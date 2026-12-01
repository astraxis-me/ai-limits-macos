import Foundation

public enum LimitWindowKind: Codable, Equatable, Hashable, Sendable {
    case fiveHour
    case weekly
    case session(seconds: Int)
    case custom(String)

    private enum CodingKeys: String, CodingKey {
        case type, seconds, label
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "fiveHour":
            self = .fiveHour
        case "weekly":
            self = .weekly
        case "session":
            let seconds = try container.decode(Int.self, forKey: .seconds)
            self = .session(seconds: seconds)
        default:
            let label = try container.decodeIfPresent(String.self, forKey: .label) ?? type
            self = .custom(label)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .fiveHour:
            try container.encode("fiveHour", forKey: .type)
        case .weekly:
            try container.encode("weekly", forKey: .type)
        case .session(let seconds):
            try container.encode("session", forKey: .type)
            try container.encode(seconds, forKey: .seconds)
        case .custom(let label):
            try container.encode("custom", forKey: .type)
            try container.encode(label, forKey: .label)
        }
    }
}

public struct LimitWindow: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let kind: LimitWindowKind
    public let usedPercent: Double
    public let usedValue: Double?
    public let limitValue: Double?
    public let unit: String?
    public let resetsAt: Date?
    public let windowSeconds: Int?

    public var remainingPercent: Double {
        max(0, min(100, 100.0 - usedPercent))
    }

    public init(
        id: String,
        title: String,
        kind: LimitWindowKind,
        usedPercent: Double,
        usedValue: Double? = nil,
        limitValue: Double? = nil,
        unit: String? = nil,
        resetsAt: Date? = nil,
        windowSeconds: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.usedPercent = max(0, min(100, usedPercent))
        self.usedValue = usedValue
        self.limitValue = limitValue
        self.unit = unit
        self.resetsAt = resetsAt
        self.windowSeconds = windowSeconds
    }
}

public enum ProviderKind: String, Codable, CaseIterable, Sendable {
    case grok
    case chatgpt
    case geminiAntigravity
    case claude
    case zcode
    case customHTTP
    case customScript

    public var displayTypeName: String {
        switch self {
        case .grok: return "Grok (xAI)"
        case .chatgpt: return "ChatGPT / Codex"
        case .geminiAntigravity: return "Antigravity (Gemini Models)"
        case .claude: return "Claude (Anthropic)"
        case .zcode: return "ZCode (Z.ai / GLM)"
        case .customHTTP: return "Свой HTTP API"
        case .customScript: return "Свой скрипт / CLI"
        }
    }
}

public enum ZCodeRegion: String, Codable, CaseIterable, Sendable {
    case global
    case china

    public var title: String {
        switch self {
        case .global: return "z.ai (Global)"
        case .china: return "bigmodel.cn (China)"
        }
    }

    public var quotaEndpoint: URL {
        switch self {
        case .global: return URL(string: "https://api.z.ai/api/monitor/usage/quota/limit")!
        case .china: return URL(string: "https://open.bigmodel.cn/api/monitor/usage/quota/limit")!
        }
    }
}

public enum GrokAuthMode: String, Codable, CaseIterable, Sendable {
    case auto
    case cli
    case webSession
    case manualCookie

    public var title: String {
        switch self {
        case .auto: return "Авто (браузер OAuth → CLI → Cookie)"
        case .cli: return "Grok CLI (~/.grok)"
        case .webSession: return "Браузер по умолчанию (OAuth)"
        case .manualCookie: return "Cookie вручную"
        }
    }
}

public struct CustomHTTPConfig: Codable, Equatable, Sendable {
    public var url: String
    public var method: String
    public var headers: [String: String]
    public var body: String?
    public var fiveHourUsedPath: String?
    public var fiveHourRemainingPath: String?
    public var fiveHourResetPath: String?
    public var weeklyUsedPath: String?
    public var weeklyRemainingPath: String?
    public var weeklyResetPath: String?
    public var planPath: String?
    public var secretHeaderName: String?

    public init(
        url: String = "",
        method: String = "GET",
        headers: [String: String] = ["Accept": "application/json"],
        body: String? = nil,
        fiveHourUsedPath: String? = nil,
        fiveHourRemainingPath: String? = nil,
        fiveHourResetPath: String? = nil,
        weeklyUsedPath: String? = nil,
        weeklyRemainingPath: String? = nil,
        weeklyResetPath: String? = nil,
        planPath: String? = nil,
        secretHeaderName: String? = nil
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
        self.fiveHourUsedPath = fiveHourUsedPath
        self.fiveHourRemainingPath = fiveHourRemainingPath
        self.fiveHourResetPath = fiveHourResetPath
        self.weeklyUsedPath = weeklyUsedPath
        self.weeklyRemainingPath = weeklyRemainingPath
        self.weeklyResetPath = weeklyResetPath
        self.planPath = planPath
        self.secretHeaderName = secretHeaderName
    }
}

public struct CustomScriptConfig: Codable, Equatable, Sendable {
    public var command: String
    public var timeoutSeconds: Int

    public init(command: String = "", timeoutSeconds: Int = 15) {
        self.command = command
        self.timeoutSeconds = max(1, timeoutSeconds)
    }
}

public struct ProviderConfig: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var kind: ProviderKind
    public var isEnabled: Bool
    public var accentHex: String
    public var symbolName: String
    public var grokAuthMode: GrokAuthMode?
    public var zcodeRegion: ZCodeRegion?
    public var preferredBrowser: String?
    public var customHTTP: CustomHTTPConfig?
    public var customScript: CustomScriptConfig?

    public init(
        id: String,
        name: String,
        kind: ProviderKind,
        isEnabled: Bool,
        accentHex: String,
        symbolName: String,
        grokAuthMode: GrokAuthMode? = nil,
        zcodeRegion: ZCodeRegion? = nil,
        preferredBrowser: String? = nil,
        customHTTP: CustomHTTPConfig? = nil,
        customScript: CustomScriptConfig? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isEnabled = isEnabled
        self.accentHex = accentHex
        self.symbolName = symbolName
        self.grokAuthMode = grokAuthMode
        self.zcodeRegion = zcodeRegion
        self.preferredBrowser = preferredBrowser
        self.customHTTP = customHTTP
        self.customScript = customScript
    }

    public static func defaultProviders() -> [ProviderConfig] {
        [
            ProviderConfig(
                id: "grok",
                name: "Grok",
                kind: .grok,
                isEnabled: true,
                accentHex: "#38BDF8",
                symbolName: "bolt.horizontal.circle.fill",
                grokAuthMode: .webSession
            ),
            ProviderConfig(
                id: "chatgpt",
                name: "ChatGPT / Codex",
                kind: .chatgpt,
                isEnabled: true,
                accentHex: "#10B981",
                symbolName: "sparkles"
            ),
            ProviderConfig(
                id: "gemini-antigravity",
                // Quotas come from Antigravity (Gemini Models group), not Google AI Studio.
                name: "Antigravity",
                kind: .geminiAntigravity,
                isEnabled: true,
                accentHex: "#A855F7",
                symbolName: "globe.americas.fill"
            ),
            ProviderConfig(
                id: "claude",
                name: "Claude",
                kind: .claude,
                isEnabled: true,
                accentHex: "#D97757",
                symbolName: "brain.head.profile"
            ),
            ProviderConfig(
                id: "zcode",
                name: "ZCode",
                kind: .zcode,
                isEnabled: true,
                accentHex: "#6366F1",
                symbolName: "z.square.fill",
                zcodeRegion: .global
            )
        ]
    }
}

public enum ProviderConnectionState: Codable, Equatable, Sendable {
    case connected
    case needsAuth
    case loading
    case error(String)
    case planned

    private enum CodingKeys: String, CodingKey {
        case kind, message
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        switch kind {
        case "connected": self = .connected
        case "needsAuth": self = .needsAuth
        case "loading": self = .loading
        case "planned": self = .planned
        case "error":
            let msg = try container.decodeIfPresent(String.self, forKey: .message) ?? "Ошибка"
            self = .error(msg)
        default:
            self = .needsAuth
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .connected:
            try container.encode("connected", forKey: .kind)
        case .needsAuth:
            try container.encode("needsAuth", forKey: .kind)
        case .loading:
            try container.encode("loading", forKey: .kind)
        case .planned:
            try container.encode("planned", forKey: .kind)
        case .error(let msg):
            try container.encode("error", forKey: .kind)
            try container.encode(msg, forKey: .message)
        }
    }
}

public struct UsageSnapshot: Codable, Equatable, Sendable {
    public let providerId: String
    public let accountLabel: String?
    public let planName: String?
    public let fiveHour: LimitWindow?
    public let weekly: LimitWindow?
    public let extraWindows: [LimitWindow]
    public let fetchedAt: Date
    public let sourceLabel: String
    public let rawDebugJSON: String?

    public init(
        providerId: String,
        accountLabel: String? = nil,
        planName: String? = nil,
        fiveHour: LimitWindow? = nil,
        weekly: LimitWindow? = nil,
        extraWindows: [LimitWindow] = [],
        fetchedAt: Date = Date(),
        sourceLabel: String,
        rawDebugJSON: String? = nil
    ) {
        self.providerId = providerId
        self.accountLabel = accountLabel
        self.planName = planName
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.extraWindows = extraWindows
        self.fetchedAt = fetchedAt
        self.sourceLabel = sourceLabel
        self.rawDebugJSON = rawDebugJSON
    }
}

public enum WidgetLevelMode: String, Codable, CaseIterable, Sendable {
    case desktopPinned
    case floatingAboveWindows

    public var title: String {
        switch self {
        case .desktopPinned: return "На рабочем столе"
        case .floatingAboveWindows: return "Поверх всех окон"
        }
    }
}

public enum MenuBarDisplayMode: String, Codable, CaseIterable, Sendable {
    case iconAndPercent
    case iconOnly
    case compactDual

    public var title: String {
        switch self {
        case .iconAndPercent: return "Иконка и один %"
        case .compactDual: return "Иконка и 5ч / Нед"
        case .iconOnly: return "Только иконка"
        }
    }
}

public enum MenuBarMetric: String, Codable, CaseIterable, Sendable {
    case auto
    case fiveHour
    case weekly

    public var title: String {
        switch self {
        case .auto: return "Авто (5ч, иначе неделя)"
        case .fiveHour: return "Окно 5 часов"
        case .weekly: return "Неделя"
        }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var refreshIntervalSeconds: Int
    public var showDesktopWidget: Bool
    public var widgetLevel: WidgetLevelMode
    public var compactWidget: Bool
    public var showRemainingPercent: Bool
    public var widgetOpacity: Double
    public var menuBarDisplayMode: MenuBarDisplayMode
    /// `nil` / empty → first enabled provider that has a snapshot.
    public var menuBarProviderId: String?
    public var menuBarMetric: MenuBarMetric
    public var widgetOriginX: Double?
    public var widgetOriginY: Double?
    public var providers: [ProviderConfig]

    public init(
        refreshIntervalSeconds: Int = 300,
        showDesktopWidget: Bool = true,
        widgetLevel: WidgetLevelMode = .desktopPinned,
        compactWidget: Bool = false,
        showRemainingPercent: Bool = true,
        widgetOpacity: Double = 0.94,
        menuBarDisplayMode: MenuBarDisplayMode = .iconAndPercent,
        menuBarProviderId: String? = nil,
        menuBarMetric: MenuBarMetric = .auto,
        widgetOriginX: Double? = nil,
        widgetOriginY: Double? = nil,
        providers: [ProviderConfig] = ProviderConfig.defaultProviders()
    ) {
        self.refreshIntervalSeconds = refreshIntervalSeconds
        self.showDesktopWidget = showDesktopWidget
        self.widgetLevel = widgetLevel
        self.compactWidget = compactWidget
        self.showRemainingPercent = showRemainingPercent
        self.widgetOpacity = widgetOpacity
        self.menuBarDisplayMode = menuBarDisplayMode
        self.menuBarProviderId = menuBarProviderId
        self.menuBarMetric = menuBarMetric
        self.widgetOriginX = widgetOriginX
        self.widgetOriginY = widgetOriginY
        self.providers = providers
    }

    private enum CodingKeys: String, CodingKey {
        case refreshIntervalSeconds, showDesktopWidget, widgetLevel, compactWidget
        case showRemainingPercent, widgetOpacity, menuBarDisplayMode
        case menuBarProviderId, menuBarMetric, widgetOriginX, widgetOriginY, providers
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        refreshIntervalSeconds = try c.decodeIfPresent(Int.self, forKey: .refreshIntervalSeconds) ?? 300
        showDesktopWidget = try c.decodeIfPresent(Bool.self, forKey: .showDesktopWidget) ?? true
        widgetLevel = try c.decodeIfPresent(WidgetLevelMode.self, forKey: .widgetLevel) ?? .desktopPinned
        compactWidget = try c.decodeIfPresent(Bool.self, forKey: .compactWidget) ?? false
        showRemainingPercent = try c.decodeIfPresent(Bool.self, forKey: .showRemainingPercent) ?? true
        widgetOpacity = try c.decodeIfPresent(Double.self, forKey: .widgetOpacity) ?? 0.94
        menuBarDisplayMode = try c.decodeIfPresent(MenuBarDisplayMode.self, forKey: .menuBarDisplayMode) ?? .iconAndPercent
        menuBarProviderId = try c.decodeIfPresent(String.self, forKey: .menuBarProviderId)
        menuBarMetric = try c.decodeIfPresent(MenuBarMetric.self, forKey: .menuBarMetric) ?? .auto
        widgetOriginX = try c.decodeIfPresent(Double.self, forKey: .widgetOriginX)
        widgetOriginY = try c.decodeIfPresent(Double.self, forKey: .widgetOriginY)
        providers = try c.decodeIfPresent([ProviderConfig].self, forKey: .providers) ?? ProviderConfig.defaultProviders()
    }
}
