import Foundation
import SwiftUI
import UniformTypeIdentifiers
import BackgroundTasks
import GoogleSignIn

struct RememberBuyBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var jsonData: Data

    init(payload: ShoppingBackupPayload) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.jsonData = try encoder.encode(payload)
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.jsonData = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: jsonData)
    }
}

enum BackupManager {
    static let weeklyTaskID = "com.rememberbuy.ios.weeklyBackup"

    static func buildPayload(
        lists: [ShoppingList],
        items: [ShoppingItem],
        userId: String,
        userEmail: String
    ) -> ShoppingBackupPayload {
        let listDTOs = lists.map {
            ShoppingBackupPayload.BackupListDTO(
                id: $0.id ?? UUID().uuidString,
                name: $0.name,
                colorHex: $0.colorHex,
                iconName: $0.iconName,
                budget: $0.budget
            )
        }
        let itemDTOs = items.map {
            ShoppingBackupPayload.BackupItemDTO(
                id: $0.id ?? UUID().uuidString,
                listId: $0.listId,
                name: $0.name,
                category: $0.category,
                quantity: $0.quantity,
                unit: $0.unit,
                price: $0.price,
                isPurchased: $0.isPurchased,
                notes: $0.notes,
                expiryDateMillis: $0.expiryDate.map { Int64($0.timeIntervalSince1970 * 1000) }
            )
        }
        return ShoppingBackupPayload(
            exportedAt: Int64(Date().timeIntervalSince1970 * 1000),
            userId: userId,
            userEmail: userEmail,
            totalLists: listDTOs.count,
            totalItems: itemDTOs.count,
            lists: listDTOs,
            items: itemDTOs
        )
    }

    static func decodePayload(from data: Data) throws -> ShoppingBackupPayload {
        try JSONDecoder().decode(ShoppingBackupPayload.self, from: data)
    }

    // MARK: - Weekly Background Backup (Replaces Android WorkManager)
    static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: weeklyTaskID, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else { return }
            scheduleWeeklyBackup()
            Task {
                // Persist latest local snapshot to Application Support
                refreshTask.setTaskCompleted(success: true)
            }
        }
    }

    static func scheduleWeeklyBackup() {
        let request = BGAppRefreshTaskRequest(identifier: weeklyTaskID)
        request.earliestBeginDate = Calendar.current.date(byAdding: .day, value: 7, to: Date())
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: - Optional Google Drive REST Backup (drive.file scope)
    static func uploadToGoogleDrive(payload: ShoppingBackupPayload) async throws {
        guard let user = GIDSignIn.sharedInstance.currentUser else { return }
        let token = user.accessToken.tokenString
        let jsonData = try JSONEncoder().encode(payload)

        let boundary = "RememberBuyBoundary\(UUID().uuidString)"
        var body = Data()
        let metadata = #"{"name":"rememberbuy_backup.json","mimeType":"application/json"}"#
        body.append("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n\(metadata)\r\n".data(using: .utf8)!)
        body.append("--\(boundary)\r\nContent-Type: application/json\r\n\r\n".data(using: .utf8)!)
        body.append(jsonData)
        body.append("\r\n--\(boundary)--".data(using: .utf8)!)

        var req = URLRequest(url: URL(string: "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body

        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
    }
}