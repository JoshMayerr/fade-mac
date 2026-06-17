import Foundation

private let beginMarker = "# BEGIN FADE BLOCKS"
private let endMarker = "# END FADE BLOCKS"
private let hostsPath = URL(fileURLWithPath: "/etc/hosts")

enum HelperError: LocalizedError {
    case mustRunAsRoot
    case invalidDomain(String)
    case unterminatedExistingBlock

    var errorDescription: String? {
        switch self {
        case .mustRunAsRoot:
            return "fade-hosts-helper must run as root."
        case .invalidDomain(let domain):
            return "Invalid domain: \(domain)"
        case .unterminatedExistingBlock:
            return "Found a Fade hosts block without an end marker."
        }
    }
}

do {
    try run()
} catch {
    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

private func run() throws {
    guard geteuid() == 0 else {
        throw HelperError.mustRunAsRoot
    }

    let domains = try readDomains()
    let block = hostsBlock(for: domains)
    try updateHostsFile(with: block)
    flushDNSCaches()
}

private func readDomains() throws -> [String] {
    let input = String(data: FileHandle.standardInput.readDataToEndOfFile(), encoding: .utf8) ?? ""
    let domains = input
        .split(whereSeparator: \.isNewline)
        .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        .filter { $0.isEmpty == false }

    var seen = Set<String>()
    var validated: [String] = []

    for domain in domains {
        guard isValidDomain(domain) else {
            throw HelperError.invalidDomain(domain)
        }
        if seen.insert(domain).inserted {
            validated.append(domain)
        }
    }

    return validated.sorted()
}

private func isValidDomain(_ domain: String) -> Bool {
    guard domain.count <= 253,
          domain.contains("."),
          domain.hasPrefix(".") == false,
          domain.hasSuffix(".") == false,
          domain.range(of: #"^[a-z0-9.-]+$"#, options: .regularExpression) != nil else {
        return false
    }

    return domain.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
        guard label.isEmpty == false,
              label.count <= 63,
              label.first != "-",
              label.last != "-" else {
            return false
        }
        return true
    }
}

private func hostsBlock(for domains: [String]) -> String {
    guard domains.isEmpty == false else { return "" }
    let lines = domains.flatMap { domain in
        ["0.0.0.0 \(domain)", "::1 \(domain)"]
    }
    return ([beginMarker] + lines + [endMarker]).joined(separator: "\n")
}

private func updateHostsFile(with block: String) throws {
    let existing = (try? String(contentsOf: hostsPath, encoding: .utf8)) ?? ""
    var updated = try removingExistingFadeBlock(from: existing)

    if block.isEmpty == false {
        if updated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updated = block + "\n"
        } else {
            updated = updated.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + block + "\n"
        }
    } else if updated.isEmpty == false {
        updated = updated.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    try updated.write(to: hostsPath, atomically: false, encoding: .utf8)
}

private func removingExistingFadeBlock(from text: String) throws -> String {
    guard let start = text.range(of: beginMarker) else {
        return text
    }
    guard let end = text.range(of: endMarker, range: start.upperBound..<text.endIndex) else {
        throw HelperError.unterminatedExistingBlock
    }

    var removalEnd = end.upperBound
    while removalEnd < text.endIndex,
          text[removalEnd].isNewline || text[removalEnd].isWhitespace {
        removalEnd = text.index(after: removalEnd)
    }

    let prefix = text[..<start.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
    let suffix = text[removalEnd...].trimmingCharacters(in: .whitespacesAndNewlines)

    switch (prefix.isEmpty, suffix.isEmpty) {
    case (true, true):
        return ""
    case (true, false):
        return suffix + "\n"
    case (false, true):
        return prefix + "\n"
    case (false, false):
        return prefix + "\n\n" + suffix + "\n"
    }
}

private func flushDNSCaches() {
    runQuietly("/usr/bin/dscacheutil", arguments: ["-flushcache"])
    runQuietly("/usr/bin/killall", arguments: ["-HUP", "mDNSResponder"])
}

private func runQuietly(_ executable: String, arguments: [String]) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try? process.run()
    process.waitUntilExit()
}
