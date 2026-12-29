import BandKit
import CoreGraphics
import CoreImage
import Foundation
import UIKit

struct CompiledWatchfaceArtifact {
    let data: Data
    let info: WatchfaceFileInfo
    let preview: UIImage
    let aodPreview: UIImage?
}

/// Rasterizzatore e compilatore principale (`212 x 520`, `scale = 1.0`, capsule `R = 106 px`).
/// Produce schermata `"norm"` e (se abilitata) schermata Always-On `"night"` su sfondo nero OLED.
enum WatchfaceRenderer {
    static let canvasWidth = WatchfaceDesign.width
    static let canvasHeight = WatchfaceDesign.height
    static let canvasSize = CGSize(width: canvasWidth, height: canvasHeight)

    private static let ciContext = CIContext()
    private static let previewCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 24
        return cache
    }()

    static func compile(design rawDesign: WatchfaceDesign, photo: UIImage?, id: String? = nil) throws -> CompiledWatchfaceArtifact {
        let design = rawDesign.normalized()
        let bgUIImage = renderBackgroundUIImage(design: design, photo: photo)
        let bgRaw = try WatchfacePartRenderers.toRawImage(bgUIImage)

        var normalParts: [WatchfacePart] = [.image(x: 0, y: 0, image: bgRaw)]
        try WatchfacePartRenderers.appendStatusIcons(design: design, into: &normalParts)
        try WatchfacePartRenderers.appendCustomLabel(design: design, into: &normalParts)

        if design.timeLayout == .analog || design.timeLayout == .hybrid {
            try WatchfacePartRenderers.appendAnalogTime(design: design, isAOD: false, colorScale: 1.0, into: &normalParts)
        } else {
            try WatchfacePartRenderers.appendDigitalTime(design: design, isAOD: false, colorScale: 1.0, into: &normalParts)
        }

        if design.showDate {
            try WatchfacePartRenderers.appendDate(design: design, isAOD: false, colorScale: 1.0, into: &normalParts)
        }
        for slot in design.slots where slot.kind != .none {
            try WatchfacePartRenderers.appendMetricSlot(slot, design: design, into: &normalParts)
        }

        var aodParts: [WatchfacePart]? = nil
        var aodPreview: UIImage? = nil
        if design.enableAOD {
            var night: [WatchfacePart] = []
            if design.timeLayout == .analog || design.timeLayout == .hybrid {
                try WatchfacePartRenderers.appendAnalogTime(design: design, isAOD: true, colorScale: design.aodBrightness, into: &night)
            } else {
                try WatchfacePartRenderers.appendDigitalTime(design: design, isAOD: true, colorScale: design.aodBrightness, into: &night)
            }
            if design.aodShowDate && design.showDate {
                try WatchfacePartRenderers.appendDate(design: design, isAOD: true, colorScale: design.aodBrightness, into: &night)
            }
            aodParts = night
            aodPreview = renderPreviewImage(design: design, photo: nil, isAOD: true)
        }

        let previewUIImage = renderPreviewImage(design: design, photo: photo, isAOD: false)
        let previewRaw = try WatchfacePartRenderers.toRawImage(previewUIImage)
        let faceID = id ?? WatchfaceContainerBuilder.generateUniqueID()

        let binData = try WatchfaceContainerBuilder.build(
            id: faceID,
            title: design.title,
            preview: previewRaw,
            parts: normalParts,
            aodParts: aodParts
        )
        let info = try WatchfaceFileInfo.parse(binData)
        return CompiledWatchfaceArtifact(data: binData, info: info, preview: previewUIImage, aodPreview: aodPreview)
    }

    static func renderPreviewImage(design rawDesign: WatchfaceDesign, photo: UIImage?, isAOD: Bool = false) -> UIImage {
        let design = rawDesign.normalized()
        let cacheKey: NSString?
        if photo == nil || isAOD, let encoded = try? JSONEncoder().encode(design) {
            let key = "\(isAOD ? "aod" : "norm"):\(encoded.base64EncodedString())" as NSString
            if let cached = previewCache.object(forKey: key) {
                return cached
            }
            cacheKey = key
        } else {
            cacheKey = nil
        }

        let bg = isAOD ? nil : renderBackgroundUIImage(design: design, photo: photo)
        let scale = isAOD ? design.aodBrightness : 1.0

        let rendered = WatchfacePartRenderers.makeRenderer(opaque: true, size: canvasSize).image { ctx in
            let cg = ctx.cgContext
            if let bg {
                bg.draw(in: CGRect(origin: .zero, size: canvasSize))
            } else {
                cg.setFillColor(UIColor.black.cgColor)
                cg.fill(CGRect(origin: .zero, size: canvasSize))
            }

            if !isAOD {
                drawPreviewStatusIcons(design: design, in: cg)
                if !design.customLabel.isEmpty {
                    let lblFont = WatchfacePartRenderers.resolveFont(style: design.fontStyle, weight: .semibold, size: design.customLabelSize)
                    drawCenteredText(design.customLabel, font: lblFont, color: WatchfacePartRenderers.uiColor(design.customLabelColor), centerY: CGFloat(design.customLabelY), shadow: design.textShadow, in: cg)
                }
            }

            drawPreviewTime(design: design, isAOD: isAOD, scale: scale, in: cg)

            if design.showDate && (!isAOD || design.aodShowDate) {
                let dFont = WatchfacePartRenderers.resolveFont(style: design.fontStyle, weight: .semibold, size: design.dateSize)
                let dColor = WatchfacePartRenderers.uiColor(isAOD ? design.dateColor.dimmed(by: scale) : design.dateColor)
                drawCenteredText(design.formattedSampleDate, font: dFont, color: dColor, centerY: CGFloat(design.dateY), shadow: design.textShadow && !isAOD, in: cg)
            }

            if !isAOD {
                for slot in design.slots where slot.kind != .none {
                    drawPreviewSlot(slot, design: design, in: cg)
                }
            }
        }
        if let cacheKey {
            previewCache.setObject(rendered, forKey: cacheKey)
        }
        return rendered
    }

    // MARK: - Background

    private static func renderBackgroundUIImage(design: WatchfaceDesign, photo: UIImage?) -> UIImage {
        return WatchfacePartRenderers.makeRenderer(opaque: true, size: canvasSize).image { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(origin: .zero, size: canvasSize)
            let topC = WatchfacePartRenderers.uiColor(design.backgroundColor).cgColor
            let botC = WatchfacePartRenderers.uiColor(design.backgroundBottomColor).cgColor

            switch design.backgroundMode {
            case .solid:
                cg.setFillColor(topC)
                cg.fill(rect)
            case .gradient:
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [topC, botC] as CFArray, locations: [0, 1]) {
                    switch design.gradientStyle {
                    case .vertical:
                        cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: canvasSize.height), options: [])
                    case .diagonal:
                        cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: canvasSize.width, y: canvasSize.height), options: [])
                    case .radial:
                        let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height * 0.42)
                        cg.drawRadialGradient(gradient, startCenter: center, startRadius: 12, endCenter: center, endRadius: 310, options: [.drawsAfterEndLocation])
                    }
                }
            case .photo:
                cg.setFillColor(topC)
                cg.fill(rect)
                if let photo {
                    if design.photoBlur > 0.2 {
                        // Downscale & normalize EXIF orientation BEFORE running Gaussian blur.
                        let downscaled = WatchfacePartRenderers.makeRenderer(opaque: true, size: canvasSize).image { _ in
                            UIColor(cgColor: topC).setFill()
                            UIRectFill(rect)
                            drawAspectFill(photo, in: rect, zoom: design.photoZoom, offsetY: CGFloat(design.photoOffsetY))
                        }
                        applyBlur(to: downscaled, radius: design.photoBlur).draw(in: rect)
                    } else {
                        drawAspectFill(photo, in: rect, zoom: design.photoZoom, offsetY: CGFloat(design.photoOffsetY))
                    }
                }
                if design.dimOpacity > 0.001 {
                    cg.setFillColor(UIColor.black.withAlphaComponent(CGFloat(design.dimOpacity)).cgColor)
                    cg.fill(rect)
                }
            }
        }
    }

    private static func drawAspectFill(_ image: UIImage, in target: CGRect, zoom: Double, offsetY: CGFloat) {
        let sz = image.size
        guard sz.width > 0, sz.height > 0 else { return }
        let scale = max(target.width / sz.width, target.height / sz.height) * CGFloat(zoom)
        let drawSize = CGSize(width: sz.width * scale, height: sz.height * scale)
        let origin = CGPoint(x: (target.width - drawSize.width) / 2, y: (target.height - drawSize.height) / 2 + offsetY)
        image.draw(in: CGRect(origin: origin, size: drawSize))
    }

    private static func applyBlur(to image: UIImage, radius: Double) -> UIImage {
        guard let ciInput = CIImage(image: image) else { return image }
        let clamped = ciInput.clampedToExtent()
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return image }
        filter.setValue(clamped, forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage?.cropped(to: ciInput.extent),
              let cg = ciContext.createCGImage(output, from: ciInput.extent) else {
            return image
        }
        return UIImage(cgImage: cg)
    }

    // MARK: - Preview Drawing

    private static func drawPreviewTime(design: WatchfaceDesign, isAOD: Bool, scale: Double, in cg: CGContext) {
        let hrColor = WatchfacePartRenderers.uiColor(isAOD ? design.timeColor.dimmed(by: scale) : design.timeColor)
        let minColor = WatchfacePartRenderers.uiColor(isAOD ? (design.minuteColor ?? design.timeColor).dimmed(by: scale) : (design.minuteColor ?? design.timeColor))
        let accent = WatchfacePartRenderers.uiColor(isAOD ? design.accentColor.dimmed(by: scale) : design.accentColor)
        let secColor = WatchfacePartRenderers.uiColor(isAOD ? design.effectiveSecondsColor.dimmed(by: scale) : design.effectiveSecondsColor)
        let shadow = design.textShadow && !isAOD

        if design.timeLayout == .analog || design.timeLayout == .hybrid {
            let dia = 186
            let dial = WatchfacePartRenderers.renderDialImage(diameter: dia, primary: hrColor, accent: accent, includeMinor: !isAOD)
            dial.draw(in: CGRect(x: (canvasWidth - dia) / 2, y: design.timeY - dia / 2, width: dia, height: dia))
            if design.timeLayout == .hybrid {
                let miniFont = WatchfacePartRenderers.resolveFont(style: design.fontStyle, weight: design.fontWeight, size: min(30, max(20, design.timeSize)))
                drawCenteredText("10\(design.timeSeparator.rawValue)09", font: miniFont, color: hrColor, centerY: CGFloat(design.timeY + 44), shadow: shadow, in: cg)
            }
            let cx = CGFloat(canvasWidth) / 2
            let cy = CGFloat(design.timeY)
            drawPreviewHand(center: CGPoint(x: cx, y: cy), length: 50, width: 7, angleDegrees: 304.5, color: hrColor, in: cg)
            drawPreviewHand(center: CGPoint(x: cx, y: cy), length: 74, width: 5, angleDegrees: 54.0, color: hrColor, in: cg)
            if design.showSeconds && !isAOD {
                drawPreviewHand(center: CGPoint(x: cx, y: cy), length: 80, width: 2, angleDegrees: 210.0, color: secColor, in: cg)
            }
            return
        }

        let sep = design.timeSeparator.rawValue
        let includeSec = design.showSeconds && !isAOD && design.timeLayout == .horizontal
        let inlineSec = includeSec && design.secondsStyle == .inline
        let fitSize = WatchfacePartRenderers.computeFittedTimeSize(
            design: design,
            includeInlineSec: inlineSec,
            includeCompactSec: includeSec && !inlineSec,
            sepChar: sep
        )
        let font = WatchfacePartRenderers.resolveFont(style: design.fontStyle, weight: design.fontWeight, size: fitSize)

        if design.timeLayout == .stacked {
            let lineH = ("0" as NSString).size(withAttributes: [.font: font]).height
            let gap = max(2.0, lineH * 0.08)
            let showSec = design.showSeconds && !isAOD
            let secFont = WatchfacePartRenderers.resolveFont(style: design.fontStyle, weight: design.fontWeight, size: max(18, Int(Double(fitSize) * 0.54)))
            let secH = showSec ? ("0" as NSString).size(withAttributes: [.font: secFont]).height : 0
            let totalH = lineH * 2 + gap + (showSec ? secH + gap : 0)
            let topCenter = CGFloat(design.timeY) - totalH / 2 + lineH / 2
            drawCenteredText("10", font: font, color: hrColor, centerY: topCenter, shadow: shadow, in: cg)
            let midCenter = topCenter + lineH + gap
            drawCenteredText("09", font: font, color: minColor, centerY: midCenter, shadow: shadow, in: cg)
            if showSec {
                drawCenteredText("42", font: secFont, color: secColor, centerY: midCenter + lineH / 2 + gap + secH / 2, shadow: shadow, in: cg)
            }
            return
        }

        let text = "10\(sep)09"
        let fullAttr = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: hrColor])
        if design.minuteColor != nil, let sepRange = text.range(of: sep) {
            let start = text.distance(from: text.startIndex, to: sepRange.upperBound)
            fullAttr.addAttribute(.foregroundColor, value: minColor, range: NSRange(location: start, length: text.count - start))
        }

        let mainSize = fullAttr.size()
        let secSize: CGSize
        let secAttr: NSAttributedString?
        if inlineSec {
            let attr = NSAttributedString(string: "\(sep)42", attributes: [.font: font, .foregroundColor: secColor])
            secAttr = attr
            secSize = attr.size()
        } else if includeSec {
            let secFont = WatchfacePartRenderers.resolveFont(style: design.fontStyle, weight: design.fontWeight, size: max(14, Int(Double(fitSize) * 0.56)))
            let attr = NSAttributedString(string: "42", attributes: [.font: secFont, .foregroundColor: secColor])
            secAttr = attr
            secSize = attr.size()
        } else {
            secAttr = nil
            secSize = .zero
        }
        let gapX: CGFloat = inlineSec ? 0 : (secAttr != nil ? 4 : 0)
        let totalW = mainSize.width + gapX + secSize.width
        let startX = (canvasSize.width - totalW) / 2
        cg.saveGState()
        if shadow {
            cg.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.75).cgColor)
        }
        fullAttr.draw(at: CGPoint(x: startX, y: CGFloat(design.timeY) - mainSize.height / 2))
        if let secAttr {
            let secY = inlineSec
                ? (CGFloat(design.timeY) - secSize.height / 2)
                : (CGFloat(design.timeY) + mainSize.height / 2 - secSize.height - 3)
            secAttr.draw(at: CGPoint(x: startX + mainSize.width + gapX, y: secY))
        }
        cg.restoreGState()
        if design.use12Hour && design.showAmPm && !isAOD {
            let apFont = WatchfacePartRenderers.resolveFont(style: design.fontStyle, weight: .semibold, size: max(10, Int(Double(fitSize) * 0.24)))
            drawCenteredText("AM", font: apFont, color: accent, centerY: CGFloat(design.timeY) + mainSize.height / 2 + 8, shadow: shadow, in: cg)
        }
    }

    private static func drawPreviewHand(center: CGPoint, length: CGFloat, width: CGFloat, angleDegrees: CGFloat, color: UIColor, in cg: CGContext) {
        cg.saveGState()
        cg.translateBy(x: center.x, y: center.y)
        cg.rotate(by: angleDegrees * .pi / 180.0)
        cg.setFillColor(color.cgColor)
        cg.addPath(UIBezierPath(roundedRect: CGRect(x: -width / 2, y: -length, width: width, height: length + 10), cornerRadius: width / 2).cgPath)
        cg.fillPath()
        let hubR = max(3, width * 0.85)
        cg.fillEllipse(in: CGRect(x: -hubR, y: -hubR, width: hubR * 2, height: hubR * 2))
        cg.restoreGState()
    }

    private static func drawPreviewStatusIcons(design: WatchfaceDesign, in cg: CGContext) {
        var drawers: [(CGContext, CGRect, UIColor) -> Void] = []
        if design.showBluetoothOffIcon { drawers.append(WatchfaceIconPainter.drawBluetoothOff) }
        if design.showDndIcon { drawers.append(WatchfaceIconPainter.drawDndMoon) }
        if design.showLockIcon { drawers.append(WatchfaceIconPainter.drawLock) }
        guard !drawers.isEmpty else { return }
        let s = 15
        let gap = 8
        let totalW = drawers.count * s + (drawers.count - 1) * gap
        var x = (canvasWidth - totalW) / 2
        let color = WatchfacePartRenderers.uiColor(design.statusColor)
        for drawFn in drawers {
            drawFn(cg, CGRect(x: x, y: design.statusY - s / 2, width: s, height: s), color)
            x += s + gap
        }
    }

    private static func drawPreviewSlot(_ slot: WatchfaceMetricSlot, design: WatchfaceDesign, in cg: CGContext) {
        let color = WatchfacePartRenderers.uiColor(slot.color)
        if slot.kind == .weather {
            let s = max(20, min(52, slot.size))
            WatchfaceIconPainter.drawWeather(code: 1, in: cg, rect: CGRect(x: slot.x - s / 2, y: slot.y - s / 2, width: s, height: s), tint: nil)
            return
        }
        if slot.style == .ring && slot.kind.supportsProgressGraphic {
            let d = max(42, min(76, slot.size))
            let thick = max(4.0, CGFloat(d) * 0.10)
            let center = CGPoint(x: slot.x, y: slot.y)
            let radius = (CGFloat(d) - thick) / 2 - 1
            cg.saveGState()
            cg.setLineWidth(thick)
            cg.setLineCap(.round)
            cg.setStrokeColor(color.withAlphaComponent(0.22).cgColor)
            cg.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
            cg.strokePath()
            cg.setStrokeColor(color.cgColor)
            cg.addArc(center: center, radius: radius, startAngle: -.pi / 2, endAngle: -.pi / 2 + .pi * 2 * CGFloat(slot.kind.sampleProgressFraction), clockwise: false)
            cg.strokePath()
            cg.restoreGState()

            let iconS = max(12, Int(Double(d) * 0.28))
            WatchfaceIconPainter.drawMetric(slot.kind, in: cg, rect: CGRect(x: slot.x - iconS / 2, y: slot.y - iconS - 1, width: iconS, height: iconS), color: color)
            let font = WatchfacePartRenderers.resolveFont(style: design.fontStyle, weight: .semibold, size: max(10, Int(Double(d) * 0.24)))
            drawTextAtCenter(slot.kind.sampleValueText, font: font, color: color, center: CGPoint(x: slot.x, y: slot.y + 8), shadow: design.textShadow, in: cg)
            return
        }
        if slot.style == .bar && slot.kind.supportsProgressGraphic {
            let barW = 148
            let barH = 8
            cg.setFillColor(color.withAlphaComponent(0.22).cgColor)
            cg.addPath(UIBezierPath(roundedRect: CGRect(x: slot.x - barW / 2, y: slot.y + 6, width: barW, height: barH), cornerRadius: 4).cgPath)
            cg.fillPath()
            let fillW = max(CGFloat(barH), CGFloat(barW) * CGFloat(slot.kind.sampleProgressFraction))
            cg.setFillColor(color.cgColor)
            cg.addPath(UIBezierPath(roundedRect: CGRect(x: CGFloat(slot.x - barW / 2), y: CGFloat(slot.y + 6), width: fillW, height: CGFloat(barH)), cornerRadius: 4).cgPath)
            cg.fillPath()
            WatchfaceIconPainter.drawMetric(slot.kind, in: cg, rect: CGRect(x: slot.x - barW / 2, y: slot.y - 14, width: 14, height: 14), color: color)
            let font = WatchfacePartRenderers.resolveFont(style: design.fontStyle, weight: .semibold, size: max(13, min(18, slot.size)))
            drawTextAtCenter(slot.kind.sampleValueText, font: font, color: color, center: CGPoint(x: slot.x, y: slot.y - 8), shadow: design.textShadow, in: cg)
            return
        }

        let iconS = max(13, Int(Double(slot.size) * 0.78))
        let iconW = slot.kind == .battery ? max(16, Int(Double(iconS) * 1.3)) : iconS
        let font = WatchfacePartRenderers.resolveFont(style: design.fontStyle, weight: .semibold, size: min(26, slot.size))
        let txtH = ("0" as NSString).size(withAttributes: [.font: font]).height
        WatchfaceIconPainter.drawMetric(slot.kind, in: cg, rect: CGRect(x: slot.x - iconW / 2, y: slot.y - Int(txtH / 2) - iconS - 2, width: iconW, height: iconS), color: color)
        drawTextAtCenter(slot.kind.sampleValueText, font: font, color: color, center: CGPoint(x: slot.x, y: slot.y), shadow: design.textShadow, in: cg)
    }

    private static func drawCenteredText(_ text: String, font: UIFont, color: UIColor, centerY: CGFloat, shadow: Bool, in cg: CGContext) {
        drawTextAtCenter(text, font: font, color: color, center: CGPoint(x: canvasSize.width / 2, y: centerY), shadow: shadow, in: cg)
    }

    private static func drawTextAtCenter(_ text: String, font: UIFont, color: UIColor, center: CGPoint, shadow: Bool, in cg: CGContext) {
        cg.saveGState()
        if shadow {
            cg.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.75).cgColor)
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let sz = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: CGPoint(x: center.x - sz.width / 2, y: center.y - sz.height / 2), withAttributes: attrs)
        cg.restoreGState()
    }
}
