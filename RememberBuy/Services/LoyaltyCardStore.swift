import Foundation
import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins
import AVFoundation
import Vision

/// v75 會員卡錢包（由 Android v54.32 移植）：一張會員卡。
/// 卡號係私人資料，只存喺手機（Documents/loyalty_cards/cards.json），
/// 永遠唔寫 Firestore、唔同步、唔 log。
enum LoyaltyBarcodeFormat: String, Codable, CaseIterable {
    case code128 = "CODE128"
    case ean13 = "EAN13"
    case qr = "QR"

    var label: String {
        switch self {
        case .code128: return "Code 128"
        case .ean13: return "EAN-13"
        case .qr: return "QR"
        }
    }
}

struct LoyaltyCard: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String = ""
    var colorHex: String = LoyaltyCard.defaultColorHex
    var barcodeValue: String = ""
    /// LoyaltyBarcodeFormat.rawValue
    var format: String = LoyaltyBarcodeFormat.code128.rawValue
    /// v90 動態二維碼（加即時時間戳，同 Android v54.47 一致）：本地 only，
    /// 只存喺手機 cards.json，唔經 Firestore、唔 log。舊卡檔案冇呢個欄位，
    /// Codable 用預設值 false，唔會讀唔到。只對 QR 格式有效。
    var isDynamicQr: Bool = false
    var createdAt: Double = Date().timeIntervalSince1970 * 1000

    static let defaultColorHex = "#8B5CF6"

    var barcodeFormat: LoyaltyBarcodeFormat {
        LoyaltyBarcodeFormat(rawValue: format) ?? .code128
    }

    var color: Color { Color(hex: colorHex) }
}

enum LoyaltyCardStore {
    private static var fileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("loyalty_cards", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("cards.json")
    }

    static func load() -> [LoyaltyCard] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        // 唔好 log 檔案內容（有卡號）
        return (try? JSONDecoder().decode([LoyaltyCard].self, from: data)) ?? []
    }

    static func save(_ cards: [LoyaltyCard]) {
        guard let data = try? JSONEncoder().encode(cards) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }
}

/// 條碼格式偵測／驗證／生成。
/// Code 128 同 QR 用 CoreImage 內置 filter（iOS 本身支援，唔使新
/// dependency；Android 版 QR 畫唔到，iOS 版畫到真 QR）。
/// EAN-13 CoreImage 冇 filter，用 Android BarcodeEncoder 嘅圖案表
/// 自己畫（12 位自動補檢查碼，13 位驗證／修正檢查碼）。
enum LoyaltyBarcode {
    /// 按內容估計格式：12/13 位純數字 → EAN-13，其餘 → Code 128。
    static func detectFormat(_ value: String) -> LoyaltyBarcodeFormat {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if (v.count == 12 || v.count == 13), v.allSatisfy({ $0.isNumber && $0.isASCII }) {
            return .ean13
        }
        return .code128
    }

    /// 相機掃描類型 → 錢包格式。
    static func format(fromScanType type: AVMetadataObject.ObjectType) -> LoyaltyBarcodeFormat {
        switch type {
        case .qr: return .qr
        case .ean13: return .ean13
        default: return .code128
        }
    }

    /// 相簿 Vision 辨識類型 → 錢包格式。
    static func format(fromSymbology symbology: VNBarcodeSymbology) -> LoyaltyBarcodeFormat {
        switch symbology {
        case .qr, .dataMatrix: return .qr
        case .ean13: return .ean13
        default: return .code128
        }
    }

    static func isEncodable(_ value: String, format: LoyaltyBarcodeFormat) -> Bool {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        switch format {
        case .qr:
            return !v.isEmpty
        case .ean13:
            return (v.count == 12 || v.count == 13) && v.allSatisfy { $0.isNumber && $0.isASCII }
        case .code128:
            return !v.isEmpty && v.unicodeScalars.allSatisfy { (32...126).contains($0.value) }
        }
    }

    /// v90 動態 QR 內容：「<卡號>;<即時 epoch 毫秒>」（同 Android v54.47 一致，
    /// 分號分隔；例如 61331049;1796962377444）。
    static func dynamicQrContent(number: String, timestampMillis: Int64) -> String {
        let v = number.trimmingCharacters(in: .whitespacesAndNewlines)
        return v + ";" + String(timestampMillis)
    }

    /// 即時 epoch 毫秒。
    static func currentTimestampMillis() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    /// EAN-13 完整 13 位（含正確檢查碼）；唔合格式回傳 nil。
    static func ean13FullDigits(_ value: String) -> String? {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard v.count == 12 || v.count == 13,
              v.allSatisfy({ $0.isNumber && $0.isASCII }) else { return nil }
        let body = String(v.prefix(12))
        var sum = 0
        for (i, ch) in body.enumerated() {
            guard let d = ch.wholeNumberValue else { return nil }
            sum += i % 2 == 0 ? d : d * 3
        }
        let check = (10 - sum % 10) % 10
        return body + String(check)
    }

    /// 顯示用卡號（EAN-13 補齊檢查碼）。
    static func displayNumber(for card: LoyaltyCard) -> String {
        if card.barcodeFormat == .ean13 {
            return ean13FullDigits(card.barcodeValue) ?? card.barcodeValue
        }
        return card.barcodeValue
    }

    /// EAN-13 模組陣列（true = 黑條），唔包靜區；唔合格式 nil。
    static func ean13Modules(_ value: String) -> [Bool]? {
        guard let digits = ean13FullDigits(value) else { return nil }
        let nums = digits.compactMap { $0.wholeNumberValue }
        guard nums.count == 13 else { return nil }
        let parity = Array(ean13Parity[nums[0]])
        var bits = "101"
        for i in 1...6 {
            bits += parity[i - 1] == "L" ? ean13L[nums[i]] : ean13G[nums[i]]
        }
        bits += "01010"
        for i in 7...12 {
            bits += ean13R[nums[i]]
        }
        bits += "101"
        return bits.map { $0 == "1" }
    }

    private static let ean13L = [
        "0001101", "0011001", "0010011", "0111101", "0100011",
        "0110001", "0101111", "0111011", "0110111", "0001011"
    ]
    private static let ean13G = [
        "0100111", "0110011", "0011011", "0100001", "0011101",
        "0111001", "0000101", "0010001", "0001001", "0010111"
    ]
    private static let ean13R = [
        "1110010", "1100110", "1101100", "1000010", "1011100",
        "1001110", "1010000", "1000100", "1001000", "1110100"
    ]
    private static let ean13Parity = [
        "LLLLLL", "LLGLGG", "LLGGLG", "LLGGGL", "LGLLGG",
        "LGGLLG", "LGGGLL", "LGLGLG", "LGLGGL", "LGGLGL"
    ]

    // MARK: - CoreImage 生成（Code 128 / QR）

    private static let ciContext = CIContext()

    /// Code 128 圖（白底黑條，左右留靜區由 filter 處理）。
    static func code128Image(_ value: String) -> UIImage? {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isEncodable(v, format: .code128),
              let data = v.data(using: .ascii) else { return nil }
        let filter = CIFilter.code128BarcodeGenerator()
        filter.message = data
        filter.quietSpace = 10
        guard let output = filter.outputImage else { return nil }
        return render(output, scaleX: 4, scaleY: 12)
    }

    /// QR 圖（白底黑碼；修正級別 M）。
    static func qrImage(_ value: String) -> UIImage? {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty, let data = v.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return render(output, scaleX: 12, scaleY: 12)
    }

    private static func render(_ image: CIImage, scaleX: CGFloat, scaleY: CGFloat) -> UIImage? {
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        guard let cgImage = ciContext.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
