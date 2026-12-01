import Foundation
import SwiftUI
import AVFoundation
import Vision
import FirebaseCore
import FirebaseAI
import UIKit

struct AIRecognizedProduct: Codable {
    let isRecognizable: Bool
    let productName: String
    let searchKeyword: String
    let fallbackKeywords: [String]?
    let suggestedCategory: String
    let suggestedUnit: String
}

enum BarcodeAndAIService {
    // MARK: - OpenFoodFacts / OpenProductsFacts / OpenBeautyFacts Lookup
    static func lookupBarcode(_ code: String) async -> String? {
        let hosts = [
            "https://world.openfoodfacts.org/api/v2/product/\(code).json",
            "https://world.openproductsfacts.org/api/v2/product/\(code).json",
            "https://world.openbeautyfacts.org/api/v2/product/\(code).json"
        ]
        for host in hosts {
            guard let url = URL(string: host) else { continue }
            if let (data, _) = try? await URLSession.shared.data(from: url),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let status = root["status"] as? Int, status == 1,
               let product = root["product"] as? [String: Any] {
                let rawName = (product["product_name_zh_hk"] as? String)
                    ?? (product["product_name_zh"] as? String)
                    ?? (product["product_name"] as? String)
                    ?? (product["product_name_en"] as? String)
                if let name = rawName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                    let qty = (product["quantity"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    return (!qty.isEmpty && !name.contains(qty)) ? "\(name) \(qty)" : name
                }
            }
        }
        return nil
    }

    // MARK: - Native Vision Barcode Detection from Album Photo
    static func detectBarcode(in image: UIImage) async -> String? {
        guard let cgImage = image.cgImage else { return nil }
        return await withCheckedContinuation { continuation in
            let request = VNDetectBarcodesRequest { req, _ in
                let results = req.results as? [VNBarcodeObservation]
                let firstPayload = results?.first(where: { ($0.payloadStringValue ?? "").isEmpty == false })?.payloadStringValue
                continuation.resume(returning: firstPayload)
            }
            request.symbologies = [.ean13, .ean8, .upce, .code128, .qr]
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    // MARK: - Firebase AI Logic (1:1 ProductVisionRecognizer.kt prompt, schema & fallback)
    static func recognizeProduct(from image: UIImage) async throws -> AIRecognizedProduct {
        guard FirebaseApp.app() != nil else {
            throw NSError(
                domain: "RememberBuyFirebase",
                code: -10,
                userInfo: [NSLocalizedDescriptionKey: "尚未配置 GoogleService-Info.plist，請加入並啟用 Firebase AI Logic 後再使用 AI 拍照識貨。"]
            )
        }
        let resized = resizeImage(image, maxDimension: 1024)
        let prompt = """
        辨識圖片中的香港超市商品，輸出繁體中文 JSON（供惠康／百佳搜價）：
        - isRecognizable：見到食品、飲品、生鮮或日用品即為 true；太模糊／無關則 false。
        - productName：完整繁中名稱（含品牌及包裝規格，如「維他檸檬茶 250ml 6包裝」）。
        - searchKeyword：2-7字核心搜尋詞，去除容量／重量／數量（如「維他檸檬茶」「富士蘋果」「Tempo 紙巾」）。
        - fallbackKeywords：最多 2 個更簡短或中英別名。
        - suggestedCategory / suggestedUnit：選最合適分類與香港常用單位。
        """
        let ai = FirebaseAI.firebaseAI(backend: .googleAI())
        let attempts = ["gemini-2.5-flash-lite", "gemini-2.5-flash", "gemini-2.5-flash-lite"]
        let config = GenerationConfig(
            temperature: 0.1,
            maxOutputTokens: 260,
            responseMIMEType: "application/json"
        )

        var lastError: Error?
        for (idx, modelName) in attempts.enumerated() {
            if idx == 2 { try? await Task.sleep(nanoseconds: 600_000_000) }
            do {
                let model = ai.generativeModel(modelName: modelName, generationConfig: config)
                let response = try await model.generateContent(resized, prompt)
                if let raw = response.text {
                    let cleaned = raw
                        .replacingOccurrences(of: "```json", with: "")
                        .replacingOccurrences(of: "```", with: "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if let data = cleaned.data(using: .utf8) {
                        return try JSONDecoder().decode(AIRecognizedProduct.self, from: data)
                    }
                }
            } catch {
                lastError = error
            }
        }
        throw lastError ?? NSError(domain: "FirebaseAI", code: -1, userInfo: [NSLocalizedDescriptionKey: "AI 識貨暫時無法使用"])
    }

    private static func resizeImage(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let maxSide = max(size.width, size.height)
        guard maxSide > 0 else { return image }
        let scale = min(maxDimension / maxSide, 1.0)
        let targetSize = CGSize(width: max(1, floor(size.width * scale)), height: max(1, floor(size.height * scale)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}

struct CameraImagePicker: UIViewControllerRepresentable {
    let onImagePicked: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraImagePicker
        init(_ parent: CameraImagePicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let picked = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage)
            parent.dismiss()
            if let image = picked {
                DispatchQueue.main.async {
                    self.parent.onImagePicked(image)
                }
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

struct BarcodeScannerPreview: UIViewControllerRepresentable {
    let torchEnabled: Bool
    let onDetected: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerVC {
        let vc = ScannerVC()
        vc.onDetected = onDetected
        vc.setTorch(enabled: torchEnabled)
        return vc
    }

    func updateUIViewController(_ uiViewController: ScannerVC, context: Context) {
        uiViewController.setTorch(enabled: torchEnabled)
    }

    final class ScannerVC: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onDetected: ((String) -> Void)?
        private let session = AVCaptureSession()
        private var previewLayer: AVCaptureVideoPreviewLayer?
        private var hasEmitted = false

        override func viewDidLoad() {
            super.viewDidLoad()
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device) else { return }
            if session.canAddInput(input) { session.addInput(input) }

            let output = AVCaptureMetadataOutput()
            if session.canAddOutput(output) {
                session.addOutput(output)
                output.setMetadataObjectsDelegate(self, queue: .main)
                output.metadataObjectTypes = [.ean8, .ean13, .upce, .code128, .qr]
            }

            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.frame = view.bounds
            preview.videoGravity = .resizeAspectFill
            view.layer.addSublayer(preview)
            previewLayer = preview
            DispatchQueue.global(qos: .userInitiated).async { self.session.startRunning() }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            previewLayer?.frame = view.bounds
        }

        func setTorch(enabled: Bool) {
            guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
            try? device.lockForConfiguration()
            device.torchMode = enabled ? .on : .off
            device.unlockForConfiguration()
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !hasEmitted,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let code = obj.stringValue else { return }
            hasEmitted = true
            session.stopRunning()
            onDetected?(code)
        }
    }
}