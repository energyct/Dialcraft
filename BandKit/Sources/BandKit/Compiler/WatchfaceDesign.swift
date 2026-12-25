import Foundation

/// Colore RGB immutabile (0...255 per canale) condiviso tra `BandKit` e l'editor SwiftUI.
public struct WatchfaceRGBColor: Equatable, Codable, Sendable {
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

    public static let backgroundPresets: [WatchfaceRGBColor] = [
        .black, .midnight, .deepOcean, .slate,
        WatchfaceRGBColor(hex: 0x1B1433),
        WatchfaceRGBColor(hex: 0x112A24),
        WatchfaceRGBColor(hex: 0x2B1218),
    ]

    public static let accentPresets: [WatchfaceRGBColor] = [
        .white, .softGray, .cyan, .mint, .amber, .coral, .violet,
    ]
}

public enum WatchfaceBackgroundMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case solid
    case gradient
    case photo

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .solid: return "Colore"
        case .gradient: return "Gradiente"
        case .photo: return "Foto"
        }
    }
}

/// Configurazione immutabile di una watchface creata nell'editor Fase 3.
/// Risoluzione target: Xiaomi Smart Band 11 (`212 x 520`, capsule `R = 106 px`).
public struct WatchfaceDesign: Equatable, Codable, Sendable {
    public static let width = XiaomiConstants.band11Width
    public static let height = XiaomiConstants.band11Height
    public static let cornerRadius = XiaomiConstants.band11CornerRadius

    /// Etichette brevi dei giorni della settimana in italiano, ordinate domenica=0...sabato=6.
    /// Fonte: Facet `app/src/main/assets/web/js/maker/parts.js` (riga 27, `src = "2012"`).
    public static let italianWeekdaysShort = ["DOM", "LUN", "MAR", "MER", "GIO", "VEN", "SAB"]

    public let title: String
    public let backgroundMode: WatchfaceBackgroundMode
    public let backgroundColor: WatchfaceRGBColor
    public let backgroundBottomColor: WatchfaceRGBColor
    public let dimOpacity: Double

    public let timeColor: WatchfaceRGBColor
    public let timeY: Int
    public let timeSize: Int

    public let showDate: Bool
    public let showWeekday: Bool
    public let dateColor: WatchfaceRGBColor
    public let dateY: Int
    public let dateSize: Int

    public let showSteps: Bool
    public let stepsColor: WatchfaceRGBColor
    public let stepsY: Int
    public let stepsSize: Int

    public let showBattery: Bool
    public let batteryColor: WatchfaceRGBColor
    public let batteryY: Int
    public let batterySize: Int

    public init(
        title: String = "Band11 Custom",
        backgroundMode: WatchfaceBackgroundMode = .gradient,
        backgroundColor: WatchfaceRGBColor = .deepOcean,
        backgroundBottomColor: WatchfaceRGBColor = .black,
        dimOpacity: Double = 0.2,
        timeColor: WatchfaceRGBColor = .white,
        timeY: Int = 132,
        timeSize: Int = 62,
        showDate: Bool = true,
        showWeekday: Bool = true,
        dateColor: WatchfaceRGBColor = .softGray,
        dateY: Int = 216,
        dateSize: Int = 20,
        showSteps: Bool = true,
        stepsColor: WatchfaceRGBColor = .mint,
        stepsY: Int = 326,
        stepsSize: Int = 24,
        showBattery: Bool = true,
        batteryColor: WatchfaceRGBColor = .amber,
        batteryY: Int = 392,
        batterySize: Int = 22
    ) {
        self.title = title
        self.backgroundMode = backgroundMode
        self.backgroundColor = backgroundColor
        self.backgroundBottomColor = backgroundBottomColor
        self.dimOpacity = dimOpacity
        self.timeColor = timeColor
        self.timeY = timeY
        self.timeSize = timeSize
        self.showDate = showDate
        self.showWeekday = showWeekday
        self.dateColor = dateColor
        self.dateY = dateY
        self.dateSize = dateSize
        self.showSteps = showSteps
        self.stepsColor = stepsColor
        self.stepsY = stepsY
        self.stepsSize = stepsSize
        self.showBattery = showBattery
        self.batteryColor = batteryColor
        self.batteryY = batteryY
        self.batterySize = batterySize
    }

    public func normalized() -> WatchfaceDesign {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeTitle = trimmed.isEmpty ? "Band11 Custom" : trimmed
        return WatchfaceDesign(
            title: safeTitle,
            backgroundMode: backgroundMode,
            backgroundColor: backgroundColor,
            backgroundBottomColor: backgroundBottomColor,
            dimOpacity: min(0.75, max(0.0, dimOpacity)),
            timeColor: timeColor,
            timeY: clamp(timeY, min: 48, max: 440),
            timeSize: clamp(timeSize, min: 36, max: 78),
            showDate: showDate,
            showWeekday: showWeekday,
            dateColor: dateColor,
            dateY: clamp(dateY, min: 36, max: 468),
            dateSize: clamp(dateSize, min: 14, max: 30),
            showSteps: showSteps,
            stepsColor: stepsColor,
            stepsY: clamp(stepsY, min: 48, max: 468),
            stepsSize: clamp(stepsSize, min: 16, max: 34),
            showBattery: showBattery,
            batteryColor: batteryColor,
            batteryY: clamp(batteryY, min: 48, max: 468),
            batterySize: clamp(batterySize, min: 16, max: 34)
        )
    }

    public func updating(
        title: String? = nil,
        backgroundMode: WatchfaceBackgroundMode? = nil,
        backgroundColor: WatchfaceRGBColor? = nil,
        backgroundBottomColor: WatchfaceRGBColor? = nil,
        dimOpacity: Double? = nil,
        timeColor: WatchfaceRGBColor? = nil,
        timeY: Int? = nil,
        timeSize: Int? = nil,
        showDate: Bool? = nil,
        showWeekday: Bool? = nil,
        dateColor: WatchfaceRGBColor? = nil,
        dateY: Int? = nil,
        dateSize: Int? = nil,
        showSteps: Bool? = nil,
        stepsColor: WatchfaceRGBColor? = nil,
        stepsY: Int? = nil,
        stepsSize: Int? = nil,
        showBattery: Bool? = nil,
        batteryColor: WatchfaceRGBColor? = nil,
        batteryY: Int? = nil,
        batterySize: Int? = nil
    ) -> WatchfaceDesign {
        WatchfaceDesign(
            title: title ?? self.title,
            backgroundMode: backgroundMode ?? self.backgroundMode,
            backgroundColor: backgroundColor ?? self.backgroundColor,
            backgroundBottomColor: backgroundBottomColor ?? self.backgroundBottomColor,
            dimOpacity: dimOpacity ?? self.dimOpacity,
            timeColor: timeColor ?? self.timeColor,
            timeY: timeY ?? self.timeY,
            timeSize: timeSize ?? self.timeSize,
            showDate: showDate ?? self.showDate,
            showWeekday: showWeekday ?? self.showWeekday,
            dateColor: dateColor ?? self.dateColor,
            dateY: dateY ?? self.dateY,
            dateSize: dateSize ?? self.dateSize,
            showSteps: showSteps ?? self.showSteps,
            stepsColor: stepsColor ?? self.stepsColor,
            stepsY: stepsY ?? self.stepsY,
            stepsSize: stepsSize ?? self.stepsSize,
            showBattery: showBattery ?? self.showBattery,
            batteryColor: batteryColor ?? self.batteryColor,
            batteryY: batteryY ?? self.batteryY,
            batterySize: batterySize ?? self.batterySize
        )
    }

    public static let minimalDark = WatchfaceDesign(
        title: "Minimal Dark",
        backgroundMode: .solid,
        backgroundColor: .black,
        backgroundBottomColor: .black,
        timeColor: .white,
        dateColor: .softGray,
        stepsColor: .mint,
        batteryColor: .amber
    )

    public static let oceanGradient = WatchfaceDesign(
        title: "Ocean Band",
        backgroundMode: .gradient,
        backgroundColor: .deepOcean,
        backgroundBottomColor: .black,
        timeColor: .white,
        dateColor: .cyan,
        stepsColor: .mint,
        batteryColor: .amber
    )

    public static let neonSport = WatchfaceDesign(
        title: "Neon Sport",
        backgroundMode: .gradient,
        backgroundColor: WatchfaceRGBColor(hex: 0x1A102B),
        backgroundBottomColor: .black,
        timeColor: .cyan,
        timeSize: 64,
        dateColor: .white,
        stepsColor: .coral,
        batteryColor: .mint
    )

    private func clamp(_ value: Int, min lower: Int, max upper: Int) -> Int {
        Swift.min(upper, Swift.max(lower, value))
    }
}
