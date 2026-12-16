import SwiftUI
import Foundation

// MARK: - Models

struct LimitWindow: Identifiable {
    let id: String
    let title: String
    let percent: Double
    let resetsAt: Date?
}

struct ModelTokens: Identifiable {
    var id: String { model }
    let model: String
    var input = 0, output = 0, cacheRead = 0, cacheWrite = 0
    var total: Int { input + output + cacheRead + cacheWrite }
}

struct TokenStats {
    var today: [ModelTokens] = []
    var week: [ModelTokens] = []
    var todayMessages = 0
    var weekMessages = 0
}

// MARK: - Plan limits (same data as Claude Code's /usage)

enum UsageError: LocalizedError {
    case noCredentials, expired, http(Int), bad
    var errorDescription: String? {
        switch self {
        case .noCredentials: return "No Claude Code login found in Keychain. Run `claude` and log in."
        case .expired: return "Login token expired. Open Claude Code once to refresh it."
        case .http(let c): return c == 401 ? "Unauthorized (401). Open Claude Code to refresh your login." : "Server returned HTTP \(c)."
        case .bad: return "Unexpected response from server."
        }
    }
}

enum LimitsClient {
    static func readToken() throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = json["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String
        else { throw UsageError.noCredentials }
        if let exp = oauth["expiresAt"] as? Double, exp / 1000 < Date().timeIntervalSince1970 {
            throw UsageError.expired
        }
        return token
    }

    static func fetch() async throws -> [LimitWindow] {
        let token = try readToken()
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("claude-usage-menubar/1.0", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw UsageError.http(h.statusCode) }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw UsageError.bad }

        let windows: [(String, String)] = [
            ("five_hour", "Current session (5h)"),
            ("seven_day", "Weekly – all models"),
            ("seven_day_opus", "Weekly – Opus"),
            ("seven_day_sonnet", "Weekly – Sonnet"),
        ]
        return windows.compactMap { key, title in
            guard let w = json[key] as? [String: Any],
                  let pct = (w["utilization_precise"] as? Double) ?? (w["utilization"] as? Double)
            else { return nil }
            return LimitWindow(id: key, title: title, percent: pct, resetsAt: parseDate(w["resets_at"] as? String))
        }
    }
}

func parseDate(_ s: String?) -> Date? {
    guard let s else { return nil }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime]
    if let d = f.date(from: s) { return d }
    // Trim long fractional seconds (e.g. microseconds) and retry
    if let dot = s.firstIndex(of: "."), let tz = s[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
        return f.date(from: String(s[..<dot]) + String(s[tz...]))
    }
    return nil
}

// MARK: - Local token stats from ~/.claude/projects/**/*.jsonl

enum LocalLogs {
    static func scan() -> TokenStats {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let now = Date()
        let startOfToday = Calendar.current.startOfDay(for: now)
        let weekAgo = now.addingTimeInterval(-7 * 86400)
        var seen = Set<String>()
        var today: [String: ModelTokens] = [:], week: [String: ModelTokens] = [:]
        var stats = TokenStats()

        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return stats }
        for case let url as URL in en where url.pathExtension == "jsonl" {
            if let mod = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, mod < weekAgo { continue }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") where line.contains("\"usage\"") {
                guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                      let msg = obj["message"] as? [String: Any],
                      let usage = msg["usage"] as? [String: Any],
                      let ts = parseDate(obj["timestamp"] as? String), ts >= weekAgo
                else { continue }
                let model = (msg["model"] as? String) ?? "unknown"
                if model == "<synthetic>" { continue }
                let key = (msg["id"] as? String) ?? (obj["requestId"] as? String) ?? (obj["uuid"] as? String) ?? UUID().uuidString
                if !seen.insert(key).inserted { continue }

                func add(_ dict: inout [String: ModelTokens]) {
                    var m = dict[model] ?? ModelTokens(model: model)
                    m.input += usage["input_tokens"] as? Int ?? 0
                    m.output += usage["output_tokens"] as? Int ?? 0
                    m.cacheRead += usage["cache_read_input_tokens"] as? Int ?? 0
                    m.cacheWrite += usage["cache_creation_input_tokens"] as? Int ?? 0
                    dict[model] = m
                }
                add(&week); stats.weekMessages += 1
                if ts >= startOfToday { add(&today); stats.todayMessages += 1 }
            }
        }
        stats.today = today.values.sorted { $0.total > $1.total }
        stats.week = week.values.sorted { $0.total > $1.total }
        return stats
    }
}

// MARK: - Store

@MainActor
final class UsageStore: ObservableObject {
    @Published var limits: [LimitWindow] = []
    @Published var tokens = TokenStats()
    @Published var error: String?
    @Published var lastUpdated: Date?
    @Published var loading = false
    private var timer: Timer?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    var sessionPercent: Double? { limits.first { $0.id == "five_hour" }?.percent }

    func refresh() {
        guard !loading else { return }
        loading = true
        Task {
            async let t = Task.detached(priority: .utility) { LocalLogs.scan() }.value
            do {
                let l = try await Task.detached { try await LimitsClient.fetch() }.value
                self.limits = l
                self.error = nil
            } catch {
                self.error = error.localizedDescription
            }
            self.tokens = await t
            self.lastUpdated = Date()
            self.loading = false
        }
    }
}

// MARK: - Views

func fmt(_ n: Int) -> String {
    switch n {
    case 1_000_000...: return String(format: "%.1fM", Double(n) / 1_000_000)
    case 1_000...: return String(format: "%.1fK", Double(n) / 1_000)
    default: return "\(n)"
    }
}

// "claude-opus-5-5" -> "Opus 5.5", "claude-sonnet-4-5-20250929" -> "Sonnet 4.5"
func shortModel(_ m: String) -> String {
    let parts = m.replacingOccurrences(of: "claude-", with: "").split(separator: "-").map(String.init)
    let words = parts.filter { Int($0) == nil }.map { $0.capitalized }
    let version = parts.filter { Int($0) != nil && $0.count < 8 }.joined(separator: ".")
    return (words + (version.isEmpty ? [] : [version])).joined(separator: " ")
}

func barColor(_ p: Double) -> Color { p >= 90 ? .red : p >= 70 ? .orange : .accentColor }

struct LimitRow: View {
    let w: LimitWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(w.title).font(.callout.weight(.medium))
                Spacer()
                Text("\(Int(w.percent.rounded()))% used").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            ProgressView(value: min(w.percent, 100), total: 100).tint(barColor(w.percent))
            if let r = w.resetsAt {
                Text("Resets \(r, style: .relative) · \(r.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct TokenTable: View {
    let title: String
    let rows: [ModelTokens]
    let messages: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.callout.weight(.medium))
                Spacer()
                Text("\(fmt(rows.reduce(0) { $0 + $1.total })) tokens · \(messages) msgs")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if rows.isEmpty {
                Text("No Claude Code activity").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(rows) { m in
                HStack {
                    Text(shortModel(m.model)).font(.caption)
                    Spacer()
                    Text("in \(fmt(m.input))  out \(fmt(m.output))  cache \(fmt(m.cacheRead + m.cacheWrite))")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct ContentView: View {
    @ObservedObject var store: UsageStore
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Claude Usage").font(.headline)
                Spacer()
                if store.loading { ProgressView().controlSize(.small) }
                Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("Refresh")
            }

            if let e = store.error {
                Label(e, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
            ForEach(store.limits) { LimitRow(w: $0) }

            Divider()
            Text("Claude Code tokens (this Mac)").font(.caption).foregroundStyle(.secondary)
            TokenTable(title: "Today", rows: store.tokens.today, messages: store.tokens.todayMessages)
            TokenTable(title: "Last 7 days", rows: store.tokens.week, messages: store.tokens.weekMessages)

            Divider()
            HStack {
                if let u = store.lastUpdated {
                    Text("Updated \(u.formatted(date: .omitted, time: .shortened))").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Open usage page") { NSWorkspace.shared.open(URL(string: "https://claude.ai/settings/usage")!) }
                    .buttonStyle(.link).font(.caption)
                Button("Quit") { NSApp.terminate(nil) }.font(.caption)
            }
        }
        .padding(14)
        .frame(width: 340)
    }
}

@main
struct ClaudeUsageBarApp: App {
    @StateObject private var store = UsageStore()
    var body: some Scene {
        MenuBarExtra {
            ContentView(store: store)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "sparkle")
                Text(store.sessionPercent.map { "\(Int($0.rounded()))%" } ?? "–")
            }
        }
        .menuBarExtraStyle(.window)
    }
}
