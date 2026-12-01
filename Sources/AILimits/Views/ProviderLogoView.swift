import SwiftUI
import AppKit
import AILimitsCore

/// Brand mark for a provider — transparent PNG, no colored tile behind it.
public struct ProviderLogoView: View {
    public let kind: ProviderKind
    public let symbolName: String
    public let accent: Color
    public var size: CGFloat = 18

    public init(kind: ProviderKind, symbolName: String, accent: Color, size: CGFloat = 18) {
        self.kind = kind
        self.symbolName = symbolName
        self.accent = accent
        self.size = size
    }

    public init(config: ProviderConfig, size: CGFloat = 18) {
        self.kind = config.kind
        self.symbolName = config.symbolName
        self.accent = Color(hex: config.accentHex)
        self.size = size
    }

    private var resourceName: String? {
        switch kind {
        case .grok: return "logo-grok"
        case .chatgpt: return "logo-chatgpt"
        case .geminiAntigravity: return "logo-gemini"
        case .claude: return "logo-claude"
        case .zcode: return "logo-zcode"
        case .customHTTP, .customScript: return nil
        }
    }

    private var usesTemplateTint: Bool {
        kind == .grok || kind == .zcode
    }

    public var body: some View {
        Group {
            if let resourceName, let nsImage = Self.loadLogo(named: resourceName, asTemplate: usesTemplateTint) {
                if usesTemplateTint {
                    Image(nsImage: nsImage)
                        .resizable()
                        .interpolation(.high)
                        .antialiased(true)
                        .aspectRatio(contentMode: .fit)
                        .foregroundStyle(.primary)
                } else {
                    Image(nsImage: nsImage)
                        .resizable()
                        .interpolation(.high)
                        .antialiased(true)
                        .aspectRatio(contentMode: .fit)
                }
            } else {
                Image(systemName: symbolName)
                    .font(.system(size: size * 0.72, weight: .semibold))
                    .foregroundStyle(accent)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// Avoid `Bundle.module` — it traps when the SPM executable is wrapped in a .app.
    private static func loadLogo(named name: String, asTemplate: Bool) -> NSImage? {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: name, withExtension: "png"),
            Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Logos"),
            Bundle.main.resourceURL?.appendingPathComponent("\(name).png"),
            Bundle.main.bundleURL
                .appendingPathComponent("Contents/Resources/\(name).png"),
            Bundle.main.bundleURL
                .appendingPathComponent("Contents/MacOS/AILimits_AILimits.bundle/Contents/Resources/\(name).png"),
            URL(fileURLWithPath: CommandLine.arguments[0])
                .deletingLastPathComponent()
                .appendingPathComponent("AILimits_AILimits.bundle/Contents/Resources/\(name).png"),
        ]
        for url in candidates {
            guard let url, FileManager.default.fileExists(atPath: url.path),
                  let image = NSImage(contentsOf: url) else { continue }
            if asTemplate { image.isTemplate = true }
            return image
        }
        return nil
    }
}
