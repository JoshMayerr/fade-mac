import Foundation

@MainActor
final class ScheduleStore: ObservableObject {
    @Published var schedules: [BlockSchedule] = [] {
        didSet {
            guard isLoading == false else { return }
            save()
        }
    }

    @Published private(set) var persistenceError: String?
    @Published private(set) var storageDescription = "Local"
    @Published private(set) var syncStatus: ScheduleSyncStatus = .idle

    private var isLoading = false
    private var lastLoadedModificationDate: Date?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init() {
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    func load() async {
        syncStatus = .loading
        isLoading = true
        defer { isLoading = false }

        do {
            let url = try resolveStorageURL()
            guard FileManager.default.fileExists(atPath: url.path) else {
                schedules = Self.sampleSchedules()
                save()
                return
            }
            try loadSchedules(from: url)
        } catch {
            persistenceError = error.localizedDescription
            syncStatus = .failed(error.localizedDescription)
            schedules = Self.sampleSchedules()
        }
    }

    func refreshFromDiskIfChanged() async -> Bool {
        do {
            syncStatus = .checking
            let url = try resolveStorageURL()
            guard FileManager.default.fileExists(atPath: url.path) else {
                syncStatus = .synced(Date())
                return false
            }
            let modificationDate = try modificationDate(for: url)
            guard let lastLoadedModificationDate, modificationDate > lastLoadedModificationDate else {
                syncStatus = .synced(Date())
                return false
            }

            isLoading = true
            defer { isLoading = false }
            try loadSchedules(from: url)
            return true
        } catch {
            persistenceError = error.localizedDescription
            syncStatus = .failed(error.localizedDescription)
            return false
        }
    }

    func addSchedule() {
        let now = Date()
        schedules.append(
            BlockSchedule(
                name: "Focus block",
                domainsText: "instagram.com\nx.com",
                weekdays: Set(Weekday.allCases.filter { $0 != .saturday && $0 != .sunday }),
                start: TimeOfDay(hour: 9, minute: 0),
                end: TimeOfDay(hour: 17, minute: 0),
                createdAt: now,
                streakStartedAt: now
            )
        )
    }

    func delete(_ schedule: BlockSchedule) {
        schedules.removeAll { $0.id == schedule.id }
    }

    func update(_ schedule: BlockSchedule) {
        guard let index = schedules.firstIndex(where: { $0.id == schedule.id }) else { return }
        schedules[index] = schedule
    }

    func setEnabled(_ schedule: BlockSchedule, enabled: Bool) {
        guard let index = schedules.firstIndex(where: { $0.id == schedule.id }) else { return }
        schedules[index].setEnabled(enabled)
    }

    func activeDomains(now: Date = Date()) -> [String] {
        schedules
            .filter { $0.shouldBlock(at: now) }
            .flatMap(\.normalizedDomains)
            .uniqued()
            .sorted()
    }

    private func save() {
        do {
            syncStatus = .saving
            let url = try resolveStorageURL()
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try encoder.encode(schedules)
            try data.write(to: url, options: .atomic)
            lastLoadedModificationDate = try modificationDate(for: url)
            persistenceError = nil
            syncStatus = .synced(Date())
        } catch {
            persistenceError = error.localizedDescription
            syncStatus = .failed(error.localizedDescription)
        }
    }

    private func loadSchedules(from url: URL) throws {
        let data = try Data(contentsOf: url)
        schedules = try decoder.decode([BlockSchedule].self, from: data)
        lastLoadedModificationDate = try modificationDate(for: url)
        persistenceError = nil
        syncStatus = .synced(Date())
    }

    private func resolveStorageURL() throws -> URL {
        let localURL = try localStorageURL()

        if let iCloudURL = iCloudDriveStorageURL() {
            try FileManager.default.createDirectory(at: iCloudURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: iCloudURL.path) == false,
               FileManager.default.fileExists(atPath: localURL.path) {
                try FileManager.default.copyItem(at: localURL, to: iCloudURL)
            }
            storageDescription = "iCloud Drive"
            return iCloudURL
        }

        storageDescription = "Local"
        return localURL
    }

    private func localStorageURL() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return base.appendingPathComponent("Fade", isDirectory: true).appendingPathComponent("schedules.json")
    }

    private func iCloudDriveStorageURL() -> URL? {
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Mobile Documents", isDirectory: true)
            .appendingPathComponent("com~apple~CloudDocs", isDirectory: true)

        guard FileManager.default.fileExists(atPath: root.path) else { return nil }
        return root.appendingPathComponent("Fade", isDirectory: true).appendingPathComponent("schedules.json")
    }

    private func modificationDate(for url: URL) throws -> Date {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return attributes[.modificationDate] as? Date ?? .distantPast
    }

    private static func sampleSchedules() -> [BlockSchedule] {
        let now = Date()
        return [
            BlockSchedule(
                name: "Instagram",
                domainsText: "instagram.com",
                weekdays: Set(Weekday.allCases),
                start: TimeOfDay(hour: 7, minute: 0),
                end: TimeOfDay(hour: 22, minute: 0),
                createdAt: now,
                streakStartedAt: now
            ),
            BlockSchedule(
                name: "Social and video",
                domainsText: "x.com\nyoutube.com\nlinkedin.com",
                weekdays: Set(Weekday.allCases),
                start: TimeOfDay(hour: 7, minute: 0),
                end: TimeOfDay(hour: 19, minute: 0),
                createdAt: now,
                streakStartedAt: now
            )
        ]
    }
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

enum ScheduleSyncStatus: Equatable {
    case idle
    case loading
    case checking
    case saving
    case synced(Date)
    case failed(String)

    var label: String {
        switch self {
        case .idle:
            return "Ready"
        case .loading:
            return "Loading schedules"
        case .checking:
            return "Checking iCloud"
        case .saving:
            return "Saving schedules"
        case .synced:
            return "Schedules synced"
        case .failed:
            return "Schedule sync failed"
        }
    }

    var isWorking: Bool {
        switch self {
        case .loading, .checking, .saving:
            return true
        default:
            return false
        }
    }
}
