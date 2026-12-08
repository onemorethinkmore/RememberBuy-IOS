import Foundation
import UIKit

// MARK: - v67 「收據掃描入單」：收據本地儲存（app Documents/receipts/）
//
// 每張收據 = 一個 JSON 記錄檔（<id>.json）＋ 一張相（<id>.jpg）。
// 唔經 Firestore，唔使改 rules / schema；Drive 備份係將呢啲檔案上傳。
// 記錄清單由目錄列出，按建立時間由新到舊。

enum ReceiptStore {
    static let receiptsDirectoryName = "receipts"

    static var receiptsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(receiptsDirectoryName, isDirectory: true)
    }

    private static func ensureDirectory() {
        try? FileManager.default.createDirectory(at: receiptsDirectory, withIntermediateDirectories: true)
    }

    static func imageFileName(for receiptId: String) -> String { "\(receiptId).jpg" }

    static func imageURL(for receiptId: String) -> URL {
        receiptsDirectory.appendingPathComponent(imageFileName(for: receiptId))
    }

    static func recordURL(for receiptId: String) -> URL {
        receiptsDirectory.appendingPathComponent("\(receiptId).json")
    }

    static func recordExists(id: String) -> Bool {
        FileManager.default.fileExists(atPath: recordURL(for: id).path)
    }

    /// 將收據相（UIImage）存入 receipts 目錄，成功回傳檔名。
    static func saveImage(_ image: UIImage, receiptId: String) -> String? {
        ensureDirectory()
        guard let data = image.jpegData(compressionQuality: 0.9) else { return nil }
        let dest = imageURL(for: receiptId)
        do {
            try data.write(to: dest, options: .atomic)
            return dest.lastPathComponent
        } catch {
            return nil
        }
    }

    static func saveRecord(_ receipt: ScannedReceipt) -> Bool {
        ensureDirectory()
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(receipt)
            try data.write(to: recordURL(for: receipt.id), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func loadRecords() -> [ScannedReceipt] {
        ensureDirectory()
        let files = (try? FileManager.default.contentsOfDirectory(at: receiptsDirectory, includingPropertiesForKeys: nil))
            ?? []
        return files
            .filter { $0.pathExtension.lowercased() == "json" }
            .compactMap { try? JSONDecoder().decode(ScannedReceipt.self, from: Data(contentsOf: $0)) }
            .sorted { $0.createdAtMillis > $1.createdAtMillis }
    }

    static func loadImage(for receipt: ScannedReceipt) -> UIImage? {
        guard let fileName = receipt.imageFileName, !fileName.isEmpty else { return nil }
        let url = receiptsDirectory.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    static func imageData(for receipt: ScannedReceipt) -> Data? {
        guard let fileName = receipt.imageFileName, !fileName.isEmpty else { return nil }
        let url = receiptsDirectory.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try? Data(contentsOf: url)
    }

    /// 刪除記錄＋相片；其中一樣唔見都當成功。
    static func deleteRecord(id: String) -> Bool {
        var ok = true
        if FileManager.default.fileExists(atPath: recordURL(for: id).path) {
            do { try FileManager.default.removeItem(at: recordURL(for: id)) } catch { ok = false }
        }
        if FileManager.default.fileExists(atPath: imageURL(for: id).path) {
            do { try FileManager.default.removeItem(at: imageURL(for: id)) } catch { ok = false }
        }
        return ok
    }
}
