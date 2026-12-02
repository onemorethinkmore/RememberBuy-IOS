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
        let resolvedAPIKey = resolveGeminiAPIKey()

        if let app = FirebaseApp.app(),
           let apiKey = app.options.apiKey, !apiKey.isEmpty, !apiKey.contains("YOUR_"),
           let projectID = app.options.projectID, !projectID.isEmpty {
            let ai = FirebaseAI.firebaseAI(backend: .googleAI())
            let attempts = ["gemini-2.5-flash-lite", "gemini-2.5-flash"]
            let config = GenerationConfig(
                temperature: 0.1,
                maxOutputTokens: 1024,
                responseMIMEType: "application/json"
            )
            for modelName in attempts {
                do {
                    let model = ai.generativeModel(modelName: modelName, generationConfig: config)
                    let response = try await model.generateContent(resized, prompt)
                    if let raw = response.text, let decoded = decodeAIJSON(raw) {
                        if !decoded.isRecognizable {
                            return decoded
                        }
                        if !decoded.searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            return decoded
                        }
                    }
                } catch {
                    lastError = error
                }
            }
        }

        // Fallback 1: Direct Gemini REST via GoogleService-Info API key (bypasses sideload AppCheck failure)
        if let apiKey = resolvedAPIKey {
            do {
                if let direct = try await recognizeViaGeminiREST(image: resized, prompt: prompt, apiKey: apiKey) {
                    if !direct.isRecognizable {
                        return direct
                    }
                    if !direct.searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return direct
                    }
                }
            } catch {
                lastError = error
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

    private static func resolveGeminiAPIKey() -> String? {
        if let fbKey = FirebaseApp.app()?.options.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
           !fbKey.isEmpty, !fbKey.contains("YOUR_") {
            return fbKey
        }
        if let plistPath = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
           let dict = NSDictionary(contentsOfFile: plistPath) as? [String: Any],
           let plistKey = (dict["API_KEY"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !plistKey.isEmpty, !plistKey.contains("YOUR_") {
            return plistKey
        }
        return nil
    }

    private static func decodeAIJSON(_ raw: String) -> AIRecognizedProduct? {
        var cleaned = raw
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = cleaned.firstIndex(of: "{"),
           let end = cleaned.lastIndex(of: "}"),
           start <= end {
            cleaned = String(cleaned[start...end])
        }
        guard let data = cleaned.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(AIRecognizedProduct.self, from: data)
    }

    private static func recognizeViaGeminiREST(image: UIImage, prompt: String, apiKey: String) async throws -> AIRecognizedProduct? {
        guard let jpegData = image.jpegData(compressionQuality: 0.8) else { return nil }
        let models = ["gemini-2.5-flash-lite", "gemini-2.5-flash"]
        let body: [String: Any] = [
            "contents": [[
                "parts": [
                    ["text": prompt],
                    ["inline_data": ["mime_type": "image/jpeg", "data": jpegData.base64EncodedString()]]
                ]
            ]],
            "generationConfig": [
                "temperature": 0.1,
                "maxOutputTokens": 1024,
                "responseMimeType": "application/json",
                "thinkingConfig": ["thinkingBudget": 0]
            ]
        ]
        let serializedBody = try JSONSerialization.data(withJSONObject: body)
        var lastRESTError: Error?

        for modelName in models {
            guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):generateContent?key=\(apiKey)") else {
                continue
            }
            var req = URLRequest(url: url, timeoutInterval: 15.0)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let bundleId = Bundle.main.bundleIdentifier, !bundleId.isEmpty {
                req.setValue(bundleId, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
            }
            req.httpBody = serializedBody

            do {
                let (data, response) = try await URLSession.shared.data(for: req)
                guard let http = response as? HTTPURLResponse else { continue }
                if !(200..<300).contains(http.statusCode) {
                    if let errRoot = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let errDict = errRoot["error"] as? [String: Any],
                       let msg = errDict["message"] as? String {
                        lastRESTError = NSError(
                            domain: "RememberBuyGeminiREST",
                            code: http.statusCode,
                            userInfo: [NSLocalizedDescriptionKey: msg]
                        )
                    }
                    continue
                }
                if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let candidates = root["candidates"] as? [[String: Any]],
                   let content = candidates.first?["content"] as? [String: Any],
                   let parts = content["parts"] as? [[String: Any]],
                   let text = parts.compactMap({ $0["text"] as? String }).first(where: { !$0.isEmpty }),
                   let decoded = decodeAIJSON(text) {
                    return decoded
                }
            } catch {
                lastRESTError = error
            }
        }

        if let lastRESTError {
            throw lastRESTError
        }
        return nil
    }

    static func downscaleForUI(_ image: UIImage, maxDimension: CGFloat = 1280) -> UIImage {
        resizeImage(image, maxDimension: maxDimension)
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
    var onError: ((String) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIViewController {
        let hasCameraUsageDesc = Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil
        let authStatus = AVCaptureDevice.authorizationStatus(for: .video)
        let cameraAllowed = hasCameraUsageDesc
            && UIImagePickerController.isSourceTypeAvailable(.camera)
            && authStatus != .denied
            && authStatus != .restricted

        if cameraAllowed {
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.cameraCaptureMode = .photo
            picker.allowsEditing = false
            picker.delegate = context.coordinator
            return picker
        }

        // Only fallback to photoLibrary when camera hardware is unavailable (e.g. simulator), never when user explicitly denied camera permission
        let hasPhotoUsageDesc = Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryUsageDescription") != nil
        if hasCameraUsageDesc
            && authStatus != .denied
            && authStatus != .restricted
            && !UIImagePickerController.isSourceTypeAvailable(.camera)
            && hasPhotoUsageDesc
            && UIImagePickerController.isSourceTypeAvailable(.photoLibrary) {
            let picker = UIImagePickerController()
            picker.sourceType = .photoLibrary
            picker.allowsEditing = false
            picker.delegate = context.coordinator
            return picker
        }

        let fallbackVC = UIViewController()
        fallbackVC.view.backgroundColor = .systemBackground
        let reason: String
        if !hasCameraUsageDesc {
            reason = "Info.plist 缺少相機權限設定（NSCameraUsageDescription），請重新執行 XcodeGen 或改用「從相簿上載圖片」。"
        } else if authStatus == .denied || authStatus == .restricted {
            reason = "相機權限未開啟，請前往「設定 → 記住買」開啟相機，或改用「從相簿上載圖片」。"
        } else {
            reason = "此裝置暫不支援相機拍攝，請使用「從相簿上載圖片」。"
        }
        DispatchQueue.main.async {
            self.onError?(reason)
            self.dismiss()
        }
        return fallbackVC
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraImagePicker
        init(_ parent: CameraImagePicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let picked = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage)
            let scaled = picked.map { BarcodeAndAIService.downscaleForUI($0, maxDimension: 1280) }
            picker.dismiss(animated: true) {
                self.parent.dismiss()
                if let image = scaled {
                    self.parent.onImagePicked(image)
                }
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true) {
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
        vc.setTorch(enabled: torchEnabled)
        return vc
    }

    func updateUIViewController(_ uiViewController: ScannerVC, context: Context) {
        uiViewController.setTorch(enabled: torchEnabled)
        if uiViewController.lastResetToken != resetToken {
            uiViewController.lastResetToken = resetToken
            uiViewController.resumeScanning()
        }
    }

    final class ScannerVC: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onDetected: ((String) -> Void)?
        var onCameraError: ((String) -> Void)?
        var lastResetToken: Int = 0
        private let session = AVCaptureSession()
        private let sessionQueue = DispatchQueue(label: "com.rememberbuy.barcode.session")
        private var previewLayer: AVCaptureVideoPreviewLayer?
        private var hasEmitted = false
        private var isConfigured = false
        private var desiredTorchEnabled = false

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
            sessionQueue.async { [weak self] in
                guard let self else { return }
                Self.applyTorchOnDevice(enabled: false)
                if self.session.isRunning {
                    self.session.stopRunning()
                }
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            previewLayer?.frame = view.bounds
        }

        private func checkPermissionAndStart() {
            guard Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil else {
                DispatchQueue.main.async {
                    self.onCameraError?("Info.plist 缺少相機權限設定（NSCameraUsageDescription），請重新執行 XcodeGen 或使用相簿／手動輸入條碼")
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
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if !self.isConfigured {
                    self.session.beginConfiguration()
                    if let device = AVCaptureDevice.default(for: .video),
                       let input = try? AVCaptureDeviceInput(device: device),
                       self.session.canAddInput(input) {
                        self.session.addInput(input)
                    } else {
                        self.session.commitConfiguration()
                        DispatchQueue.main.async {
                            self.onCameraError?("無法啟動相機鏡頭，請使用相簿選圖或手動輸入條碼")
                        }
                        return
                    }
                    let output = AVCaptureMetadataOutput()
                    if self.session.canAddOutput(output) {
                        self.session.addOutput(output)
                        output.setMetadataObjectsDelegate(self, queue: .main)
                        let desiredTypes: [AVMetadataObject.ObjectType] = [.ean8, .ean13, .upce, .code128, .code39, .itf14, .qr]
                        let supportedTypes = desiredTypes.filter { output.availableMetadataObjectTypes.contains($0) }
                        if !supportedTypes.isEmpty {
                            output.metadataObjectTypes = supportedTypes
                        }
                    }
                    self.session.commitConfiguration()
                    self.isConfigured = true
                }
                if !self.session.isRunning {
                    self.session.startRunning()
                }
                Self.applyTorchOnDevice(enabled: self.desiredTorchEnabled)
            }
        }

        func resumeScanning() {
            hasEmitted = false
            guard isConfigured else {
                checkPermissionAndStart()
                return
            }
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if !self.session.isRunning {
                    self.session.startRunning()
                }
                Self.applyTorchOnDevice(enabled: self.desiredTorchEnabled)
            }
        }

        func setTorch(enabled: Bool) {
            sessionQueue.async { [weak self] in
                self?.desiredTorchEnabled = enabled
                Self.applyTorchOnDevice(enabled: enabled)
            }
        }

        private static func applyTorchOnDevice(enabled: Bool) {
            guard let device = AVCaptureDevice.default(for: .video),
                  device.hasTorch,
                  device.isTorchAvailable else { return }
            do {
                try device.lockForConfiguration()
                device.torchMode = enabled ? .on : .off
                device.unlockForConfiguration()
            } catch {
                // Ignore torch errors on unsupported states
            }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !hasEmitted,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let code = obj.stringValue, !code.isEmpty else { return }
            hasEmitted = true
            sessionQueue.async { [weak self] in
                guard let self else { return }
                Self.applyTorchOnDevice(enabled: false)
                if self.session.isRunning {
                    self.session.stopRunning()
                }
            }
            onDetected?(code)
        }
    }
}
