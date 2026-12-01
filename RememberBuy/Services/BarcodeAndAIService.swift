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
    // MARK: - OpenFoodFacts / OpenProductsFacts / OpenBeautyFacts / UPCitemdb Lookup
    static func lookupBarcode(_ code: String) async -> String? {
        let cleanCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanCode.isEmpty else { return nil }
        let hosts = [
            "https://world.openfoodfacts.org/api/v2/product/\(cleanCode).json",
            "https://world.openproductsfacts.org/api/v2/product/\(cleanCode).json",
            "https://world.openbeautyfacts.org/api/v2/product/\(cleanCode).json"
        ]
        for host in hosts {
            guard let url = URL(string: host) else { continue }
            var req = URLRequest(url: url, timeoutInterval: 6.0)
            req.setValue("RememberBuy-iOS/1.0 (https://rememberbuy.app)", forHTTPHeaderField: "User-Agent")
            if let (data, _) = try? await URLSession.shared.data(for: req),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let status = (root["status"] as? NSNumber)?.intValue, status == 1,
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
        // Fallback: UPCitemdb trial endpoint
        if let upcUrl = URL(string: "https://api.upcitemdb.com/prod/trial/lookup?upc=\(cleanCode)") {
            var req = URLRequest(url: upcUrl, timeoutInterval: 6.0)
            req.setValue("RememberBuy-iOS/1.0", forHTTPHeaderField: "User-Agent")
            if let (data, _) = try? await URLSession.shared.data(for: req),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let items = root["items"] as? [[String: Any]],
               let title = (items.first?["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !title.isEmpty {
                return title
            }
        }
        return nil
    }

    // MARK: - Native Vision Barcode Detection from Album Photo
    static func detectBarcode(in image: UIImage) async -> String? {
        let normalized = normalizeImage(image)
        guard let cgImage = normalized.cgImage else { return nil }
        return await withCheckedContinuation { continuation in
            let request = VNDetectBarcodesRequest { req, _ in
                let results = req.results as? [VNBarcodeObservation]
                let firstPayload = results?.first(where: { ($0.payloadStringValue ?? "").isEmpty == false })?.payloadStringValue
                continuation.resume(returning: firstPayload)
            }
            request.symbologies = [.ean13, .ean8, .upce, .code128, .code39, .itf14, .qr, .dataMatrix]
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

    static func recognizeTextKeywords(in image: UIImage) async -> String? {
        let normalized = normalizeImage(image)
        guard let cgImage = normalized.cgImage else { return nil }
        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { req, _ in
                let observations = req.results as? [VNRecognizedTextObservation] ?? []
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { $0.count >= 2 && $0.count <= 24 }
                let best = lines.prefix(2).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                continuation.resume(returning: best.isEmpty ? nil : best)
            }
            request.recognitionLanguages = ["zh-Hant", "en-US"]
            request.recognitionLevel = .accurate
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

    // MARK: - Firebase AI Logic + REST + Vision Fallback
    static func recognizeProduct(from image: UIImage) async throws -> AIRecognizedProduct {
        let resized = resizeImage(image, maxDimension: 1024)
        let prompt = """
        辨識圖片中的香港超市商品，輸出繁體中文 JSON（供惠康／百佳搜價）：
        - isRecognizable：見到食品、飲品、生鮮或日用品即為 true；太模糊／無關則 false。
        - productName：完整繁中名稱（含品牌及包裝規格，如「維他檸檬茶 250ml 6包裝」）。
        - searchKeyword：2-7字核心搜尋詞，去除容量／重量／數量（如「維他檸檬茶」「富士蘋果」「Tempo 紙巾」）。
        - fallbackKeywords：最多 2 個更簡短或中英別名。
        - suggestedCategory / suggestedUnit：選最合適分類與香港常用單位。
        """

        var lastError: Error?
        if FirebaseApp.app() != nil {
            let ai = FirebaseAI.firebaseAI(backend: .googleAI())
            let attempts = ["gemini-2.5-flash-lite", "gemini-2.5-flash"]
            let config = GenerationConfig(
                temperature: 0.1,
                maxOutputTokens: 260,
                responseMIMEType: "application/json"
            )
            for modelName in attempts {
                do {
                    let model = ai.generativeModel(modelName: modelName, generationConfig: config)
                    let response = try await model.generateContent(resized, prompt)
                    if let raw = response.text, let decoded = decodeAIJSON(raw) {
                        return decoded
                    }
                } catch {
                    lastError = error
                }
            }

            // Fallback 1: Direct Gemini REST via GoogleService-Info API key (bypasses sideload AppCheck failure)
            if let apiKey = FirebaseApp.app()?.options.apiKey, !apiKey.isEmpty,
               let direct = try? await recognizeViaGeminiREST(image: resized, prompt: prompt, apiKey: apiKey) {
                return direct
            }
        }

        // Fallback 2: Barcode inside image
        if let barcode = await detectBarcode(in: resized),
           let apiName = await lookupBarcode(barcode) {
            return AIRecognizedProduct(
                isRecognizable: true,
                productName: apiName,
                searchKeyword: apiName,
                fallbackKeywords: [barcode],
                suggestedCategory: "其他",
                suggestedUnit: "個"
            )
        }

        // Fallback 3: Native Apple Vision OCR packaging text recognition
        if let ocrText = await recognizeTextKeywords(in: resized) {
            return AIRecognizedProduct(
                isRecognizable: true,
                productName: ocrText,
                searchKeyword: String(ocrText.prefix(12)),
                fallbackKeywords: nil,
                suggestedCategory: "其他",
                suggestedUnit: "個"
            )
        }

        throw lastError ?? NSError(
            domain: "RememberBuyAI",
            code: -10,
            userInfo: [NSLocalizedDescriptionKey: "未能透過 AI 或圖片文字辨識商品，請靠近正面拍攝包裝或直接使用下方商品搜尋。"]
        )
    }

    private static func decodeAIJSON(_ raw: String) -> AIRecognizedProduct? {
        let cleaned = raw
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = cleaned.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(AIRecognizedProduct.self, from: data)
    }

    private static func recognizeViaGeminiREST(image: UIImage, prompt: String, apiKey: String) async throws -> AIRecognizedProduct? {
        guard let jpegData = image.jpegData(compressionQuality: 0.78),
              let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-lite:generateContent?key=\(apiKey)") else {
            return nil
        }
        let body: [String: Any] = [
            "contents": [[
                "parts": [
                    ["text": prompt],
                    ["inline_data": ["mime_type": "image/jpeg", "data": jpegData.base64EncodedString()]]
                ]
            ]],
            "generationConfig": [
                "temperature": 0.1,
                "maxOutputTokens": 260,
                "responseMimeType": "application/json"
            ]
        ]
        var req = URLRequest(url: url, timeoutInterval: 12.0)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.first?["text"] as? String else { return nil }
        return decodeAIJSON(text)
    }

    private static func normalizeImage(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up, image.cgImage != nil { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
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
    var onCancel: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        let hasCamera = UIImagePickerController.isSourceTypeAvailable(.camera)
            && AVCaptureDevice.default(for: .video) != nil
        let authStatus = AVCaptureDevice.authorizationStatus(for: .video)
        let cameraAllowed = hasCamera && (authStatus == .authorized || authStatus == .notDetermined)
        if cameraAllowed {
            picker.sourceType = .camera
            picker.cameraCaptureMode = .photo
        } else {
            picker.sourceType = .photoLibrary
        }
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
            DispatchQueue.main.async {
                self.parent.dismiss()
                if let image = picked {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        self.parent.onImagePicked(image)
                    }
                }
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            DispatchQueue.main.async {
                self.parent.onCancel?()
                self.parent.dismiss()
            }
        }
    }
}

struct BarcodeScannerPreview: UIViewControllerRepresentable {
    let torchEnabled: Bool
    var resetToken: Int = 0
    var onCameraError: ((String) -> Void)? = nil
    let onDetected: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerVC {
        let vc = ScannerVC()
        vc.onDetected = onDetected
        vc.onCameraError = onCameraError
        vc.lastResetToken = resetToken
        vc.desiredTorch = torchEnabled
        return vc
    }

    func updateUIViewController(_ uiViewController: ScannerVC, context: Context) {
        uiViewController.onDetected = onDetected
        uiViewController.onCameraError = onCameraError
        uiViewController.setTorch(enabled: torchEnabled)
        if uiViewController.lastResetToken != resetToken {
            uiViewController.lastResetToken = resetToken
            uiViewController.resumeScanning()
        }
    }

    static func dismantleUIViewController(_ uiViewController: ScannerVC, coordinator: ()) {
        uiViewController.stopSession()
    }

    final class ScannerVC: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onDetected: ((String) -> Void)?
        var onCameraError: ((String) -> Void)?
        var lastResetToken: Int = 0
        var desiredTorch: Bool = false

        private let session = AVCaptureSession()
        private let sessionQueue = DispatchQueue(label: "com.rememberbuy.barcode.session")
        private var previewLayer: AVCaptureVideoPreviewLayer?
        private var hasEmitted = false
        private var isConfigured = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.frame = view.bounds
            preview.videoGravity = .resizeAspectFill
            view.layer.addSublayer(preview)
            previewLayer = preview
            checkPermissionAndStart()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            stopSession()
        }

        func stopSession() {
            let captureSession = session
            sessionQueue.async {
                if captureSession.isRunning {
                    captureSession.stopRunning()
                }
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            previewLayer?.frame = view.bounds
        }

        private func checkPermissionAndStart() {
            guard AVCaptureDevice.default(for: .video) != nil else {
                DispatchQueue.main.async {
                    self.onCameraError?("此裝置無法使用相機鏡頭，請改用「相簿圖片掃條碼」或手動輸入")
                }
                return
            }

            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                configureAndStartSession()
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                    DispatchQueue.main.async {
                        if granted {
                            self?.configureAndStartSession()
                        } else {
                            self?.onCameraError?("請在 iPhone 設定允許相機權限，或改用相簿／手動輸入條碼")
                        }
                    }
                }
            default:
                DispatchQueue.main.async {
                    self.onCameraError?("相機權限未開啟，請前往「設定 → 記住買」開啟相機，或使用下方手動／相簿查詢")
                }
            }
        }

        private func configureAndStartSession() {
            let captureSession = session
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if !self.isConfigured {
                    captureSession.beginConfiguration()
                    if captureSession.canSetSessionPreset(.high) {
                        captureSession.sessionPreset = .high
                    }

                    guard let device = AVCaptureDevice.default(for: .video),
                          let input = try? AVCaptureDeviceInput(device: device),
                          captureSession.canAddInput(input) else {
                        captureSession.commitConfiguration()
                        DispatchQueue.main.async {
                            self.onCameraError?("無法啟動相機鏡頭，請使用相簿選圖或手動輸入條碼")
                        }
                        return
                    }
                    captureSession.addInput(input)

                    let output = AVCaptureMetadataOutput()
                    if captureSession.canAddOutput(output) {
                        captureSession.addOutput(output)
                        output.setMetadataObjectsDelegate(self, queue: .main)
                        let desiredTypes: [AVMetadataObject.ObjectType] = [.ean8, .ean13, .upce, .code128, .code39, .itf14, .qr]
                        let supportedTypes = desiredTypes.filter { output.availableMetadataObjectTypes.contains($0) }
                        if !supportedTypes.isEmpty {
                            output.metadataObjectTypes = supportedTypes
                        }
                    }

                    captureSession.commitConfiguration()
                    self.isConfigured = true
                }

                if !captureSession.isRunning {
                    captureSession.startRunning()
                }
                if self.desiredTorch {
                    self.applyTorch(enabled: true)
                }
            }
        }

        func resumeScanning() {
            hasEmitted = false
            guard isConfigured else {
                checkPermissionAndStart()
                return
            }
            let captureSession = session
            sessionQueue.async {
                if !captureSession.isRunning {
                    captureSession.startRunning()
                }
            }
        }

        func setTorch(enabled: Bool) {
            desiredTorch = enabled
            guard isConfigured, AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
            sessionQueue.async { [weak self] in
                self?.applyTorch(enabled: enabled)
            }
        }

        private func applyTorch(enabled: Bool) {
            guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
            do {
                try device.lockForConfiguration()
                device.torchMode = enabled ? .on : .off
                device.unlockForConfiguration()
            } catch {
                // Ignore torch lock failures
            }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !hasEmitted,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let code = obj.stringValue, !code.isEmpty else { return }
            hasEmitted = true
            let captureSession = session
            sessionQueue.async {
                if captureSession.isRunning {
                    captureSession.stopRunning()
                }
            }
            onDetected?(code)
        }
    }
}