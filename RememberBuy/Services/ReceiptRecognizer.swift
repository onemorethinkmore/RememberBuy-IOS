import Foundation
import UIKit
import FirebaseCore
import FirebaseAI
import FirebaseAppCheck

// MARK: - v67 「收據掃描入單」：用同圖片搜尋一樣嘅 Firebase AI Logic
// （Gemini 3.8 Flash 主力＋Gemini 3.5 Flash-Lite 備援，SDK 失敗再行 REST）
// 辨識香港超市收據。價錢一律用字串傳，再喺 Swift 轉 Double，避免
// 數字型別喺唔同 SDK 版本嘅差異。睇唔清楚、拆唔到價錢嘅行都要列出
// （name 填原文、價錢 null、needsReview 由解析邏輯判斷），絕對唔可以
// 靜靜丟棄或者作大。

enum ReceiptRecognizer {
    private static let primaryModelName = "gemini-3.8-flash"
    private static let fallbackModelName = "gemini-3.5-flash-lite"
    private static let totalTimeoutSeconds: UInt64 = 45

    private static let receiptPrompt = """
        你是香港超市收據辨識助手。分析圖片中的超市收據（惠康、百佳、優品360、759阿信屋等），輸出繁體中文 JSON：
        - isReceipt：圖片是否一張購物收據（true/false）。
        - storeName：店名，如「惠康」「百佳」；睇唔到就留空字串。
        - receiptDate：收據日期，格式 YYYY-MM-DD；睇唔到就留空字串。
        - items：逐行商品，每行 {name, quantity, unitPrice, lineTotal, rawText}。name 用繁中商品名；quantity 係數量（預設 "1"）；unitPrice 係單價（字串，如 "12.5"；睇唔到就 null）；lineTotal 係該行總價（字串；睇唔到就 null）；rawText 係收據上該行的原文。每一行都要列出，唔好漏；睇唔清楚、拆唔到價錢嘅行都要列出，name 填原文，價錢填 null。
        - total：收據總金額（字串，如 "105.5"；睇唔到就 null）。
        價錢全部用數字字串，唔好加 $ 號、逗號或者其他符號。
        """

    private struct ReceiptJSONDTO: Decodable {
        var isReceipt: Bool?
        var storeName: String?
        var receiptDate: String?
        var items: [ReceiptItemJSONDTO]?
        var total: String?
    }

    private struct ReceiptItemJSONDTO: Decodable {
        var name: String?
        var quantity: String?
        var unitPrice: String?
        var lineTotal: String?
        var rawText: String?
    }

    static func recognizeReceipt(from image: UIImage) async throws -> ScannedReceipt {
        try await withThrowingTaskGroup(of: ScannedReceipt.self) { group in
            group.addTask { try await runRecognition(from: image) }
            group.addTask {
                try await Task.sleep(nanoseconds: totalTimeoutSeconds * 1_000_000_000)
                throw receiptError("收據辨識逾時（超過 45 秒），請檢查網絡連線後再試。")
            }
            guard let result = try await group.next() else {
                throw receiptError("收據辨識失敗，請稍後再試。")
            }
            group.cancelAll()
            return result
        }
    }

    private static func runRecognition(from image: UIImage) async throws -> ScannedReceipt {
        let resized = BarcodeAndAIService.downscaleForUI(image, maxDimension: 1024)
        guard let app = FirebaseApp.app(),
              let apiKey = app.options.apiKey, !apiKey.isEmpty, !apiKey.contains("YOUR_"),
              let projectID = app.options.projectID, !projectID.isEmpty else {
            throw receiptError("App 尚未載入 GoogleService-Info.plist，請確認已將設定檔打包進 Resources。")
        }

        var lastError: Error?

        // 1. Firebase AI SDK（同圖片搜尋同一條已驗證可用嘅路徑）
        let ai = FirebaseAI.firebaseAI(backend: .googleAI())
        for modelName in [primaryModelName, fallbackModelName] {
            do {
                let config = GenerationConfig(
                    temperature: 0.1,
                    maxOutputTokens: 1400,
                    responseMIMEType: "application/json"
                )
                let model = ai.generativeModel(modelName: modelName, generationConfig: config)
                let response = try await model.generateContent(resized, receiptPrompt)
                if let raw = response.text, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return try parseReceiptJSON(raw)
                }
            } catch {
                lastError = error
                continue
            }
        }

        // 2. REST 備援：Firebase Vertex endpoint → Gemini Developer endpoint
        for useVertex in [true, false] {
            do {
                let raw = try await recognizeViaREST(
                    image: resized,
                    apiKey: apiKey,
                    projectID: projectID,
                    googleAppID: app.options.googleAppID,
                    useFirebaseVertexEndpoint: useVertex
                )
                return try parseReceiptJSON(raw)
            } catch {
                lastError = error
                continue
            }
        }

        throw mapRecognitionError(lastError)
    }

    private static func recognizeViaREST(
        image: UIImage,
        apiKey: String,
        projectID: String,
        googleAppID: String,
        useFirebaseVertexEndpoint: Bool
    ) async throws -> String {
        guard let jpegData = image.jpegData(compressionQuality: 0.85) else {
            throw receiptError("圖片 JPEG 編碼失敗")
        }

        var lastError: Error?
        for modelName in [primaryModelName, fallbackModelName] {
            let endpoint = useFirebaseVertexEndpoint
                ? "https://firebasevertexai.googleapis.com/v1beta/projects/\(projectID)/models/\(modelName):generateContent"
                : "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):generateContent?key=\(apiKey)"
            guard let url = URL(string: endpoint) else { continue }

            let body: [String: Any] = [
                "contents": [[
                    "role": "user",
                    "parts": [
                        ["inline_data": ["mime_type": "image/jpeg", "data": jpegData.base64EncodedString()]],
                        ["text": receiptPrompt]
                    ]
                ]],
                "generationConfig": [
                    "temperature": 0.1,
                    "maxOutputTokens": 1400,
                    "responseMimeType": "application/json",
                    "thinkingConfig": ["thinkingBudget": 0],
                    "responseSchema": [
                        "type": "OBJECT",
                        "properties": [
                            "isReceipt": ["type": "BOOLEAN"],
                            "storeName": ["type": "STRING"],
                            "receiptDate": ["type": "STRING"],
                            "items": ["type": "ARRAY", "items": [
                                "type": "OBJECT",
                                "properties": [
                                    "name": ["type": "STRING"],
                                    "quantity": ["type": "STRING"],
                                    "unitPrice": ["type": "STRING"],
                                    "lineTotal": ["type": "STRING"],
                                    "rawText": ["type": "STRING"]
                                ]
                            ]],
                            "total": ["type": "STRING"]
                        ],
                        "required": ["isReceipt", "storeName", "receiptDate", "items", "total"]
                    ]
                ]
            ]
            var req = URLRequest(url: url, timeoutInterval: 15.0)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let bundleId = Bundle.main.bundleIdentifier, !bundleId.isEmpty {
                req.setValue(bundleId, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
            }
            if useFirebaseVertexEndpoint {
                req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
                req.setValue(googleAppID, forHTTPHeaderField: "X-Firebase-AppId")
                if let acToken = try? await AppCheck.appCheck().token(forcingRefresh: false).token {
                    req.setValue(acToken, forHTTPHeaderField: "X-Firebase-AppCheck")
                }
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            do {
                let (data, response) = try await URLSession.shared.data(for: req)
                let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard (200..<300).contains(statusCode) else {
                    var apiMessage = "HTTP \(statusCode)"
                    if let errRoot = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let errObj = errRoot["error"] as? [String: Any],
                       let msg = errObj["message"] as? String, !msg.isEmpty {
                        apiMessage = "HTTP \(statusCode): \(msg)"
                    }
                    lastError = receiptError(apiMessage)
                    continue
                }
                guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let candidates = root["candidates"] as? [[String: Any]],
                      let content = candidates.first?["content"] as? [String: Any],
                      let parts = content["parts"] as? [[String: Any]] else {
                    lastError = receiptError("Gemini (\(modelName)) 未回傳有效內容")
                    continue
                }
                let text = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    lastError = receiptError("Gemini (\(modelName)) 未回傳有效內容")
                    continue
                }
                return text
            } catch {
                lastError = error
            }
        }

        throw lastError ?? receiptError("Gemini REST 連線失敗")
    }

    private static func parseReceiptJSON(_ raw: String) throws -> ScannedReceipt {
        let cleaned = raw
            .replacingOccurrences(of: "```json", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var jsonText = cleaned
        if let start = cleaned.firstIndex(of: "{"),
           let end = cleaned.lastIndex(of: "}"),
           start < end {
            jsonText = String(cleaned[start...end])
        }

        guard let data = jsonText.data(using: .utf8),
              let dto = try? JSONDecoder().decode(ReceiptJSONDTO.self, from: data) else {
            throw receiptError("收據辨識結果解析失敗，請再試一次。")
        }

        guard dto.isReceipt == true else {
            throw receiptError("呢張相唔似係收據，請對準收據再影一次。")
        }

        let lines: [ReceiptLineItem] = (dto.items ?? []).compactMap { item in
            let rawText = (item.rawText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (item.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedName = name.isEmpty ? rawText : name
            guard !resolvedName.isEmpty else { return nil }
            let quantity = Int((item.quantity ?? "1").trimmingCharacters(in: .whitespacesAndNewlines)) ?? 1
            let unitPrice = parseMoney(item.unitPrice)
            let lineTotal = parseMoney(item.lineTotal)
            return ReceiptLineItem(
                name: String(resolvedName.prefix(100)),
                quantity: min(max(quantity, 1), 9999),
                unitPrice: unitPrice,
                lineTotal: lineTotal,
                rawText: String(rawText.prefix(200)),
                needsReview: unitPrice == nil && lineTotal == nil
            )
        }

        guard !lines.isEmpty else {
            throw receiptError("收據上面搵唔到任何商品行，請影清楚啲再試一次。")
        }

        return ScannedReceipt(
            id: "receipt_\(Int64(Date().timeIntervalSince1970 * 1000))_\(UUID().uuidString.prefix(8))",
            storeName: String((dto.storeName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(50)),
            dateText: String((dto.receiptDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(20)),
            total: parseMoney(dto.total),
            lines: lines,
            createdAtMillis: Int64(Date().timeIntervalSince1970 * 1000)
        )
    }

    private static func parseMoney(_ raw: String?) -> Double? {
        guard var cleaned = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !cleaned.isEmpty,
              !cleaned.equalsIgnoreCase("null") else { return nil }
        cleaned = cleaned
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "HK", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(cleaned), value >= 0 else { return nil }
        return value
    }

    private static func mapRecognitionError(_ error: Error?) -> Error {
        guard let error else { return receiptError("收據辨識失敗，請稍後再試。") }
        let message = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        if message.isEmpty { return receiptError("收據辨識失敗，請稍後再試。") }
        if message.localizedCaseInsensitiveContains("app check") || message.localizedCaseInsensitiveContains("appcheck") {
            return receiptError("\(message) —— 如果提到 App Check：請確認已將 App 內顯示嘅真 Debug Token 登記到 Firebase Console（remember-buy）→ App Check → Apps → com.rememberbuy.ios → Manage debug tokens，並重新開啟 App。")
        }
        return error
    }

    private static func receiptError(_ message: String) -> NSError {
        NSError(domain: "RememberBuyReceipt", code: -20, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

private extension String {
    func equalsIgnoreCase(_ other: String) -> Bool {
        lowercased() == other.lowercased()
    }
}
