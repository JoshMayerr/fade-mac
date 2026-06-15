import SwiftUI

struct ContentView: View {
    @ObservedObject var store: ScheduleStore
    @ObservedObject var blocker: HostsBlocker

    @State private var now = Date()
    @State private var selectedScheduleID: UUID?
    @State private var lastReconcileMinute = Calendar.current.component(.minute, from: Date())

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let snapshot = scheduleSnapshot

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                FocusTimerPanel(schedule: snapshot.shortestActiveSchedule, now: now)
                scheduleList
                SystemStatusFooter(
                    store: store,
                    blocker: blocker,
                    activeDomains: snapshot.activeDomains
                )
            }
            .padding(32)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(FadeBrand.background)
        .sheet(isPresented: Binding(
            get: { selectedScheduleID != nil },
            set: { isPresented in
                if isPresented == false {
                    selectedScheduleID = nil
                }
            }
        )) {
            if let binding = selectedScheduleBinding {
                ScheduleEditSheet(schedule: binding) {
                    selectedScheduleID = nil
                }
            }
        }
        .onReceive(timer) { value in
            now = value
            let minute = Calendar.current.component(.minute, from: value)
            if minute != lastReconcileMinute {
                lastReconcileMinute = minute
                Task {
                    _ = await store.refreshFromDiskIfChanged()
                    await blocker.reconcile(with: store.schedules, now: value)
                }
            }
        }
        .onChange(of: store.schedules) { _, schedules in
            Task { await blocker.reconcile(with: schedules) }
        }
    }

    private var scheduleSnapshot: ScheduleSnapshot {
        let activeSchedules = store.schedules
            .filter { $0.shouldBlock(at: now) }

        return ScheduleSnapshot(
            activeDomains: activeSchedules
                .flatMap(\.normalizedDomains)
                .uniqued()
                .sorted(),
            shortestActiveSchedule: activeSchedules.min { lhs, rhs in
                lhs.streakInterval(now: now) < rhs.streakInterval(now: now)
            }
        )
    }
    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                FadeLogoView(height: 48)
                Text(currentTime)
                    .font(FadeBrand.ibmPlexMono(size: 12))
                    .foregroundStyle(FadeBrand.primary.opacity(0.6))
            }

            Spacer()

            Button {
                store.addSchedule()
                selectedScheduleID = store.schedules.last?.id
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .background(FadeBrand.surface, in: Circle())
            .foregroundStyle(FadeBrand.accent)
            .shadow(color: FadeBrand.primary.opacity(0.10), radius: 12, x: 0, y: 6)
            .help("Add Schedule")
        }
    }

    private var scheduleList: some View {
        VStack(spacing: 12) {
            if store.schedules.isEmpty {
                EmptySchedulePanel {
                    store.addSchedule()
                    selectedScheduleID = store.schedules.last?.id
                }
            } else {
                ForEach($store.schedules) { $schedule in
                    ScheduleRow(
                        schedule: $schedule,
                        now: now,
                        editAction: { selectedScheduleID = schedule.id },
                        deleteAction: { store.delete(schedule) }
                    )
                }
            }
        }
    }

    private var selectedScheduleBinding: Binding<BlockSchedule>? {
        guard let selectedScheduleID,
              let index = store.schedules.firstIndex(where: { $0.id == selectedScheduleID }) else {
            return nil
        }
        return $store.schedules[index]
    }

    private var currentTime: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .full
        return formatter.string(from: now)
    }
}

private struct ScheduleSnapshot {
    let activeDomains: [String]
    let shortestActiveSchedule: BlockSchedule?
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

private struct FocusTimerPanel: View {
    let schedule: BlockSchedule?
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(statusLabel)
                .font(FadeBrand.ibmPlexMono(size: 12, weight: .bold))
                .foregroundStyle(FadeBrand.primary.opacity(0.58))

            Text(timerText)
                .font(FadeBrand.joshThick(size: 74))
                .foregroundStyle(FadeBrand.primary.opacity(0.92))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Text(detailText)
                .font(FadeBrand.ibmPlexMono(size: 13))
                .foregroundStyle(FadeBrand.primary.opacity(0.58))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(
            LinearGradient(
                colors: [
                    FadeBrand.surface.opacity(0.96),
                    FadeBrand.surface.opacity(0.74),
                    Color(red: 0.90, green: 0.93, blue: 0.98).opacity(0.72)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(FadeBrand.primary.opacity(0.14))
        }
        .shadow(color: FadeBrand.primary.opacity(0.08), radius: 18, x: 0, y: 10)
    }

    private var statusLabel: String {
        schedule == nil ? "no active block" : "current block"
    }

    private var timerText: String {
        guard let schedule else {
            return "00:00:00"
        }
        return FadeFormatters.timer(schedule.streakInterval(now: now))
    }

    private var detailText: String {
        guard let schedule else {
            return "your next schedule will start automatically"
        }
        return "\(schedule.name) has been running the shortest"
    }
}

private struct SystemStatusFooter: View {
    @ObservedObject var store: ScheduleStore
    @ObservedObject var blocker: HostsBlocker
    let activeDomains: [String]

    var body: some View {
        HStack(spacing: 10) {
            StateGlyph(kind: overallKind, size: 26)

            Text(primaryText.lowercased())
                .font(FadeBrand.ibmPlexMono(size: 11, weight: .bold))
                .foregroundStyle(FadeBrand.primary.opacity(0.52))

            Text(secondaryText)
                .font(FadeBrand.ibmPlexMono(size: 11))
                .foregroundStyle(FadeBrand.primary.opacity(0.44))
                .lineLimit(1)

            Spacer()

            if isWorking {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 4)
    }

    private var isWorking: Bool {
        store.syncStatus.isWorking || {
            if case .applying = blocker.status { return true }
            return false
        }()
    }

    private var primaryText: String {
        if case .failed = blocker.status {
            return "Blocking failed"
        }
        if case .failed = store.syncStatus {
            return "iCloud sync failed"
        }
        if isWorking {
            return "Updating"
        }
        if activeDomains.isEmpty {
            return "Nothing blocked right now"
        }
        return "Blocking \(activeDomains.count) domains"
    }

    private var secondaryText: String {
        if case .failed(let message) = blocker.status {
            return message
        }
        if case .failed(let message) = store.syncStatus {
            return message
        }
        if isWorking {
            return "\(store.syncStatus.label) - \(blocker.status.label)"
        }
        if activeDomains.isEmpty {
            return "\(store.storageDescription) synced"
        }
        return activeDomains.prefix(6).joined(separator: ", ")
    }

    private var overallKind: StateGlyph.Kind {
        if case .failed = blocker.status { return .error }
        if case .failed = store.syncStatus { return .error }
        if isWorking { return .loading }
        return activeDomains.isEmpty ? .success : .active
    }
}

private struct StateGlyph: View {
    enum Kind {
        case loading
        case success
        case active
        case error
    }

    let kind: Kind
    var size: CGFloat = 48

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.16))
                .frame(width: size, height: size)

            if kind == .loading {
                ProgressView()
                    .controlSize(.small)
                    .tint(color)
            } else {
                Image(systemName: iconName)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(color)
            }
        }
    }

    private var iconName: String {
        switch kind {
        case .loading:
            return "arrow.triangle.2.circlepath"
        case .success:
            return "checkmark"
        case .active:
            return "lock.fill"
        case .error:
            return "exclamationmark"
        }
    }

    private var color: Color {
        switch kind {
        case .loading:
            return FadeBrand.accent
        case .success:
            return FadeBrand.success
        case .active:
            return FadeBrand.accent
        case .error:
            return .red
        }
    }
}

private struct ScheduleRow: View {
    @Binding var schedule: BlockSchedule
    let now: Date
    let editAction: () -> Void
    let deleteAction: () -> Void

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text(schedule.name)
                    .font(FadeBrand.ibmPlexMono(size: 14, weight: .bold))
                    .foregroundStyle(FadeBrand.primary)

                Text(rowSubtitle)
                    .font(FadeBrand.ibmPlexMono(size: 12))
                    .foregroundStyle(FadeBrand.primary.opacity(0.55))
                    .lineLimit(1)
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { schedule.isEnabled },
                set: { schedule.setEnabled($0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)

            Button(action: editAction) {
                Image(systemName: "pencil")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .background(FadeBrand.primary.opacity(0.08), in: Circle())
            .foregroundStyle(FadeBrand.accent)
            .help("Edit Schedule")
        }
        .padding(18)
        .background(schedule.shouldBlock(at: now) ? FadeBrand.accent.opacity(0.06) : FadeBrand.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            if schedule.shouldBlock(at: now) {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(FadeBrand.accent.opacity(0.42))
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(FadeBrand.primary.opacity(0.14))
            }
        }
        .shadow(color: FadeBrand.primary.opacity(0.06), radius: 14, x: 0, y: 8)
        .contextMenu {
            Button("Edit", action: editAction)
            Button("Delete", role: .destructive, action: deleteAction)
        }
        .onTapGesture(perform: editAction)
    }

    private var rowSubtitle: String {
        if schedule.isEnabled == false {
            return "paused"
        }
        return "enabled"
    }
}

private struct EmptySchedulePanel: View {
    let addAction: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            StateGlyph(kind: .success)
            Text("no schedules")
                .font(FadeBrand.ibmPlexMono(size: 16, weight: .bold))
                .foregroundStyle(FadeBrand.primary)
            Button("Add Schedule", action: addAction)
                .buttonStyle(.borderedProminent)
                .font(FadeBrand.ibmPlexMono(size: 13, weight: .bold))
                .tint(FadeBrand.accent)
        }
        .frame(maxWidth: .infinity)
        .padding(36)
        .background(FadeBrand.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(FadeBrand.primary.opacity(0.14))
        }
    }
}

private struct ScheduleEditSheet: View {
    @Binding var schedule: BlockSchedule
    let doneAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("edit schedule")
                        .font(FadeBrand.ibmPlexMono(size: 18, weight: .bold))
                        .foregroundStyle(FadeBrand.primary)
                    Text(summaryText)
                        .font(FadeBrand.ibmPlexMono(size: 11))
                        .foregroundStyle(FadeBrand.primary.opacity(0.52))
                }

                Spacer()

                Button("Done", action: doneAction)
                    .keyboardShortcut(.defaultAction)
                    .tint(FadeBrand.accent)
            }

            HStack(spacing: 12) {
                TextField("Name", text: $schedule.name)
                    .textFieldStyle(.roundedBorder)

                Toggle("Enabled", isOn: Binding(
                    get: { schedule.isEnabled },
                    set: { schedule.setEnabled($0) }
                ))
                .font(FadeBrand.ibmPlexMono(size: 12, weight: .bold))
                .toggleStyle(.switch)
            }

            HStack(spacing: 18) {
                TimeStepper(title: "Start", time: $schedule.start)
                TimeStepper(title: "End", time: $schedule.end)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("days")
                    .font(FadeBrand.ibmPlexMono(size: 12, weight: .bold))
                    .foregroundStyle(FadeBrand.primary.opacity(0.72))
                HStack(spacing: 8) {
                    ForEach(Weekday.allCases) { day in
                        Toggle(day.shortLabel, isOn: Binding(
                            get: { schedule.weekdays.contains(day) },
                            set: { isOn in
                                if isOn {
                                    schedule.weekdays.insert(day)
                                } else {
                                    schedule.weekdays.remove(day)
                                }
                            }
                        ))
                        .toggleStyle(.button)
                        .font(FadeBrand.ibmPlexMono(size: 11, weight: .bold))
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("domains")
                    .font(FadeBrand.ibmPlexMono(size: 12, weight: .bold))
                    .foregroundStyle(FadeBrand.primary.opacity(0.72))
                TextEditor(text: $schedule.domainsText)
                    .font(FadeBrand.ibmPlexMono(size: 13))
                    .frame(height: 110)
                    .scrollContentBackground(.hidden)
                    .background(FadeBrand.surface, in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(FadeBrand.primary.opacity(0.16))
                    }
            }
        }
        .padding(24)
        .frame(width: 540, height: 400)
        .background(FadeBrand.background)
    }

    private var summaryText: String {
        let state = schedule.isEnabled ? "enabled" : "paused"
        let domains = enteredDomainsCount == 1 ? "1 domain" : "\(enteredDomainsCount) domains"
        return "\(state) · \(schedule.start.label) - \(schedule.end.label) · \(domains)"
    }

    private var enteredDomainsCount: Int {
        schedule.domainsText
            .components(separatedBy: CharacterSet(charactersIn: ",\n\t "))
            .filter { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
            .count
    }
}

private struct TimeStepper: View {
    let title: String
    @Binding var time: TimeOfDay

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(FadeBrand.ibmPlexMono(size: 12, weight: .bold))
                .foregroundStyle(FadeBrand.primary.opacity(0.72))
            HStack(spacing: 8) {
                Stepper(value: $time.hour, in: 0...23) {
                    Text("\(time.hour.formatted(.number.precision(.integerLength(2))))")
                        .font(FadeBrand.ibmPlexMono(size: 13))
                        .monospacedDigit()
                        .frame(width: 28, alignment: .trailing)
                }
                Text(":")
                Stepper(value: $time.minute, in: 0...59, step: 5) {
                    Text("\(time.minute.formatted(.number.precision(.integerLength(2))))")
                        .font(FadeBrand.ibmPlexMono(size: 13))
                        .monospacedDigit()
                        .frame(width: 28, alignment: .trailing)
                }
                Text(time.label)
                    .font(FadeBrand.ibmPlexMono(size: 12))
                    .foregroundStyle(FadeBrand.primary.opacity(0.56))
                    .frame(width: 74, alignment: .leading)
            }
        }
    }
}
