import SwiftUI
import AppKit
import AILimitsCore

/// Brand mark for a provider (bundled PNG from official Simple Icons / site marks).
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
        case .customHTTP, .customScript: return nil
        }
    }

    public var body: some View {
        Group {
            if let resourceName, let nsImage = loadLogo(named: resourceName) {
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(kind == .grok ? Color.primary : Color.clear)
            } else {
                Image(systemName: symbolName)
                    .font(.system(size: size * 0.72, weight: .semibold))
                    .foregroundStyle(accent)
            }
        }
        .frame(width: size, height: size)
    }

    private func loadLogo(named name: String) -> NSImage? {
        let url = Bundle.module.url(forResource: name, withExtension: "png")
            ?? Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Logos")
        guard let url, let image = NSImage(contentsOf: url) else {
            return Bundle.module.image(forResource: name)
        }
        // Grok/X mark is black ink — template so it adapts to light/dark glass.
        if kind == .grok {
            image.isTemplate = true
        }
        return image
    }
}
