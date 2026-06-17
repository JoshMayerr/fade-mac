import Foundation

@MainActor
final class HostsBlocker: ObservableObject {
    @Published private(set) var status: BlockerStatus = .idle
    @Published private(set) var lastAppliedDomains: [String] = []

    private let beginMarker = "# BEGIN FADE BLOCKS"
    private let endMarker = "# END FADE BLOCKS"
    private nonisolated static let helperPath = "/usr/local/bin/fade-hosts-helper"

    func reconcile(with schedules: [BlockSchedule], now: Date = Date()) async {
        let scheduledDomains = schedules
            .filter { $0.shouldBlock(at: now) }
            .flatMap(\.normalizedDomains)
            .uniqued()
            .sorted()

        let domains = scheduledDomains.isEmpty ? [] : (scheduledDomains + Self.encryptedDNSHosts).uniqued().sorted()
        await apply(domains: domains)
    }

    func clear() async {
        await apply(domains: [])
    }

    private func apply(domains: [String]) async {
        if domains == lastAppliedDomains {
            if case .idle = status {
                status = domains.isEmpty ? .cleared(Date()) : .applied(Date(), domains.count)
            }
            return
        }

        status = .applying(domains.count)

        do {
            try await Self.applyWithPasswordlessHelper(domains: domains)
            lastAppliedDomains = domains
            status = domains.isEmpty ? .cleared(Date()) : .applied(Date(), domains.count)
        } catch {
            do {
                let block = hostsBlock(for: domains)
                let script = Self.appleScript(
                    block: block,
                    beginMarker: beginMarker,
                    endMarker: endMarker
                )
                try await Self.runAppleScriptWithTimeout(script)
                lastAppliedDomains = domains
                status = domains.isEmpty ? .cleared(Date()) : .applied(Date(), domains.count)
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    private func hostsBlock(for domains: [String]) -> String {
        guard domains.isEmpty == false else { return "" }
        let lines = domains.flatMap { domain in
            ["0.0.0.0 \(domain)", "::1 \(domain)"]
        }
        return ([beginMarker] + lines + [endMarker]).joined(separator: "\n")
    }

    private nonisolated static let encryptedDNSHosts = [
        "mozilla.cloudflare-dns.com",
        "cloudflare-dns.com",
        "one.one.one.one",
        "dns.google",
        "dns.quad9.net",
        "dns10.quad9.net",
        "doh.opendns.com",
        "doh.cleanbrowsing.org",
        "freedns.controld.com"
    ]

    private nonisolated static func applyWithPasswordlessHelper(domains: [String]) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try runPasswordlessHelper(domains: domains)
            }
            group.addTask {
                try await Task.sleep(for: .seconds(15))
                throw HostsBlockerError.scriptFailed("Passwordless hosts helper timed out.")
            }

            do {
                try await group.next()
                group.cancelAll()
            } catch {
                group.cancelAll()
                throw error
            }
        }
    }

    private nonisolated static func runPasswordlessHelper(domains: [String]) throws {
        let process = Process()
        let stdin = Pipe()
        let stderr = Pipe()

        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = ["-n", helperPath]
        process.standardInput = stdin
        process.standardError = stderr

        try process.run()

        let input = domains.joined(separator: "\n") + "\n"
        stdin.fileHandleForWriting.write(Data(input.utf8))
        stdin.fileHandleForWriting.closeFile()

        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let data = stderr.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw HostsBlockerError.scriptFailed(message ?? "Passwordless hosts helper is not installed.")
        }
    }

    private nonisolated static func appleScript(block: String, beginMarker: String, endMarker: String) -> String {
        """
        set fadeBlock to \(appleScriptString(block))
        do shell script "FADE_BLOCK=" & quoted form of fadeBlock & " python3 - <<'PY'\\nimport os\\nfrom pathlib import Path\\npath = Path('/etc/hosts')\\ntext = path.read_text() if path.exists() else ''\\nbegin = '\(beginMarker)'\\nend = '\(endMarker)'\\nstart = text.find(begin)\\nif start != -1:\\n    finish = text.find(end, start)\\n    if finish != -1:\\n        finish = finish + len(end)\\n        while finish < len(text) and text[finish] in '\\\\r\\\\n':\\n            finish += 1\\n        text = text[:start].rstrip() + '\\\\n' + text[finish:].lstrip()\\nblock = os.environ.get('FADE_BLOCK', '').strip()\\nif block:\\n    if text.strip():\\n        text = text.rstrip() + '\\\\n\\\\n' + block + '\\\\n'\\n    else:\\n        text = block + '\\\\n'\\npath.write_text(text)\\nPY\\ndscacheutil -flushcache >/dev/null 2>&1 || true\\nkillall -HUP mDNSResponder >/dev/null 2>&1 || true" with administrator privileges
        """
    }

    private nonisolated static func runAppleScriptWithTimeout(_ source: String) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try runAppleScript(source)
            }
            group.addTask {
                try await Task.sleep(for: .seconds(45))
                throw HostsBlockerError.scriptFailed("Administrator authorization timed out.")
            }

            do {
                try await group.next()
                group.cancelAll()
            } catch {
                group.cancelAll()
                throw error
            }
        }
    }

    private nonisolated static func runAppleScript(_ source: String) throws {
        let process = Process()
        let stderr = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let data = stderr.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw HostsBlockerError.scriptFailed(message ?? "Administrator authorization was cancelled or failed.")
        }
    }

    private nonisolated static func appleScriptString(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

enum BlockerStatus: Equatable {
    case idle
    case applying(Int)
    case applied(Date, Int)
    case cleared(Date)
    case failed(String)

    var label: String {
        switch self {
        case .idle:
            return "Idle"
        case .applying(let count):
            return count == 0 ? "Clearing blocks..." : "Applying \(count) blocked domains..."
        case .applied(_, let count):
            return "Blocking \(count) domains"
        case .cleared:
            return "No active blocks"
        case .failed:
            return "Needs attention"
        }
    }
}

enum HostsBlockerError: LocalizedError {
    case scriptFailed(String)

    var errorDescription: String? {
        switch self {
        case .scriptFailed(let message):
            return message
        }
    }
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
