import SwiftUI

struct SettingsView: View {
    @ObservedObject var blocker: HostsBlocker

    var body: some View {
        Form {
            Section {
                Text("Fade uses macOS administrator approval to maintain a marked block in /etc/hosts. This keeps blocking browser-independent and source-friendly.")
                    .foregroundStyle(.secondary)

                Button("Remove Fade Hosts Entries") {
                    Task { await blocker.clear() }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
        .frame(width: 480)
    }
}
