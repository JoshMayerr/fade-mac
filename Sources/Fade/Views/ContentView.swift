import SwiftUI

struct ContentView: View {
    @ObservedObject var store: ScheduleStore
    @ObservedObject var blocker: HostsBlocker

    @State private var now = Date()
    @State private var selectedScheduleID: UUID?

    private let timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                SystemStatePanel(store: store, blocker: blocker, now: now)
                scheduleList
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
            Task {
                _ = await store.refreshFromDiskIfChanged()
                await blocker.reconcile(with: store.schedules, now: value)
            }
        }
        .onChange(of: store.schedules) { _, schedules in
            Task { await blocker.reconcile(with: schedules) }
        }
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

private struct SystemStatePanel: View {
    @ObservedObject var store: ScheduleStore
    @ObservedObject var blocker: HostsBlocker
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                StateGlyph(kind: overallKind)

                VStack(alignment: .leading, spacing: 4) {
                    Text(primaryText.lowercased())
                        .font(FadeBrand.ibmPlexMono(size: 17, weight: .bold))
                        .foregroundStyle(FadeBrand.primary)
                    Text(secondaryText)
                        .font(FadeBrand.ibmPlexMono(size: 12))
                        .foregroundStyle(FadeBrand.primary.opacity(0.62))
                        .lineLimit(2)
                }

                Spacer()

                if isWorking {
                    ProgressView()
                        .controlSize(.small)
                }

                Button {
                    Task {
                        _ = await store.refreshFromDiskIfChanged()
                        await blocker.reconcile(with: store.schedules)
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .background(FadeBrand.primary.opacity(0.08), in: Circle())
                .foregroundStyle(FadeBrand.accent)
                .help("Refresh and Apply")
            }
        }
        .padding(18)
        .background(FadeBrand.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(FadeBrand.primary.opacity(0.16))
        }
        .shadow(color: FadeBrand.primary.opacity(0.08), radius: 18, x: 0, y: 10)
    }

    private var activeDomains: [String] {
        store.activeDomains(now: now)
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
            return "\(store.storageDescription) is synced. The next schedule will apply automatically."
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

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.16))
                .frame(width: 48, height: 48)

            if kind == .loading {
                ProgressView()
                    .controlSize(.small)
                    .tint(color)
            } else {
                Image(systemName: iconName)
                    .font(.system(size: 20, weight: .semibold))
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
                HStack(spacing: 8) {
                    Text(schedule.name)
                        .font(FadeBrand.ibmPlexMono(size: 13, weight: .bold))
                        .foregroundStyle(FadeBrand.primary)
                    if schedule.shouldBlock(at: now) {
                        Text("ON")
                            .font(FadeBrand.ibmPlexMono(size: 10, weight: .bold))
                            .foregroundStyle(FadeBrand.accent)
                    }
                }

                Text("\(schedule.start.label) - \(schedule.end.label)")
                    .font(FadeBrand.joshThick(size: 34))
                    .foregroundStyle(FadeBrand.primary.opacity(0.9))
                    .monospacedDigit()

                Text(schedule.domainsText.components(separatedBy: .newlines).filter { $0.isEmpty == false }.joined(separator: ", "))
                    .font(FadeBrand.ibmPlexMono(size: 12))
                    .foregroundStyle(FadeBrand.primary.opacity(0.55))
                    .lineLimit(1)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 12) {
                Toggle("", isOn: Binding(
                    get: { schedule.isEnabled },
                    set: { schedule.setEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)

                Text(FadeFormatters.duration(schedule.streakInterval(now: now)))
                    .font(FadeBrand.ibmPlexMono(size: 11, weight: .bold))
                    .foregroundStyle(FadeBrand.primary.opacity(0.55))
            }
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
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("edit schedule")
                    .font(FadeBrand.ibmPlexMono(size: 18, weight: .bold))
                    .foregroundStyle(FadeBrand.primary)
                Spacer()
                Button("Done", action: doneAction)
                    .keyboardShortcut(.defaultAction)
                    .tint(FadeBrand.accent)
            }

            TextField("Name", text: $schedule.name)
                .textFieldStyle(.roundedBorder)

            VStack(alignment: .leading, spacing: 8) {
                Text("Domains")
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

            HStack(spacing: 20) {
                TimeStepper(title: "Start", time: $schedule.start)
                TimeStepper(title: "End", time: $schedule.end)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Days")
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
                    }
                }
            }

            Spacer()
        }
        .padding(24)
        .frame(width: 560, height: 460)
        .background(FadeBrand.background)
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
