import Foundation

struct BlockSchedule: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var name: String
    var isEnabled: Bool
    var domainsText: String
    var weekdays: Set<Weekday>
    var start: TimeOfDay
    var end: TimeOfDay
    var createdAt: Date
    var streakStartedAt: Date
    var lastInterruptedAt: Date?

    init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        domainsText: String,
        weekdays: Set<Weekday> = Set(Weekday.allCases),
        start: TimeOfDay,
        end: TimeOfDay,
        createdAt: Date = Date(),
        streakStartedAt: Date = Date(),
        lastInterruptedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.domainsText = domainsText
        self.weekdays = weekdays
        self.start = start
        self.end = end
        self.createdAt = createdAt
        self.streakStartedAt = streakStartedAt
        self.lastInterruptedAt = lastInterruptedAt
    }

    var normalizedDomains: [String] {
        domainsText
            .components(separatedBy: CharacterSet(charactersIn: ",\n\t "))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .compactMap(Self.normalizedDomain)
            .flatMap(Self.expandedDomains)
            .uniqued()
    }

    var scheduleDescription: String {
        "\(start.label)-\(end.label)"
    }

    func shouldBlock(at date: Date, calendar: Calendar = .current) -> Bool {
        guard isEnabled, normalizedDomains.isEmpty == false else { return false }

        let weekday = Weekday(date: date, calendar: calendar)
        let minute = TimeOfDay(date: date, calendar: calendar).minutesAfterMidnight
        let startMinute = start.minutesAfterMidnight
        let endMinute = end.minutesAfterMidnight

        if startMinute == endMinute {
            return weekdays.contains(weekday)
        }

        if startMinute < endMinute {
            return weekdays.contains(weekday) && minute >= startMinute && minute < endMinute
        }

        if minute >= startMinute {
            return weekdays.contains(weekday)
        }

        let previous = weekday.previous
        return weekdays.contains(previous) && minute < endMinute
    }

    func streakInterval(now: Date = Date()) -> TimeInterval {
        now.timeIntervalSince(streakStartedAt)
    }

    mutating func setEnabled(_ enabled: Bool, now: Date = Date()) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled
        if enabled {
            streakStartedAt = now
        } else {
            lastInterruptedAt = now
        }
    }

    private static func normalizedDomain(_ raw: String) -> String? {
        guard raw.isEmpty == false else { return nil }
        var value = raw
        if let url = URL(string: raw), let host = url.host {
            value = host
        }
        value = value
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
        if let slash = value.firstIndex(of: "/") {
            value = String(value[..<slash])
        }
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        guard value.contains("."), value.range(of: #"^[a-z0-9.-]+$"#, options: .regularExpression) != nil else {
            return nil
        }
        return value
    }

    private static func expandedDomains(for domain: String) -> [String] {
        let base = domain.hasPrefix("www.") ? [domain] : [domain, "www.\(domain)"]
        let knownAliases: [String: [String]] = [
            "instagram.com": [
                "i.instagram.com",
                "graph.instagram.com",
                "gateway.instagram.com",
                "static.cdninstagram.com",
                "scontent.cdninstagram.com",
                "scontent-iad3-1.cdninstagram.com",
                "scontent-bos5-1.cdninstagram.com",
                "cdninstagram.com",
                "facebook.com",
                "www.facebook.com",
                "static.xx.fbcdn.net",
                "scontent.xx.fbcdn.net"
            ],
            "x.com": [
                "twitter.com",
                "www.twitter.com",
                "api.x.com",
                "api.twitter.com",
                "mobile.twitter.com",
                "tweetdeck.twitter.com",
                "t.co",
                "abs.twimg.com",
                "pbs.twimg.com",
                "video.twimg.com",
                "ton.twimg.com",
                "twimg.com"
            ],
            "youtube.com": [
                "m.youtube.com",
                "music.youtube.com",
                "studio.youtube.com",
                "youtu.be",
                "youtubei.googleapis.com",
                "youtube.googleapis.com",
                "youtube-nocookie.com",
                "www.youtube-nocookie.com",
                "googlevideo.com",
                "ytimg.com",
                "i.ytimg.com",
                "s.ytimg.com",
                "www.gstatic.com"
            ],
            "linkedin.com": [
                "www.linkedin.com",
                "api.linkedin.com",
                "platform.linkedin.com",
                "static.licdn.com",
                "media.licdn.com",
                "dms.licdn.com",
                "licdn.com"
            ]
        ]

        let aliases = knownAliases[domain] ?? knownAliases[domain.replacingOccurrences(of: "www.", with: "")] ?? []
        return base + aliases
    }
}

struct TimeOfDay: Codable, Equatable, Hashable, Comparable {
    var hour: Int
    var minute: Int

    var minutesAfterMidnight: Int {
        (hour * 60) + minute
    }

    var label: String {
        var dateComponents = DateComponents()
        dateComponents.hour = hour
        dateComponents.minute = minute
        let date = Calendar.current.date(from: dateComponents) ?? Date()
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }

    init(hour: Int, minute: Int) {
        self.hour = min(23, max(0, hour))
        self.minute = min(59, max(0, minute))
    }

    init(date: Date, calendar: Calendar = .current) {
        self.hour = calendar.component(.hour, from: date)
        self.minute = calendar.component(.minute, from: date)
    }

    static func < (lhs: TimeOfDay, rhs: TimeOfDay) -> Bool {
        lhs.minutesAfterMidnight < rhs.minutesAfterMidnight
    }
}

enum Weekday: Int, CaseIterable, Codable, Identifiable, Hashable {
    case sunday = 1
    case monday
    case tuesday
    case wednesday
    case thursday
    case friday
    case saturday

    var id: Int { rawValue }

    var shortLabel: String {
        switch self {
        case .sunday: return "Sun"
        case .monday: return "Mon"
        case .tuesday: return "Tue"
        case .wednesday: return "Wed"
        case .thursday: return "Thu"
        case .friday: return "Fri"
        case .saturday: return "Sat"
        }
    }

    var previous: Weekday {
        Weekday(rawValue: rawValue == 1 ? 7 : rawValue - 1) ?? .sunday
    }

    init(date: Date, calendar: Calendar = .current) {
        self = Weekday(rawValue: calendar.component(.weekday, from: date)) ?? .sunday
    }
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
