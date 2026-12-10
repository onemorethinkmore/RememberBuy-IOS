import Foundation
import Speech
import AVFoundation
import Observation

/// v81 語音輸入語言（同 Android v54.38 一致）：粵語 zh-HK／國語 zh-TW／英語 en-US，
/// 上次選擇存喺 UserDefaults（key 同 Android app_settings 一樣：voice_locale_tag），重開 App 都記得。
enum VoiceInputLocale: String, CaseIterable {
    case cantonese = "zh-HK"
    case mandarin = "zh-TW"
    case english = "en-US"

    static let defaultsKey = "voice_locale_tag"

    static func load() -> String {
        let stored = UserDefaults.standard.string(forKey: defaultsKey) ?? "zh-HK"
        return VoiceInputLocale(rawValue: stored) != nil ? stored : "zh-HK"
    }

    static func save(_ id: String) {
        guard VoiceInputLocale(rawValue: id) != nil else { return }
        UserDefaults.standard.set(id, forKey: defaultsKey)
    }

    func shortLabel(isEnglish: Bool) -> String {
        switch self {
        case .cantonese: return isEnglish ? "Cantonese" : "粵語"
        case .mandarin: return isEnglish ? "Mandarin" : "國語"
        case .english: return "English"
        }
    }
}

struct ParsedVoiceItem: Identifiable {
    let id = UUID()
    let name: String
    let quantity: Int
    let unit: String
}

@Observable
final class SpeechRecognizerService {
    var transcript = ""
    var isRecording = false
    var errorMessage: String? = nil

    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var isStoppingIntentionally = false

    @MainActor
    func startListening(localeIdentifier: String = "zh-HK") async {
        errorMessage = nil
        let micGranted = await AVAudioApplication.requestRecordPermission()
        guard micGranted else {
            errorMessage = "請在 iPhone「設定 → 記住買」允許麥克風權限"
            return
        }
        let authStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard authStatus == .authorized else {
            errorMessage = "請在 iPhone「設定 → 記住買」允許語音辨識權限"
            return
        }

        stopListening()
        isStoppingIntentionally = false

        let candidateLocales = [localeIdentifier, "zh-HK", "zh-Hant-HK", "zh-TW", "en-US"]
        guard let recognizer = candidateLocales.compactMap({ SFSpeechRecognizer(locale: Locale(identifier: $0)) }).first(where: { $0.isAvailable })
            ?? SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)) else {
            errorMessage = "語音辨識尚未就緒，請確認 iPhone 已啟用「設定 → 一般 → 鍵盤 → 啟用聽寫」並保持網絡連線"
            return
        }

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

            audioEngine.stop()
            audioEngine.reset()
            let inputNode = audioEngine.inputNode
            inputNode.removeTap(onBus: 0)

            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            self.request = req

            let hwFormat = inputNode.outputFormat(forBus: 0)
            let tapFormat: AVAudioFormat? = (hwFormat.sampleRate > 0 && hwFormat.channelCount > 0) ? hwFormat : nil
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: tapFormat) { [weak req] buffer, _ in
                req?.append(buffer)
            }

            audioEngine.prepare()
            try audioEngine.start()
            isRecording = true

            recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                    }
                    if let error {
                        if !self.isStoppingIntentionally && self.transcript.isEmpty {
                            self.errorMessage = "語音辨識失敗：\(error.localizedDescription)（請確認已開啟網路與聽寫）"
                        }
                        self.stopListening()
                    } else if result?.isFinal ?? false {
                        self.stopListening()
                    }
                }
            }
        } catch {
            errorMessage = "無法啟動語音錄音：\(error.localizedDescription)"
            stopListening()
        }
    }

    func stopListening() {
        isStoppingIntentionally = true
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        request = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - 1:1 VoiceGroceryParser.kt Cantonese/English Quantity & Unit Parser
    private static let unitAliasMap: [String: String] = [
        "個": "個", "个": "個", "件": "個", "隻": "隻", "只": "隻", "排": "排",
        "包": "包", "袋": "包", "pack": "包", "packs": "包", "bag": "包", "bags": "包",
        "瓶": "瓶", "支": "瓶", "樽": "瓶", "bottle": "瓶", "bottles": "瓶",
        "盒": "盒", "箱": "盒", "box": "盒", "boxes": "盒", "carton": "盒", "cartons": "盒",
        "份": "份", "portion": "份", "portions": "份",
        "克": "克", "g": "克", "gram": "克", "grams": "克",
        "斤": "斤", "公斤": "公斤", "千克": "公斤", "kg": "公斤",
        "磅": "磅", "lb": "磅", "lbs": "磅", "pound": "磅", "pounds": "磅",
        "罐": "罐", "can": "罐", "cans": "罐", "tin": "罐",
        "條": "條", "条": "條", "根": "條",
        "顆": "顆", "粒": "顆", "pcs": "個", "piece": "個", "pieces": "個"
    ]

    private static let numberMap: [String: Int] = [
        "一": 1, "兩": 2, "两": 2, "二": 2, "三": 3, "四": 4,
        "五": 5, "六": 6, "七": 7, "八": 8, "九": 9, "十": 10,
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10
    ]

    static func parseItems(from text: String) -> [ParsedVoiceItem] {
        let cleaned = text
            .replacingOccurrences(of: "我要買", with: "")
            .replacingOccurrences(of: "幫我買", with: "")
            .replacingOccurrences(of: "買", with: "")
            .replacingOccurrences(of: "新增", with: "")
            .replacingOccurrences(of: "加入", with: "")
            .replacingOccurrences(of: "add ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "buy ", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }

        let connectorPattern = "[、,，。;；]+|\\s*(?:同埋|仲有|以及|加上|and|plus)\\s*"
        let normalizedText = cleaned.replacingOccurrences(of: connectorPattern, with: "|", options: .regularExpression)
        let segments = normalizedText.components(separatedBy: "|")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let unitKeys = unitAliasMap.keys.sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        let numPattern = "(\\d+|一|兩|两|二|三|四|五|六|七|八|九|十|one|two|three|four|five|six|seven|eight|nine|ten)"
        let leadingRegex = try? NSRegularExpression(pattern: "^\(numPattern)\\s*(\(unitKeys))?\\s*(?:of|的)?\\s*(.+)$", options: .caseInsensitive)
        let trailingRegex = try? NSRegularExpression(pattern: "^(.+?)\\s*\(numPattern)\\s*(\(unitKeys))$", options: .caseInsensitive)

        return segments.map { seg in
            let range = NSRange(seg.startIndex..., in: seg)
            if let m = trailingRegex?.firstMatch(in: seg, range: range),
               let nameR = Range(m.range(at: 1), in: seg),
               let numR = Range(m.range(at: 2), in: seg),
               let unitR = Range(m.range(at: 3), in: seg) {
                let qty = Int(seg[numR]) ?? numberMap[String(seg[numR]).lowercased()] ?? 1
                let unit = unitAliasMap[String(seg[unitR]).lowercased()] ?? "個"
                return ParsedVoiceItem(name: String(seg[nameR]).trimmingCharacters(in: .whitespaces), quantity: min(max(qty, 1), 999), unit: unit)
            }
            if let m = leadingRegex?.firstMatch(in: seg, range: range),
               let numR = Range(m.range(at: 1), in: seg),
               let nameR = Range(m.range(at: 3), in: seg) {
                let qty = Int(seg[numR]) ?? numberMap[String(seg[numR]).lowercased()] ?? 1
                let rawUnit = Range(m.range(at: 2), in: seg).map { String(seg[$0]).lowercased() } ?? ""
                let unit = unitAliasMap[rawUnit] ?? "個"
                let cleanName = String(seg[nameR]).trimmingCharacters(in: CharacterSet(charactersIn: "的個 "))
                return ParsedVoiceItem(name: cleanName.isEmpty ? seg : cleanName, quantity: min(max(qty, 1), 999), unit: unit)
            }
            return ParsedVoiceItem(name: seg, quantity: 1, unit: "個")
        }
    }
}