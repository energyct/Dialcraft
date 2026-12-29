import BandKit
import CoreGraphics
import UIKit

/// Helper di rendering modulari (`scale = 1.0`) per ora digitale/analogica, data, widget, anelli, barre e icone di stato.
enum WatchfacePartRenderers {
    static let canvasWidth = WatchfaceDesign.width
    static let canvasHeight = WatchfaceDesign.height

    struct TextMetrics {
        let cellWidth: Int
        let cellHeight: Int
        let font: UIFont
    }

    // MARK: - Fonts & Primitives

    static func resolveFont(style: WatchfaceFontStyle, weight: WatchfaceFontWeight, size: Int) -> UIFont {
        let pt = CGFloat(size)
        let uiWeight: UIFont.Weight
        switch weight {
        case .light: uiWeight = .light
        case .regular: uiWeight = .regular
        case .semibold: uiWeight = .semibold
        case .bold: uiWeight = .bold
        case .heavy: uiWeight = .heavy
        }

        if style == .condensed {
            let base = UIFont.systemFont(ofSize: pt, weight: uiWeight)
            if let desc = base.fontDescriptor.withSymbolicTraits(.traitCondensed) {
                return UIFont(descriptor: desc, size: pt)
            }
            return base
        }

        let design: UIFontDescriptor.SystemDesign
        switch style {
        case .system: design = .default
        case .rounded: design = .rounded
        case .monospaced: design = .monospaced
        case .serif: design = .serif
        case .condensed: design = .default
        }

        let base = UIFont.monospacedDigitSystemFont(ofSize: pt, weight: uiWeight)
        if let desc = base.fontDescriptor.withDesign(design) {
            return UIFont(descriptor: desc, size: pt)
        }
        return base
    }

    static func measureDigits(style: WatchfaceFontStyle, weight: WatchfaceFontWeight, size: Int) -> TextMetrics {
        let font = resolveFont(style: style, weight: weight, size: size)
        let maxW = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]
            .map { measureWidth($0, font: font) }
            .max() ?? CGFloat(size) * 0.6
        let sampleH = ("0" as NSString).size(withAttributes: [.font: font]).height
        return TextMetrics(cellWidth: max(6, Int(ceil(maxW))), cellHeight: max(10, Int(ceil(sampleH))), font: font)
    }

    static func measureWidth(_ text: String, font: UIFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    static func uiColor(_ color: WatchfaceRGBColor, alpha: CGFloat = 1.0) -> UIColor {
        UIColor(
            red: CGFloat(color.red) / 255.0,
            green: CGFloat(color.green) / 255.0,
            blue: CGFloat(color.blue) / 255.0,
            alpha: alpha
        )
    }

    static func makeRenderer(opaque: Bool, size: CGSize) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = opaque
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format)
    }

    static func toRawImage(_ image: UIImage) throws -> RawImage {
        guard let cgImage = image.cgImage else {
            throw WatchfaceCompilerError.invalidImageDimensions(width: 0, height: 0)
        }
        let width = cgImage.width
        let height = cgImage.height
        guard (1...2048).contains(width), (1...2048).contains(height) else {
            throw WatchfaceCompilerError.invalidImageDimensions(width: width, height: height)
        }
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo
        ) else {
            throw WatchfaceCompilerError.invalidImageDimensions(width: width, height: height)
        }
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var i = 0
        while i + 3 < buffer.count {
            let a = Int(buffer[i + 3])
            if a > 0 && a < 255 {
                buffer[i] = UInt8(min(255, (Int(buffer[i]) * 255 + a / 2) / a))
                buffer[i + 1] = UInt8(min(255, (Int(buffer[i + 1]) * 255 + a / 2) / a))
                buffer[i + 2] = UInt8(min(255, (Int(buffer[i + 2]) * 255 + a / 2) / a))
            } else if a == 0 {
                buffer[i] = 0; buffer[i + 1] = 0; buffer[i + 2] = 0
            }
            i += 4
        }
        return try RawImage(width: width, height: height, rgba: buffer)
    }

    static func renderGlyphFrames(
        glyphs: [String],
        font: UIFont,
        color: UIColor,
        width: Int,
        height: Int,
        shadow: Bool
    ) throws -> [RawImage] {
        try glyphs.map { try renderTextImage($0, font: font, color: color, width: width, height: height, shadow: shadow) }
    }

    static func renderTextImage(
        _ text: String,
        font: UIFont,
        color: UIColor,
        width: Int,
        height: Int,
        shadow: Bool
    ) throws -> RawImage {
        let size = CGSize(width: width, height: height)
        let img = makeRenderer(opaque: false, size: size).image { ctx in
            guard !text.isEmpty else { return }
            if shadow {
                ctx.cgContext.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.75).cgColor)
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let measured = (text as NSString).size(withAttributes: attrs)
            let point = CGPoint(x: (size.width - measured.width) / 2, y: (size.height - measured.height) / 2)
            (text as NSString).draw(at: point, withAttributes: attrs)
        }
        return try toRawImage(img)
    }

    // MARK: - Digital Time

    static func appendDigitalTime(
        design: WatchfaceDesign,
        isAOD: Bool,
        colorScale: Double,
        into parts: inout [WatchfacePart]
    ) throws {
        let shadow = design.textShadow && !isAOD
        let hrColor = uiColor(isAOD ? design.timeColor.dimmed(by: colorScale) : design.timeColor)
        let minRGB = design.minuteColor ?? design.timeColor
        let minColor = uiColor(isAOD ? minRGB.dimmed(by: colorScale) : minRGB)
        let secColor = uiColor(isAOD ? design.effectiveSecondsColor.dimmed(by: colorScale) : design.effectiveSecondsColor)
        let sepChar = design.timeSeparator.rawValue
        let includeSec = design.showSeconds && !isAOD && design.timeLayout == .horizontal
        let inlineSec = includeSec && design.secondsStyle == .inline

        // Auto-adattamento dimensione per evitare tagli laterali sui 212 px quando HH:MM:SS e' attivo.
        let fitSize = computeFittedTimeSize(design: design, includeInlineSec: inlineSec, includeCompactSec: includeSec && !inlineSec, sepChar: sepChar)
        let metrics = measureDigits(style: design.fontStyle, weight: design.fontWeight, size: fitSize)
        let hrFrames = try renderGlyphFrames(glyphs: ["0","1","2","3","4","5","6","7","8","9",""], font: metrics.font, color: hrColor, width: metrics.cellWidth, height: metrics.cellHeight, shadow: shadow)
        let minFrames = (design.minuteColor == nil) ? hrFrames : try renderGlyphFrames(glyphs: ["0","1","2","3","4","5","6","7","8","9",""], font: metrics.font, color: minColor, width: metrics.cellWidth, height: metrics.cellHeight, shadow: shadow)

        let hourValues = Array(Int32(0)...Int32(23))
        let h12TensChars = ["1", "0", "1", "0", "1"]
        let h12TensValues: [Int32] = [0, 1, 10, 13, 22]
        let h12OnesFrames = (0..<24).map { i -> RawImage in
            let digit = (i % 12 == 0) ? 12 : (i % 12)
            return hrFrames[digit % 10]
        }
        let h12TensFrames = h12TensChars.compactMap { Int($0).map { hrFrames[$0] } }

        func addHourDigits(x: Int, y: Int) {
            if design.use12Hour {
                parts.append(.list(x: x, y: y, source: .hourFull, values: h12TensValues, frames: h12TensFrames))
                parts.append(.list(x: x + metrics.cellWidth, y: y, source: .hourFull, values: hourValues, frames: h12OnesFrames))
            } else {
                parts.append(.number(x: x, y: y, source: .hourTens, digits: 1, align: .left, zeroPad: true, gap: 0, frames: hrFrames, unit: nil))
                parts.append(.number(x: x + metrics.cellWidth, y: y, source: .hourOnes, digits: 1, align: .left, zeroPad: true, gap: 0, frames: hrFrames, unit: nil))
            }
        }

        if design.timeLayout == .stacked {
            let gap = max(2, Int(Double(metrics.cellHeight) * 0.08))
            let startX = (canvasWidth - metrics.cellWidth * 2) / 2
            let showStackedSec = design.showSeconds && !isAOD
            let secMetrics = showStackedSec ? measureDigits(style: design.fontStyle, weight: design.fontWeight, size: max(18, Int(Double(fitSize) * 0.54))) : nil
            let totalH = metrics.cellHeight * 2 + gap + (secMetrics.map { $0.cellHeight + gap } ?? 0)
            let topY = design.timeY - totalH / 2
            let midY = topY + metrics.cellHeight + gap
            addHourDigits(x: startX, y: topY)
            parts.append(.number(x: startX, y: midY, source: .minuteTens, digits: 1, align: .left, zeroPad: true, gap: 0, frames: minFrames, unit: nil))
            parts.append(.number(x: startX + metrics.cellWidth, y: midY, source: .minuteOnes, digits: 1, align: .left, zeroPad: true, gap: 0, frames: minFrames, unit: nil))
            if let sm = secMetrics {
                let secFrames = try renderGlyphFrames(glyphs: ["0","1","2","3","4","5","6","7","8","9",""], font: sm.font, color: secColor, width: sm.cellWidth, height: sm.cellHeight, shadow: shadow)
                let secX = (canvasWidth - sm.cellWidth * 2) / 2
                let secY = midY + metrics.cellHeight + gap
                parts.append(.number(x: secX, y: secY, source: .secondTens, digits: 1, align: .left, zeroPad: true, gap: 0, frames: secFrames, unit: nil))
                parts.append(.number(x: secX + sm.cellWidth, y: secY, source: .secondOnes, digits: 1, align: .left, zeroPad: true, gap: 0, frames: secFrames, unit: nil))
            }
            return
        }

        let sepWidth = max(5, Int(ceil(measureWidth(sepChar == " " ? " " : sepChar, font: metrics.font))) + 1)
        let sepImage = try renderTextImage(sepChar.trimmingCharacters(in: .whitespaces), font: metrics.font, color: hrColor, width: sepWidth, height: metrics.cellHeight, shadow: shadow)
        let emptySep = try RawImage.solid(width: sepWidth, height: metrics.cellHeight, r: 0, g: 0, b: 0, a: 0)

        let secMetrics: TextMetrics?
        let secBlockW: Int
        if inlineSec {
            secMetrics = metrics
            secBlockW = sepWidth + metrics.cellWidth * 2
        } else if includeSec {
            let sm = measureDigits(style: design.fontStyle, weight: design.fontWeight, size: max(14, Int(Double(fitSize) * 0.56)))
            secMetrics = sm
            secBlockW = 4 + sm.cellWidth * 2
        } else {
            secMetrics = nil
            secBlockW = 0
        }

        let totalW = metrics.cellWidth * 4 + sepWidth + secBlockW
        var cursorX = (canvasWidth - totalW) / 2
        let topY = design.timeY - metrics.cellHeight / 2

        addHourDigits(x: cursorX, y: topY)
        cursorX += metrics.cellWidth * 2

        if design.blinkSeparator && !isAOD && !sepChar.trimmingCharacters(in: .whitespaces).isEmpty {
            parts.append(.animation(x: cursorX, y: topY, intervalMs: 1000, repeatCount: 0, frames: [sepImage, emptySep]))
        } else {
            parts.append(.image(x: cursorX, y: topY, image: sepImage))
        }
        cursorX += sepWidth

        parts.append(.number(x: cursorX, y: topY, source: .minuteTens, digits: 1, align: .left, zeroPad: true, gap: 0, frames: minFrames, unit: nil))
        parts.append(.number(x: cursorX + metrics.cellWidth, y: topY, source: .minuteOnes, digits: 1, align: .left, zeroPad: true, gap: 0, frames: minFrames, unit: nil))
        cursorX += metrics.cellWidth * 2

        if let sm = secMetrics {
            let secFrames = try renderGlyphFrames(glyphs: ["0","1","2","3","4","5","6","7","8","9",""], font: sm.font, color: secColor, width: sm.cellWidth, height: sm.cellHeight, shadow: shadow)
            if inlineSec {
                let secSepImage = try renderTextImage(sepChar.trimmingCharacters(in: .whitespaces), font: metrics.font, color: secColor, width: sepWidth, height: metrics.cellHeight, shadow: shadow)
                if design.blinkSeparator && !isAOD && !sepChar.trimmingCharacters(in: .whitespaces).isEmpty {
                    parts.append(.animation(x: cursorX, y: topY, intervalMs: 1000, repeatCount: 0, frames: [secSepImage, emptySep]))
                } else {
                    parts.append(.image(x: cursorX, y: topY, image: secSepImage))
                }
                cursorX += sepWidth
                parts.append(.number(x: cursorX, y: topY, source: .secondTens, digits: 1, align: .left, zeroPad: true, gap: 0, frames: secFrames, unit: nil))
                parts.append(.number(x: cursorX + sm.cellWidth, y: topY, source: .secondOnes, digits: 1, align: .left, zeroPad: true, gap: 0, frames: secFrames, unit: nil))
            } else {
                let secY = topY + metrics.cellHeight - sm.cellHeight - 3
                parts.append(.number(x: cursorX + 4, y: secY, source: .secondTens, digits: 1, align: .left, zeroPad: true, gap: 0, frames: secFrames, unit: nil))
                parts.append(.number(x: cursorX + 4 + sm.cellWidth, y: secY, source: .secondOnes, digits: 1, align: .left, zeroPad: true, gap: 0, frames: secFrames, unit: nil))
            }
        }

        if design.use12Hour && design.showAmPm && !isAOD {
            let apFont = resolveFont(style: design.fontStyle, weight: .semibold, size: max(10, Int(Double(fitSize) * 0.24)))
            let apW = max(24, Int(ceil(measureWidth("PM", font: apFont))) + 4)
            let apH = max(12, Int(ceil(("AM" as NSString).size(withAttributes: [.font: apFont]).height)))
            let apFrames = try renderGlyphFrames(glyphs: ["AM", "PM"], font: apFont, color: uiColor(design.accentColor), width: apW, height: apH, shadow: shadow)
            parts.append(.list(x: (canvasWidth - apW) / 2, y: topY + metrics.cellHeight + 2, source: .ampm, values: [0, 1], frames: apFrames))
        }
    }

    static func computeFittedTimeSize(design: WatchfaceDesign, includeInlineSec: Bool, includeCompactSec: Bool, sepChar: String) -> Int {
        guard design.timeLayout == .horizontal || design.timeLayout == .hybrid else {
            return design.timeSize
        }
        var size = design.timeSize
        let maxTotalWidth = canvasWidth - 10
        while size > 24 {
            let m = measureDigits(style: design.fontStyle, weight: design.fontWeight, size: size)
            let sepW = max(5, Int(ceil(measureWidth(sepChar == " " ? " " : sepChar, font: m.font))) + 1)
            let totalW: Int
            if includeInlineSec {
                totalW = m.cellWidth * 6 + sepW * 2
            } else if includeCompactSec {
                let sm = measureDigits(style: design.fontStyle, weight: design.fontWeight, size: max(14, Int(Double(size) * 0.56)))
                totalW = m.cellWidth * 4 + sepW + 4 + sm.cellWidth * 2
            } else {
                totalW = m.cellWidth * 4 + sepW
            }
            if totalW <= maxTotalWidth { break }
            size -= 2
        }
        return size
    }

    // MARK: - Analog Dial & Hands

    static func appendAnalogTime(
        design: WatchfaceDesign,
        isAOD: Bool,
        colorScale: Double,
        into parts: inout [WatchfacePart]
    ) throws {
        let dia = 186
        let cx = canvasWidth / 2
        let cy = design.timeY
        let primary = uiColor(isAOD ? design.timeColor.dimmed(by: colorScale) : design.timeColor)
        let accent = uiColor(isAOD ? design.accentColor.dimmed(by: colorScale) : design.accentColor)

        let dialUI = renderDialImage(diameter: dia, primary: primary, accent: accent, includeMinor: !isAOD)
        parts.append(.image(x: cx - dia / 2, y: cy - dia / 2, image: try toRawImage(dialUI)))

        if design.timeLayout == .hybrid {
            var mini = design.updating(
                timeLayout: .horizontal,
                showAmPm: false,
                showSeconds: false,
                timeY: cy + 44,
                timeSize: min(30, max(20, design.timeSize))
            )
            if isAOD { mini = mini.updating(blinkSeparator: false) }
            try appendDigitalTime(design: mini, isAOD: isAOD, colorScale: colorScale, into: &parts)
        }

        let hourLen = 50
        let hourHand = try renderHandImage(length: hourLen, tail: 10, width: 7, color: primary, hubSize: 10)
        parts.append(.hand(x: cx - hourHand.pivotX, y: cy - hourHand.pivotY, source: .hourFull, intervalMs: 1000, min: 0, max: 24, pivotX: Int16(hourHand.pivotX), pivotY: Int16(hourHand.pivotY), fromAngleTenths: 0, toAngleTenths: 7200, image: hourHand.raw))

        let minLen = 74
        let minHand = try renderHandImage(length: minLen, tail: 12, width: 5, color: primary, hubSize: 8)
        parts.append(.hand(x: cx - minHand.pivotX, y: cy - minHand.pivotY, source: .minuteFull, intervalMs: 1000, min: 0, max: 60, pivotX: Int16(minHand.pivotX), pivotY: Int16(minHand.pivotY), fromAngleTenths: 0, toAngleTenths: 3600, image: minHand.raw))

        if design.showSeconds && !isAOD {
            let secColor = uiColor(design.effectiveSecondsColor)
            let secHand = try renderHandImage(length: 80, tail: 16, width: 2, color: secColor, hubSize: 6)
            parts.append(.hand(x: cx - secHand.pivotX, y: cy - secHand.pivotY, source: .secondFull, intervalMs: design.secondsMotion.intervalMs, min: 0, max: 60, pivotX: Int16(secHand.pivotX), pivotY: Int16(secHand.pivotY), fromAngleTenths: 0, toAngleTenths: 3600, image: secHand.raw))
        }
    }

    static func renderDialImage(diameter: Int, primary: UIColor, accent: UIColor, includeMinor: Bool) -> UIImage {
        let size = CGSize(width: diameter, height: diameter)
        let r = CGFloat(diameter) / 2.0 - 4.0
        return makeRenderer(opaque: false, size: size).image { ctx in
            let cg = ctx.cgContext
            cg.translateBy(x: size.width / 2, y: size.height / 2)
            cg.setLineCap(.round)

            if includeMinor {
                cg.setStrokeColor(primary.withAlphaComponent(0.30).cgColor)
                cg.setLineWidth(1.5)
                for i in 0..<60 where i % 5 != 0 {
                    cg.saveGState()
                    cg.rotate(by: CGFloat(i) * .pi / 30.0)
                    cg.move(to: CGPoint(x: 0, y: -r))
                    cg.addLine(to: CGPoint(x: 0, y: -r + 5))
                    cg.strokePath()
                    cg.restoreGState()
                }
            }

            for i in 0..<12 {
                cg.saveGState()
                cg.rotate(by: CGFloat(i) * .pi / 6.0)
                let major = (i % 3 == 0)
                cg.setStrokeColor((major ? accent : primary.withAlphaComponent(0.85)).cgColor)
                cg.setLineWidth(major ? 3.5 : 2.2)
                cg.move(to: CGPoint(x: 0, y: -r))
                cg.addLine(to: CGPoint(x: 0, y: -r + (major ? 14 : 10)))
                cg.strokePath()
                cg.restoreGState()
            }
        }
    }

    static func renderHandImage(length: Int, tail: Int, width: Int, color: UIColor, hubSize: Int) throws -> (raw: RawImage, pivotX: Int, pivotY: Int) {
        let pad = 2
        let w = max(width, hubSize) + pad * 2
        let h = length + tail + pad * 2
        let px = w / 2
        let py = length + pad
        let img = makeRenderer(opaque: false, size: CGSize(width: w, height: h)).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(color.cgColor)
            let body = CGRect(x: CGFloat(px) - CGFloat(width) / 2, y: CGFloat(pad), width: CGFloat(width), height: CGFloat(length + tail))
            cg.addPath(UIBezierPath(roundedRect: body, cornerRadius: CGFloat(width) / 2).cgPath)
            cg.fillPath()
            let hubR = CGFloat(hubSize) / 2
            cg.fillEllipse(in: CGRect(x: CGFloat(px) - hubR, y: CGFloat(py) - hubR, width: hubR * 2, height: hubR * 2))
        }
        return (try toRawImage(img), px, py)
    }

    // MARK: - Date & Label

    static func appendDate(
        design: WatchfaceDesign,
        isAOD: Bool,
        colorScale: Double,
        into parts: inout [WatchfacePart]
    ) throws {
        let shadow = design.textShadow && !isAOD
        let color = uiColor(isAOD ? design.dateColor.dimmed(by: colorScale) : design.dateColor)
        let metrics = measureDigits(style: design.fontStyle, weight: .semibold, size: design.dateSize)
        let digitFrames = try renderGlyphFrames(glyphs: ["0","1","2","3","4","5","6","7","8","9",""], font: metrics.font, color: color, width: metrics.cellWidth, height: metrics.cellHeight, shadow: shadow)
        let wdW = Int(ceil(design.weekdaysShort.map { measureWidth($0, font: metrics.font) }.max() ?? 34)) + 2
        let wdFrames = try renderGlyphFrames(glyphs: design.weekdaysShort, font: metrics.font, color: color, width: wdW, height: metrics.cellHeight, shadow: shadow)
        let moW = Int(ceil(design.monthsShort.map { measureWidth($0, font: metrics.font) }.max() ?? 34)) + 2
        let moFrames = try renderGlyphFrames(glyphs: design.monthsShort, font: metrics.font, color: color, width: moW, height: metrics.cellHeight, shadow: shadow)
        let slashW = max(5, Int(ceil(measureWidth("/", font: metrics.font))) + 2)
        let dotW = max(4, Int(ceil(measureWidth(".", font: metrics.font))) + 2)
        let slashImg = try renderTextImage("/", font: metrics.font, color: color, width: slashW, height: metrics.cellHeight, shadow: shadow)
        let dotImg = try renderTextImage(".", font: metrics.font, color: color, width: dotW, height: metrics.cellHeight, shadow: shadow)
        let yearLabels = WatchfaceDesign.supportedYears.map(String.init)
        let yrW = Int(ceil(measureWidth("2026", font: metrics.font))) + 2
        let yrFrames = try renderGlyphFrames(glyphs: yearLabels, font: metrics.font, color: color, width: yrW, height: metrics.cellHeight, shadow: shadow)
        let topY = design.dateY - metrics.cellHeight / 2

        enum Token { case wd, day, monthNum, monthName, slash, dot, year, space(Int) }
        let tokens: [Token]
        switch design.dateFormat {
        case .weekdayDayMonthName: tokens = [.wd, .space(5), .day, .space(5), .monthName]
        case .weekdayDayMonthNum: tokens = [.wd, .space(5), .day, .slash, .monthNum]
        case .dayMonthNum: tokens = [.day, .slash, .monthNum]
        case .dayMonthName: tokens = [.day, .space(5), .monthName]
        case .fullNumeric: tokens = [.day, .dot, .monthNum, .dot, .year]
        case .weekdayOnly: tokens = [.wd]
        }

        let totalW = tokens.reduce(0) { acc, t in
            switch t {
            case .wd: return acc + wdW
            case .day, .monthNum: return acc + metrics.cellWidth * 2
            case .monthName: return acc + moW
            case .slash: return acc + slashW
            case .dot: return acc + dotW
            case .year: return acc + yrW
            case .space(let s): return acc + s
            }
        }
        var x = (canvasWidth - totalW) / 2
        for token in tokens {
            switch token {
            case .wd:
                parts.append(.list(x: x, y: topY, source: .weekday, values: [0,1,2,3,4,5,6], frames: wdFrames))
                x += wdW
            case .day:
                parts.append(.number(x: x, y: topY, source: .dayTens, digits: 1, align: .left, zeroPad: true, gap: 0, frames: digitFrames, unit: nil))
                parts.append(.number(x: x + metrics.cellWidth, y: topY, source: .dayOnes, digits: 1, align: .left, zeroPad: true, gap: 0, frames: digitFrames, unit: nil))
                x += metrics.cellWidth * 2
            case .monthNum:
                parts.append(.number(x: x, y: topY, source: .monthTens, digits: 1, align: .left, zeroPad: true, gap: 0, frames: digitFrames, unit: nil))
                parts.append(.number(x: x + metrics.cellWidth, y: topY, source: .monthOnes, digits: 1, align: .left, zeroPad: true, gap: 0, frames: digitFrames, unit: nil))
                x += metrics.cellWidth * 2
            case .monthName:
                parts.append(.list(x: x, y: topY, source: .monthFull, values: Array(Int32(1)...Int32(12)), frames: moFrames))
                x += moW
            case .slash:
                parts.append(.image(x: x, y: topY, image: slashImg))
                x += slashW
            case .dot:
                parts.append(.image(x: x, y: topY, image: dotImg))
                x += dotW
            case .year:
                parts.append(.list(x: x, y: topY, source: .year, values: WatchfaceDesign.supportedYears.map(Int32.init), frames: yrFrames))
                x += yrW
            case .space(let s):
                x += s
            }
        }
    }

    static func appendCustomLabel(design: WatchfaceDesign, into parts: inout [WatchfacePart]) throws {
        guard !design.customLabel.isEmpty else { return }
        let font = resolveFont(style: design.fontStyle, weight: .semibold, size: design.customLabelSize)
        let w = min(canvasWidth - 16, max(20, Int(ceil(measureWidth(design.customLabel, font: font))) + 8))
        let h = max(12, Int(ceil(("Ag" as NSString).size(withAttributes: [.font: font]).height)) + 4)
        let raw = try renderTextImage(design.customLabel, font: font, color: uiColor(design.customLabelColor), width: w, height: h, shadow: design.textShadow)
        parts.append(.image(x: (canvasWidth - w) / 2, y: design.customLabelY - h / 2, image: raw))
    }

    // MARK: - Metric Slots & Status Icons

    static func appendMetricSlot(_ slot: WatchfaceMetricSlot, design: WatchfaceDesign, into parts: inout [WatchfacePart]) throws {
        guard slot.kind != .none, let source = slot.kind.dataSource else { return }
        let color = uiColor(slot.color)

        if slot.kind == .weather {
            let s = max(20, min(52, slot.size))
            let frames = try WatchfaceIconPainter.weatherCodes.map { code -> RawImage in
                let img = makeRenderer(opaque: false, size: CGSize(width: s, height: s)).image { ctx in
                    WatchfaceIconPainter.drawWeather(code: code, in: ctx.cgContext, rect: CGRect(x: 0, y: 0, width: s, height: s), tint: nil)
                }
                return try toRawImage(img)
            }
            parts.append(.list(x: slot.x - s / 2, y: slot.y - s / 2, source: .weatherCondition, values: WatchfaceIconPainter.weatherCodes, frames: frames))
            return
        }

        if slot.style == .ring, let progressSrc = slot.kind.progressSource, let range = slot.kind.progressRange {
            let d = max(42, min(76, slot.size))
            let thick = max(4.0, CGFloat(d) * 0.10)
            let track = try renderRingFrame(diameter: d, thickness: thick, fraction: 1.0, color: color.withAlphaComponent(0.22))
            parts.append(.image(x: slot.x - d / 2, y: slot.y - d / 2, image: track))
            let steps = 20
            let frames = try (0...steps).map { i in try renderRingFrame(diameter: d, thickness: thick, fraction: CGFloat(i) / CGFloat(steps), color: color) }
            let values = makeProgressValues(min: range.min, max: range.max, steps: steps)
            parts.append(.list(x: slot.x - d / 2, y: slot.y - d / 2, source: progressSrc, values: values, frames: frames))
            let iconSize = max(12, Int(Double(d) * 0.28))
            let iconRaw = try renderMetricIcon(slot.kind, width: iconSize, height: iconSize, color: color)
            parts.append(.image(x: slot.x - iconSize / 2, y: slot.y - iconSize - 1, image: iconRaw))
            let numSize = max(10, Int(Double(d) * 0.24))
            try appendNumber(slot: slot, source: source, fontSize: numSize, design: design, x: slot.x, y: slot.y + 1, into: &parts)
            return
        }

        if slot.style == .bar, let progressSrc = slot.kind.progressSource, let range = slot.kind.progressRange {
            let barW = 148
            let barH = 8
            let track = try renderBarFrame(width: barW, height: barH, fraction: 1.0, color: color.withAlphaComponent(0.22))
            parts.append(.image(x: slot.x - barW / 2, y: slot.y + 6, image: track))
            let steps = 20
            let frames = try (0...steps).map { i in try renderBarFrame(width: barW, height: barH, fraction: CGFloat(i) / CGFloat(steps), color: color) }
            let values = makeProgressValues(min: range.min, max: range.max, steps: steps)
            parts.append(.list(x: slot.x - barW / 2, y: slot.y + 6, source: progressSrc, values: values, frames: frames))
            let iconSize = 14
            let iconRaw = try renderMetricIcon(slot.kind, width: iconSize, height: iconSize, color: color)
            parts.append(.image(x: slot.x - barW / 2, y: slot.y - 14, image: iconRaw))
            try appendNumber(slot: slot, source: source, fontSize: max(13, min(18, slot.size)), design: design, x: slot.x, y: slot.y - 18, into: &parts)
            return
        }

        let iconSize = max(13, Int(Double(slot.size) * 0.78))
        let iconW = slot.kind == .battery ? max(16, Int(Double(iconSize) * 1.3)) : iconSize
        let iconRaw = try renderMetricIcon(slot.kind, width: iconW, height: iconSize, color: color)
        let metrics = measureDigits(style: design.fontStyle, weight: .semibold, size: min(26, slot.size))
        parts.append(.image(x: slot.x - iconW / 2, y: slot.y - metrics.cellHeight / 2 - iconSize - 2, image: iconRaw))
        try appendNumber(slot: slot, source: source, fontSize: min(26, slot.size), design: design, x: slot.x, y: slot.y - metrics.cellHeight / 2, into: &parts)
    }

    private static func appendNumber(slot: WatchfaceMetricSlot, source: WatchfaceDataSource, fontSize: Int, design: WatchfaceDesign, x: Int, y: Int, into parts: inout [WatchfacePart]) throws {
        let color = uiColor(slot.color)
        let metrics = measureDigits(style: design.fontStyle, weight: .semibold, size: fontSize)
        let frames = try renderGlyphFrames(glyphs: ["0","1","2","3","4","5","6","7","8","9","-"], font: metrics.font, color: color, width: metrics.cellWidth, height: metrics.cellHeight, shadow: design.textShadow)
        let unitImg: RawImage?
        if let suffix = slot.kind.unitSuffix {
            let uw = max(8, Int(ceil(measureWidth(suffix, font: metrics.font))) + 2)
            unitImg = try renderTextImage(suffix, font: metrics.font, color: color, width: uw, height: metrics.cellHeight, shadow: design.textShadow)
        } else {
            unitImg = nil
        }
        parts.append(.number(x: x, y: y, source: source, digits: slot.kind.digitCount, align: .center, zeroPad: false, gap: 0, frames: frames, unit: unitImg))
    }

    static func renderMetricIcon(_ kind: WatchfaceMetricKind, width: Int, height: Int, color: UIColor) throws -> RawImage {
        let img = makeRenderer(opaque: false, size: CGSize(width: width, height: height)).image { ctx in
            WatchfaceIconPainter.drawMetric(kind, in: ctx.cgContext, rect: CGRect(x: 0, y: 0, width: width, height: height), color: color)
        }
        return try toRawImage(img)
    }

    static func renderRingFrame(diameter: Int, thickness: CGFloat, fraction: CGFloat, color: UIColor) throws -> RawImage {
        let size = CGSize(width: diameter, height: diameter)
        let img = makeRenderer(opaque: false, size: size).image { ctx in
            guard fraction > 0.001 else { return }
            let cg = ctx.cgContext
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = (min(size.width, size.height) - thickness) / 2 - 1
            cg.setStrokeColor(color.cgColor)
            cg.setLineWidth(thickness)
            cg.setLineCap(.round)
            let start: CGFloat = -.pi / 2
            let end = start + (.pi * 2 * min(1.0, fraction))
            cg.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
            cg.strokePath()
        }
        return try toRawImage(img)
    }

    static func renderBarFrame(width: Int, height: Int, fraction: CGFloat, color: UIColor) throws -> RawImage {
        let size = CGSize(width: width, height: height)
        let img = makeRenderer(opaque: false, size: size).image { ctx in
            guard fraction > 0.001 else { return }
            let w = max(CGFloat(height), CGFloat(width) * min(1.0, fraction))
            let rect = CGRect(x: 0, y: 0, width: w, height: CGFloat(height))
            ctx.cgContext.setFillColor(color.cgColor)
            ctx.cgContext.addPath(UIBezierPath(roundedRect: rect, cornerRadius: CGFloat(height) / 2).cgPath)
            ctx.cgContext.fillPath()
        }
        return try toRawImage(img)
    }

    static func appendStatusIcons(design: WatchfaceDesign, into parts: inout [WatchfacePart]) throws {
        var active: [(WatchfaceDataSource, [Int32], Bool, (CGContext, CGRect, UIColor) -> Void)] = []
        if design.showBluetoothOffIcon {
            active.append((.bluetoothStatus, [0, 1], true, WatchfaceIconPainter.drawBluetoothOff))
        }
        if design.showDndIcon {
            active.append((.dndStatus, [0, 1], false, WatchfaceIconPainter.drawDndMoon))
        }
        if design.showLockIcon {
            active.append((.lockStatus, [0, 1], false, WatchfaceIconPainter.drawLock))
        }
        guard !active.isEmpty else { return }
        let iconSize = 15
        let gap = 8
        let totalW = active.count * iconSize + (active.count - 1) * gap
        var x = (canvasWidth - totalW) / 2
        let y = design.statusY - iconSize / 2
        let color = uiColor(design.statusColor)
        let clear = try RawImage.solid(width: iconSize, height: iconSize, r: 0, g: 0, b: 0, a: 0)

        for (source, values, showWhenZero, drawFn) in active {
            let onImg = makeRenderer(opaque: false, size: CGSize(width: iconSize, height: iconSize)).image { ctx in
                drawFn(ctx.cgContext, CGRect(x: 0, y: 0, width: iconSize, height: iconSize), color)
            }
            let onRaw = try toRawImage(onImg)
            let frames = showWhenZero ? [onRaw, clear] : [clear, onRaw]
            parts.append(.list(x: x, y: y, source: source, values: values, frames: frames))
            x += iconSize + gap
        }
    }

    private static func makeProgressValues(min lo: Int, max hi: Int, steps: Int) -> [Int32] {
        var values: [Int32] = []
        values.reserveCapacity(steps + 1)
        let loDouble = Double(lo)
        let spanDouble = Double(hi - lo)
        let stepsDouble = Double(steps)
        for i in 0...steps {
            if i == 0 {
                values.append(Int32(Swift.min(0, lo)))
            } else {
                let raw = loDouble + (spanDouble * Double(i)) / stepsDouble - 1e-6
                values.append(Int32(ceil(raw)))
            }
        }
        return values
    }
}
