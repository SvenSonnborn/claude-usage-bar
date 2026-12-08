import Foundation
import CryptoKit

// MARK: - Typen

struct UsageWindow: Equatable {
    let percent: Double
    let resetsAt: Date?
}

struct UsageSnapshot: Equatable {
    let fiveHour: UsageWindow?
    let sevenDay: UsageWindow?
}

enum Level {
    case ok, warn, critical
}

struct Credentials: Equatable {
    let accessToken: String
    let expiresAt: Date?
}

struct AccountConfig: Equatable {
    let name: String
    let configDir: String?
    let keychainService: String?
}

enum FetchError: Error, Equatable {
    case noCredentials(String)
    case tokenExpired
    case unauthorized
    case rateLimited(TimeInterval)
    case network(String)
    case badResponse(Int)
    case parse
}

// MARK: - Datum

func parseISODate(_ s: String) -> Date? {
    var str = s
    if let dot = str.firstIndex(of: ".") {
        var end = str.index(after: dot)
        while end < str.endIndex, str[end].isNumber {
            end = str.index(after: end)
        }
        str.removeSubrange(dot..<end)
    }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: str)
}

// MARK: - Nutzungsdaten

private func parseWindow(_ value: Any?) -> UsageWindow? {
    guard let dict = value as? [String: Any] else { return nil }
    let raw = (dict["utilization"] as? NSNumber)?.doubleValue ?? 0
    let clamped = min(100.0, max(0.0, raw))
    var resets: Date? = nil
    if let s = dict["resets_at"] as? String {
        resets = parseISODate(s)
    }
    return UsageWindow(percent: clamped, resetsAt: resets)
}

func parseUsage(_ data: Data) throws -> UsageSnapshot {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let root = obj as? [String: Any] else {
        throw FetchError.parse
    }
    return UsageSnapshot(fiveHour: parseWindow(root["five_hour"]),
                         sevenDay: parseWindow(root["seven_day"]))
}

func level(for percent: Double) -> Level {
    if percent >= 90 { return .critical }
    if percent >= 70 { return .warn }
    return .ok
}

func percentText(_ w: UsageWindow?) -> String {
    guard let w = w else { return "0%" }
    return "\(Int(w.percent.rounded()))%"
}

// MARK: - Zeitformate

func formatRemaining(until date: Date, now: Date) -> String {
    let secs = Int(date.timeIntervalSince(now))
    if secs <= 0 { return "jetzt" }
    if secs < 60 { return "<1 min" }
    let minutes = secs / 60
    if minutes < 60 { return "\(minutes) min" }
    let mm = minutes % 60
    let pad = mm < 10 ? "0" : ""
    return "\(minutes / 60):\(pad)\(mm) h"
}

func formatRemainingCompact(until date: Date, now: Date) -> String {
    let secs = Int(date.timeIntervalSince(now))
    if secs <= 0 { return "jetzt" }
    if secs < 60 { return "<1m" }
    let minutes = secs / 60
    if minutes < 60 { return "\(minutes)m" }
    let mm = minutes % 60
    let pad = mm < 10 ? "0" : ""
    return "\(minutes / 60):\(pad)\(mm)h"
}

func formatReset(_ date: Date, now: Date, timeZone: TimeZone) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let f = DateFormatter()
    f.locale = Locale(identifier: "de_DE")
    f.timeZone = timeZone
    f.dateFormat = cal.isDate(date, inSameDayAs: now) ? "HH:mm" : "ccc HH:mm"
    return f.string(from: date)
}

// MARK: - Zugangsdaten und Accounts

func sha256Hex(_ s: String) -> String {
    let digest = SHA256.hash(data: Data(s.utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
}

func expandTilde(_ path: String) -> String {
    if path == "~" { return NSHomeDirectory() }
    if path.hasPrefix("~/") { return NSHomeDirectory() + String(path.dropFirst(1)) }
    return path
}

func keychainService(forConfigDir dir: String?) -> String {
    let base = "Claude Code-credentials"
    guard let dir = dir else { return base }
    var path = expandTilde(dir)
    while path.count > 1 && path.hasSuffix("/") {
        path.removeLast()
    }
    return base + "-" + String(sha256Hex(path).prefix(8))
}

func parseCredentials(_ data: Data) -> Credentials? {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let root = obj as? [String: Any],
          let oauth = root["claudeAiOauth"] as? [String: Any],
          let token = oauth["accessToken"] as? String,
          !token.isEmpty else { return nil }
    var expires: Date? = nil
    if let ms = (oauth["expiresAt"] as? NSNumber)?.doubleValue {
        expires = Date(timeIntervalSince1970: ms / 1000)
    }
    return Credentials(accessToken: token, expiresAt: expires)
}

private func hexValue(_ c: UInt8) -> Int? {
    switch c {
    case 48...57: return Int(c) - 48
    case 97...102: return Int(c) - 87
    case 65...70: return Int(c) - 55
    default: return nil
    }
}

/// `security -w` liefert JSON als Text, in seltenen Fällen als Hex. Beides wird zu JSON-Daten.
func decodeKeychainOutput(_ data: Data) -> Data {
    guard let s = String(data: data, encoding: .utf8) else { return data }
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.hasPrefix("{") { return Data(t.utf8) }
    let chars = Array(t.utf8)
    guard !chars.isEmpty, chars.count % 2 == 0 else { return data }
    var out = Data()
    var i = 0
    while i < chars.count {
        guard let hi = hexValue(chars[i]), let lo = hexValue(chars[i + 1]) else { return data }
        out.append(UInt8(hi * 16 + lo))
        i += 2
    }
    return out
}

func defaultAccounts() -> [AccountConfig] {
    return [
        AccountConfig(name: "Standard", configDir: nil, keychainService: nil),
        AccountConfig(name: "Work", configDir: "~/.claude-work", keychainService: nil)
    ]
}

func parseAccounts(_ data: Data?) -> [AccountConfig] {
    guard let data = data,
          let obj = try? JSONSerialization.jsonObject(with: data),
          let root = obj as? [String: Any],
          let list = root["accounts"] as? [[String: Any]] else {
        return defaultAccounts()
    }
    var result: [AccountConfig] = []
    for item in list {
        guard let name = item["name"] as? String, !name.isEmpty else { continue }
        result.append(AccountConfig(name: name,
                                    configDir: item["configDir"] as? String,
                                    keychainService: item["keychainService"] as? String))
    }
    return result.isEmpty ? defaultAccounts() : result
}

// MARK: - Layout

enum BarLayout: Equatable {
    case oneRow, twoRows
}

/// Liest "layout" aus der Config: "two-rows" oder (Standard) "one-row".
func parseLayout(_ data: Data?) -> BarLayout {
    guard let data = data,
          let obj = try? JSONSerialization.jsonObject(with: data),
          let root = obj as? [String: Any],
          let value = root["layout"] as? String else { return .oneRow }
    return value == "two-rows" ? .twoRows : .oneRow
}

// MARK: - Abfrage-Takt

/// Sekunden zwischen zwei Abrufen: "pollSeconds" aus der Config, Standard 300, mindestens 120.
func parsePollInterval(_ data: Data?) -> TimeInterval {
    guard let data = data,
          let obj = try? JSONSerialization.jsonObject(with: data),
          let root = obj as? [String: Any],
          let value = (root["pollSeconds"] as? NSNumber)?.doubleValue else { return 300 }
    return max(120, value)
}

/// Vorübergehende Fehler: die zuletzt gezeigten Zahlen bleiben dann stehen.
func isTransient(_ e: FetchError) -> Bool {
    switch e {
    case .rateLimited, .network:
        return true
    case .badResponse(let code):
        return code >= 500
    default:
        return false
    }
}

// MARK: - Texte

func errorText(_ e: FetchError) -> String {
    switch e {
    case .noCredentials:
        return "Nicht angemeldet (kein Login gefunden)"
    case .tokenExpired, .unauthorized:
        return "Claude Code kurz öffnen"
    case .rateLimited(let secs):
        let minutes = max(1, Int((secs / 60).rounded(.up)))
        return "Zu viele Abfragen, neuer Versuch in \(minutes) min"
    case .network(let message):
        return "Netzwerkfehler: \(message)"
    case .badResponse(let code):
        return "Unerwartete Antwort (HTTP \(code))"
    case .parse:
        return "Antwort nicht lesbar"
    }
}
