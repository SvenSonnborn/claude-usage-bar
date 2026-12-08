import Foundation

var failures = 0
var checks = 0

func check(_ ok: @autoclosure () -> Bool, _ msg: String, line: Int = #line) {
    checks += 1
    if !ok() {
        failures += 1
        print("FEHLER (Zeile \(line)): \(msg)")
    }
}

func date(_ s: String) -> Date {
    return parseISODate(s) ?? Date(timeIntervalSince1970: 0)
}

func parse(_ s: String) -> UsageSnapshot? {
    return try? parseUsage(Data(s.utf8))
}

let now = date("2026-12-08T20:00:00+00:00")
let utc = TimeZone(identifier: "UTC")!
let berlin = TimeZone(identifier: "Europe/Berlin")!

// --- SHA-256 und Keychain-Namen
check(sha256Hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "sha256 abc")
check(keychainService(forConfigDir: nil) == "Claude Code-credentials", "Standard-Service")
check(keychainService(forConfigDir: "/Users/example/.claude-work") == "Claude Code-credentials-dd1118a7", "Work-Service")
check(keychainService(forConfigDir: "/Users/example/.claude-work/") == "Claude Code-credentials-dd1118a7", "Work-Service mit Schrägstrich am Ende")
check(expandTilde("~/.claude-work") == NSHomeDirectory() + "/.claude-work", "Tilde wird aufgelöst")
check(expandTilde("/tmp/x") == "/tmp/x", "absoluter Pfad bleibt")

// --- Schwellen
check(level(for: 0) == .ok, "0 ok")
check(level(for: 69.9) == .ok, "69.9 ok")
check(level(for: 70) == .warn, "70 warn")
check(level(for: 89.9) == .warn, "89.9 warn")
check(level(for: 90) == .critical, "90 critical")
check(level(for: 100) == .critical, "100 critical")

// --- Restzeit
check(formatRemaining(until: now.addingTimeInterval(108 * 60), now: now) == "1:48 h", "108 min")
check(formatRemaining(until: now.addingTimeInterval(3600), now: now) == "1:00 h", "60 min")
check(formatRemaining(until: now.addingTimeInterval(59 * 60), now: now) == "59 min", "59 min")
check(formatRemaining(until: now.addingTimeInterval(30), now: now) == "<1 min", "30 s")
check(formatRemaining(until: now, now: now) == "jetzt", "genau jetzt")
check(formatRemaining(until: now.addingTimeInterval(-10), now: now) == "jetzt", "Vergangenheit")
check(formatRemainingCompact(until: now.addingTimeInterval(108 * 60), now: now) == "1:48h", "kompakt 108 min")
check(formatRemainingCompact(until: now.addingTimeInterval(59 * 60), now: now) == "59m", "kompakt 59 min")
check(formatRemainingCompact(until: now.addingTimeInterval(30), now: now) == "<1m", "kompakt 30 s")
check(formatRemainingCompact(until: now.addingTimeInterval(-10), now: now) == "jetzt", "kompakt Vergangenheit")

// --- Reset-Zeit
check(formatReset(date("2026-12-08T22:10:00+00:00"), now: now, timeZone: utc) == "22:10", "gleicher Tag UTC")
check(formatReset(date("2026-12-08T22:10:00+00:00"), now: now, timeZone: berlin) == "23:10", "gleicher Tag Berlin")
let later = formatReset(date("2026-12-13T14:00:00+00:00"), now: now, timeZone: utc)
check(later.hasSuffix("14:00"), "anderer Tag endet auf Uhrzeit")
check(later.count > "14:00".count, "anderer Tag enthält Wochentag")

// --- Prozenttext
check(percentText(nil) == "0%", "kein Fenster")
check(percentText(UsageWindow(percent: 62.4, resetsAt: nil)) == "62%", "62.4 -> 62%")

// --- parseUsage
let normal = parse(#"{"five_hour":{"utilization":62.5,"resets_at":"2026-12-08T22:10:00.123456+00:00"},"seven_day":{"utilization":18,"resets_at":"2026-12-13T14:00:00+00:00"}}"#)
check(normal != nil, "Normalfall wird geparst")
check(normal?.fiveHour?.percent == 62.5, "5h Prozent")
check(normal?.fiveHour?.resetsAt == date("2026-12-08T22:10:00+00:00"), "5h Reset mit 6 Nachkommastellen")
check(normal?.sevenDay?.percent == 18, "Ganzzahl-utilization")
check(normal?.sevenDay?.resetsAt == date("2026-12-13T14:00:00+00:00"), "7d Reset")

let noWindow = parse(#"{"five_hour":null,"seven_day":{"utilization":3,"resets_at":null}}"#)
check(noWindow != nil, "five_hour null parst")
check(noWindow?.fiveHour == nil, "five_hour null -> nil")
check(noWindow?.sevenDay?.percent == 3, "seven_day bleibt")
check(noWindow?.sevenDay?.resetsAt == nil, "resets_at null -> nil")

let empty = parse("{}")
check(empty != nil && empty?.fiveHour == nil && empty?.sevenDay == nil, "fehlende Keys")

let clamped = parse(#"{"five_hour":{"utilization":130,"resets_at":null},"seven_day":{"utilization":-5,"resets_at":null}}"#)
check(clamped?.fiveHour?.percent == 100, "130 -> 100")
check(clamped?.sevenDay?.percent == 0, "-5 -> 0")

check(parse("kein json") == nil, "Müll wirft")
check(parse("[1,2]") == nil, "Array statt Objekt wirft")

// --- Zugangsdaten
let cred = parseCredentials(Data(#"{"claudeAiOauth":{"accessToken":"tok","expiresAt":1765230000000}}"#.utf8))
check(cred?.accessToken == "tok", "Token gelesen")
check(cred?.expiresAt == Date(timeIntervalSince1970: 1765230000), "Ablauf in ms")
check(parseCredentials(Data(#"{"foo":1}"#.utf8)) == nil, "ohne claudeAiOauth")
check(parseCredentials(Data(#"{"claudeAiOauth":{"accessToken":""}}"#.utf8)) == nil, "leerer Token")
check(parseCredentials(Data("nope".utf8)) == nil, "kein JSON")

let hexJSON = "7b2261223a317d"
check(decodeKeychainOutput(Data((hexJSON + "\n").utf8)) == Data(#"{"a":1}"#.utf8), "Hex-Ausgabe wird dekodiert")
check(decodeKeychainOutput(Data("{\"a\":1}\n".utf8)) == Data(#"{"a":1}"#.utf8), "JSON-Ausgabe bleibt, ohne Zeilenumbruch")

// --- Accounts
check(parseAccounts(nil).count == 2, "ohne Datei: zwei Standard-Accounts")
check(parseAccounts(nil).first?.name == "Standard", "erster Account ist Standard")
check(parseAccounts(nil).last?.configDir == "~/.claude-work", "zweiter Account ist Work")
check(parseAccounts(Data("{kaputt".utf8)).count == 2, "kaputtes JSON -> Standard")
check(parseAccounts(Data(#"{"accounts":[]}"#.utf8)).count == 2, "leere Liste -> Standard")
let custom = parseAccounts(Data(#"{"accounts":[{"name":"A","configDir":null},{"name":"B","configDir":"~/.x","keychainService":"svc"}]}"#.utf8))
check(custom.count == 2 && custom[0].configDir == nil && custom[1].keychainService == "svc", "eigene Accounts")

// --- Layout
check(parseLayout(nil) == .oneRow, "ohne Datei: eine Zeile")
check(parseLayout(Data(#"{"layout":"two-rows"}"#.utf8)) == .twoRows, "two-rows")
check(parseLayout(Data(#"{"layout":"one-row"}"#.utf8)) == .oneRow, "one-row")
check(parseLayout(Data(#"{"layout":"quatsch"}"#.utf8)) == .oneRow, "unbekannter Wert -> eine Zeile")
check(parseLayout(Data(#"{"accounts":[]}"#.utf8)) == .oneRow, "Key fehlt -> eine Zeile")
check(parseLayout(Data("{kaputt".utf8)) == .oneRow, "kaputtes JSON -> eine Zeile")

// --- Abfrage-Takt und transiente Fehler
check(parsePollInterval(nil) == 300, "Standard 300 s")
check(parsePollInterval(Data(#"{"pollSeconds":600}"#.utf8)) == 600, "600 s")
check(parsePollInterval(Data(#"{"pollSeconds":30}"#.utf8)) == 120, "zu klein -> 120 s")
check(parsePollInterval(Data(#"{"pollSeconds":"abc"}"#.utf8)) == 300, "Text -> 300 s")
check(parsePollInterval(Data("{kaputt".utf8)) == 300, "kaputtes JSON -> 300 s")
check(isTransient(.rateLimited(5)), "429 ist vorübergehend")
check(isTransient(.network("x")), "Netzwerk ist vorübergehend")
check(isTransient(.badResponse(503)), "503 ist vorübergehend")
check(!isTransient(.badResponse(404)), "404 ist nicht vorübergehend")
check(!isTransient(.unauthorized), "401 ist nicht vorübergehend")
check(!isTransient(.tokenExpired), "abgelaufen ist nicht vorübergehend")
check(!isTransient(.noCredentials("x")), "kein Login ist nicht vorübergehend")

// --- Fehlertexte
check(errorText(.unauthorized) == "Claude Code kurz öffnen", "401-Text")
check(errorText(.tokenExpired) == "Claude Code kurz öffnen", "Ablauf-Text")

if failures == 0 {
    print("ALLE TESTS OK (\(checks) Prüfungen)")
    exit(0)
} else {
    print("\(failures) von \(checks) Prüfungen fehlgeschlagen")
    exit(1)
}
