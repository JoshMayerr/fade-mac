import SwiftUI

struct SettingsView: View {
    @ObservedObject var blocker: HostsBlocker

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            FadeLogoView(height: 34)

            Text("Fade maintains a marked block in /etc/hosts. Install the passwordless helper to apply schedule changes without repeated administrator prompts.")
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
