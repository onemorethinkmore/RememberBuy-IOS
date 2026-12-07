import CryptoKit
import Foundation
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import GoogleSignIn
import UIKit

@MainActor
final class FirestoreService {
    /// Android 版（res/values/firebase_applet_config.xml 的 firestore_database_id）用嘅係命名資料庫，
    /// 唔係 "(default)"。iOS 必須用同一個 ID，兩邊先會讀寫同一份資料。
    static let firestoreDatabaseID = "ai-studio-android-29739433-54ea-41ab-b350-7b667fdd5ffb"

    private var db: Firestore? {
        FirebaseApp.app() != nil ? Firestore.firestore(database: Self.firestoreDatabaseID) : nil
    }

    /// 顯示名稱不可為空（Firestore rules 要求 1–80 字）
    private func safeName(_ user: User, fallback: String) -> String {
        let raw = (user.displayName ?? user.email ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return String((raw.isEmpty ? fallback : raw).prefix(80))
    }

    var currentUser: User? {
        FirebaseApp.app() != nil ? Auth.auth().currentUser : nil
    }

    private func requireDB() throws -> Firestore {
        guard let db else {
            throw NSError(domain: "RememberBuyFirebase", code: -10, userInfo: [NSLocalizedDescriptionKey: "尚未配置 GoogleService-Info.plist，目前使用離線訪客模式"])
        }
        return db
    }

    // MARK: - Google Sign-In (Uses GoogleService-Info.plist CLIENT_ID for remember-buy)
    func signInWithGoogle() async throws -> User {
        guard let clientID = GoogleOAuthClientHelper.resolveClientID() ?? FirebaseApp.app()?.options.clientID else {
            throw NSError(domain: "RememberBuyAuth", code: -1, userInfo: [NSLocalizedDescriptionKey: "Missing GoogleService-Info.plist clientID"])
        }
        let config = GIDConfiguration(clientID: clientID)
        GIDSignIn.sharedInstance.configuration = config

        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootVC = scene.windows.first?.rootViewController else {
            throw NSError(domain: "RememberBuyAuth", code: -2, userInfo: [NSLocalizedDescriptionKey: "No active root ViewController"])
        }

        let result = try await GIDSignIn.sharedInstance.signIn(
            withPresenting: rootVC,
            hint: nil,
            additionalScopes: [BackupManager.driveScope]
        )
        guard let idToken = result.user.idToken?.tokenString else {
            throw NSError(domain: "RememberBuyAuth", code: -3, userInfo: [NSLocalizedDescriptionKey: "Missing Google ID token"])
        }

        let credential = GoogleAuthProvider.credential(
            withIDToken: idToken,
            accessToken: result.user.accessToken.tokenString
        )
        let authResult = try await Auth.auth().signIn(with: credential)
        return authResult.user
    }

    func signOut() throws {
        GIDSignIn.sharedInstance.signOut()
        if FirebaseApp.app() != nil {
            try Auth.auth().signOut()
        }
    }

    // MARK: - Private Lists & Items (/users/{uid}/lists, /users/{uid}/items)
    func upsertList(_ list: ShoppingList, userId: String) async throws -> String {
        let db = try requireDB()
        let docRef = list.id.map { db.collection("users").document(userId).collection("lists").document($0) }
            ?? db.collection("users").document(userId).collection("lists").document()

        var payload: [String: Any] = [
            "userId": userId,
            "name": String(list.name.prefix(100)),
            "colorHex": String(list.colorHex.prefix(16)),
            "iconName": String(list.iconName.prefix(50)),
            "updatedAt": FieldValue.serverTimestamp()
        ]
        if list.id == nil { payload["createdAt"] = FieldValue.serverTimestamp() }
        if let budget = list.budget, budget >= 0 {
            payload["budget"] = budget
        } else {
            // 清空預算時要明確刪走雲端舊值，唔可以只係唔寫入（merge 會保留舊 budget）
            payload["budget"] = FieldValue.delete()
        }

        try await writeWithCreateFallback(docRef, payload: payload, isNew: list.id == nil)
        return docRef.documentID
    }

    func upsertItem(_ item: ShoppingItem, userId: String) async throws -> String {
        let db = try requireDB()
        let docRef = item.id.map { db.collection("users").document(userId).collection("items").document($0) }
            ?? db.collection("users").document(userId).collection("items").document()

        var payload: [String: Any] = [
            "userId": userId,
            "listId": item.listId,
            "name": String(item.name.prefix(100)),
            "category": String(item.category.prefix(50)),
            "quantity": min(max(item.quantity, 1), 99999),
            "isPurchased": item.isPurchased,
            "updatedAt": FieldValue.serverTimestamp()
        ]
        if item.id == nil { payload["createdAt"] = FieldValue.serverTimestamp() }
        // 可選欄位清空時要用 FieldValue.delete()，否則 merge 會保留雲端舊值
        if let unit = item.unit, !unit.isEmpty {
            payload["unit"] = String(unit.prefix(20))
        } else {
            payload["unit"] = FieldValue.delete()
        }
        if let price = item.price, price >= 0 {
            payload["price"] = price
        } else {
            payload["price"] = FieldValue.delete()
        }
        if let notes = item.notes, !notes.isEmpty {
            payload["notes"] = String(notes.prefix(500))
        } else {
            payload["notes"] = FieldValue.delete()
        }
        if let storeName = item.storeName, !storeName.isEmpty {
            payload["storeName"] = String(storeName.prefix(50))
        } else {
            payload["storeName"] = FieldValue.delete()
        }
        if let expiryDate = item.expiryDate {
            payload["expiryDate"] = Timestamp(date: expiryDate)
        } else {
            payload["expiryDate"] = FieldValue.delete()
        }

        try await writeWithCreateFallback(docRef, payload: payload, isNew: item.id == nil)
        return docRef.documentID
    }

    func fetchPrivateLists(userId: String) async throws -> [ShoppingList] {
        let db = try requireDB()
        let snap = try await db.collection("users").document(userId).collection("lists").getDocuments()
        return snap.documents.compactMap { doc in
            guard var parsed = try? doc.data(as: ShoppingList.self) else { return nil }
            parsed.id = doc.documentID
            return parsed
        }
    }

    func fetchPrivateItems(userId: String) async throws -> [ShoppingItem] {
        let db = try requireDB()
        let snap = try await db.collection("users").document(userId).collection("items").getDocuments()
        return snap.documents.compactMap { doc in
            guard var parsed = try? doc.data(as: ShoppingItem.self) else { return nil }
            parsed.id = doc.documentID
            return parsed
        }
    }

    // MARK: - Live listeners for private lists / items
    func observePrivateLists(userId: String,
                             onChange: @escaping ([ShoppingList]) -> Void,
                             onError: @escaping (Error) -> Void) -> ListenerRegistration? {
        guard let db else { return nil }
        return db.collection("users").document(userId).collection("lists")
            .addSnapshotListener { snap, error in
                if let error { onError(error); return }
                guard let snap else { return }
                // 本機快取空快照／有未送出寫入 = 唔係可信嘅雲端狀態
                if snap.metadata.isFromCache || snap.metadata.hasPendingWrites { return }
                let parsed: [ShoppingList] = snap.documents.compactMap { doc in
                    guard var list = try? doc.data(as: ShoppingList.self) else { return nil }
                    list.id = doc.documentID
                    return list
                }
                if parsed.isEmpty && !snap.documents.isEmpty {
                    onError(NSError(domain: "PrivateSync", code: 1003, userInfo: [NSLocalizedDescriptionKey: "雲端有 \(snap.documents.count) 份私人清單但讀取失敗（欄位格式不符）"]))
                    return
                }
                onChange(parsed)
            }
    }

    func observePrivateItems(userId: String,
                             onChange: @escaping ([ShoppingItem]) -> Void,
                             onError: @escaping (Error) -> Void) -> ListenerRegistration? {
        guard let db else { return nil }
        return db.collection("users").document(userId).collection("items")
            .addSnapshotListener { snap, error in
                if let error { onError(error); return }
                guard let snap else { return }
                if snap.metadata.isFromCache || snap.metadata.hasPendingWrites { return }
                let parsed: [ShoppingItem] = snap.documents.compactMap { doc in
                    guard var item = try? doc.data(as: ShoppingItem.self) else { return nil }
                    item.id = doc.documentID
                    return item
                }
                if parsed.isEmpty && !snap.documents.isEmpty {
                    onError(NSError(domain: "PrivateSync", code: 1004, userInfo: [NSLocalizedDescriptionKey: "雲端有 \(snap.documents.count) 項私人商品但讀取失敗（欄位格式不符）"]))
                    return
                }
                onChange(parsed)
            }
    }

    // MARK: - Storage Inventory (/users/{uid}/storageItems)
    func upsertStorageItem(_ item: StorageItem, userId: String) async throws {
        let db = try requireDB()
        let docRef = item.id.map { db.collection("users").document(userId).collection("storageItems").document($0) }
            ?? db.collection("users").document(userId).collection("storageItems").document()

        var payload: [String: Any] = [
            "userId": userId,
            "name": String(item.name.prefix(100)),
            "category": String(item.category.prefix(50)),
            "quantity": min(max(item.quantity, 0), 99999),
            "updatedAt": FieldValue.serverTimestamp()
        ]
        if item.id == nil { payload["createdAt"] = FieldValue.serverTimestamp() }
        if let unit = item.unit, !unit.isEmpty {
            payload["unit"] = String(unit.prefix(20))
        } else {
            payload["unit"] = FieldValue.delete()
        }
        if let notes = item.notes, !notes.isEmpty {
            payload["notes"] = String(notes.prefix(500))
        } else {
            payload["notes"] = FieldValue.delete()
        }

        try await writeWithCreateFallback(docRef, payload: payload, isNew: item.id == nil)
    }

    // MARK: - Shared Lists Join by Invite Code (/listInvites/{code} single getDocument only)
    func joinSharedList(inviteCode: String, user: User) async throws -> SharedList {
        let db = try requireDB()
        let normalized = inviteCode.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let inviteSnap = try await db.collection("listInvites").document(normalized).getDocument()
        guard let listId = inviteSnap.data()?["listId"] as? String else {
            throw NSError(domain: "SharedList", code: 404, userInfo: [NSLocalizedDescriptionKey: "找不到邀請碼對應的清單"])
        }

        let listRef = db.collection("sharedLists").document(listId)
        try await listRef.updateData([
            "memberUids": FieldValue.arrayUnion([user.uid]),
            "joinCodeAttempt": normalized,
            "updatedAt": FieldValue.serverTimestamp()
        ])

        try await listRef.collection("members").document(user.uid).setData([
            "uid": user.uid,
            "displayName": safeName(user, fallback: "協作者"),
            "role": "editor",
            "joinedAt": FieldValue.serverTimestamp()
        ], merge: true)

        var joined = try await listRef.getDocument(as: SharedList.self)
        joined.id = listRef.documentID
        return joined
    }

    func deleteItem(id: String, userId: String) async throws {
        let db = try requireDB()
        try await db.collection("users").document(userId).collection("items").document(id).delete()
    }

    /// 批量刪除私人商品文件（Firestore WriteBatch 每批上限 500，呢度用 450 分批）
    func deleteItems(ids: [String], userId: String) async throws {
        let db = try requireDB()
        let uniqueIds = Array(Set(ids.filter { !$0.isEmpty }))
        guard !uniqueIds.isEmpty else { return }
        let itemsRef = db.collection("users").document(userId).collection("items")
        for start in stride(from: 0, to: uniqueIds.count, by: 450) {
            let batch = db.batch()
            for itemId in uniqueIds[start..<min(start + 450, uniqueIds.count)] {
                batch.deleteDocument(itemsRef.document(itemId))
            }
            try await batch.commit()
        }
    }

    /// 刪除私人清單時，連同該清單底下嘅商品一齊刪走，避免 Firestore 留低孤兒商品
    func deleteList(id: String, userId: String) async throws {
        let db = try requireDB()
        let userRef = db.collection("users").document(userId)
        let itemSnap = try await userRef.collection("items")
            .whereField("listId", isEqualTo: id)
            .getDocuments()
        let itemRefs = itemSnap.documents.map { $0.reference }
        for start in stride(from: 0, to: itemRefs.count, by: 450) {
            let batch = db.batch()
            for ref in itemRefs[start..<min(start + 450, itemRefs.count)] {
                batch.deleteDocument(ref)
            }
            try await batch.commit()
        }
        try await userRef.collection("lists").document(id).delete()
    }

    /// 用現有 ID 上傳私人清單／商品（手動重新同步用；唔會好似 mergeOfflineData 咁產生新 ID）
    func syncPrivateData(lists: [ShoppingList], items: [ShoppingItem], userId: String) async throws {
        for list in lists {
            _ = try await upsertList(list, userId: userId)
        }
        for item in items {
            _ = try await upsertItem(item, userId: userId)
        }
    }

    /// 產生 4 位數字邀請碼（0000–9999）；查 listInvites 確保唔同現有碼撞（最多試 20 次，同 Android 一致）
    private func generateUniqueInviteCode(db: Firestore) async throws -> String {
        for _ in 0..<20 {
            let code = String((0..<4).map { _ in "0123456789".randomElement()! })
            let snap = try await db.collection("listInvites").document(code).getDocument()
            if !snap.exists { return code }
        }
        throw NSError(domain: "SharedList", code: 409, userInfo: [NSLocalizedDescriptionKey: "無法產生不重複的邀請碼，請稍後再試"])
    }

    func createSharedList(name: String, budget: Double?, items: [ShoppingItem] = [], user: User) async throws -> SharedList {
        let db = try requireDB()
        let inviteCode = try await generateUniqueInviteCode(db: db)
        let listRef = db.collection("sharedLists").document()
        let ownerName = safeName(user, fallback: "發起人")
        let listName = String(name.prefix(100))
        var payload: [String: Any] = [
            "ownerId": user.uid,
            "ownerName": ownerName,
            "name": listName,
            "colorHex": "#8B5CF6",
            "iconName": "cart",
            "inviteCode": inviteCode,
            "memberUids": [user.uid],
            "createdAt": FieldValue.serverTimestamp(),
            "updatedAt": FieldValue.serverTimestamp()
        ]
        if let budget, budget >= 0 { payload["budget"] = budget }
        try await listRef.setData(payload)
        try await db.collection("listInvites").document(inviteCode).setData([
            "listId": listRef.documentID,
            "ownerId": user.uid,
            "listName": listName,
            "createdAt": FieldValue.serverTimestamp()
        ])
        try await listRef.collection("members").document(user.uid).setData([
            "uid": user.uid,
            "displayName": ownerName,
            "role": "owner",
            "joinedAt": FieldValue.serverTimestamp()
        ])
        for item in items {
            var itemPayload: [String: Any] = [
                "userId": user.uid,
                "listId": listRef.documentID,
                "name": String(item.name.prefix(100)),
                "category": String(item.category.prefix(50)),
                "quantity": min(max(item.quantity, 1), 99999),
                "isPurchased": item.isPurchased,
                "updatedByUid": user.uid,
                "updatedByName": ownerName,
                "createdAt": FieldValue.serverTimestamp(),
                "updatedAt": FieldValue.serverTimestamp()
            ]
            if let unit = item.unit, !unit.isEmpty { itemPayload["unit"] = String(unit.prefix(20)) }
            if let price = item.price, price >= 0 { itemPayload["price"] = price }
            if let notes = item.notes, !notes.isEmpty { itemPayload["notes"] = String(notes.prefix(500)) }
            if let storeName = item.storeName, !storeName.isEmpty { itemPayload["storeName"] = String(storeName.prefix(50)) }
            try await listRef.collection("items").document(item.id ?? UUID().uuidString).setData(itemPayload)
        }
        var created = try await listRef.getDocument(as: SharedList.self)
        created.id = listRef.documentID
        return created
    }

    func fetchSharedLists(userId: String) async throws -> [SharedList] {
        let db = try requireDB()
        let snap = try await db.collection("sharedLists")
            .whereField("memberUids", arrayContains: userId)
            .getDocuments()
        return snap.documents.compactMap { doc in
            guard var parsed = try? doc.data(as: SharedList.self) else { return nil }
            parsed.id = doc.documentID
            return parsed
        }
    }

    /// 退出協作清單。notifyOwner 時先寫一條退出通知俾建立者（下次開 App 會見到）；
    /// 通知寫入失敗唔應該阻住退出，所以用 try?。
    func leaveSharedList(listId: String, userId: String, userName: String? = nil, notifyOwner: Bool = true) async throws {
        let db = try requireDB()
        let listRef = db.collection("sharedLists").document(listId)
        if notifyOwner, let userName, !userName.isEmpty {
            try? await listRef.collection("notices").document().setData([
                "type": "memberLeft",
                "uid": userId,
                "name": String(userName.prefix(80)),
                "createdAt": FieldValue.serverTimestamp()
            ])
        }
        try? await listRef.collection("members").document(userId).delete()
        try await listRef.updateData([
            "memberUids": FieldValue.arrayRemove([userId]),
            "updatedAt": FieldValue.serverTimestamp()
        ])
    }

    // MARK: - 協作清單通知（成員退出 → 建立者）
    func fetchSharedNotices(listId: String) async throws -> [SharedListNotice] {
        let db = try requireDB()
        let snap = try await db.collection("sharedLists").document(listId).collection("notices").getDocuments()
        return snap.documents.compactMap { try? $0.data(as: SharedListNotice.self) }
            .sorted { ($0.createdAt ?? Date()) < ($1.createdAt ?? Date()) }
    }

    func deleteSharedNotice(listId: String, noticeId: String) async throws {
        let db = try requireDB()
        try await db.collection("sharedLists").document(listId).collection("notices").document(noticeId).delete()
    }

    // MARK: - Shared List Items (/sharedLists/{listId}/items) — 欄位同 Android / firestore.rules 一致
    func fetchSharedMembers(listId: String) async throws -> [SharedListMember] {
        let db = try requireDB()
        let snap = try await db.collection("sharedLists").document(listId).collection("members").getDocuments()
        return snap.documents.compactMap { try? $0.data(as: SharedListMember.self) }
    }

    func fetchSharedItems(listId: String) async throws -> [ShoppingItem] {
        let db = try requireDB()
        let snap = try await db.collection("sharedLists").document(listId).collection("items").getDocuments()
        return snap.documents.compactMap { try? $0.data(as: ShoppingItem.self) }
    }

    func createSharedItem(_ item: ShoppingItem, listId: String, user: User) async throws -> String {
        let db = try requireDB()
        let itemsRef = db.collection("sharedLists").document(listId).collection("items")
        let ref: DocumentReference
        if let existingId = item.id, !existingId.isEmpty {
            ref = itemsRef.document(existingId)
        } else {
            ref = itemsRef.document()
        }
        var payload: [String: Any] = [
            "userId": user.uid,
            "listId": listId,
            "name": String(item.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100)),
            "category": String(item.category.prefix(50)),
            "quantity": min(max(item.quantity, 1), 99999),
            "isPurchased": item.isPurchased,
            "updatedByUid": user.uid,
            "updatedByName": safeName(user, fallback: "協作者"),
            "createdAt": FieldValue.serverTimestamp(),
            "updatedAt": FieldValue.serverTimestamp()
        ]
        if let unit = item.unit, !unit.isEmpty { payload["unit"] = String(unit.prefix(20)) }
        if let price = item.price, price >= 0 { payload["price"] = price }
        if let notes = item.notes, !notes.isEmpty { payload["notes"] = String(notes.prefix(500)) }
        if let storeName = item.storeName, !storeName.isEmpty { payload["storeName"] = String(storeName.prefix(50)) }
        if let expiry = item.expiryDate { payload["expiryDate"] = Timestamp(date: expiry) }
        try await ref.setData(payload)
        return ref.documentID
    }

    func updateSharedItem(_ item: ShoppingItem, listId: String, user: User) async throws {
        guard let id = item.id else { return }
        let db = try requireDB()
        let ref = db.collection("sharedLists").document(listId).collection("items").document(id)
        var updates: [String: Any] = [
            "name": String(item.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100)),
            "category": String(item.category.prefix(50)),
            "quantity": min(max(item.quantity, 1), 99999),
            "isPurchased": item.isPurchased,
            "updatedByUid": user.uid,
            "updatedByName": safeName(user, fallback: "協作者"),
            "updatedAt": FieldValue.serverTimestamp()
        ]
        if let unit = item.unit, !unit.isEmpty { updates["unit"] = String(unit.prefix(20)) } else { updates["unit"] = FieldValue.delete() }
        if let price = item.price, price >= 0 { updates["price"] = price } else { updates["price"] = FieldValue.delete() }
        if let notes = item.notes, !notes.isEmpty { updates["notes"] = String(notes.prefix(500)) } else { updates["notes"] = FieldValue.delete() }
        if let storeName = item.storeName, !storeName.isEmpty { updates["storeName"] = String(storeName.prefix(50)) } else { updates["storeName"] = FieldValue.delete() }
        if let expiry = item.expiryDate { updates["expiryDate"] = Timestamp(date: expiry) } else { updates["expiryDate"] = FieldValue.delete() }
        try await ref.updateData(updates)
    }

    func toggleSharedItemPurchased(itemId: String, isPurchased: Bool, listId: String, user: User) async throws {
        let db = try requireDB()
        try await db.collection("sharedLists").document(listId).collection("items").document(itemId).updateData([
            "isPurchased": isPurchased,
            "updatedByUid": user.uid,
            "updatedByName": safeName(user, fallback: "協作者"),
            "updatedAt": FieldValue.serverTimestamp()
        ])
    }

    func deleteSharedItem(itemId: String, listId: String) async throws {
        let db = try requireDB()
        try await db.collection("sharedLists").document(listId).collection("items").document(itemId).delete()
    }

    // MARK: - Live Listeners (Android 版用 snapshots()，iOS 用 addSnapshotListener，兩邊即時同步)
    /// 監聽登入狀態變化（App 啟動時 Auth 未必即時還原 session，bootstrap 攞唔到 user 時靠呢個補返）
    func observeAuthState(onChange: @escaping (User?) -> Void) -> AuthStateDidChangeListenerHandle {
        Auth.auth().addStateDidChangeListener { _, user in
            onChange(user)
        }
    }

    func observeSharedLists(userId: String,
                            onChange: @escaping ([SharedList]) -> Void,
                            onError: @escaping (Error) -> Void) -> ListenerRegistration? {
        guard let db else { return nil }
        return db.collection("sharedLists")
            .whereField("memberUids", arrayContains: userId)
            .addSnapshotListener { snap, error in
                if let error { onError(error); return }
                guard let snap else { return }
                if snap.metadata.isFromCache && snap.documents.isEmpty { return }
                let parsed: [SharedList] = snap.documents.compactMap { doc in
                    guard var list = try? doc.data(as: SharedList.self) else { return nil }
                    list.id = doc.documentID
                    return list
                }
                onChange(parsed)
            }
    }

    func observeSharedItems(listId: String,
                            onChange: @escaping ([ShoppingItem]) -> Void,
                            onError: @escaping (Error) -> Void) -> ListenerRegistration? {
        guard let db else { return nil }
        return db.collection("sharedLists").document(listId).collection("items")
            .addSnapshotListener { snap, error in
                if let error { onError(error); return }
                guard let snap else { return }
                if snap.metadata.isFromCache && snap.documents.isEmpty { return }
                let parsed: [ShoppingItem] = snap.documents.compactMap { try? $0.data(as: ShoppingItem.self) }
                if parsed.isEmpty && !snap.documents.isEmpty {
                    onError(NSError(domain: "SharedSync", code: 1001, userInfo: [NSLocalizedDescriptionKey: "雲端有 \(snap.documents.count) 項商品但讀取失敗（欄位格式不符）"]))
                    return
                }
                onChange(parsed)
            }
    }

    func observeSharedMembers(listId: String,
                              onChange: @escaping ([SharedListMember]) -> Void,
                              onError: @escaping (Error) -> Void) -> ListenerRegistration? {
        guard let db else { return nil }
        return db.collection("sharedLists").document(listId).collection("members")
            .addSnapshotListener { snap, error in
                if let error { onError(error); return }
                guard let snap else { return }
                if snap.metadata.isFromCache && snap.documents.isEmpty { return }
                let parsed: [SharedListMember] = snap.documents.compactMap { try? $0.data(as: SharedListMember.self) }
                if parsed.isEmpty && !snap.documents.isEmpty {
                    onError(NSError(domain: "SharedSync", code: 1002, userInfo: [NSLocalizedDescriptionKey: "雲端有 \(snap.documents.count) 位成員但讀取失敗（欄位格式不符）"]))
                    return
                }
                onChange(parsed)
            }
    }

    /// 規則要求「建立」時必須有 createdAt、「更新」時唔可以改 createdAt。
    /// 本機清單／項目一開始就有自己嘅 UUID，所以唔可以靠 id == nil 判斷係咪新文件：
    /// 先試更新；文件唔存在（notFound，或規則因 existing() 為空而 permissionDenied）就帶 createdAt 建立。
    /// payload 內嘅 FieldValue.delete()（清空欄位）喺 updateData 同 setData(merge:) 都有效。
    private func writeWithCreateFallback(_ ref: DocumentReference, payload: [String: Any], isNew: Bool) async throws {
        var createPayload = payload
        createPayload["createdAt"] = FieldValue.serverTimestamp()
        if isNew {
            try await ref.setData(createPayload, merge: true)
            return
        }
        do {
            try await ref.updateData(payload)
        } catch {
            let ns = error as NSError
            guard ns.domain == FirestoreErrorDomain,
                  ns.code == FirestoreErrorCode.notFound.rawValue
                    || ns.code == FirestoreErrorCode.permissionDenied.rawValue else { throw error }
            try await ref.setData(createPayload, merge: true)
        }
    }

    /// 轉存商品嘅固定 ID：sharedId + 來源商品 ID 嘅 SHA-256 前綴，
    /// 長度固定 43 字。來源商品 ID 本身可以好長（反覆「轉存→再分享」
    /// 會巢狀累積，曾見 100 字），直接拼接會超過 Firestore rules
    /// isValidId 嘅 128 字上限而被拒（PERMISSION_DENIED）。
    func convertedItemId(sharedId: String, sourceItemId: String) -> String {
        let digest = SHA256.hash(data: Data("\(sharedId)|\(sourceItemId)".utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "sc-" + String(hex.prefix(40))
    }

    /// 轉存為單人清單。轉換 ID 由 shared list ID + user ID 決定，確保重試時
    /// 重用同一份私人清單及商品文件，避免中途失敗後建立同名空清單／重複商品。
    /// 建立者解散前，必須先完成所有商品複製及讀回核對。
    /// 將協作清單複製為使用者自己嘅私人清單（固定 ID，重試唔重複），並讀回核對。
    /// 只做複製，唔解散、唔退出；convert 同已解除清單嘅「儲存副本」共用。
    func copySharedToPrivate(shared: SharedList, user: User) async throws -> (list: ShoppingList, items: [ShoppingItem]) {
        guard let sharedId = shared.id, !sharedId.isEmpty else {
            throw NSError(domain: "SharedList", code: 400, userInfo: [NSLocalizedDescriptionKey: "協作清單資料異常"])
        }

        let sharedItems = try await fetchSharedItems(listId: sharedId)
        let trimmedName = shared.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeSharedId = sharedId.replacingOccurrences(of: "/", with: "_")
        let privateListId = "shared-convert-\(safeSharedId)-\(user.uid)"

        var newList = ShoppingList(
            id: privateListId,
            userId: user.uid,
            name: trimmedName.isEmpty ? "日常清單" : trimmedName,
            colorHex: shared.colorHex,
            iconName: shared.iconName.isEmpty ? "cart.fill" : shared.iconName,
            budget: shared.budget,
            createdAt: shared.createdAt ?? Date(),
            updatedAt: Date()
        )
        do {
            _ = try await upsertList(newList, userId: user.uid)
        } catch {
            throw NSError(domain: "SharedList", code: 501, userInfo: [NSLocalizedDescriptionKey: "建立私人清單失敗：\(error.localizedDescription)"])
        }

        var copied: [ShoppingItem] = []
        copied.reserveCapacity(sharedItems.count)
        for item in sharedItems {
            guard let sourceItemId = item.id, !sourceItemId.isEmpty else {
                throw NSError(domain: "SharedList", code: 422, userInfo: [NSLocalizedDescriptionKey: "有商品缺少文件 ID，為避免重複或遺失，已停止轉換"])
            }
            var copy = item
            copy.id = convertedItemId(sharedId: safeSharedId, sourceItemId: sourceItemId)
            copy.userId = user.uid
            copy.listId = privateListId
            do {
                _ = try await upsertItem(copy, userId: user.uid)
            } catch {
                throw NSError(domain: "SharedList", code: 502, userInfo: [NSLocalizedDescriptionKey: "複製商品「\(copy.name)」失敗：\(error.localizedDescription)"])
            }
            copied.append(copy)
        }

        // 讀回核對：數量及來源商品 ID 對應完成前，絕不解散原協作清單。
        let allPrivateItems = try await fetchPrivateItems(userId: user.uid)
        let verify = allPrivateItems.filter { $0.listId == privateListId }
        let expectedIds = Set(copied.compactMap { $0.id })
        let verifiedIds = Set(verify.compactMap { $0.id })
        guard verify.count == copied.count, expectedIds == verifiedIds else {
            throw NSError(domain: "SharedList", code: 500, userInfo: [NSLocalizedDescriptionKey: "私人清單商品核對未通過；原協作清單仍會保留，請稍後重試"])
        }

        newList.id = privateListId
        newList.updatedAt = Date()
        return (newList, copied)
    }

    func convertSharedListToPrivate(shared: SharedList, user: User, dissolve: Bool = true) async throws -> (list: ShoppingList, items: [ShoppingItem]) {
        let db = try requireDB()
        guard let sharedId = shared.id, !sharedId.isEmpty else {
            throw NSError(domain: "SharedList", code: 400, userInfo: [NSLocalizedDescriptionKey: "協作清單資料異常"])
        }
        let (newList, copied) = try await copySharedToPrivate(shared: shared, user: user)
        let sharedRef = db.collection("sharedLists").document(sharedId)
        if shared.ownerId == user.uid {
            if !dissolve { return (newList, copied) }

            // 清理失敗時保留主文件，讓轉換可以安全重試；不可用 try? 靜默忽略。
            // 邀請碼文件可能已經唔存在（例如重設過邀請碼）：先確認存在先刪，
            // 刪不存在嘅文件會因規則讀 existing() 而被拒。
            if !shared.inviteCode.isEmpty {
                let inviteRef = db.collection("listInvites").document(shared.inviteCode)
                do {
                    let inviteSnap = try await inviteRef.getDocument()
                    if inviteSnap.exists { try await inviteRef.delete() }
                } catch {
                    throw NSError(domain: "SharedList", code: 503, userInfo: [NSLocalizedDescriptionKey: "刪除邀請碼失敗：\(error.localizedDescription)"])
                }
            }
            if shared.memberUids.count <= 1 {
                // 冇其他成員：唔使留低俾人儲存副本，直接刪走全部文件
                do {
                    let itemDocs = try await sharedRef.collection("items").getDocuments()
                    for doc in itemDocs.documents { try await doc.reference.delete() }
                } catch {
                    throw NSError(domain: "SharedList", code: 504, userInfo: [NSLocalizedDescriptionKey: "刪除協作商品失敗：\(error.localizedDescription)"])
                }
                do {
                    let memberDocs = try await sharedRef.collection("members").getDocuments()
                    for doc in memberDocs.documents { try await doc.reference.delete() }
                } catch {
                    throw NSError(domain: "SharedList", code: 505, userInfo: [NSLocalizedDescriptionKey: "刪除協作成員失敗：\(error.localizedDescription)"])
                }
                do {
                    try await sharedRef.delete()
                } catch {
                    throw NSError(domain: "SharedList", code: 506, userInfo: [NSLocalizedDescriptionKey: "刪除協作清單失敗：\(error.localizedDescription)"])
                }
            } else {
                // 有其他成員：唔即刻刪，標記已解除並移除自己，商品保留喺雲端
                // 俾成員下次開 App 時儲存副本；全部成員處理完先由最後一位清理。
                do {
                    try await sharedRef.updateData([
                        "status": "dissolved",
                        "dissolvedAt": FieldValue.serverTimestamp(),
                        "dissolvedBy": user.uid,
                        "memberUids": FieldValue.arrayRemove([user.uid]),
                        "updatedAt": FieldValue.serverTimestamp()
                    ])
                } catch {
                    throw NSError(domain: "SharedList", code: 507, userInfo: [NSLocalizedDescriptionKey: "標記清單已解除失敗：\(error.localizedDescription)"])
                }
                do {
                    try await sharedRef.collection("members").document(user.uid).delete()
                } catch {
                    throw NSError(domain: "SharedList", code: 508, userInfo: [NSLocalizedDescriptionKey: "移除自己成員記錄失敗：\(error.localizedDescription)"])
                }
            }
        } else {
            try await leaveSharedList(listId: sharedId, userId: user.uid,
                                      userName: safeName(user, fallback: "成員"),
                                      notifyOwner: !shared.isDissolved)
        }
        return (newList, copied)
    }

    /// 成員處理「已解除」嘅協作清單：可選擇先儲存副本（固定 ID，唔重複），
    /// 之後移除自己；如果係最後一位未處理成員，順手清理雲端文件。
    func acknowledgeDissolved(shared: SharedList, user: User, saveCopy: Bool) async throws -> (list: ShoppingList, items: [ShoppingItem])? {
        let db = try requireDB()
        guard let sharedId = shared.id, !sharedId.isEmpty else {
            throw NSError(domain: "SharedList", code: 400, userInfo: [NSLocalizedDescriptionKey: "協作清單資料異常"])
        }
        var result: (list: ShoppingList, items: [ShoppingItem])? = nil
        if saveCopy {
            result = try await copySharedToPrivate(shared: shared, user: user)
        }
        let sharedRef = db.collection("sharedLists").document(sharedId)
        // 用雲端最新 memberUids 判斷係咪最後一位（本機快照可能過時）
        let freshMemberUids = (try? await sharedRef.getDocument(as: SharedList.self))?.memberUids ?? shared.memberUids
        let isLastPending = freshMemberUids.count <= 1
        if isLastPending {
            // 仲係成員嗰陣先有權刪商品；退出之後就冇權，所以次序唔可以調轉
            do {
                let itemDocs = try await sharedRef.collection("items").getDocuments()
                for doc in itemDocs.documents { try await doc.reference.delete() }
            } catch {
                throw NSError(domain: "SharedList", code: 509, userInfo: [NSLocalizedDescriptionKey: "清理已解除清單商品失敗：\(error.localizedDescription)"])
            }
        }
        try await leaveSharedList(listId: sharedId, userId: user.uid, notifyOwner: false)
        if isLastPending {
            do {
                try await sharedRef.delete()
            } catch {
                throw NSError(domain: "SharedList", code: 510, userInfo: [NSLocalizedDescriptionKey: "清理已解除清單失敗：\(error.localizedDescription)"])
            }
        }
        return result
    }

    /// 協作者／建立者修改共享清單名稱、顏色、預算（符合 Android 規則 Action 1／2）
    func updateSharedListMeta(listId: String, name: String, colorHex: String, budget: Double?) async throws {
        let db = try requireDB()
        var updates: [String: Any] = [
            "name": String(name.prefix(100)),
            "colorHex": String(colorHex.prefix(16)),
            "updatedAt": FieldValue.serverTimestamp()
        ]
        if let budget, budget >= 0 { updates["budget"] = budget } else { updates["budget"] = FieldValue.delete() }
        try await db.collection("sharedLists").document(listId).updateData(updates)
    }

    func regenerateInviteCode(shared: SharedList, user: User) async throws -> String {
        let db = try requireDB()
        guard let listId = shared.id else {
            throw NSError(domain: "SharedList", code: 400, userInfo: [NSLocalizedDescriptionKey: "協作清單資料異常"])
        }
        let newCode = try await generateUniqueInviteCode(db: db)
        // 先建新碼、更新清單，最後先刪舊碼，避免中途失敗時冇碼可用
        try await db.collection("listInvites").document(newCode).setData([
            "listId": listId,
            "ownerId": user.uid,
            "listName": String(shared.name.prefix(100)),
            "createdAt": FieldValue.serverTimestamp()
        ])
        try await db.collection("sharedLists").document(listId).updateData([
            "inviteCode": newCode,
            "updatedAt": FieldValue.serverTimestamp()
        ])
        if !shared.inviteCode.isEmpty && shared.inviteCode != newCode {
            try? await db.collection("listInvites").document(shared.inviteCode).delete()
        }
        return newCode
    }

    // MARK: - Merge Offline Guest Lists/Items on Sign-In
    func mergeOfflineData(lists: [ShoppingList], items: [ShoppingItem], userId: String) async throws {
        var idMap: [String: String] = [:]
        for list in lists {
            let oldId = list.id ?? UUID().uuidString
            var copy = list
            copy.id = nil
            let newId = try await upsertList(copy, userId: userId)
            idMap[oldId] = newId
        }
        for item in items {
            var copy = item
            copy.id = nil
            copy.listId = idMap[item.listId] ?? item.listId
            _ = try await upsertItem(copy, userId: userId)
        }
    }
}