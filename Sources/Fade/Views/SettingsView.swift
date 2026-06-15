import SwiftUI

struct SettingsView: View {
    @ObservedObject var blocker: HostsBlocker

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            FadeLogoView(height: 34)

            Text("Fade uses macOS administrator approval to maintain a marked block in /etc/hosts. This keeps blocking browser-independent and source-friendly.")
                .font(FadeBrand.ibmPlexMono(size: 12))
                .foregroundStyle(FadeBrand.primary.opacity(0.64))
                .fixedSize(horizontal: false, vertical: true)

            Button("Remove Fade Hosts Entries") {
                Task { await blocker.clear() }
            }
            .font(FadeBrand.ibmPlexMono(size: 12, weight: .bold))
            .tint(FadeBrand.accent)
        }
        .padding(24)
        .frame(width: 480)
        .background(FadeBrand.background)
    }
}
