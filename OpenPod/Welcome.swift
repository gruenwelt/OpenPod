import SwiftUI

enum PodTheme: String, CaseIterable {
    case system = "System", light = "Light", dark = "Dark"
    var scheme: ColorScheme? {
        switch self { case .system: nil; case .light: .light; case .dark: .dark }
    }
}

extension PodTheme {
    #if canImport(UIKit)
    var interfaceStyle: UIUserInterfaceStyle {
        switch self { case .system: .unspecified; case .light: .light; case .dark: .dark }
    }
    // SwiftUI keeps the previous color scheme on sheets that are already
    // presented until they are dismissed, so apply the new style to the
    // windows directly for an immediate change.
    static func applyToWindows(_ theme: PodTheme) {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = theme.interfaceStyle
            }
        }
    }
    #else
    static func applyToWindows(_ theme: PodTheme) {}
    #endif
}

struct ThemePicker:View {
    @AppStorage("appearance") private var theme = PodTheme.system
    var body:some View {
        Picker(selection:$theme) {
            ForEach(PodTheme.allCases,id:\.self) { Text(NSLocalizedString($0.rawValue,comment:"")).tag($0) }
        } label: { Label("Appearance",systemImage:"circle.lefthalf.filled") }
    }
}

extension View {
    @ViewBuilder func colorInvertIfDark(_ enabled:Bool) -> some View {
        if enabled { self.colorInvert().brightness(0.12) } else { self }
    }
}
