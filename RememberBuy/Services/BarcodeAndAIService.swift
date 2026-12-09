import Foundation
import SwiftUI
import AVFoundation
import Vision
import FirebaseCore
import FirebaseAI
import FirebaseAppCheck
import UIKit

struct AIRecognizedProduct: Codable {
    let isRecognizable: Bool
    let productName: String
    let searchKeyword: String
    let fallbackKeywords: [String]?
    let suggestedCategory: String
    let suggestedUnit: String
    var recognitionSource: String? = nil
    var diagnosticNote: String? = nil

    enum CodingKeys: String, CodingKey {
        case isRecognizable
        case productName
        case searchKeyword
        case fallbackKeywords
        case suggestedCategory
        case suggestedUnit
        case recognitionSource
        case diagnosticNote
    }

    init(
        isRecognizable: Bool,
        productName: String,
        searchKeyword: String,
        fallbackKeywords: [String]?,
        suggestedCategory: String,
        suggestedUnit: String,
        recognitionSource: String? = nil,
        diagnosticNote: String? = nil
    ) {
        self.isRecognizable = isRecognizable
        self.productName = productName
        self.searchKeyword = searchKeyword
        self.fallbackKeywords = fallbackKeywords
        self.suggestedCategory = suggestedCategory
        self.suggestedUnit = suggestedUnit
        self.recognitionSource = recognitionSource
        self.diagnosticNote = diagnosticNote
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawName = (try? c.decodeIfPresent(String.self, forKey: .productName))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawKw = (try? c.decodeIfPresent(String.self, forKey: .searchKeyword))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.isRecognizable = (try? c.decodeIfPresent(Bool.self, forKey: .isRecognizable)) ?? (!rawName.isEmpty || !rawKw.isEmpty)
        self.productName = rawName.isEmpty ? rawKw : rawName
        self.searchKeyword = rawKw.isEmpty ? rawName : rawKw
        self.fallbackKeywords = try? c.decodeIfPresent([String].self, forKey: .fallbackKeywords)
        let cat = (try? c.decodeIfPresent(String.self, forKey: .suggestedCategory))?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.suggestedCategory = (cat?.isEmpty == false) ? cat! : "其他"
        let unit = (try? c.decodeIfPresent(String.self, forKey: .suggestedUnit))?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.suggestedUnit = (unit?.isEmpty == false) ? unit! : "個"
        self.recognitionSource = try? c.decodeIfPresent(String.self, forKey: .recognitionSource)
        self.diagnosticNote = try? c.decodeIfPresent(String.self, forKey: .diagnosticNote)
    }
}

enum BarcodeAndAIService {
    // MARK: - OpenFoodFacts / OpenProductsFacts / OpenBeautyFacts / UPCitemdb Lookup (Language-Aware)
    static func lookupBarcode(_ code: String, preferChinese: Bool = true) async -> String? {
        let cleanCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanCode.isEmpty else { return nil }

        var codeCandidates = [cleanCode]
        if cleanCode.count == 13 && cleanCode.hasPrefix("0") {
            codeCandidates.append(String(cleanCode.dropFirst()))
        }

        let zhKeys = ["product_name_zh_hk", "product_name_zh_tw", "product_name_hant", "product_name_zh", "generic_name_zh_hk", "generic_name_zh", "product_name", "product_name_en"]
        let enKeys = ["product_name_en", "generic_name_en", "product_name", "product_name_zh_hk", "product_name_zh_tw", "product_name_zh"]
        let fieldOrder = preferChinese ? zhKeys : enKeys

        for candidateCode in codeCandidates {
            let hosts = [
                "https://world.openfoodfacts.org/api/v2/product/\(candidateCode).json",
                "https://world.openproductsfacts.org/api/v2/product/\(candidateCode).json",
                "https://world.openbeautyfacts.org/api/v2/product/\(candidateCode).json"
            ]
            for host in hosts {
                guard let url = URL(string: host) else { continue }
                var req = URLRequest(url: url, timeoutInterval: 6.0)
                req.setValue("RememberBuy-iOS/1.0 (https://rememberbuy.app)", forHTTPHeaderField: "User-Agent")
                if let (data, _) = try? await URLSession.shared.data(for: req),
                   let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let status = (root["status"] as? NSNumber)?.intValue, status == 1,
                   let product = root["product"] as? [String: Any] {
                    let pickedName = fieldOrder
                        .compactMap { (product[$0] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .first { !$0.isEmpty }
                    if let name = pickedName {
                        let qty = (product["quantity"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        let full = (!qty.isEmpty && !name.lowercased().contains(qty.lowercased())) ? "\(name) \(qty)" : name
                        // 同 Android 一致：OFF 名冇中文時，用百佳條碼直搜嘅中文名
                        if preferChinese && !containsCJK(full) {
                            let storeQuotes = await SupermarketPriceService.shared.searchByBarcode(cleanCode)
                            if let storeName = storeQuotes.first(where: { containsCJK($0.name) })?.name {
                                return storeName
                            }
                        }
                        return await localizeProductName(full, barcode: cleanCode, preferChinese: preferChinese)
                    }
                }
            }
        }

        // Fallback: UPCitemdb trial endpoint
        for candidateCode in codeCandidates {
            if let upcUrl = URL(string: "https://api.upcitemdb.com/prod/trial/lookup?upc=\(candidateCode)") {
                var req = URLRequest(url: upcUrl, timeoutInterval: 6.0)
                req.setValue("RememberBuy-iOS/1.0", forHTTPHeaderField: "User-Agent")
                if let (data, _) = try? await URLSession.shared.data(for: req),
                   let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let items = root["items"] as? [[String: Any]],
                   let title = (items.first?["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !title.isEmpty {
                    return await localizeProductName(title, barcode: cleanCode, preferChinese: preferChinese)
                }
            }
        }
        return nil
    }

    private static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
    }

    /// 判斷名稱是否已經以目標語言為主。
    /// 中文：要有中文字，而且英文字母數量唔多過中文字（例如「Sweet 豉油 for Dimsum」中英夾雜、英文佔多數，會判為唔符合，要翻譯）。
    /// 英文：唔可以有中文字。
    private static func matchesLanguage(_ text: String, preferChinese: Bool) -> Bool {
        var cjkCount = 0
        var latinCount = 0
        for scalar in text.unicodeScalars {
            if (0x4E00...0x9FFF).contains(scalar.value) {
                cjkCount += 1
            } else if (65...90).contains(scalar.value) || (97...122).contains(scalar.value) {
                latinCount += 1
            }
        }
        if preferChinese {
            return cjkCount > 0 && latinCount <= cjkCount
        }
        return cjkCount == 0
    }

    private static func localizeProductName(_ rawName: String, barcode: String, preferChinese: Bool) async -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return rawName }
        if matchesLanguage(trimmed, preferChinese: preferChinese) {
            return trimmed
        }

        if let aiTranslated = await translateProductNameWithGemini(trimmed, barcode: barcode, toChinese: preferChinese) {
            let clean = aiTranslated.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty && matchesLanguage(clean, preferChinese: preferChinese) {
                return clean
            }
        }

        // 本地字典只做部分替換會做出「Sweet 豉油 for Dim Sum」咁嘅中英夾雜名；
        // 替換後唔符合目標語言就寧願用返原名。
        let local = translateProductNameLocally(trimmed, toChinese: preferChinese)
        return matchesLanguage(local, preferChinese: preferChinese) ? local : trimmed
    }

    private static func translateProductNameWithGemini(_ name: String, barcode: String, toChinese: Bool) async -> String? {
        guard let app = FirebaseApp.app(),
              let apiKey = app.options.apiKey, !apiKey.isEmpty, !apiKey.contains("YOUR_") else {
            return nil
        }

        let prompt = toChinese
            ? "將以下香港超市條碼商品名稱翻譯成簡潔自然的香港繁體中文商品名稱（保留品牌、品名及容量／規格，例如「LKK's PREMIUM DARK SOY SAUCE 500ml」轉成「李錦記 特級老抽 500ml」）。只輸出商品名稱本身，不要任何解釋。條碼：\(barcode)，原名：\(name)"
            : "Translate the following Hong Kong supermarket product name into concise, natural English (keep brand, product name, and size/volume, e.g. '李錦記 特級老抽 500ml' -> 'Lee Kum Kee Premium Dark Soy Sauce 500ml'). Output ONLY the product name with no explanation. Barcode: \(barcode), Original: \(name)"

        // 先用 Firebase AI SDK（同圖片搜尋同一條已驗證可用嘅路徑），失敗先行 REST
        let ai = FirebaseAI.firebaseAI(backend: .googleAI())
        for modelName in ["gemini-3.8-flash", "gemini-3.5-flash-lite"] {
            let config = GenerationConfig(temperature: 0.1, maxOutputTokens: 96)
            let model = ai.generativeModel(modelName: modelName, generationConfig: config)
            if let response = try? await model.generateContent(prompt),
               let text = response.text?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty {
                return text
                    .replacingOccurrences(of: "\"", with: "")
                    .components(separatedBy: .newlines)
                    .first?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        let body: [String: Any] = [
            "contents": [[
                "parts": [["text": prompt]]
            ]],
            "generationConfig": [
                "temperature": 0.1,
                "maxOutputTokens": 96,
                "thinkingConfig": ["thinkingBudget": 0]
            ]
        ]
        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else { return nil }

        var endpoints: [(url: String, isFirebaseVertex: Bool)] = []
        if let projectID = app.options.projectID, !projectID.isEmpty {
            endpoints.append(("https://firebasevertexai.googleapis.com/v1beta/projects/\(projectID)/models/gemini-3.5-flash-lite:generateContent", true))
        }
        endpoints.append(("https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=\(apiKey)", false))

        for endpoint in endpoints {
            guard let url = URL(string: endpoint.url) else { continue }
            var req = URLRequest(url: url, timeoutInterval: 5.0)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let bundleId = Bundle.main.bundleIdentifier, !bundleId.isEmpty {
                req.setValue(bundleId, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
            }
            if endpoint.isFirebaseVertex {
                req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
                req.setValue(app.options.googleAppID, forHTTPHeaderField: "X-Firebase-AppId")
                if let acToken = try? await AppCheck.appCheck().token(forcingRefresh: false).token {
                    req.setValue(acToken, forHTTPHeaderField: "X-Firebase-AppCheck")
                }
            }
            req.httpBody = httpBody

            if let (data, response) = try? await URLSession.shared.data(for: req),
               let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let candidates = root["candidates"] as? [[String: Any]],
               let content = candidates.first?["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]],
               let text = parts.compactMap({ $0["text"] as? String }).first {
                return text
                    .replacingOccurrences(of: "\"", with: "")
                    .components(separatedBy: .newlines)
                    .first?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    /// 將 Firebase AI SDK 嘅 error 完整展開（SDK 嘅 localizedDescription 只會顯示 "error 0"，睇唔到真正原因）。
    private static func describeAIError(_ error: Error) -> String {
        let full = String(reflecting: error)
        let trimmed = full.count > 700 ? String(full.prefix(700)) + "…" : full
        return trimmed
    }

    private static func translateProductNameLocally(_ rawName: String, toChinese: Bool) -> String {
        let pairs: [(en: String, zh: String)] = [
            ("Lee Kum Kee", "李錦記"),
            ("LKK's", "李錦記"),
            ("LKK", "李錦記"),
            ("Premium Dark Soy Sauce", "特級老抽"),
            ("Selected Dark Soy Sauce", "精選老抽"),
            ("Dark Soy Sauce", "老抽"),
            ("Premium Soy Sauce", "特鮮生抽"),
            ("Selected Light Soy Sauce", "精選生抽"),
            ("Light Soy Sauce", "生抽"),
            ("Soy Sauce", "豉油"),
            ("Oyster Sauce", "蠔油"),
            ("Sesame Oil", "麻油"),
            ("Peanut Oil", "花生油"),
            ("Cooking Oil", "煮食油"),
            ("Olive Oil", "橄欖油"),
            ("Chili Oil", "辣椒油"),
            ("Kikkoman", "萬字"),
            ("Amoy", "淘大"),
            ("Maggi", "美極"),
            ("Knorr", "家樂牌"),
            ("Swanson", "史雲生"),
            ("Chicken Broth", "清雞湯"),
            ("Vitasoy", "維他奶"),
            ("Vita", "維他"),
            ("Lemon Tea", "檸檬茶"),
            ("Green Tea", "綠茶"),
            ("Milk Tea", "奶茶"),
            ("Coca-Cola", "可口可樂"),
            ("Pepsi", "百事可樂"),
            ("Sprite", "雪碧"),
            ("Pocari Sweat", "寶礦力水特"),
            ("Yakult", "益力多"),
            ("Nissin", "日清"),
            ("Demae Iccho", "出前一丁"),
            ("Instant Noodles", "即食麵"),
            ("Cup Noodles", "合味道杯麵"),
            ("Calbee", "卡樂B"),
            ("Potato Chips", "薯片"),
            ("Oreo", "奧利奧"),
            ("Nestle", "雀巢"),
            ("Nescafe", "雀巢咖啡"),
            ("Milo", "美祿"),
            ("Ovaltine", "阿華田"),
            ("Horlicks", "好立克"),
            ("Fresh Milk", "鮮牛奶"),
            ("Soy Milk", "豆奶"),
            ("Milk", "鮮奶"),
            ("Jasmine Rice", "茉莉香米"),
            ("White Rice", "白米"),
            ("Tempo", "Tempo 得寶"),
            ("Kleenex", "健力氏"),
            ("Box Tissue", "盒裝紙巾"),
            ("Toilet Paper", "衛生紙"),
            ("Tissue", "紙巾"),
            ("Dove", "多芬"),
            ("Colgate", "高露潔"),
            ("Darlie", "好來"),
            ("Toothpaste", "牙膏"),
            ("Shampoo", "洗頭水"),
            ("Body Wash", "沐浴露"),
            ("Laundry Detergent", "洗衣液"),
            ("Dishwashing Liquid", "洗潔精"),
            ("Heinz", "亨氏"),
            ("Tomato Ketchup", "茄汁"),
            ("Campbell's", "金寶"),
            ("Condensed Soup", "濃湯")
        ]

        var result = rawName
        if toChinese {
            for pair in pairs {
                let escaped = NSRegularExpression.escapedPattern(for: pair.en)
                if let regex = try? NSRegularExpression(pattern: "(?<![A-Za-z])" + escaped + "(?![A-Za-z])", options: .caseInsensitive) {
                    let range = NSRange(result.startIndex..., in: result)
                    result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: pair.zh)
                }
            }
            return result.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            for pair in pairs.sorted(by: { $0.zh.count > $1.zh.count }) {
                if result.contains(pair.zh) {
                    result = result.replacingOccurrences(of: pair.zh, with: " \(pair.en) ")
                }
            }
            return result.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    // MARK: - Native Vision Barcode Detection from Album Photo
    static func detectBarcode(in image: UIImage) async -> String? {
        await detectBarcodeWithSymbology(in: image)?.value
    }

    /// v75 會員卡錢包原始掃描：連條碼類型一齊回傳（QR／EAN-13／
    /// Code 128 分得開），唔做商品查詢。
    static func detectBarcodeWithSymbology(in image: UIImage) async -> (value: String, symbology: VNBarcodeSymbology)? {
        let normalized = normalizeImage(image)
        guard let cgImage = normalized.cgImage else { return nil }
        return await withCheckedContinuation { continuation in
            let request = VNDetectBarcodesRequest { req, _ in
                let results = req.results as? [VNBarcodeObservation]
                let first = results?.first(where: { ($0.payloadStringValue ?? "").isEmpty == false })
                if let first, let payload = first.payloadStringValue {
                    continuation.resume(returning: (value: payload, symbology: first.symbology))
                } else {
                    continuation.resume(returning: nil)
                }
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

    private static func isPlausibleOCRLine(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 && trimmed.count <= 28 else { return false }
        let lower = trimmed.lowercased()
        if lower.contains("http") || lower.contains("www.") || lower.contains(".com") || lower.contains(".hk") {
            return false
        }
        // Reject OCR noise with dots inside ASCII tokens (e.g. "plrt.bS4.bd")
        if trimmed.range(of: #"[A-Za-z]\.[A-Za-z0-9]"#, options: .regularExpression) != nil {
            return false
        }
        // Reject mixed digit-letter garble (e.g. "bS4") unless common unit like 500ml/250g/6x
        if trimmed.range(of: #"[A-Za-z]+\d+[A-Za-z]+"#, options: .regularExpression) != nil {
            return false
        }
        let cjkCount = trimmed.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
        if cjkCount >= 2 { return true }
        let cleanLatinWords = trimmed.split(separator: " ").filter { word in
            word.count >= 3 && word.allSatisfy { $0.isLetter || $0 == "-" || $0 == "&" }
        }
        return !cleanLatinWords.isEmpty
    }

    static func recognizeTextKeywords(in image: UIImage) async -> String? {
        let normalized = normalizeImage(image)
        guard let cgImage = normalized.cgImage else { return nil }
        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { req, _ in
                let observations = req.results as? [VNRecognizedTextObservation] ?? []
                let ranked: [(text: String, score: Double, box: CGRect, hasCJK: Bool)] = observations.compactMap { obs in
                    guard let candidate = obs.topCandidates(1).first,
                          candidate.confidence >= 0.55 else { return nil }
                    let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard isPlausibleOCRLine(text) else { return nil }
                    let hasCJK = containsCJK(text)
                    let score = Double(obs.boundingBox.height) * (hasCJK ? 1.5 : 1.0) * Double(candidate.confidence)
                    return (text, score, obs.boundingBox, hasCJK)
                }
                .sorted { $0.score > $1.score }

                guard let primary = ranked.first else {
                    continuation.resume(returning: nil)
                    return
                }

                var selected = [primary.text]
                if let second = ranked.dropFirst().first(where: { cand in
                    let sameScript = (cand.hasCJK == primary.hasCJK)
                    let closeX = abs(cand.box.midX - primary.box.midX) < 0.35
                    let closeY = abs(cand.box.midY - primary.box.midY) < 0.25
                    return sameScript && closeX && closeY
                }) {
                    selected.append(second.text)
                }

                let best = selected.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                continuation.resume(returning: best.isEmpty ? nil : best)
            }
            request.recognitionLanguages = ["zh-Hant", "en-US"]
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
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

    // MARK: - Firebase AI Logic + REST + Barcode / Vision Fallback
    static func recognizeProduct(from image: UIImage, preferChinese: Bool = true) async throws -> AIRecognizedProduct {
        let resized = resizeImage(image, maxDimension: 1024)
        let prompt = preferChinese ? """
        你是一位熟悉香港超級市場（百佳 PARKnSHOP、惠康 Wellcome）商品的視覺辨識助手。
        請仔細觀看圖片中的實際商品外觀與正面主要品牌／產品名稱（不要隨便擷取角落小字、說明文字、浮水印或條碼亂碼），並僅輸出一個符合以下結構的 JSON 物件（繁體中文）：
        {
          "isRecognizable": true,
          "productName": "完整繁體中文商品名稱（含品牌及包裝規格，例如「維他檸檬茶 250ml 6包裝」或「李錦記特鮮生抽 500毫升」）",
          "searchKeyword": "2至7字核心搜尋詞，去除容量重量（例如「維他檸檬茶」「富士蘋果」「Tempo 紙巾」）",
          "fallbackKeywords": ["更簡短別名1", "英文或品牌別名2"],
          "suggestedCategory": "蔬菜、生果、肉品、海鮮、飲料、零食、乾貨、調味料、日常用品、冷凍、其他（必須選其中一項）",
          "suggestedUnit": "個、隻、排、包、瓶、盒、份、克、斤、公斤、磅、罐、條、顆（選最合適一項）"
        }
        若圖片過於模糊、全黑或完全不是食品、飲品、生鮮及日用品，請將 isRecognizable 設為 false、productName 與 searchKeyword 設為空字串。
        """ : """
        You are a visual recognition assistant for Hong Kong supermarket products (PARKnSHOP, Wellcome).
        Carefully identify the main product and primary front brand/title in the image (ignore tiny fine print, watermarks, or random background text) and output ONLY one JSON object in English matching:
        {
          "isRecognizable": true,
          "productName": "Full English product name with brand and size (e.g. Lee Kum Kee Premium Dark Soy Sauce 500ml or Vita Lemon Tea 250ml 6-Pack)",
          "searchKeyword": "2-5 word core search term without size (e.g. Lee Kum Kee Soy Sauce, Fuji Apple, Tempo Tissue)",
          "fallbackKeywords": ["shorter alias", "alternative keyword"],
          "suggestedCategory": "Choose one Traditional Chinese category key: 蔬菜, 生果, 肉品, 海鮮, 飲料, 零食, 乾貨, 調味料, 日常用品, 冷凍, 其他",
          "suggestedUnit": "Choose one unit key: 個, 隻, 排, 包, 瓶, 盒, 份, 克, 斤, 公斤, 磅, 罐, 條, 顆"
        }
        If too blurry or not a grocery/household product, set isRecognizable to false and productName/searchKeyword to empty string.
        """

        var diagnosticErrors: [String] = []
        var lastError: Error?

        if let app = FirebaseApp.app(),
           let apiKey = app.options.apiKey, !apiKey.isEmpty, !apiKey.contains("YOUR_"),
           let projectID = app.options.projectID, !projectID.isEmpty {
            let ai = FirebaseAI.firebaseAI(backend: .googleAI())
            let attempts = ["gemini-3.8-flash", "gemini-3.5-flash-lite"]
            let config = GenerationConfig(
                temperature: 0.1,
                maxOutputTokens: 1024,
                responseMIMEType: "application/json"
            )
            for modelName in attempts {
                do {
                    let model = ai.generativeModel(modelName: modelName, generationConfig: config)
                    let response = try await model.generateContent(resized, prompt)
                    if let raw = response.text, var decoded = decodeAIJSON(raw) {
                        if !decoded.isRecognizable || !decoded.searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            decoded.recognitionSource = "Gemini AI"
                            decoded.diagnosticNote = nil
                            return decoded
                        }
                    }
                } catch {
                    lastError = error
                    diagnosticErrors.append("FirebaseAI(\(modelName)): \(describeAIError(error))")
                    continue
                }
            }

            // Fallback 1A: Direct Firebase AI Logic REST (bypasses local DeviceCheck on unsigned IPA if AppCheck is not enforced)
            do {
                let vertex = try await recognizeViaREST(
                    image: resized,
                    prompt: prompt,
                    apiKey: apiKey,
                    projectID: projectID,
                    googleAppID: app.options.googleAppID,
                    useFirebaseVertexEndpoint: true
                )
                if !vertex.isRecognizable || !vertex.searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return vertex
                }
            } catch {
                lastError = error
                diagnosticErrors.append("AI Logic REST: \(error.localizedDescription)")
            }

            // Fallback 1B: Direct Gemini Developer REST via GoogleService-Info API key
            do {
                let direct = try await recognizeViaREST(
                    image: resized,
                    prompt: prompt,
                    apiKey: apiKey,
                    projectID: projectID,
                    googleAppID: app.options.googleAppID,
                    useFirebaseVertexEndpoint: false
                )
                if !direct.isRecognizable || !direct.searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return direct
                }
            } catch {
                lastError = error
                diagnosticErrors.append("Gemini REST: \(error.localizedDescription)")
            }
        } else {
            let msg = "App 尚未載入 GoogleService-Info.plist，請確認已將設定檔打包進 Resources。"
            lastError = NSError(domain: "RememberBuyAI", code: -14, userInfo: [NSLocalizedDescriptionKey: msg])
            diagnosticErrors.append(msg)
        }

        var aiFailureReason = diagnosticErrors.isEmpty ? lastError?.localizedDescription : diagnosticErrors.joined(separator: " ｜ ")
        if let reason = aiFailureReason,
           reason.localizedCaseInsensitiveContains("app check") || reason.localizedCaseInsensitiveContains("appcheck") {
            aiFailureReason = "\(reason) —— 如果 error 提到 App Check：請確認已將 App 內顯示嘅真 Debug Token 登記到 Firebase Console（remember-buy）→ App Check → Apps → com.rememberbuy.ios → Manage debug tokens，並重新開啟 App。"
        }

        // Fallback 2: Barcode inside image
        if let barcode = await detectBarcode(in: resized),
           let apiName = await lookupBarcode(barcode, preferChinese: preferChinese) {
            return AIRecognizedProduct(
                isRecognizable: true,
                productName: apiName,
                searchKeyword: apiName,
                fallbackKeywords: [barcode],
                suggestedCategory: "其他",
                suggestedUnit: "個",
                recognitionSource: "條碼資料庫",
                diagnosticNote: aiFailureReason.map { "Gemini AI 暫時無法連線（\($0)），已改用圖片條碼辨識。" }
            )
        }

        // Fallback 3: Native Apple Vision OCR packaging text recognition (high-confidence & filtered)
        if let ocrText = await recognizeTextKeywords(in: resized) {
            return AIRecognizedProduct(
                isRecognizable: true,
                productName: ocrText,
                searchKeyword: String(ocrText.prefix(12)),
                fallbackKeywords: nil,
                suggestedCategory: "其他",
                suggestedUnit: "個",
                recognitionSource: "本機文字辨識（備援）",
                diagnosticNote: aiFailureReason.map { "Gemini AI 辨識未成功（\($0)），目前僅為本機包裝文字擷取結果，建議核對或手動修改搜尋詞。" }
            )
        }

        throw NSError(
            domain: "RememberBuyAI",
            code: -10,
            userInfo: [NSLocalizedDescriptionKey: aiFailureReason ?? "未能透過 AI 或圖片文字辨識商品，請靠近正面拍攝包裝或直接使用下方商品搜尋。"]
        )
    }

    private static func decodeAIJSON(_ raw: String) -> AIRecognizedProduct? {
        let cleaned = raw
            .replacingOccurrences(of: "```json", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let data = cleaned.data(using: .utf8) {
            if let single = try? JSONDecoder().decode(AIRecognizedProduct.self, from: data) {
                return single
            }
            if let list = try? JSONDecoder().decode([AIRecognizedProduct].self, from: data), let first = list.first {
                return first
            }
        }

        if let start = cleaned.firstIndex(of: "{"),
           let end = cleaned.lastIndex(of: "}"),
           start < end {
            let slice = String(cleaned[start...end])
            if let data = slice.data(using: .utf8),
               let single = try? JSONDecoder().decode(AIRecognizedProduct.self, from: data) {
                return single
            }
        }
        return nil
    }

    private static func recognizeViaREST(
        image: UIImage,
        prompt: String,
        apiKey: String,
        projectID: String,
        googleAppID: String,
        useFirebaseVertexEndpoint: Bool
    ) async throws -> AIRecognizedProduct {
        guard let jpegData = image.jpegData(compressionQuality: 0.85) else {
            throw NSError(domain: "RememberBuyAI", code: -11, userInfo: [NSLocalizedDescriptionKey: "圖片 JPEG 編碼失敗"])
        }

        let models = ["gemini-3.8-flash", "gemini-3.5-flash-lite"]
        var lastError: Error?

        for modelName in models {
            let endpoint = useFirebaseVertexEndpoint
                ? "https://firebasevertexai.googleapis.com/v1beta/projects/\(projectID)/models/\(modelName):generateContent"
                : "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):generateContent?key=\(apiKey)"
            guard let url = URL(string: endpoint) else { continue }

            let body: [String: Any] = [
                "contents": [[
                    "role": "user",
                    "parts": [
                        ["inline_data": ["mime_type": "image/jpeg", "data": jpegData.base64EncodedString()]],
                        ["text": prompt]
                    ]
                ]],
                "generationConfig": [
                    "temperature": 0.1,
                    "maxOutputTokens": 1024,
                    "responseMimeType": "application/json",
                    "thinkingConfig": ["thinkingBudget": 0],
                    "responseSchema": [
                        "type": "OBJECT",
                        "properties": [
                            "isRecognizable": ["type": "BOOLEAN"],
                            "productName": ["type": "STRING"],
                            "searchKeyword": ["type": "STRING"],
                            "fallbackKeywords": ["type": "ARRAY", "items": ["type": "STRING"]],
                            "suggestedCategory": ["type": "STRING"],
                            "suggestedUnit": ["type": "STRING"]
                        ],
                        "required": ["isRecognizable", "productName", "searchKeyword", "suggestedCategory", "suggestedUnit"]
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
                    lastError = NSError(domain: "RememberBuyAI", code: statusCode, userInfo: [NSLocalizedDescriptionKey: apiMessage])
                    continue
                }
                guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let candidates = root["candidates"] as? [[String: Any]],
                      let content = candidates.first?["content"] as? [String: Any],
                      let parts = content["parts"] as? [[String: Any]] else {
                    lastError = NSError(domain: "RememberBuyAI", code: -12, userInfo: [NSLocalizedDescriptionKey: "Gemini (\(modelName)) 未回傳有效內容"])
                    continue
                }
                let text = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
                guard !text.isEmpty, var decoded = decodeAIJSON(text) else {
                    lastError = NSError(domain: "RememberBuyAI", code: -12, userInfo: [NSLocalizedDescriptionKey: "Gemini (\(modelName)) JSON 解析失敗"])
                    continue
                }
                decoded.recognitionSource = "Gemini AI"
                decoded.diagnosticNote = nil
                return decoded
            } catch {
                lastError = error
            }
        }

        throw lastError ?? NSError(domain: "RememberBuyAI", code: -13, userInfo: [NSLocalizedDescriptionKey: "Gemini REST 連線失敗"])
    }

    static func downscaleForUI(_ image: UIImage, maxDimension: CGFloat = 1280) -> UIImage {
        resizeImage(image, maxDimension: maxDimension)
    }

    private static func normalizeImage(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up, image.cgImage != nil { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: image.size))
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
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: targetSize))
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

        // Fallback to photoLibrary only if NSPhotoLibraryUsageDescription is present; otherwise return a safe placeholder VC and report error instead of crashing
        let hasPhotoUsageDesc = Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryUsageDescription") != nil
        if hasPhotoUsageDesc && UIImagePickerController.isSourceTypeAvailable(.photoLibrary) {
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
    /// v75 會員卡錢包原始掃描：連條碼類型一齊回傳（唔做商品查詢）。
    var onDetectedWithType: ((String, AVMetadataObject.ObjectType) -> Void)? = nil

    func makeUIViewController(context: Context) -> ScannerVC {
        let vc = ScannerVC()
        vc.onDetected = onDetected
        vc.onDetectedWithType = onDetectedWithType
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
        var onDetectedWithType: ((String, AVMetadataObject.ObjectType) -> Void)?
        var onCameraError: ((String) -> Void)?
        var lastResetToken: Int = 0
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
            sessionQueue.async { [weak self] in
                guard let self else { return }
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
            }
        }

        func setTorch(enabled: Bool) {
            sessionQueue.async {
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
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !hasEmitted,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let code = obj.stringValue, !code.isEmpty else { return }
            hasEmitted = true
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if self.session.isRunning {
                    self.session.stopRunning()
                }
            }
            onDetected?(code)
            onDetectedWithType?(code, obj.type)
        }
    }
}
