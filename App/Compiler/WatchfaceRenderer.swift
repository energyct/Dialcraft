import BandKit
import CoreGraphics
import Foundation
import UIKit

struct CompiledWatchfaceArtifact {
    let data: Data
    let info: WatchfaceFileInfo
    let preview: UIImage
}

/// Rasterizzatore CoreGraphics (scale = 1.0, pixel esatti `212 x 520`) per la Fase 3.
/// Produce immagini RGBA non premoltiplicate e invoca `WatchfaceContainerBuilder` in `BandKit`.
enum WatchfaceRenderer {
    static let canvasWidth = WatchfaceDesign.width
    static let canvasHeight = WatchfaceDesign.height
    static let canvasSize = CGSize(width: canvasWidth, height: canvasHeight)

    private struct TextMetrics {
        let cellWidth: Int
        let cellHeight: Int
        let font: UIFont
    }

    static func compile(design rawDesign: WatchfaceDesign, photo: UIImage?, id: String? = nil) throws -> CompiledWatchfaceArtifact {
        let design = rawDesign.normalized()
        let bgUIImage = renderBackgroundUIImage(design: design, photo: photo)
        let bgRaw = try toRawImage(bgUIImage)

        var parts: [WatchfacePart] = [.image(x: 0, y: 0, image: bgRaw)]
        try appendTimeParts(design: design, into: &parts)
        if design.showDate {
            try appendDateParts(design: design, into: &parts)
        }
        if design.showSteps {
            try appendStepsParts(design: design, into: &parts)
        }
        if design.showBattery {
            try appendBatteryParts(design: design, into: &parts)
        }

        let previewUIImage = renderPreviewImage(design: design, photo: photo)
        let previewRaw = try toRawImage(previewUIImage)
        let faceID = id ?? WatchfaceContainerBuilder.generateUniqueID()
        let binData = try WatchfaceContainerBuilder.build(
            id: faceID,
            title: design.title,
            preview: previewRaw,
            parts: parts
        )
        let info = try WatchfaceFileInfo.parse(binData)
        return CompiledWatchfaceArtifact(data: binData, info: info, preview: previewUIImage)
    }

    /// Anteprima pixel-esatta (`212 x 520`) usata sia nell'editor SwiftUI sia nel file `.bin`.
    static func renderPreviewImage(design rawDesign: WatchfaceDesign, photo: UIImage?) -> UIImage {
        let design = rawDesign.normalized()
        let bg = renderBackgroundUIImage(design: design, photo: photo)
        return makeRenderer(opaque: true).image { ctx in
            bg.draw(in: CGRect(origin: .zero, size: canvasSize))

            let timeFont = digitFont(size: design.timeSize, weight: .bold)
            let timeStr = "10:09"
            drawCenteredText(
                timeStr,
                font: timeFont,
                color: uiColor(design.timeColor),
                centerY: CGFloat(design.timeY)
            )

            if design.showDate {
                let dateFont = digitFont(size: design.dateSize, weight: .semibold)
                let dateStr = design.showWeekday ? "MER 25/12" : "25/12"
                drawCenteredText(
                    dateStr,
                    font: dateFont,
                    color: uiColor(design.dateColor),
                    centerY: CGFloat(design.dateY)
                )
            }

            if design.showSteps {
                let metrics = measureDigits(size: design.stepsSize, weight: .semibold)
                let iconSize = max(14, Int(round(Double(design.stepsSize) * 0.72)))
                let iconRect = CGRect(
                    x: (canvasWidth - iconSize) / 2,
                    y: design.stepsY - metrics.cellHeight / 2 - iconSize - 2,
                    width: iconSize,
                    height: iconSize
                )
                drawStepsIcon(in: ctx.cgContext, rect: iconRect, color: uiColor(design.stepsColor))
                drawCenteredText(
                    "7420",
                    font: metrics.font,
                    color: uiColor(design.stepsColor),
                    centerY: CGFloat(design.stepsY)
                )
            }

            if design.showBattery {
                let metrics = measureDigits(size: design.batterySize, weight: .semibold)
                let iconW = max(18, Int(round(Double(design.batterySize) * 1.05)))
                let iconH = max(10, Int(round(Double(design.batterySize) * 0.56)))
                let iconRect = CGRect(
                    x: (canvasWidth - iconW) / 2,
                    y: design.batteryY - metrics.cellHeight / 2 - iconH - 4,
                    width: iconW,
                    height: iconH
                )
                drawBatteryIcon(in: ctx.cgContext, rect: iconRect, color: uiColor(design.batteryColor))
                drawCenteredText(
                    "91%",
                    font: metrics.font,
                    color: uiColor(design.batteryColor),
                    centerY: CGFloat(design.batteryY)
                )
            }
        }
    }

    // MARK: - Section Builders

    private static func appendTimeParts(design: WatchfaceDesign, into parts: inout [WatchfacePart]) throws {
        let color = uiColor(design.timeColor)
        let metrics = measureDigits(size: design.timeSize, weight: .bold)
        let frames = try renderGlyphFrames(
            glyphs: ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ""],
            font: metrics.font,
            color: color,
            width: metrics.cellWidth,
            height: metrics.cellHeight
        )
        let colonWidth = max(6, Int(ceil(measureTextWidth(":", font: metrics.font))) + 2)
        let colonImage = try renderGlyphImage(
            text: ":",
            font: metrics.font,
            color: color,
            width: colonWidth,
            height: metrics.cellHeight
        )

        let totalWidth = metrics.cellWidth * 4 + colonWidth
        let startX = (canvasWidth - totalWidth) / 2
        let topY = design.timeY - metrics.cellHeight / 2

        let slots: [(Int, WatchfaceDataSource?)] = [
            (startX, .hourTens),
            (startX + metrics.cellWidth, .hourOnes),
            (startX + metrics.cellWidth * 2, nil),
            (startX + metrics.cellWidth * 2 + colonWidth, .minuteTens),
            (startX + metrics.cellWidth * 3 + colonWidth, .minuteOnes),
        ]

        for (x, source) in slots {
            if let source {
                parts.append(
                    .number(
                        x: x,
                        y: topY,
                        source: source,
                        digits: 1,
                        align: .left,
                        zeroPad: true,
                        gap: 0,
                        frames: frames,
                        unit: nil
                    )
                )
            } else {
                parts.append(.image(x: x, y: topY, image: colonImage))
            }
        }
    }

    private static func appendDateParts(design: WatchfaceDesign, into parts: inout [WatchfacePart]) throws {
        let color = uiColor(design.dateColor)
        let metrics = measureDigits(size: design.dateSize, weight: .semibold)
        let digitFrames = try renderGlyphFrames(
            glyphs: ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ""],
            font: metrics.font,
            color: color,
            width: metrics.cellWidth,
            height: metrics.cellHeight
        )
        let slashWidth = max(5, Int(ceil(measureTextWidth("/", font: metrics.font))) + 2)
        let slashImage = try renderGlyphImage(
            text: "/",
            font: metrics.font,
            color: color,
            width: slashWidth,
            height: metrics.cellHeight
        )

        let dateWidth = metrics.cellWidth * 4 + slashWidth
        let weekdayWidth: Int
        let weekdayGap: Int
        let weekdayFrames: [RawImage]?
        if design.showWeekday {
            let maxLabelW = WatchfaceDesign.italianWeekdaysShort
                .map { measureTextWidth($0, font: metrics.font) }
                .max() ?? 36
            weekdayWidth = Int(ceil(maxLabelW)) + 2
            weekdayGap = 6
            weekdayFrames = try renderGlyphFrames(
                glyphs: WatchfaceDesign.italianWeekdaysShort,
                font: metrics.font,
                color: color,
                width: weekdayWidth,
                height: metrics.cellHeight
            )
        } else {
            weekdayWidth = 0
            weekdayGap = 0
            weekdayFrames = nil
        }

        let totalWidth = weekdayWidth + weekdayGap + dateWidth
        var cursorX = (canvasWidth - totalWidth) / 2
        let topY = design.dateY - metrics.cellHeight / 2

        if let weekdayFrames {
            parts.append(
                .list(
                    x: cursorX,
                    y: topY,
                    source: .weekday,
                    values: [0, 1, 2, 3, 4, 5, 6],
                    frames: weekdayFrames
                )
            )
            cursorX += weekdayWidth + weekdayGap
        }

        let dateSlots: [(Int, WatchfaceDataSource?)] = [
            (cursorX, .dayTens),
            (cursorX + metrics.cellWidth, .dayOnes),
            (cursorX + metrics.cellWidth * 2, nil),
            (cursorX + metrics.cellWidth * 2 + slashWidth, .monthTens),
            (cursorX + metrics.cellWidth * 3 + slashWidth, .monthOnes),
        ]
        for (x, source) in dateSlots {
            if let source {
                parts.append(
                    .number(
                        x: x,
                        y: topY,
                        source: source,
                        digits: 1,
                        align: .left,
                        zeroPad: true,
                        gap: 0,
                        frames: digitFrames,
                        unit: nil
                    )
                )
            } else {
                parts.append(.image(x: x, y: topY, image: slashImage))
            }
        }
    }

    private static func appendStepsParts(design: WatchfaceDesign, into parts: inout [WatchfacePart]) throws {
        let color = uiColor(design.stepsColor)
        let metrics = measureDigits(size: design.stepsSize, weight: .semibold)
        let frames = try renderGlyphFrames(
            glyphs: ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "-"],
            font: metrics.font,
            color: color,
            width: metrics.cellWidth,
            height: metrics.cellHeight
        )
        let iconSize = max(14, Int(round(Double(design.stepsSize) * 0.72)))
        let iconUIImage = makeRenderer(opaque: false, size: CGSize(width: iconSize, height: iconSize)).image { ctx in
            drawStepsIcon(in: ctx.cgContext, rect: CGRect(x: 0, y: 0, width: iconSize, height: iconSize), color: color)
        }
        let iconRaw = try toRawImage(iconUIImage)
        let iconX = (canvasWidth - iconSize) / 2
        let iconY = design.stepsY - metrics.cellHeight / 2 - iconSize - 2

        parts.append(.image(x: iconX, y: iconY, image: iconRaw))
        parts.append(
            .number(
                x: canvasWidth / 2,
                y: design.stepsY - metrics.cellHeight / 2,
                source: .steps,
                digits: 5,
                align: .center,
                zeroPad: false,
                gap: 0,
                frames: frames,
                unit: nil
            )
        )
    }

    private static func appendBatteryParts(design: WatchfaceDesign, into parts: inout [WatchfacePart]) throws {
        let color = uiColor(design.batteryColor)
        let metrics = measureDigits(size: design.batterySize, weight: .semibold)
        let frames = try renderGlyphFrames(
            glyphs: ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "-"],
            font: metrics.font,
            color: color,
            width: metrics.cellWidth,
            height: metrics.cellHeight
        )
        let unitWidth = max(10, Int(ceil(measureTextWidth("%", font: metrics.font))) + 2)
        let unitImage = try renderGlyphImage(
            text: "%",
            font: metrics.font,
            color: color,
            width: unitWidth,
            height: metrics.cellHeight
        )

        let iconW = max(18, Int(round(Double(design.batterySize) * 1.05)))
        let iconH = max(10, Int(round(Double(design.batterySize) * 0.56)))
        let iconUIImage = makeRenderer(opaque: false, size: CGSize(width: iconW, height: iconH)).image { ctx in
            drawBatteryIcon(in: ctx.cgContext, rect: CGRect(x: 0, y: 0, width: iconW, height: iconH), color: color)
        }
        let iconRaw = try toRawImage(iconUIImage)
        let iconX = (canvasWidth - iconW) / 2
        let iconY = design.batteryY - metrics.cellHeight / 2 - iconH - 4

        parts.append(.image(x: iconX, y: iconY, image: iconRaw))
        parts.append(
            .number(
                x: canvasWidth / 2,
                y: design.batteryY - metrics.cellHeight / 2,
                source: .battery,
                digits: 3,
                align: .center,
                zeroPad: false,
                gap: 0,
                frames: frames,
                unit: unitImage
            )
        )
    }

    // MARK: - CoreGraphics Drawing Primitives

    private static func renderBackgroundUIImage(design: WatchfaceDesign, photo: UIImage?) -> UIImage {
        makeRenderer(opaque: true).image { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(origin: .zero, size: canvasSize)

            switch design.backgroundMode {
            case .solid:
                cg.setFillColor(uiColor(design.backgroundColor).cgColor)
                cg.fill(rect)
            case .gradient:
                let colors = [uiColor(design.backgroundColor).cgColor, uiColor(design.backgroundBottomColor).cgColor] as CFArray
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                    cg.drawLinearGradient(
                        gradient,
                        start: CGPoint(x: 0, y: 0),
                        end: CGPoint(x: 0, y: canvasSize.height),
                        options: []
                    )
                }
            case .photo:
                cg.setFillColor(uiColor(design.backgroundColor).cgColor)
                cg.fill(rect)
                if let photo {
                    drawAspectFill(photo, in: rect)
                }
            }

            if design.dimOpacity > 0.001, design.backgroundMode == .photo {
                cg.setFillColor(UIColor.black.withAlphaComponent(CGFloat(design.dimOpacity)).cgColor)
                cg.fill(rect)
            }
        }
    }

    private static func drawAspectFill(_ image: UIImage, in target: CGRect) {
        let imgSize = image.size
        guard imgSize.width > 0, imgSize.height > 0 else { return }
        let scale = max(target.width / imgSize.width, target.height / imgSize.height)
        let drawSize = CGSize(width: imgSize.width * scale, height: imgSize.height * scale)
        let origin = CGPoint(
            x: (target.width - drawSize.width) / 2,
            y: (target.height - drawSize.height) / 2
        )
        image.draw(in: CGRect(origin: origin, size: drawSize))
    }

    private static func drawCenteredText(_ text: String, font: UIFont, color: UIColor, centerY: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attrs)
        let point = CGPoint(x: (canvasSize.width - size.width) / 2, y: centerY - size.height / 2)
        (text as NSString).draw(at: point, withAttributes: attrs)
    }

    private static func drawStepsIcon(in cg: CGContext, rect: CGRect, color: UIColor) {
        cg.saveGState()
        cg.setFillColor(color.cgColor)
        let w = rect.width
        let h = rect.height
        let leftFoot = CGRect(x: rect.minX + w * 0.16, y: rect.minY + h * 0.12, width: w * 0.28, height: h * 0.48)
        let rightFoot = CGRect(x: rect.minX + w * 0.56, y: rect.minY + h * 0.36, width: w * 0.28, height: h * 0.48)
        cg.fillEllipse(in: leftFoot)
        cg.fillEllipse(in: rightFoot)
        let leftToe = CGRect(x: rect.minX + w * 0.20, y: rect.minY + h * 0.02, width: w * 0.20, height: h * 0.12)
        let rightToe = CGRect(x: rect.minX + w * 0.60, y: rect.minY + h * 0.24, width: w * 0.20, height: h * 0.12)
        cg.fillEllipse(in: leftToe)
        cg.fillEllipse(in: rightToe)
        cg.restoreGState()
    }

    private static func drawBatteryIcon(in cg: CGContext, rect: CGRect, color: UIColor) {
        cg.saveGState()
        cg.setStrokeColor(color.cgColor)
        cg.setFillColor(color.cgColor)
        let capW = max(2, rect.width * 0.12)
        let bodyRect = CGRect(
            x: rect.minX + 1,
            y: rect.minY + 1,
            width: max(4, rect.width - capW - 2),
            height: max(4, rect.height - 2)
        )
        let lineW = max(1.2, rect.height * 0.12)
        cg.setLineWidth(lineW)
        let path = UIBezierPath(roundedRect: bodyRect, cornerRadius: max(1.5, rect.height * 0.2))
        cg.addPath(path.cgPath)
        cg.strokePath()

        let fillInset = lineW + 1.0
        let fillRect = bodyRect.insetBy(dx: fillInset, dy: fillInset)
        if fillRect.width > 1, fillRect.height > 1 {
            let levelRect = CGRect(x: fillRect.minX, y: fillRect.minY, width: fillRect.width * 0.85, height: fillRect.height)
            cg.fill(levelRect)
        }

        let capH = rect.height * 0.42
        let capRect = CGRect(x: bodyRect.maxX + 1, y: rect.midY - capH / 2, width: max(1.5, capW - 1), height: capH)
        cg.fill(capRect)
        cg.restoreGState()
    }

    private static func renderGlyphFrames(
        glyphs: [String],
        font: UIFont,
        color: UIColor,
        width: Int,
        height: Int
    ) throws -> [RawImage] {
        try glyphs.map { try renderGlyphImage(text: $0, font: font, color: color, width: width, height: height) }
    }

    private static func renderGlyphImage(
        text: String,
        font: UIFont,
        color: UIColor,
        width: Int,
        height: Int
    ) throws -> RawImage {
        let size = CGSize(width: width, height: height)
        let image = makeRenderer(opaque: false, size: size).image { _ in
            guard !text.isEmpty else { return }
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let measured = (text as NSString).size(withAttributes: attrs)
            let point = CGPoint(x: (size.width - measured.width) / 2, y: (size.height - measured.height) / 2)
            (text as NSString).draw(at: point, withAttributes: attrs)
        }
        return try toRawImage(image)
    }

    private static func measureDigits(size: Int, weight: UIFont.Weight) -> TextMetrics {
        let font = digitFont(size: size, weight: weight)
        let digits = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]
        let maxW = digits.map { measureTextWidth($0, font: font) }.max() ?? CGFloat(size) * 0.6
        let sample = ("0" as NSString).size(withAttributes: [.font: font])
        return TextMetrics(
            cellWidth: max(8, Int(ceil(maxW))),
            cellHeight: max(10, Int(ceil(sample.height))),
            font: font
        )
    }

    private static func measureTextWidth(_ text: String, font: UIFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    private static func digitFont(size: Int, weight: UIFont.Weight) -> UIFont {
        UIFont.monospacedDigitSystemFont(ofSize: CGFloat(size), weight: weight)
    }

    private static func uiColor(_ color: WatchfaceRGBColor) -> UIColor {
        UIColor(
            red: CGFloat(color.red) / 255.0,
            green: CGFloat(color.green) / 255.0,
            blue: CGFloat(color.blue) / 255.0,
            alpha: 1.0
        )
    }

    private static func makeRenderer(opaque: Bool, size: CGSize = canvasSize) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = opaque
        return UIGraphicsImageRenderer(size: size, format: format)
    }

    /// Estrae byte RGBA non premoltiplicati da una `UIImage` (con `scale = 1.0`).
    private static func toRawImage(_ image: UIImage) throws -> RawImage {
        guard let cgImage = image.cgImage else {
            throw WatchfaceCompilerError.invalidImageDimensions(width: 0, height: 0)
        }
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let context = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo
        ) else {
            throw WatchfaceCompilerError.invalidImageDimensions(width: width, height: height)
        }

        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Un-premultiply RGB per evitare aloni scuri sui bordi anti-aliased dei caratteri.
        var i = 0
        while i + 3 < buffer.count {
            let a = Int(buffer[i + 3])
            if a > 0 && a < 255 {
                buffer[i] = UInt8(min(255, (Int(buffer[i]) * 255 + a / 2) / a))
                buffer[i + 1] = UInt8(min(255, (Int(buffer[i + 1]) * 255 + a / 2) / a))
                buffer[i + 2] = UInt8(min(255, (Int(buffer[i + 2]) * 255 + a / 2) / a))
            } else if a == 0 {
                buffer[i] = 0
                buffer[i + 1] = 0
                buffer[i + 2] = 0
            }
            i += 4
        }

        return try RawImage(width: width, height: height, rgba: buffer)
    }
}
