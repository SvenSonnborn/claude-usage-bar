import Foundation

// MARK: - Hilfsfunktionen

private func runProcess(_ path: String, _ args: [String]) -> (status: Int32, out: Data) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do {
        try p.run()
    } catch {
        return (-1, Data())
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, data)
}

// MARK: - Accounts

func configURL() -> URL {
    return URL(fileURLWithPath: NSHomeDirectory() + "/.config/claude-usage-bar/config.json")
}

/// Liest die Config. Beim ersten Start wird sie mit den Standard-Accounts angelegt.
func loadAccounts() -> [AccountConfig] {
    let url = configURL()
    if let data = try? Data(contentsOf: url) {
        return parseAccounts(data)
    }
    let json = """
    {
      "layout": "one-row",
      "pollSeconds": 300,
      "accounts": [
        { "name": "Standard", "configDir": null },
        { "name": "Work", "configDir": "~/.claude-work" }
      ]
    }
    """
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                             withIntermediateDirectories: true)
    try? json.write(to: url, atomically: true, encoding: .utf8)
    return parseAccounts(nil)
}

func loadLayout() -> BarLayout {
    return parseLayout(try? Data(contentsOf: configURL()))
}

func loadPollInterval() -> TimeInterval {
    return parsePollInterval(try? Data(contentsOf: configURL()))
}

// MARK: - Zugangsdaten (nur lesen, nie schreiben)

func credentialsService(for account: AccountConfig) -> String {
    return account.keychainService ?? keychainService(forConfigDir: account.configDir)
}

func readCredentials(for account: AccountConfig) throws -> Credentials {
    let service = credentialsService(for: account)
    let r = runProcess("/usr/bin/security", ["find-generic-password", "-s", service, "-w"])
    if r.status == 0, let creds = parseCredentials(decodeKeychainOutput(r.out)) {
        return creds
    }
    let dir = account.configDir.map(expandTilde) ?? (NSHomeDirectory() + "/.claude")
    let fileURL = URL(fileURLWithPath: dir + "/.credentials.json")
    if let data = try? Data(contentsOf: fileURL), let creds = parseCredentials(data) {
        return creds
    }
    throw FetchError.noCredentials(service)
}

/// Nur die Namen der Claude-Einträge im Schlüsselbund (keine Inhalte), für die Fehlersuche.
func listClaudeKeychainServices() -> [String] {
    let r = runProcess("/usr/bin/security", ["dump-keychain"])
    guard let text = String(data: r.out, encoding: .utf8) else { return [] }
    let marker = "\"svce\"<blob>=\""
    var names = Set<String>()
    for line in text.components(separatedBy: "\n") {
        guard let range = line.range(of: marker) else { continue }
        var rest = String(line[range.upperBound...])
        if let q = rest.lastIndex(of: "\"") {
            rest = String(rest[..<q])
        }
        if rest.hasPrefix("Claude Code-credentials") {
            names.insert(rest)
        }
    }
    return names.sorted()
}

// MARK: - Abruf

func fetchUsage(for account: AccountConfig,
                now: Date = Date(),
                completion: @escaping (Result<UsageSnapshot, FetchError>) -> Void) {
    let creds: Credentials
    do {
        creds = try readCredentials(for: account)
    } catch let e as FetchError {
        completion(.failure(e))
        return
    } catch {
        completion(.failure(.network("\(error)")))
        return
    }
    if let expires = creds.expiresAt, expires <= now {
        completion(.failure(.tokenExpired))
        return
    }

    var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
    req.httpMethod = "GET"
    req.timeoutInterval = 15
    req.setValue("Bearer \(creds.accessToken)", forHTTPHeaderField: "Authorization")
    req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
    req.setValue("claude-usage-bar/1.0", forHTTPHeaderField: "User-Agent")
    req.setValue("application/json", forHTTPHeaderField: "Accept")

    URLSession.shared.dataTask(with: req) { data, response, error in
        if let error = error {
            completion(.failure(.network(error.localizedDescription)))
            return
        }
        guard let http = response as? HTTPURLResponse else {
            completion(.failure(.badResponse(0)))
            return
        }
        switch http.statusCode {
        case 200:
            do {
                completion(.success(try parseUsage(data ?? Data())))
            } catch {
                completion(.failure(.parse))
            }
        case 401, 403:
            completion(.failure(.unauthorized))
        case 429:
            // Manche Antworten haben Retry-After 0 oder keinen Wert: mindestens 5 Minuten Pause.
            let retry = max(Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 0, 300)
            completion(.failure(.rateLimited(retry)))
        default:
            completion(.failure(.badResponse(http.statusCode)))
        }
    }.resume()
}
