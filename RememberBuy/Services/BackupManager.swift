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
    static let driveScope = "https://www.googleapis.com/auth/drive.file"
    static let backupFileName = "rememberbuy_backup.json"

    private static let lastCloudKey = "rb_last_cloud_backup_at"
    private static let autoWeeklyKey = "rb_auto_weekly_cloud"
    private static let lastCloudErrorKey = "rb_last_cloud_backup_error"
    private static let lastCloudErrorAtKey = "rb_last_cloud_backup_error_at"

    static var lastCloudBackupDate: Date? {
        get {
            let ts = UserDefaults.standard.double(forKey: lastCloudKey)
            return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
        }
        set { UserDefaults.standard.set(newValue?.timeIntervalSince1970 ?? 0, forKey: lastCloudKey) }
    }

    static var autoWeeklyCloudEnabled: Bool {
        get { UserDefaults.standard.object(forKey: autoWeeklyKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoWeeklyKey) }
    }

    /// 最近一次雲端備份失敗原因（背景備份失敗都有記錄，俾備份視窗顯示）
    static var lastCloudBackupError: String? {
        get { UserDefaults.standard.string(forKey: lastCloudErrorKey) }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue, forKey: lastCloudErrorKey)
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCloudErrorAtKey)
            } else {
                UserDefaults.standard.removeObject(forKey: lastCloudErrorKey)
                UserDefaults.standard.removeObject(forKey: lastCloudErrorAtKey)
            }
        }
    }

    static var lastCloudBackupErrorDate: Date? {
        let ts = UserDefaults.standard.double(forKey: lastCloudErrorAtKey)
        return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
    }

    static func recordCloudBackupSuccess() {
        lastCloudBackupDate = Date()
        lastCloudBackupError = nil
    }

    static func recordCloudBackupFailure(_ error: Error) {
        if error is CancellationError || (error as? URLError)?.code == .cancelled {
            lastCloudBackupError = "背景備份逾時，已被 iOS 取消"
        } else {
            lastCloudBackupError = error.localizedDescription
        }
    }

    /// 本機快照檔案（ShoppingViewModel.saveGuestSnapshot 每次改動都會寫）
    static var localSnapshotURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("rememberbuy_guest_backup.json")
    }

    /// 手動定點備份檔案（只由「一鍵立即備份到手機」寫入，唔會俾日常改動覆蓋）
    static var manualBackupURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("rememberbuy_manual_backup.json")
    }

    static var manualBackupDate: Date? {
        (try? FileManager.default.attributesOfItem(atPath: manualBackupURL.path))?[.modificationDate] as? Date
    }

    static func saveManualBackup(payload: ShoppingBackupPayload) throws {
        let data = try JSONEncoder().encode(payload)
        try data.write(to: manualBackupURL, options: .atomic)
    }

    static func loadManualBackup() throws -> ShoppingBackupPayload {
        guard FileManager.default.fileExists(atPath: manualBackupURL.path) else {
            throw NSError(domain: "RememberBuyBackup", code: 404, userInfo: [NSLocalizedDescriptionKey: "未有本機備份，請先按「一鍵立即備份到手機」"])
        }
        let data = try Data(contentsOf: manualBackupURL)
        return try decodePayload(from: data)
    }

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
        // 只備份屬於今次清單嘅商品，避免已刪清單留低嘅孤兒商品俾計入備份
        let validListIds = Set(listDTOs.map { $0.id })
        let itemDTOs = items.filter { validListIds.contains($0.listId) }.map {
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

    /// 確保 BGTask 只回報完成一次（expirationHandler 同正常完成可能先後觸發）
    private final class BackgroundTaskCompletionGate {
        private let lock = NSLock()
        private var completed = false

        func complete(_ task: BGAppRefreshTask, success: Bool) {
            lock.lock()
            defer { lock.unlock() }
            guard !completed else { return }
            completed = true
            task.setTaskCompleted(success: success)
        }
    }

    // MARK: - Weekly Background Backup (Replaces Android WorkManager)
    static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: weeklyTaskID, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else { return }
            scheduleWeeklyBackup()
            let gate = BackgroundTaskCompletionGate()
            let work = Task {
                // 讀本機最新快照，登入咗 Google 且開咗每週自動備份就上傳去 Drive
                var success = true
                if autoWeeklyCloudEnabled {
                    do {
                        try Task.checkCancellation()
                        let data = try Data(contentsOf: localSnapshotURL)
                        let payload = try decodePayload(from: data)
                        try await uploadToGoogleDrive(payload: payload)
                        recordCloudBackupSuccess()
                    } catch {
                        success = false
                        recordCloudBackupFailure(error)
                    }
                }
                gate.complete(refreshTask, success: success && !Task.isCancelled)
            }
            // iOS 提早終止背景工作時取消上傳、記錄失敗原因，並正確回報完成狀態
            refreshTask.expirationHandler = {
                work.cancel()
                lastCloudBackupError = "背景備份逾時，已被 iOS 取消"
                gate.complete(refreshTask, success: false)
            }
        }
    }

    static func scheduleWeeklyBackup() {
        let request = BGAppRefreshTaskRequest(identifier: weeklyTaskID)
        request.earliestBeginDate = Calendar.current.date(byAdding: .day, value: 7, to: Date())
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: - Google Drive REST Backup (drive.file scope)
    private static func driveAccessToken() async throws -> String {
        // GIDSignIn 嘅 currentUser 只會喺互動登入嗰次 session 先有值；
        // 重新開 App 後 Firebase 登入狀態會自動回復，但 GIDSignIn 唔會，
        // 要先 restorePreviousSignIn，唔係就會誤判「尚未登入」，
        // 每週背景備份亦永遠行唔到。
        var candidate = GIDSignIn.sharedInstance.currentUser
        if candidate == nil {
            candidate = try? await restoreGoogleSignIn()
        }
        guard let user = candidate else {
            throw NSError(domain: "RememberBuyBackup", code: 401, userInfo: [NSLocalizedDescriptionKey: "尚未登入 Google 帳戶，請先登入再進行雲端備份"])
        }
        let scopes = user.grantedScopes ?? []
        guard scopes.contains(driveScope) else {
            throw NSError(domain: "RememberBuyBackup", code: 403, userInfo: [NSLocalizedDescriptionKey: "未授權 Google Drive 存取，請登出後重新登入並同意 Drive 權限"])
        }
        let refreshed = try await refreshGoogleTokens(user)
        return refreshed.accessToken.tokenString
    }

    private static func restoreGoogleSignIn() async throws -> GIDGoogleUser {
        try await withCheckedThrowingContinuation { continuation in
            GIDSignIn.sharedInstance.restorePreviousSignIn { user, error in
                if let user {
                    continuation.resume(returning: user)
                } else {
                    continuation.resume(throwing: error ?? NSError(domain: "RememberBuyBackup", code: 401, userInfo: [NSLocalizedDescriptionKey: "尚未登入 Google 帳戶，請先登入再進行雲端備份"]))
                }
            }
        }
    }

    private static func refreshGoogleTokens(_ user: GIDGoogleUser) async throws -> GIDGoogleUser {
        try await withCheckedThrowingContinuation { continuation in
            user.refreshTokensIfNeeded { refreshedUser, error in
                if let refreshedUser {
                    continuation.resume(returning: refreshedUser)
                } else {
                    continuation.resume(throwing: error ?? NSError(domain: "RememberBuyBackup", code: 401, userInfo: [NSLocalizedDescriptionKey: "Google 登入已過期，請重新登入"]))
                }
            }
        }
    }

    private static func findBackupFileId(token: String) async throws -> String? {
        var comps = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: "name = '\(backupFileName)' and trashed = false"),
            URLQueryItem(name: "spaces", value: "drive"),
            URLQueryItem(name: "fields", value: "files(id,name,modifiedTime)"),
            URLQueryItem(name: "orderBy", value: "modifiedTime desc"),
            URLQueryItem(name: "pageSize", value: "1")
        ]
        var req = URLRequest(url: comps.url!)
        req.timeoutInterval = 25
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "RememberBuyBackup", code: (response as? HTTPURLResponse)?.statusCode ?? -1, userInfo: [NSLocalizedDescriptionKey: "Google Drive 查詢失敗（HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)），請確認已啟用 Drive API"])
        }
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let files = root?["files"] as? [[String: Any]]
        return files?.first?["id"] as? String
    }

    static func uploadToGoogleDrive(payload: ShoppingBackupPayload) async throws {
        do {
            try await performUploadToGoogleDrive(payload: payload)
            recordCloudBackupSuccess()
        } catch {
            recordCloudBackupFailure(error)
            throw error
        }
    }

    private static func performUploadToGoogleDrive(payload: ShoppingBackupPayload) async throws {
        try Task.checkCancellation()
        let token = try await driveAccessToken()
        try Task.checkCancellation()
        let jsonData = try JSONEncoder().encode(payload)
        let existingId = try await findBackupFileId(token: token)

        let boundary = "RememberBuyBoundary\(UUID().uuidString)"
        var body = Data()
        let metadata = #"{"name":"rememberbuy_backup.json","mimeType":"application/json"}"#
        body.append("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n\(metadata)\r\n".data(using: .utf8)!)
        body.append("--\(boundary)\r\nContent-Type: application/json\r\n\r\n".data(using: .utf8)!)
        body.append(jsonData)
        body.append("\r\n--\(boundary)--".data(using: .utf8)!)

        // 已有備份檔就更新同一檔案，冇就新建，避免 Drive 入面堆積重複檔案
        let urlString = existingId.map { "https://www.googleapis.com/upload/drive/v3/files/\($0)?uploadType=multipart" }
            ?? "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart"
        var req = URLRequest(url: URL(string: urlString)!)
        req.timeoutInterval = 25
        req.httpMethod = existingId == nil ? "POST" : "PATCH"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body

        try Task.checkCancellation()
        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "RememberBuyBackup", code: (response as? HTTPURLResponse)?.statusCode ?? -1, userInfo: [NSLocalizedDescriptionKey: "上傳至 Google Drive 失敗（HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)）"])
        }
    }

    // MARK: - v67 收據掃描入單：上傳單一收據檔案去 Drive（每次新建檔案，唔覆蓋舊檔）
    static func uploadReceiptFile(fileName: String, data: Data, mimeType: String) async throws {
        let token = try await driveAccessToken()
        let boundary = "RememberBuyBoundary\(UUID().uuidString)"
        var body = Data()
        let metadata = #"{"name":"\#(fileName)","mimeType":"\#(mimeType)"}"#
        body.append("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n\(metadata)\r\n".data(using: .utf8)!)
        body.append("--\(boundary)\r\nContent-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--".data(using: .utf8)!)

        var req = URLRequest(url: URL(string: "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart")!)
        req.timeoutInterval = 30
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body

        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "RememberBuyBackup", code: (response as? HTTPURLResponse)?.statusCode ?? -1, userInfo: [NSLocalizedDescriptionKey: "上傳至 Google Drive 失敗（HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)）"])
        }
    }

    static func downloadFromGoogleDrive() async throws -> ShoppingBackupPayload {
        let token = try await driveAccessToken()
        guard let fileId = try await findBackupFileId(token: token) else {
            throw NSError(domain: "RememberBuyBackup", code: 404, userInfo: [NSLocalizedDescriptionKey: "Google Drive 入面未有備份檔，請先備份一次"])
        }
        var req = URLRequest(url: URL(string: "https://www.googleapis.com/drive/v3/files/\(fileId)?alt=media")!)
        req.timeoutInterval = 25
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "RememberBuyBackup", code: (response as? HTTPURLResponse)?.statusCode ?? -1, userInfo: [NSLocalizedDescriptionKey: "由 Google Drive 下載備份失敗（HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)）"])
        }
        return try decodePayload(from: data)
    }
}