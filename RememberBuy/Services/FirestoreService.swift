import Foundation
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import GoogleSignIn
import UIKit

@MainActor
final class FirestoreService {
    private var db: Firestore? {
        FirebaseApp.app() != nil ? Firestore.firestore() : nil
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

    // MARK: - Google Sign-In (Matches Android Web Client ID)
    func signInWithGoogle() async throws -> User {
        guard let clientID = FirebaseApp.app()?.options.clientID else {
            throw NSError(domain: "RememberBuyAuth", code: -1, userInfo: [NSLocalizedDescriptionKey: "Missing GoogleService-Info.plist clientID"])
        }
        let config = GIDConfiguration(
            clientID: clientID,
            serverClientID: "445138617797-5qc58i9hp9i01vfl83ovbmp7pbn7aj13.apps.googleusercontent.com"
        )
        GIDSignIn.sharedInstance.configuration = config

        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootVC = scene.windows.first?.rootViewController else {
            throw NSError(domain: "RememberBuyAuth", code: -2, userInfo: [NSLocalizedDescriptionKey: "No active root ViewController"])
        }

        let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: rootVC)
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
        if let budget = list.budget, budget >= 0 { payload["budget"] = budget }

        try await docRef.setData(payload, merge: true)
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
        if let unit = item.unit, !unit.isEmpty { payload["unit"] = String(unit.prefix(20)) }
        if let price = item.price, price >= 0 { payload["price"] = price }
        if let notes = item.notes, !notes.isEmpty { payload["notes"] = String(notes.prefix(500)) }
        if let expiryDate = item.expiryDate { payload["expiryDate"] = Timestamp(date: expiryDate) }

        try await docRef.setData(payload, merge: true)
        return docRef.documentID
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
        if let unit = item.unit, !unit.isEmpty { payload["unit"] = String(unit.prefix(20)) }
        if let notes = item.notes, !notes.isEmpty { payload["notes"] = String(notes.prefix(500)) }

        try await docRef.setData(payload, merge: true)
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
            "displayName": user.displayName ?? "成員",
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

    func deleteList(id: String, userId: String) async throws {
        let db = try requireDB()
        try await db.collection("users").document(userId).collection("lists").document(id).delete()
    }

    func createSharedList(name: String, budget: Double?, items: [ShoppingItem] = [], user: User) async throws -> SharedList {
        let db = try requireDB()
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let inviteCode = String((0..<8).map { _ in chars.randomElement()! })
        let listRef = db.collection("sharedLists").document()
        var payload: [String: Any] = [
            "ownerId": user.uid,
            "ownerName": user.displayName ?? user.email ?? "發起人",
            "name": String(name.prefix(100)),
            "colorHex": "#8B5CF6",
            "iconName": "person.2.fill",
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
            "createdAt": FieldValue.serverTimestamp()
        ])
        try await listRef.collection("members").document(user.uid).setData([
            "uid": user.uid,
            "displayName": user.displayName ?? user.email ?? "發起人",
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
                "createdAt": FieldValue.serverTimestamp(),
                "updatedAt": FieldValue.serverTimestamp()
            ]
            if let unit = item.unit, !unit.isEmpty { itemPayload["unit"] = String(unit.prefix(20)) }
            if let price = item.price, price >= 0 { itemPayload["price"] = price }
            if let notes = item.notes, !notes.isEmpty { itemPayload["notes"] = String(notes.prefix(500)) }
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

    func leaveSharedList(listId: String, userId: String) async throws {
        let db = try requireDB()
        try await db.collection("sharedLists").document(listId).updateData([
            "memberUids": FieldValue.arrayRemove([userId]),
            "updatedAt": FieldValue.serverTimestamp()
        ])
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