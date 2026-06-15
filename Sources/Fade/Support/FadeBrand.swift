import AppKit
import CoreText
import SwiftUI

enum FadeBrand {
    static let primary = Color(red: 0.004, green: 0.004, blue: 0.004)
    static let background = Color(red: 0.878, green: 0.871, blue: 0.890)
    static let accent = Color(red: 0.110, green: 0.004, blue: 0.800)
    static let surface = Color.white
    static let success = Color(red: 0.16, green: 0.64, blue: 0.33)
    static let warning = Color(red: 0.96, green: 0.57, blue: 0.14)

    static var logo: NSImage? {
        image(named: "FadeLogo", extension: "png")
    }

    static var appIcon: NSImage? {
        image(named: "FadeIcon", extension: "png")
    }

    static var menuBarIcon: NSImage? {
        guard let icon = image(named: "FadeMenuBarIcon", extension: "png") else {
            return nil
        }
        icon.isTemplate = true
        icon.size = NSSize(width: 18, height: 18)
        return icon
    }

    static func registerFonts() {
        registerFont(named: "IBMPlexMono-Medium", extension: "ttf")
        registerFont(named: "Joshthick-Regular", extension: "otf")
    }

    static func ibmPlexMono(size: CGFloat, weight: Font.Weight = .medium) -> Font {
        for name in ["IBMPlexMono-Medium", "IBM Plex Mono Medium", "IBMPlexMono"] {
            if NSFont(name: name, size: size) != nil {
                return .custom(name, size: size)
            }
        }
        return .system(size: size, weight: weight, design: .monospaced)
    }

    static func joshThick(size: CGFloat) -> Font {
        for name in ["Joshthick-Regular", "JoshthickRegular", "Joshthick", "Joshthick Regular", "JoshthickRegularCalligraphr"] {
            if NSFont(name: name, size: size) != nil {
                return .custom(name, size: size)
            }
        }
        return .system(size: size, weight: .medium, design: .rounded)
    }

    private static func image(named name: String, extension fileExtension: String) -> NSImage? {
        guard let url = Bundle.module.url(forResource: name, withExtension: fileExtension) else {
            return nil
        }
        return NSImage(contentsOf: url)
    }

    private static func registerFont(named name: String, extension fileExtension: String) {
        guard let url = Bundle.module.url(forResource: name, withExtension: fileExtension) else {
            return
        }
        var error: Unmanaged<CFError>?
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
    }
}

struct FadeLogoView: View {
    var height: CGFloat = 44

    var body: some View {
        Group {
            if let logo = FadeBrand.logo {
                Image(nsImage: logo)
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
            } else {
                Text("Fade")
                    .font(FadeBrand.joshThick(size: height))
            }
        }
        .frame(height: height)
        .foregroundStyle(FadeBrand.primary)
        .accessibilityLabel("Fade")
    }
}
