import Foundation
import SwiftUI

struct J {
    let v: Any?
    subscript(_ k: String) -> J { J(v: (v as? [String: Any])?[k]) }
    var s: String? { v as? String }
    var str: String { s ?? "" }
    var int: Int { (v as? NSNumber)?.intValue ?? Int(str) ?? 0 }
    var bool: Bool { (v as? NSNumber)?.boolValue ?? false }
    var arr: [J] { (v as? [Any])?.map { J(v: $0) } ?? [] }
    var isNull: Bool { v == nil || v is NSNull }
    func ref(_ id: String) -> J? {
        let x = self["refs"][id]
        return x.isNull ? nil : x
    }
}

extension J: Identifiable {
    var id: String { self["id"].s ?? String(self["id"].int) }
}

enum API {
    static let base = Snapshot.env["BACKTRAIL_URL"] ?? "http://127.0.0.1:8799"
    private static let allowed: CharacterSet = {
        var c = CharacterSet.urlQueryAllowed
        c.remove(charactersIn: "&+=?#")
        return c
    }()
    static func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s }

    static func get(_ path: String) async throws -> J {
        try await load(path).0
    }

    static func fresh(_ path: String) async throws -> J? {
        let (j, changed) = try await load(path)
        return changed ? j : nil
    }

    private static func load(_ path: String) async throws -> (J, Bool) {
        let (data, response) = try await URLSession.shared.data(from: URL(string: base + path)!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        if let same = lock.withLock({ raw[path] == data ? memo[path] : nil }) { return (same, false) }
        let j = J(v: try JSONSerialization.jsonObject(with: data))
        lock.withLock {
            memo[path] = j
            raw[path] = data
        }
        return (j, true)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var memo: [String: J] = [:]
    nonisolated(unsafe) private static var raw: [String: Data] = [:]
    static func cached(_ path: String) -> J? {
        lock.withLock { memo[path] }
    }

    @discardableResult
    static func post(_ path: String, _ body: [String: Any]) async throws -> J {
        var rq = URLRequest(url: URL(string: base + path)!)
        rq.httpMethod = "POST"
        rq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        rq.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: rq)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return J(v: try JSONSerialization.jsonObject(with: data))
    }

    static func url(_ path: String) -> URL { URL(string: base + path)! }
}

enum Page: Hashable {
    case home
    case read
    case memory
    case decisions(String)
    case thread(String)
    case source(Int, chunk: Int?)

    var label: String {
        switch self {
        case .home: "Home"
        case .read: "Read"
        case .memory: "Memory"
        case .decisions(let name), .thread(let name): name
        case .source: "Source"
        }
    }
}

@MainActor
final class Store: ObservableObject {
    @Published var today: J?
    @Published var offline = false
    @Published var problem: String?
    @Published var page: Page = .home
    @Published var back: [Page] = []
    @Published var sheet: Sheet?
    @Published var memory: MemoryTab = .search
    var memoryThread: String?

    enum Sheet: Identifiable, Equatable {
        case search(String, thread: String)
        var id: String {
            switch self {
            case .search(let q, let t): "search|\(q)|\(t)"
            }
        }
    }

    func go(_ p: Page) {
        sheet = nil
        guard p != page else { return }
        back.append(page)
        page = p
    }

    func goBack() {
        if let p = back.popLast() { page = p }
    }
    @Published var capture: String?? = nil
    @Published var focusItem = Snapshot.env["BACKTRAIL_ITEM"]
    @Published var tick = 0

    func reload() async {
        do {
            let first = today == nil
            today = try await API.get("/api/today")
            offline = false
            if first { prefetch() }
        } catch {
            offline = true
        }
    }

    private func prefetch() {
        let names = moving.map { $0["name"].str }
        Task.detached(priority: .utility) {
            await withTaskGroup(of: Void.self) { g in
                for n in names { g.addTask { _ = try? await API.get(threadPage(n)) } }
                g.addTask { _ = try? await API.get("/api/reading") }
            }
        }
    }

    @discardableResult
    func save(_ path: String, _ body: [String: Any]) async -> Bool {
        do {
            let reply = try await API.post(path, body)
            if reply["ok"].bool { return true }
            problem = reply["error"].s ?? "Nothing was changed. The item may have been handled already."
        } catch {
            problem = "Backtrail did not answer, so nothing was saved. \(error.localizedDescription)"
        }
        return false
    }

    func changed() {
        tick += 1
        Task { await reload() }
    }

    var threads: [J] { today?["threads"].arr ?? [] }
    var scope: String { if case .thread(let n) = page { n } else { "" } }
    var moving: [J] { threads.filter { $0["state"].str == "moving" } }
    func hue(_ name: String) -> Color {
        if let i = moving.firstIndex(where: { $0["name"].str == name }) { return HUES[i % HUES.count] }
        return Color(hex: 0x71717a)
    }
}

func threadPage(_ name: String) -> String { "/api/thread/page?name=\(API.q(name))" }

func threadList(_ name: String, _ list: String, offset: Int = 0, limit: Int) -> String {
    "/api/thread/list?name=\(API.q(name))&list=\(list)&offset=\(offset)&limit=\(limit)"
}

@MainActor
final class Paged: ObservableObject {
    @Published var rows: [J] = []
    @Published var total = 0
    @Published var top = J(v: nil)
    private(set) var loaded = false
    let thread: String
    let list: String

    init(_ thread: String, _ list: String) {
        self.thread = thread
        self.list = list
    }

    func load(_ n: Int) async {
        let want = max(n, rows.count)
        var got: [J] = []
        var head = J(v: nil)
        repeat {
            guard let j = try? await API.get(threadList(thread, list, offset: got.count, limit: min(500, want - got.count))) else { return }
            if got.isEmpty { head = j }
            let page = j["rows"].arr
            got += page
            if page.isEmpty || got.count >= j["total"].int { break }
        } while got.count < want
        rows = got
        total = head["total"].int
        top = head
        loaded = true
    }

    func more(_ n: Int) async {
        guard let j = try? await API.get(threadList(thread, list, offset: rows.count, limit: n)) else { return }
        rows += j["rows"].arr
        total = j["total"].int
    }
}

func dayFmt(_ t: String?) -> String {
    guard let t, t.count >= 10 else { return t ?? "" }
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    guard let d = f.date(from: String(t.prefix(10))) else { return t }
    let o = DateFormatter()
    o.locale = Locale(identifier: "en_GB")
    o.dateFormat = "d MMM"
    return o.string(from: d)
}

func parseTS(_ t: String?) -> Date? {
    guard let t else { return nil }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: t) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: t)
}
