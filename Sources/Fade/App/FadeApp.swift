import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let icon = FadeBrand.appIcon {
            NSApp.applicationIconImage = icon
        }
    }
}

@main
struct FadeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = ScheduleStore()
    private let blocker = HostsBlocker()

    init() {
        FadeBrand.registerFonts()
    }

    var body: some Scene {
        WindowGroup("Fade", id: "main") {
            ContentView(store: store, blocker: blocker)
                .frame(minWidth: 980, minHeight: 660)
                .task {
                    await store.load()
                    await blocker.reconcile(with: store.schedules)
                }
        }
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Schedule") {
                Button("Add Schedule") {
                    store.addSchedule()
                }
                .keyboardShortcut("n")

                Button("Apply Blocking Now") {
                    Task { await blocker.reconcile(with: store.schedules) }
                }
                .keyboardShortcut("b")
            }
        }

        Settings {
            SettingsView(blocker: blocker)
        }

        MenuBarExtra {
            MenuBarView(store: store, blocker: blocker)
        } label: {
            if let icon = FadeBrand.menuBarIcon {
                Image(nsImage: icon)
            } else {
                Image(systemName: menuBarIconName)
            }
        }
    }

    private var menuBarIconName: String {
        if case .failed = blocker.status {
            return "exclamationmark.triangle.fill"
        }
        if case .applying = blocker.status {
            return "arrow.triangle.2.circlepath"
        }
        if store.activeDomains().isEmpty {
            return "checkmark.circle"
        }
        return "lock.fill"
    }
}

private struct MenuBarView: View {
    @ObservedObject var store: ScheduleStore
    @ObservedObject var blocker: HostsBlocker
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Fade") {
            if Self.openExistingMainWindow() == false {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
        }

        Divider()

        Label(statusTitle, systemImage: statusIcon)

        if activeDomains.isEmpty == false {
            Text(activeDomains.prefix(3).joined(separator: ", "))
        }

        Divider()

        Button("Apply Now") {
            Task { await blocker.reconcile(with: store.schedules) }
        }

        Button("Refresh iCloud") {
            Task {
                _ = await store.refreshFromDiskIfChanged()
                await blocker.reconcile(with: store.schedules)
            }
        }

        Divider()

        Button("Quit Fade") {
            NSApplication.shared.terminate(nil)
        }
    }

    private var activeDomains: [String] {
        store.activeDomains()
    }

    private var statusTitle: String {
        if case .failed = blocker.status {
            return "Needs Attention"
        }
        if case .applying = blocker.status {
            return "Applying"
        }
        return activeDomains.isEmpty ? "Clear" : "Blocking"
    }

    private var statusIcon: String {
        if case .failed = blocker.status {
            return "exclamationmark.triangle.fill"
        }
        if case .applying = blocker.status {
            return "arrow.triangle.2.circlepath"
        }
        return activeDomains.isEmpty ? "checkmark.circle" : "lock.fill"
    }

    private static func openExistingMainWindow() -> Bool {
        guard let window = NSApp.windows.first(where: { $0.title == "Fade" }) else {
            return false
        }

        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return true
    }
}
