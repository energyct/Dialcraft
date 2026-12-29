import Foundation

/// Configurazione immutabile completa di una watchface creata nell'editor Dialcraft.
/// Risoluzione target: Xiaomi Smart Band 11 (`212 x 520`, capsule `R = 106 px`).
public struct WatchfaceDesign: Equatable, Codable, Sendable {
    public static let width = XiaomiConstants.band11Width
    public static let height = XiaomiConstants.band11Height
    public static let cornerRadius = XiaomiConstants.band11CornerRadius

    /// Etichette brevi ordinate domenica=0...sabato=6 (Facet `maker/parts.js:22-27`, `src = "2012"`).
    public static let italianWeekdaysShort = ["DOM", "LUN", "MAR", "MER", "GIO", "VEN", "SAB"]
    public static let englishWeekdaysShort = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]
    public static let italianMonthsShort = ["GEN", "FEB", "MAR", "APR", "MAG", "GIU", "LUG", "AGO", "SET", "OTT", "NOV", "DIC"]
    public static let englishMonthsShort = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
    public static let supportedYears: [Int] = Array(2025...2035)

    public let title: String
    public let backgroundMode: WatchfaceBackgroundMode
    public let backgroundColor: WatchfaceRGBColor
    public let backgroundBottomColor: WatchfaceRGBColor
    public let gradientStyle: WatchfaceBackgroundGradientStyle
    public let dimOpacity: Double
    public let photoZoom: Double
    public let photoOffsetY: Int
    public let photoBlur: Double

    public let timeLayout: WatchfaceTimeLayout
    public let fontStyle: WatchfaceFontStyle
    public let fontWeight: WatchfaceFontWeight
    public let use12Hour: Bool
    public let showAmPm: Bool
    public let showSeconds: Bool
    public let secondsStyle: WatchfaceSecondsStyle
    public let secondsMotion: WatchfaceSecondsMotion
    public let secondsColor: WatchfaceRGBColor?
    public let timeSeparator: WatchfaceTimeSeparator
    public let blinkSeparator: Bool
    public let timeColor: WatchfaceRGBColor
    public let minuteColor: WatchfaceRGBColor?
    public let accentColor: WatchfaceRGBColor
    public let timeY: Int
    public let timeSize: Int
    public let textShadow: Bool

    public let showDate: Bool
    public let dateFormat: WatchfaceDateFormat
    public let dateLanguage: WatchfaceDateLanguage
    public let dateColor: WatchfaceRGBColor
    public let dateY: Int
    public let dateSize: Int

    public let customLabel: String
    public let customLabelColor: WatchfaceRGBColor
    public let customLabelY: Int
    public let customLabelSize: Int

    public let showBluetoothOffIcon: Bool
    public let showDndIcon: Bool
    public let showLockIcon: Bool
    public let statusColor: WatchfaceRGBColor
    public let statusY: Int

    public let slots: [WatchfaceMetricSlot]

    public let enableAOD: Bool
    public let aodBrightness: Double
    public let aodShowDate: Bool

    public init(
        title: String = "Ocean Digital",
        backgroundMode: WatchfaceBackgroundMode = .gradient,
        backgroundColor: WatchfaceRGBColor = .deepOcean,
        backgroundBottomColor: WatchfaceRGBColor = .black,
        gradientStyle: WatchfaceBackgroundGradientStyle = .vertical,
        dimOpacity: Double = 0.25,
        photoZoom: Double = 1.0,
        photoOffsetY: Int = 0,
        photoBlur: Double = 0.0,
        timeLayout: WatchfaceTimeLayout = .horizontal,
        fontStyle: WatchfaceFontStyle = .rounded,
        fontWeight: WatchfaceFontWeight = .bold,
        use12Hour: Bool = false,
        showAmPm: Bool = false,
        showSeconds: Bool = false,
        secondsStyle: WatchfaceSecondsStyle = .compact,
        secondsMotion: WatchfaceSecondsMotion = .ticking,
        secondsColor: WatchfaceRGBColor? = nil,
        timeSeparator: WatchfaceTimeSeparator = .colon,
        blinkSeparator: Bool = false,
        timeColor: WatchfaceRGBColor = .white,
        minuteColor: WatchfaceRGBColor? = nil,
        accentColor: WatchfaceRGBColor = .cyan,
        timeY: Int = 148,
        timeSize: Int = 58,
        textShadow: Bool = false,
        showDate: Bool = true,
        dateFormat: WatchfaceDateFormat = .weekdayDayMonthName,
        dateLanguage: WatchfaceDateLanguage = .italian,
        dateColor: WatchfaceRGBColor = .cyan,
        dateY: Int = 216,
        dateSize: Int = 18,
        customLabel: String = "",
        customLabelColor: WatchfaceRGBColor = .softGray,
        customLabelY: Int = 76,
        customLabelSize: Int = 13,
        showBluetoothOffIcon: Bool = true,
        showDndIcon: Bool = false,
        showLockIcon: Bool = false,
        statusColor: WatchfaceRGBColor = .softGray,
        statusY: Int = 46,
        slots: [WatchfaceMetricSlot] = WatchfaceDesign.defaultGridSlots(),
        enableAOD: Bool = true,
        aodBrightness: Double = 0.55,
        aodShowDate: Bool = true
    ) {
        self.title = title
        self.backgroundMode = backgroundMode
        self.backgroundColor = backgroundColor
        self.backgroundBottomColor = backgroundBottomColor
        self.gradientStyle = gradientStyle
        self.dimOpacity = dimOpacity
        self.photoZoom = photoZoom
        self.photoOffsetY = photoOffsetY
        self.photoBlur = photoBlur
        self.timeLayout = timeLayout
        self.fontStyle = fontStyle
        self.fontWeight = fontWeight
        self.use12Hour = use12Hour
        self.showAmPm = showAmPm
        self.showSeconds = showSeconds
        self.secondsStyle = secondsStyle
        self.secondsMotion = secondsMotion
        self.secondsColor = secondsColor
        self.timeSeparator = timeSeparator
        self.blinkSeparator = blinkSeparator
        self.timeColor = timeColor
        self.minuteColor = minuteColor
        self.accentColor = accentColor
        self.timeY = timeY
        self.timeSize = timeSize
        self.textShadow = textShadow
        self.showDate = showDate
        self.dateFormat = dateFormat
        self.dateLanguage = dateLanguage
        self.dateColor = dateColor
        self.dateY = dateY
        self.dateSize = dateSize
        self.customLabel = customLabel
        self.customLabelColor = customLabelColor
        self.customLabelY = customLabelY
        self.customLabelSize = customLabelSize
        self.showBluetoothOffIcon = showBluetoothOffIcon
        self.showDndIcon = showDndIcon
        self.showLockIcon = showLockIcon
        self.statusColor = statusColor
        self.statusY = statusY
        self.slots = slots
        self.enableAOD = enableAOD
        self.aodBrightness = aodBrightness
        self.aodShowDate = aodShowDate
    }

    public func normalized() -> WatchfaceDesign {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeTitle = trimmedTitle.isEmpty ? "Dialcraft Custom" : trimmedTitle
        let safeLabel = String(customLabel.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))

        var normalizedSlots: [WatchfaceMetricSlot] = (0..<4).map { idx in
            let existing = slots.first(where: { $0.id == idx })
                ?? WatchfaceMetricSlot(id: idx, kind: .none, x: 106, y: 340, size: 22)
            return WatchfaceMetricSlot(
                id: idx,
                kind: existing.kind,
                style: existing.kind.supportsProgressGraphic ? existing.style : .numberWithIcon,
                color: existing.color,
                x: clamp(existing.x, min: 28, max: Self.width - 28),
                y: clamp(existing.y, min: 48, max: Self.height - 48),
                size: clamp(existing.size, min: 14, max: 76)
            )
        }
        // Mantieni ordinati 0..3
        normalizedSlots.sort { $0.id < $1.id }

        return WatchfaceDesign(
            title: safeTitle,
            backgroundMode: backgroundMode,
            backgroundColor: backgroundColor,
            backgroundBottomColor: backgroundBottomColor,
            gradientStyle: gradientStyle,
            dimOpacity: min(0.8, max(0.0, dimOpacity)),
            photoZoom: min(2.5, max(1.0, photoZoom)),
            photoOffsetY: clamp(photoOffsetY, min: -120, max: 120),
            photoBlur: min(12.0, max(0.0, photoBlur)),
            timeLayout: timeLayout,
            fontStyle: fontStyle,
            fontWeight: fontWeight,
            use12Hour: use12Hour,
            showAmPm: showAmPm,
            showSeconds: showSeconds,
            secondsStyle: secondsStyle,
            secondsMotion: secondsMotion,
            secondsColor: secondsColor,
            timeSeparator: timeSeparator,
            blinkSeparator: blinkSeparator,
            timeColor: timeColor,
            minuteColor: minuteColor,
            accentColor: accentColor,
            timeY: clamp(timeY, min: 64, max: 430),
            timeSize: clamp(timeSize, min: 28, max: 82),
            textShadow: textShadow,
            showDate: showDate,
            dateFormat: dateFormat,
            dateLanguage: dateLanguage,
            dateColor: dateColor,
            dateY: clamp(dateY, min: 40, max: 468),
            dateSize: clamp(dateSize, min: 12, max: 28),
            customLabel: safeLabel,
            customLabelColor: customLabelColor,
            customLabelY: clamp(customLabelY, min: 34, max: 480),
            customLabelSize: clamp(customLabelSize, min: 10, max: 24),
            showBluetoothOffIcon: showBluetoothOffIcon,
            showDndIcon: showDndIcon,
            showLockIcon: showLockIcon,
            statusColor: statusColor,
            statusY: clamp(statusY, min: 26, max: 492),
            slots: normalizedSlots,
            enableAOD: enableAOD,
            aodBrightness: min(0.85, max(0.35, aodBrightness)),
            aodShowDate: aodShowDate
        )
    }

    public func updating(
        title: String? = nil,
        backgroundMode: WatchfaceBackgroundMode? = nil,
        backgroundColor: WatchfaceRGBColor? = nil,
        backgroundBottomColor: WatchfaceRGBColor? = nil,
        gradientStyle: WatchfaceBackgroundGradientStyle? = nil,
        dimOpacity: Double? = nil,
        photoZoom: Double? = nil,
        photoOffsetY: Int? = nil,
        photoBlur: Double? = nil,
        timeLayout: WatchfaceTimeLayout? = nil,
        fontStyle: WatchfaceFontStyle? = nil,
        fontWeight: WatchfaceFontWeight? = nil,
        use12Hour: Bool? = nil,
        showAmPm: Bool? = nil,
        showSeconds: Bool? = nil,
        secondsStyle: WatchfaceSecondsStyle? = nil,
        secondsMotion: WatchfaceSecondsMotion? = nil,
        secondsColor: WatchfaceRGBColor?? = nil,
        timeSeparator: WatchfaceTimeSeparator? = nil,
        blinkSeparator: Bool? = nil,
        timeColor: WatchfaceRGBColor? = nil,
        minuteColor: WatchfaceRGBColor?? = nil,
        accentColor: WatchfaceRGBColor? = nil,
        timeY: Int? = nil,
        timeSize: Int? = nil,
        textShadow: Bool? = nil,
        showDate: Bool? = nil,
        dateFormat: WatchfaceDateFormat? = nil,
        dateLanguage: WatchfaceDateLanguage? = nil,
        dateColor: WatchfaceRGBColor? = nil,
        dateY: Int? = nil,
        dateSize: Int? = nil,
        customLabel: String? = nil,
        customLabelColor: WatchfaceRGBColor? = nil,
        customLabelY: Int? = nil,
        customLabelSize: Int? = nil,
        showBluetoothOffIcon: Bool? = nil,
        showDndIcon: Bool? = nil,
        showLockIcon: Bool? = nil,
        statusColor: WatchfaceRGBColor? = nil,
        statusY: Int? = nil,
        slots: [WatchfaceMetricSlot]? = nil,
        enableAOD: Bool? = nil,
        aodBrightness: Double? = nil,
        aodShowDate: Bool? = nil
    ) -> WatchfaceDesign {
        WatchfaceDesign(
            title: title ?? self.title,
            backgroundMode: backgroundMode ?? self.backgroundMode,
            backgroundColor: backgroundColor ?? self.backgroundColor,
            backgroundBottomColor: backgroundBottomColor ?? self.backgroundBottomColor,
            gradientStyle: gradientStyle ?? self.gradientStyle,
            dimOpacity: dimOpacity ?? self.dimOpacity,
            photoZoom: photoZoom ?? self.photoZoom,
            photoOffsetY: photoOffsetY ?? self.photoOffsetY,
            photoBlur: photoBlur ?? self.photoBlur,
            timeLayout: timeLayout ?? self.timeLayout,
            fontStyle: fontStyle ?? self.fontStyle,
            fontWeight: fontWeight ?? self.fontWeight,
            use12Hour: use12Hour ?? self.use12Hour,
            showAmPm: showAmPm ?? self.showAmPm,
            showSeconds: showSeconds ?? self.showSeconds,
            secondsStyle: secondsStyle ?? self.secondsStyle,
            secondsMotion: secondsMotion ?? self.secondsMotion,
            secondsColor: secondsColor ?? self.secondsColor,
            timeSeparator: timeSeparator ?? self.timeSeparator,
            blinkSeparator: blinkSeparator ?? self.blinkSeparator,
            timeColor: timeColor ?? self.timeColor,
            minuteColor: minuteColor ?? self.minuteColor,
            accentColor: accentColor ?? self.accentColor,
            timeY: timeY ?? self.timeY,
            timeSize: timeSize ?? self.timeSize,
            textShadow: textShadow ?? self.textShadow,
            showDate: showDate ?? self.showDate,
            dateFormat: dateFormat ?? self.dateFormat,
            dateLanguage: dateLanguage ?? self.dateLanguage,
            dateColor: dateColor ?? self.dateColor,
            dateY: dateY ?? self.dateY,
            dateSize: dateSize ?? self.dateSize,
            customLabel: customLabel ?? self.customLabel,
            customLabelColor: customLabelColor ?? self.customLabelColor,
            customLabelY: customLabelY ?? self.customLabelY,
            customLabelSize: customLabelSize ?? self.customLabelSize,
            showBluetoothOffIcon: showBluetoothOffIcon ?? self.showBluetoothOffIcon,
            showDndIcon: showDndIcon ?? self.showDndIcon,
            showLockIcon: showLockIcon ?? self.showLockIcon,
            statusColor: statusColor ?? self.statusColor,
            statusY: statusY ?? self.statusY,
            slots: slots ?? self.slots,
            enableAOD: enableAOD ?? self.enableAOD,
            aodBrightness: aodBrightness ?? self.aodBrightness,
            aodShowDate: aodShowDate ?? self.aodShowDate
        )
    }

    public func updatingSlot(_ updated: WatchfaceMetricSlot) -> WatchfaceDesign {
        let next = slots.map { $0.id == updated.id ? updated : $0 }
        return updating(slots: next)
    }

    public func applyCenteredLayout() -> WatchfaceDesign {
        let ys = [294, 344, 394, 444]
        let next = slots.enumerated().map { idx, slot in
            slot.updating(x: 106, y: ys[min(idx, ys.count - 1)], size: slot.style == .ring ? 52 : 20)
        }
        return updating(slots: next)
    }

    public func applyGrid2x2Layout() -> WatchfaceDesign {
        let coords = [(58, 304), (154, 304), (58, 388), (154, 388)]
        let next = slots.enumerated().map { idx, slot in
            let pt = coords[min(idx, coords.count - 1)]
            return slot.updating(x: pt.0, y: pt.1, size: slot.style == .ring ? 56 : 18)
        }
        return updating(slots: next)
    }

    public func applyCompactBottomLayout() -> WatchfaceDesign {
        let coords = [(58, 362), (154, 362), (106, 424), (106, 464)]
        let next = slots.enumerated().map { idx, slot in
            let pt = coords[min(idx, coords.count - 1)]
            return slot.updating(x: pt.0, y: pt.1, size: slot.style == .ring ? 48 : 18)
        }
        return updating(slots: next)
    }

    public static func defaultGridSlots() -> [WatchfaceMetricSlot] {
        [
            WatchfaceMetricSlot(id: 0, kind: .steps, style: .ring, color: .mint, x: 58, y: 304, size: 56),
            WatchfaceMetricSlot(id: 1, kind: .battery, style: .ring, color: .amber, x: 154, y: 304, size: 56),
            WatchfaceMetricSlot(id: 2, kind: .heartRate, style: .numberWithIcon, color: .coral, x: 58, y: 388, size: 18),
            WatchfaceMetricSlot(id: 3, kind: .calories, style: .numberWithIcon, color: .orange, x: 154, y: 388, size: 18),
        ]
    }

    public var weekdaysShort: [String] {
        dateLanguage == .italian ? Self.italianWeekdaysShort : Self.englishWeekdaysShort
    }

    public var monthsShort: [String] {
        dateLanguage == .italian ? Self.italianMonthsShort : Self.englishMonthsShort
    }

    public var formattedSampleDate: String {
        switch dateFormat {
        case .weekdayDayMonthName:
            return dateLanguage == .italian ? "MER 25 DIC" : "WED 25 DEC"
        case .weekdayDayMonthNum:
            return dateLanguage == .italian ? "MER 25/12" : "WED 25/12"
        case .dayMonthNum:
            return "25/12"
        case .dayMonthName:
            return dateLanguage == .italian ? "25 DIC" : "25 DEC"
        case .fullNumeric:
            return "25.12.2026"
        case .weekdayOnly:
            return dateLanguage == .italian ? "MER" : "WED"
        }
    }

    // MARK: - Preset pronti all'uso (6 stili curati)

    public static let oceanDigital = WatchfaceDesign(
        title: "Ocean Digital",
        backgroundMode: .gradient,
        backgroundColor: .deepOcean,
        backgroundBottomColor: .black,
        gradientStyle: .vertical,
        timeLayout: .horizontal,
        fontStyle: .rounded,
        fontWeight: .bold,
        timeColor: .white,
        accentColor: .cyan,
        timeY: 146,
        timeSize: 58,
        dateColor: .cyan,
        dateY: 212,
        slots: defaultGridSlots()
    )

    public static let minimalOLED = WatchfaceDesign(
        title: "Minimal OLED",
        backgroundMode: .solid,
        backgroundColor: .black,
        backgroundBottomColor: .black,
        timeLayout: .stacked,
        fontStyle: .monospaced,
        fontWeight: .bold,
        timeColor: .white,
        minuteColor: .cyan,
        accentColor: .cyan,
        timeY: 196,
        timeSize: 72,
        dateFormat: .weekdayDayMonthNum,
        dateColor: .softGray,
        dateY: 326,
        showBluetoothOffIcon: false,
        slots: [
            WatchfaceMetricSlot(id: 0, kind: .battery, style: .bar, color: .mint, x: 106, y: 392, size: 18),
            WatchfaceMetricSlot(id: 1, kind: .none, x: 106, y: 420, size: 18),
            WatchfaceMetricSlot(id: 2, kind: .none, x: 106, y: 440, size: 18),
            WatchfaceMetricSlot(id: 3, kind: .none, x: 106, y: 460, size: 18),
        ],
        enableAOD: true,
        aodBrightness: 0.45,
        aodShowDate: false
    )

    public static let fitnessPro = WatchfaceDesign(
        title: "Fitness Pro",
        backgroundMode: .gradient,
        backgroundColor: WatchfaceRGBColor(hex: 0x1A102B),
        backgroundBottomColor: .black,
        gradientStyle: .diagonal,
        timeLayout: .horizontal,
        fontStyle: .condensed,
        fontWeight: .heavy,
        showSeconds: true,
        timeColor: .white,
        accentColor: .coral,
        timeY: 124,
        timeSize: 42,
        dateFormat: .weekdayDayMonthNum,
        dateColor: .amber,
        dateY: 176,
        slots: [
            WatchfaceMetricSlot(id: 0, kind: .steps, style: .ring, color: .mint, x: 58, y: 266, size: 58),
            WatchfaceMetricSlot(id: 1, kind: .calories, style: .ring, color: .orange, x: 154, y: 266, size: 58),
            WatchfaceMetricSlot(id: 2, kind: .heartRate, style: .bar, color: .coral, x: 106, y: 356, size: 18),
            WatchfaceMetricSlot(id: 3, kind: .standing, style: .bar, color: .cyan, x: 106, y: 418, size: 18),
        ]
    )

    public static let classicAnalog = WatchfaceDesign(
        title: "Classic Analog",
        backgroundMode: .gradient,
        backgroundColor: WatchfaceRGBColor(hex: 0x111827),
        backgroundBottomColor: .black,
        gradientStyle: .radial,
        timeLayout: .analog,
        fontStyle: .serif,
        fontWeight: .semibold,
        showSeconds: true,
        timeColor: .white,
        accentColor: .gold,
        timeY: 196,
        timeSize: 48,
        dateFormat: .weekdayDayMonthName,
        dateColor: .softGray,
        dateY: 342,
        customLabel: "CLASSIC",
        customLabelColor: .gold,
        customLabelY: 78,
        customLabelSize: 12,
        slots: [
            WatchfaceMetricSlot(id: 0, kind: .battery, style: .numberWithIcon, color: .gold, x: 64, y: 404, size: 18),
            WatchfaceMetricSlot(id: 1, kind: .steps, style: .numberWithIcon, color: .softGray, x: 148, y: 404, size: 18),
            WatchfaceMetricSlot(id: 2, kind: .none, x: 106, y: 440, size: 18),
            WatchfaceMetricSlot(id: 3, kind: .none, x: 106, y: 460, size: 18),
        ]
    )

    public static let meteoSalute = WatchfaceDesign(
        title: "Weather & Health",
        backgroundMode: .gradient,
        backgroundColor: WatchfaceRGBColor(hex: 0x0C2233),
        backgroundBottomColor: WatchfaceRGBColor(hex: 0x09131C),
        gradientStyle: .vertical,
        timeLayout: .hybrid,
        fontStyle: .rounded,
        fontWeight: .bold,
        timeColor: .white,
        accentColor: .cyan,
        timeY: 170,
        timeSize: 30,
        dateFormat: .dayMonthName,
        dateColor: .softGray,
        dateY: 288,
        slots: [
            WatchfaceMetricSlot(id: 0, kind: .weather, style: .numberWithIcon, color: .amber, x: 62, y: 346, size: 32),
            WatchfaceMetricSlot(id: 1, kind: .temperature, style: .numberWithIcon, color: .white, x: 144, y: 346, size: 22),
            WatchfaceMetricSlot(id: 2, kind: .spo2, style: .ring, color: .cyan, x: 58, y: 422, size: 50),
            WatchfaceMetricSlot(id: 3, kind: .sleepScore, style: .ring, color: .violet, x: 154, y: 422, size: 50),
        ]
    )

    public static let photoClean = WatchfaceDesign(
        title: "Photo Clean",
        backgroundMode: .photo,
        backgroundColor: .midnight,
        backgroundBottomColor: .black,
        dimOpacity: 0.30,
        timeLayout: .horizontal,
        fontStyle: .system,
        fontWeight: .bold,
        timeColor: .white,
        accentColor: .white,
        timeY: 142,
        timeSize: 58,
        textShadow: true,
        dateFormat: .weekdayDayMonthName,
        dateColor: .white,
        dateY: 204,
        slots: [
            WatchfaceMetricSlot(id: 0, kind: .steps, style: .numberWithIcon, color: .white, x: 64, y: 392, size: 18),
            WatchfaceMetricSlot(id: 1, kind: .battery, style: .numberWithIcon, color: .white, x: 148, y: 392, size: 18),
            WatchfaceMetricSlot(id: 2, kind: .none, x: 106, y: 430, size: 18),
            WatchfaceMetricSlot(id: 3, kind: .none, x: 106, y: 450, size: 18),
        ]
    )

    public static let allPresets: [WatchfaceDesign] = [
        .oceanDigital, .minimalOLED, .fitnessPro, .classicAnalog, .meteoSalute, .photoClean,
    ]

    public var effectiveSecondsColor: WatchfaceRGBColor {
        secondsColor ?? accentColor
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            title: try c.decode(String.self, forKey: .title),
            backgroundMode: try c.decode(WatchfaceBackgroundMode.self, forKey: .backgroundMode),
            backgroundColor: try c.decode(WatchfaceRGBColor.self, forKey: .backgroundColor),
            backgroundBottomColor: try c.decode(WatchfaceRGBColor.self, forKey: .backgroundBottomColor),
            gradientStyle: try c.decode(WatchfaceBackgroundGradientStyle.self, forKey: .gradientStyle),
            dimOpacity: try c.decode(Double.self, forKey: .dimOpacity),
            photoZoom: try c.decode(Double.self, forKey: .photoZoom),
            photoOffsetY: try c.decode(Int.self, forKey: .photoOffsetY),
            photoBlur: try c.decode(Double.self, forKey: .photoBlur),
            timeLayout: try c.decode(WatchfaceTimeLayout.self, forKey: .timeLayout),
            fontStyle: try c.decode(WatchfaceFontStyle.self, forKey: .fontStyle),
            fontWeight: try c.decode(WatchfaceFontWeight.self, forKey: .fontWeight),
            use12Hour: try c.decode(Bool.self, forKey: .use12Hour),
            showAmPm: try c.decode(Bool.self, forKey: .showAmPm),
            showSeconds: try c.decode(Bool.self, forKey: .showSeconds),
            secondsStyle: try c.decodeIfPresent(WatchfaceSecondsStyle.self, forKey: .secondsStyle) ?? .compact,
            secondsMotion: try c.decodeIfPresent(WatchfaceSecondsMotion.self, forKey: .secondsMotion) ?? .ticking,
            secondsColor: try c.decodeIfPresent(WatchfaceRGBColor.self, forKey: .secondsColor),
            timeSeparator: try c.decode(WatchfaceTimeSeparator.self, forKey: .timeSeparator),
            blinkSeparator: try c.decode(Bool.self, forKey: .blinkSeparator),
            timeColor: try c.decode(WatchfaceRGBColor.self, forKey: .timeColor),
            minuteColor: try c.decodeIfPresent(WatchfaceRGBColor.self, forKey: .minuteColor),
            accentColor: try c.decode(WatchfaceRGBColor.self, forKey: .accentColor),
            timeY: try c.decode(Int.self, forKey: .timeY),
            timeSize: try c.decode(Int.self, forKey: .timeSize),
            textShadow: try c.decode(Bool.self, forKey: .textShadow),
            showDate: try c.decode(Bool.self, forKey: .showDate),
            dateFormat: try c.decode(WatchfaceDateFormat.self, forKey: .dateFormat),
            dateLanguage: try c.decode(WatchfaceDateLanguage.self, forKey: .dateLanguage),
            dateColor: try c.decode(WatchfaceRGBColor.self, forKey: .dateColor),
            dateY: try c.decode(Int.self, forKey: .dateY),
            dateSize: try c.decode(Int.self, forKey: .dateSize),
            customLabel: try c.decode(String.self, forKey: .customLabel),
            customLabelColor: try c.decode(WatchfaceRGBColor.self, forKey: .customLabelColor),
            customLabelY: try c.decode(Int.self, forKey: .customLabelY),
            customLabelSize: try c.decode(Int.self, forKey: .customLabelSize),
            showBluetoothOffIcon: try c.decode(Bool.self, forKey: .showBluetoothOffIcon),
            showDndIcon: try c.decode(Bool.self, forKey: .showDndIcon),
            showLockIcon: try c.decode(Bool.self, forKey: .showLockIcon),
            statusColor: try c.decode(WatchfaceRGBColor.self, forKey: .statusColor),
            statusY: try c.decode(Int.self, forKey: .statusY),
            slots: try c.decode([WatchfaceMetricSlot].self, forKey: .slots),
            enableAOD: try c.decode(Bool.self, forKey: .enableAOD),
            aodBrightness: try c.decode(Double.self, forKey: .aodBrightness),
            aodShowDate: try c.decode(Bool.self, forKey: .aodShowDate)
        )
    }

    private func clamp(_ value: Int, min lower: Int, max upper: Int) -> Int {
        Swift.min(upper, Swift.max(lower, value))
    }
}
