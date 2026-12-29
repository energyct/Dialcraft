import Foundation

/// Colore RGB immutabile (0...255 per canale) condiviso tra `BandKit` e l'editor SwiftUI.
public struct WatchfaceRGBColor: Equatable, Codable, Hashable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public init(hex: UInt32) {
        self.red = UInt8((hex >> 16) & 0xFF)
        self.green = UInt8((hex >> 8) & 0xFF)
        self.blue = UInt8(hex & 0xFF)
    }

    public var hexString: String {
        String(format: "#%02X%02X%02X", red, green, blue)
    }

    public func dimmed(by factor: Double) -> WatchfaceRGBColor {
        let clamped = min(1.0, max(0.0, factor))
        return WatchfaceRGBColor(
            red: UInt8(min(255, max(0, Int(round(Double(red) * clamped))))),
            green: UInt8(min(255, max(0, Int(round(Double(green) * clamped))))),
            blue: UInt8(min(255, max(0, Int(round(Double(blue) * clamped)))))
        )
    }

    public static let black = WatchfaceRGBColor(hex: 0x000000)
    public static let midnight = WatchfaceRGBColor(hex: 0x0D1B2A)
    public static let deepOcean = WatchfaceRGBColor(hex: 0x101A33)
    public static let slate = WatchfaceRGBColor(hex: 0x1F2937)
    public static let white = WatchfaceRGBColor(hex: 0xFFFFFF)
    public static let softGray = WatchfaceRGBColor(hex: 0xCBD5E1)
    public static let cyan = WatchfaceRGBColor(hex: 0x38BDF8)
    public static let mint = WatchfaceRGBColor(hex: 0x4ADE80)
    public static let amber = WatchfaceRGBColor(hex: 0xFBBF24)
    public static let coral = WatchfaceRGBColor(hex: 0xFB7185)
    public static let violet = WatchfaceRGBColor(hex: 0xA78BFA)
    public static let orange = WatchfaceRGBColor(hex: 0xFB923C)
    public static let gold = WatchfaceRGBColor(hex: 0xEAB308)

    public static let backgroundPresets: [WatchfaceRGBColor] = [
        .black, .midnight, .deepOcean, .slate,
        WatchfaceRGBColor(hex: 0x1B1433),
        WatchfaceRGBColor(hex: 0x112A24),
        WatchfaceRGBColor(hex: 0x2B1218),
    ]

    public static let accentPresets: [WatchfaceRGBColor] = [
        .white, .softGray, .cyan, .mint, .amber, .coral, .violet, .orange,
    ]
}

public enum WatchfaceBackgroundMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case solid
    case gradient
    case photo
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .solid: return BandKitL10n.string("Solid")
        case .gradient: return BandKitL10n.string("Gradient")
        case .photo: return BandKitL10n.string("Photo")
        }
    }
}

public enum WatchfaceBackgroundGradientStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case vertical
    case diagonal
    case radial
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .vertical: return BandKitL10n.string("Vertical")
        case .diagonal: return BandKitL10n.string("Diagonal")
        case .radial: return BandKitL10n.string("Radial")
        }
    }
}

public enum WatchfaceFontStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case rounded
    case monospaced
    case serif
    case condensed
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .system: return BandKitL10n.string("Modern")
        case .rounded: return BandKitL10n.string("Rounded")
        case .monospaced: return BandKitL10n.string("Technical")
        case .serif: return BandKitL10n.string("Classic")
        case .condensed: return BandKitL10n.string("Compact")
        }
    }
}

public enum WatchfaceFontWeight: String, CaseIterable, Identifiable, Codable, Sendable {
    case light
    case regular
    case semibold
    case bold
    case heavy
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .light: return BandKitL10n.string("Light")
        case .regular: return BandKitL10n.string("Regular")
        case .semibold: return BandKitL10n.string("Medium")
        case .bold: return BandKitL10n.string("Bold")
        case .heavy: return BandKitL10n.string("Heavy")
        }
    }
}

public enum WatchfaceTimeLayout: String, CaseIterable, Identifiable, Codable, Sendable {
    case horizontal
    case stacked
    case analog
    case hybrid
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .horizontal: return BandKitL10n.string("Row")
        case .stacked: return BandKitL10n.string("Stacked")
        case .analog: return BandKitL10n.string("Analog")
        case .hybrid: return BandKitL10n.string("Hybrid")
        }
    }
}

public enum WatchfaceSecondsStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case compact
    case inline
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .compact: return BandKitL10n.string("Compact (10:09₄₂)")
        case .inline: return BandKitL10n.string("Inline (10:09:42)")
        }
    }
}

public enum WatchfaceSecondsMotion: String, CaseIterable, Identifiable, Codable, Sendable {
    case ticking
    case smooth
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .ticking: return BandKitL10n.string("Ticking (1s)")
        case .smooth: return BandKitL10n.string("Smooth")
        }
    }
    /// Verificato su Facet `maker/parts.js:327` (`ms: e.smooth === false ? 1000 : 30`).
    public var intervalMs: UInt16 {
        self == .smooth ? 30 : 1000
    }
}

public enum WatchfaceTimeSeparator: String, CaseIterable, Identifiable, Codable, Sendable {
    case colon = ":"
    case dot = "."
    case middleDot = "·"
    case dash = "-"
    case space = " "
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .colon: return BandKitL10n.string("Colon (:)")
        case .dot: return BandKitL10n.string("Dot (.)")
        case .middleDot: return BandKitL10n.string("Middle Dot (·)")
        case .dash: return BandKitL10n.string("Dash (-)")
        case .space: return BandKitL10n.string("Space")
        }
    }
}

public enum WatchfaceDateFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case weekdayDayMonthName
    case weekdayDayMonthNum
    case dayMonthNum
    case dayMonthName
    case fullNumeric
    case weekdayOnly
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .weekdayDayMonthName: return BandKitL10n.string("WED 25 DEC")
        case .weekdayDayMonthNum: return BandKitL10n.string("WED 25/12")
        case .dayMonthNum: return "25/12"
        case .dayMonthName: return BandKitL10n.string("25 DEC")
        case .fullNumeric: return "25.12.2026"
        case .weekdayOnly: return BandKitL10n.string("WED")
        }
    }
}

public enum WatchfaceDateLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case italian
    case english
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .italian: return "Italiano"
        case .english: return "English"
        }
    }
}

public enum WatchfaceMetricKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case steps
    case heartRate
    case battery
    case calories
    case spo2
    case stress
    case sleepScore
    case standing
    case temperature
    case weather
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return BandKitL10n.string("None")
        case .steps: return BandKitL10n.string("Steps")
        case .heartRate: return BandKitL10n.string("Heart Rate")
        case .battery: return BandKitL10n.string("Battery")
        case .calories: return BandKitL10n.string("Calories")
        case .spo2: return BandKitL10n.string("SpO2")
        case .stress: return BandKitL10n.string("Stress")
        case .sleepScore: return BandKitL10n.string("Sleep")
        case .standing: return BandKitL10n.string("Standing")
        case .temperature: return BandKitL10n.string("Temperature")
        case .weather: return BandKitL10n.string("Weather")
        }
    }

    public var dataSource: WatchfaceDataSource? {
        switch self {
        case .none: return nil
        case .steps: return .steps
        case .heartRate: return .heartRate
        case .battery: return .battery
        case .calories: return .calories
        case .spo2: return .spo2
        case .stress: return .stress
        case .sleepScore: return .sleepScore
        case .standing: return .standing
        case .temperature: return .temperature
        case .weather: return .weatherCondition
        }
    }

    public var progressSource: WatchfaceDataSource? {
        switch self {
        case .steps: return .stepsPercent
        case .calories: return .caloriesPercent
        case .standing: return .standingPercent
        case .battery: return .battery
        case .heartRate: return .heartRate
        case .spo2: return .spo2
        case .stress: return .stress
        case .sleepScore: return .sleepScore
        case .none, .temperature, .weather: return nil
        }
    }

    public var progressRange: (min: Int, max: Int)? {
        switch self {
        case .steps, .calories, .standing, .battery, .stress, .sleepScore: return (0, 100)
        case .heartRate: return (40, 200)
        case .spo2: return (80, 100)
        case .none, .temperature, .weather: return nil
        }
    }

    public var supportsProgressGraphic: Bool {
        progressSource != nil && progressRange != nil
    }

    public var digitCount: UInt8 {
        switch self {
        case .steps: return 5
        case .calories: return 4
        case .standing: return 2
        case .heartRate, .battery, .spo2, .stress, .sleepScore, .temperature: return 3
        case .none, .weather: return 0
        }
    }

    public var unitSuffix: String? {
        switch self {
        case .battery, .spo2: return "%"
        case .temperature: return "°"
        default: return nil
        }
    }

    public var sampleValueText: String {
        switch self {
        case .none: return ""
        case .steps: return "7420"
        case .heartRate: return "72"
        case .battery: return "91%"
        case .calories: return "380"
        case .spo2: return "98%"
        case .stress: return "34"
        case .sleepScore: return "84"
        case .standing: return "9"
        case .temperature: return "21°"
        case .weather: return ""
        }
    }

    public var sampleProgressFraction: Double {
        switch self {
        case .steps: return 0.74
        case .heartRate: return 0.25
        case .battery: return 0.91
        case .calories: return 0.65
        case .spo2: return 0.90
        case .stress: return 0.34
        case .sleepScore: return 0.84
        case .standing: return 0.75
        case .none, .temperature, .weather: return 0.0
        }
    }
}

public enum WatchfaceMetricDisplayStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case numberWithIcon
    case ring
    case bar
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .numberWithIcon: return BandKitL10n.string("Number")
        case .ring: return BandKitL10n.string("Ring")
        case .bar: return BandKitL10n.string("Bar")
        }
    }
}

public struct WatchfaceMetricSlot: Equatable, Codable, Identifiable, Sendable {
    public let id: Int
    public let kind: WatchfaceMetricKind
    public let style: WatchfaceMetricDisplayStyle
    public let color: WatchfaceRGBColor
    public let x: Int
    public let y: Int
    public let size: Int

    public init(
        id: Int,
        kind: WatchfaceMetricKind,
        style: WatchfaceMetricDisplayStyle = .numberWithIcon,
        color: WatchfaceRGBColor = .white,
        x: Int = 106,
        y: Int = 340,
        size: Int = 22
    ) {
        self.id = id
        self.kind = kind
        self.style = style
        self.color = color
        self.x = x
        self.y = y
        self.size = size
    }

    public func updating(
        kind: WatchfaceMetricKind? = nil,
        style: WatchfaceMetricDisplayStyle? = nil,
        color: WatchfaceRGBColor? = nil,
        x: Int? = nil,
        y: Int? = nil,
        size: Int? = nil
    ) -> WatchfaceMetricSlot {
        WatchfaceMetricSlot(
            id: id,
            kind: kind ?? self.kind,
            style: style ?? self.style,
            color: color ?? self.color,
            x: x ?? self.x,
            y: y ?? self.y,
            size: size ?? self.size
        )
    }
}
