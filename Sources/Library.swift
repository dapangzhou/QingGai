import Foundation
import CryptoKit
import Security
import SwiftUI

struct Notebook: Codable, Identifiable {
    var id = UUID()
    var title: String
    var note = ""
    var terms = ""
    var privacy = -1
    var saves = [SavedText]()
}
struct SavedText: Codable, Identifiable {
    var id = UUID()
    var when = Date()
    var text: String
    var draft: String
    var kind: String
    var expires: Date?
}
struct LocalLibrary: Codable {
    var books = [Notebook]()
    var preferences = [String]()
    var history = [SavedText]()
    mutating func purge(at now: Date = Date()) {
        history.removeAll { ($0.expires ?? .distantFuture) <= now }
        for i in books.indices { books[i].saves.removeAll { ($0.expires ?? .distantFuture) <= now } }
    }
}
enum SafeFile {
    static let domain = Bundle.main.bundleIdentifier ?? "local.qinggai.test"
    static var path: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(domain + "/Library.v4")
    }
    static func query() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: domain + ".memory",
            kSecAttrAccount as String: "book-key-v1",
        ]
    }
    static func key(create: Bool) throws -> SymmetricKey {
        var q = query(); q[kSecReturnData as String] = true
        var value: CFTypeRef?
        let rc = SecItemCopyMatching(q as CFDictionary, &value)
        if rc == errSecSuccess, let data = value as? Data, data.count == 32 {
            return SymmetricKey(data: data)
        }
        guard create && rc == errSecItemNotFound else { throw Problem("资料库未解锁，已保留原文件") }
        let key = SymmetricKey(size: .bits256)
        q = query(); q[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw Problem("无法在钥匙串保存本机资料库密钥") }
        return key
    }
    static func seal(_ content: LocalLibrary, key: SymmetricKey) throws -> Data {
        guard let sealed = try AES.GCM.seal(JSONEncoder().encode(content), using: key).combined else {
            throw Problem("加密失败")
        }
        return sealed
    }
    static func unseal(_ bytes: Data, key: SymmetricKey) throws -> LocalLibrary {
        try JSONDecoder().decode(
            LocalLibrary.self, from: AES.GCM.open(AES.GCM.SealedBox(combined: bytes), using: key))
    }
    static func read() throws -> LocalLibrary {
        guard FileManager.default.fileExists(atPath: path.path) else { return LocalLibrary() }
        return try unseal(Data(contentsOf: path), key: key(create: false))
    }
    static func store(_ content: LocalLibrary) throws {
        let data = try seal(content, key: key(create: !FileManager.default.fileExists(atPath: path.path)))
        try FileManager.default.createDirectory(
            at: path.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try data.write(to: path, options: .atomic)
    }
}

@MainActor final class LibraryStore: ObservableObject {
    @Published private(set) var data = LocalLibrary()
    #if QINGGAI_TEST || QINGGAI_LOOPBACK
        // Tests use in-memory fixtures and never unlock or write a user's library.
        func loadFixture(_ value: LocalLibrary) { data = value }
    #endif
    @Published var selected: UUID?
    @Published var status = ""
    @Published var suggestion = ""
    private var loaded = false
    private var observed = [String: Int]()
    private var bindings = [String: UUID]()
    var book: Notebook? { data.books.first { $0.id == selected } }
    var items: [SavedText] {
        (book?.saves ?? data.history).filter { ($0.expires ?? .distantFuture) > Date() }
    }
    func unlock() {
        if loaded { return }
        do {
            var library = try SafeFile.read(); library.purge()
            data = library; loaded = true; status = "已打开本机资料库"
            if FileManager.default.fileExists(atPath: SafeFile.path.path) { try SafeFile.store(library) }
        } catch { status = "资料库暂不可用，未覆盖已保存的数据" }
    }
    @discardableResult func modify(_ change: (inout LocalLibrary) -> Void) -> Bool {
        unlock(); guard loaded else { return false }
        var updated = data; updated.purge(); change(&updated)
        do { try SafeFile.store(updated); data = updated; status = "已加密保存到本机"; return true } catch {
            status = "保存失败，原记录未变"; return false
        }
    }
    func save(_ draft: String, _ text: String, kind: String, days: Int = 0) {
        guard !text.isEmpty, !Privacy.secret(text + draft), !Privacy.restricted(text + draft) else {
            status = "无法保存空白或敏感记录"; return
        }
        let entry = SavedText(
            text: text, draft: draft, kind: kind,
            expires: days > 0 ? Date().addingTimeInterval(86400 * Double(days)) : nil)
        modify { d in
            if let selected {
                if let i = d.books.firstIndex(where: { $0.id == selected }) {
                    d.books[i].saves.insert(entry, at: 0)
                }
            } else {
                d.history.insert(entry, at: 0)
            }
        }
    }
    func note(_ text: String) {
        guard
            UserDefaults.standard.bool(forKey: "v4.learn") && PrivacyLevel.current == .standard
                && !Privacy.secret(text) && !Privacy.restricted(text)
        else { return }
        for (rule, value) in [
            ("先给结论|结论放前|结论先行", "先给结论，再解释理由"), ("通俗|好懂|大白话", "使用通俗易懂的语言"), ("别用表格|不要表格|不用表格", "尽量不用表格"),
            ("标明出处|给出来源|附来源", "为关键结论提供来源"),
        ] where Fit.contains(text, rule) {
            observed[value, default: 0] += 1
            if observed[value] == 2 && !data.preferences.contains(value) { suggestion = value }
        }
    }
    func bind(_ document: String) { bindings[document] = selected }
    func match(_ document: String?) -> Notebook? {
        guard let document, let id = bindings[document] else { return nil }
        return data.books.first { $0.id == id }
    }
    func details(_ book: Notebook?, _ mode: PrivacyLevel) -> String {
        guard mode == .standard || mode == .local else { return "" }
        var lines = data.preferences
        if let book, !book.note.isEmpty { lines.append("项目要求（如有冲突按本次草稿）" + book.note) }
        return lines.joined(separator: "\n")
    }
    func validate(_ packet: Delivery, project: Notebook?) throws {
        guard packet.projectID == project?.id, packet.projectPrivacy == project?.privacy,
            packet.blocked == (project?.terms.components(separatedBy: .newlines).filter { !$0.isEmpty } ?? [])
        else { throw Problem("项目或保护规则已变化，请重新预览") }
        if packet.guide.preferences { try packet.validateSupplement(details(project, packet.mode)) }
    }
    func close() {
        selected = nil; bindings.removeAll(); observed.removeAll(); suggestion = ""; loaded = false;
        data = LocalLibrary(); status = "已关闭资料库"
    }
}
struct LocalCache {
    struct Item { let key: Data, edit: EditOutcome, date: Date }
    var item: Item?
    mutating func get(_ key: Data, at: Date = Date()) -> EditOutcome? {
        guard let item, (0..<600).contains(at.timeIntervalSince(item.date)) else {
            self.item = nil; return nil
        }
        return item.key == key ? item.edit : nil
    }
    mutating func checked(_ key: Data, for plan: Delivery) throws -> EditOutcome? {
        guard let edit = get(key) else { return nil }
        guard !Privacy.restricted(edit.text), !Privacy.restricted(edit.text, terms: plan.blocked),
            !Privacy.secret(edit.text)
        else {
            item = nil
            throw Problem("暂存结果命中当前保护规则，已清除，请核对后再试")
        }
        return edit
    }
    static func digest(_ plan: Delivery, scope: String) throws -> Data {
        var data = Data(scope.utf8)
        data.append(try JSONEncoder().encode([plan.main.id, plan.review.id]))
        if let project = plan.projectID { data.append(Data(project.uuidString.utf8)) }
        data.append(Data(plan.summary.utf8))
        let q = try plan.request(UUID(), key: "")
        let obj = try JSONSerialization.jsonObject(with: q.httpBody ?? Data())
        data.append(try JSONSerialization.data(withJSONObject: obj, options: .sortedKeys))
        return Data(SHA256.hash(data: data))
    }
}
