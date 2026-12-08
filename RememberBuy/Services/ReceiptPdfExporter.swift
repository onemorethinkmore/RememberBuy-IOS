import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - v67 「收據掃描入單」：將收據輸出做 PDF（iOS UIGraphicsPDFRenderer，唔使新 dependency）。
//
// 第 1 頁：店名、日期、商品表（名、數量、單價、行總價）、合計、備註。
// 第 2 頁（如有相片）：收據原相。

enum ReceiptPdfExporter {
    private static let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)
    private static let margin: CGFloat = 48

    static func buildPDFData(receipt: ScannedReceipt, image: UIImage?) -> Data {
        let format = UIGraphicsPDFRendererFormat()
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)
        return renderer.pdfData { context in
            context.beginPage()
            drawSummaryPage(receipt: receipt, context: context)
            if let image {
                context.beginPage()
                drawPhotoPage(image: image, context: context)
            }
        }
    }

    static func pdfFileName(receipt: ScannedReceipt) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmm"
        let stamp = formatter.string(from: receipt.createdAt)
        let store = receipt.storeName.isEmpty ? "receipt" : receipt.storeName
        let sanitized = store
            .unicodeScalars
            .filter { (0x4E00...0x9FFF).contains($0.value) || (0x41...0x5A).contains($0.value) || (0x61...0x7A).contains($0.value) || (0x30...0x39).contains($0.value) || $0.value == 0x5F || $0.value == 0x2D }
            .map { String($0) }
            .joined()
        let safeStore = String(sanitized.prefix(20)).isEmpty ? "receipt" : String(sanitized.prefix(20))
        return "Receipt_\(safeStore)_\(stamp).pdf"
    }

    private static func money(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "$%.2f", value)
    }

    private static func drawText(_ text: String, at point: CGPoint, font: UIFont, color: UIColor = .black) {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        (text as NSString).draw(at: point, withAttributes: attributes)
    }

    private static func drawSummaryPage(receipt: ScannedReceipt, context: UIGraphicsPDFRendererContext) {
        var y = margin + 8
        let storeLabel = receipt.storeName.isEmpty ? "掃描結果" : receipt.storeName
        drawText("收據掃描 — \(storeLabel)", at: CGPoint(x: margin, y: y), font: .boldSystemFont(ofSize: 20))
        y += 30

        let dateLabel: String
        if !receipt.dateText.isEmpty {
            dateLabel = receipt.dateText
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH:mm"
            dateLabel = formatter.string(from: receipt.createdAt)
        }
        drawText("日期：\(dateLabel)", at: CGPoint(x: margin, y: y), font: .systemFont(ofSize: 11), color: .darkGray)
        y += 28

        let colName = margin
        let colQty: CGFloat = 340
        let colUnit: CGFloat = 400
        let colTotal: CGFloat = 470
        drawText("商品", at: CGPoint(x: colName, y: y), font: .boldSystemFont(ofSize: 12))
        drawText("數量", at: CGPoint(x: colQty, y: y), font: .boldSystemFont(ofSize: 12))
        drawText("單價", at: CGPoint(x: colUnit, y: y), font: .boldSystemFont(ofSize: 12))
        drawText("總價", at: CGPoint(x: colTotal, y: y), font: .boldSystemFont(ofSize: 12))
        y += 8
        drawDivider(at: y)
        y += 22

        for line in receipt.lines {
            if y > pageRect.height - 90 { break } // 超出第 1 頁嘅行唔印（相片頁唔重印表）
            drawText(String(line.name.prefix(28)), at: CGPoint(x: colName, y: y), font: .systemFont(ofSize: 12))
            drawText("x\(line.quantity)", at: CGPoint(x: colQty, y: y), font: .systemFont(ofSize: 12))
            drawText(money(line.unitPrice), at: CGPoint(x: colUnit, y: y), font: .systemFont(ofSize: 12))
            drawText(money(line.effectiveTotal()), at: CGPoint(x: colTotal, y: y), font: .systemFont(ofSize: 12))
            y += 20
        }

        y += 6
        drawDivider(at: y)
        y += 26
        drawText("合計", at: CGPoint(x: colName, y: y), font: .boldSystemFont(ofSize: 12))
        drawText(money(receipt.displayTotal()), at: CGPoint(x: colTotal, y: y), font: .boldSystemFont(ofSize: 12))
        y += 30
        drawText("價錢已記錄為實付價錢（記住買 v67 收據掃描）", at: CGPoint(x: margin, y: y), font: .systemFont(ofSize: 11), color: .darkGray)
    }

    private static func drawDivider(at y: CGFloat) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: margin, y: y))
        path.addLine(to: CGPoint(x: pageRect.width - margin, y: y))
        UIColor.lightGray.setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    private static func drawPhotoPage(image: UIImage, context: UIGraphicsPDFRendererContext) {
        let maxW = pageRect.width - margin * 2
        let maxH = pageRect.height - margin * 2 - 30
        let scale = min(maxW / image.size.width, maxH / image.size.height, 1)
        let w = max(1, image.size.width * scale)
        let h = max(1, image.size.height * scale)
        drawText("收據原相", at: CGPoint(x: margin, y: margin + 8), font: .boldSystemFont(ofSize: 12))
        image.draw(in: CGRect(x: margin, y: margin + 24, width: w, height: h))
    }
}

/// fileExporter 用嘅 PDF 文件包裝（同 BackupManager.RememberBuyBackupDocument 一樣模式）。
struct ReceiptPDFDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    var pdfData: Data

    init(pdfData: Data) {
        self.pdfData = pdfData
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.pdfData = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: pdfData)
    }
}
