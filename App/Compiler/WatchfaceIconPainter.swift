import BandKit
import CoreGraphics
import UIKit

/// Icone vettoriali originali in pure CoreGraphics (zero asset esterni, zero grafiche copiate).
enum WatchfaceIconPainter {
    /// Codici meteo Xiaomi ordinati come in Facet `maker/parts.js:39-40`.
    static let weatherCodes: [Int32] = [0, 1, 2, 3, 4, 6, 7, 13, 18, 99]

    static func drawMetric(_ kind: WatchfaceMetricKind, in cg: CGContext, rect: CGRect, color: UIColor) {
        cg.saveGState()
        cg.setFillColor(color.cgColor)
        cg.setStrokeColor(color.cgColor)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)

        switch kind {
        case .steps:
            drawSteps(in: cg, rect: rect)
        case .heartRate:
            drawHeart(in: cg, rect: rect)
        case .battery:
            drawBattery(in: cg, rect: rect, fillRatio: 0.82)
        case .calories:
            drawFlame(in: cg, rect: rect)
        case .spo2:
            drawDrop(in: cg, rect: rect)
        case .stress:
            drawPulseWave(in: cg, rect: rect)
        case .sleepScore:
            drawMoon(in: cg, rect: rect)
        case .standing:
            drawPersonStanding(in: cg, rect: rect)
        case .temperature:
            drawThermometer(in: cg, rect: rect)
        case .weather:
            drawWeather(code: 1, in: cg, rect: rect, tint: nil)
        case .none:
            break
        }

        cg.restoreGState()
    }

    static func drawBluetoothOff(in cg: CGContext, rect: CGRect, color: UIColor) {
        cg.saveGState()
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(max(1.2, rect.width * 0.11))
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        let cx = rect.midX
        let h = rect.height
        let w = rect.width
        let path = CGMutablePath()
        path.move(to: CGPoint(x: cx - w * 0.2, y: rect.minY + h * 0.30))
        path.addLine(to: CGPoint(x: cx + w * 0.24, y: rect.minY + h * 0.70))
        path.addLine(to: CGPoint(x: cx, y: rect.minY + h * 0.90))
        path.addLine(to: CGPoint(x: cx, y: rect.minY + h * 0.10))
        path.addLine(to: CGPoint(x: cx + w * 0.24, y: rect.minY + h * 0.30))
        path.addLine(to: CGPoint(x: cx - w * 0.2, y: rect.minY + h * 0.70))
        cg.addPath(path)
        cg.strokePath()
        cg.move(to: CGPoint(x: rect.minX + w * 0.12, y: rect.minY + h * 0.14))
        cg.addLine(to: CGPoint(x: rect.maxX - w * 0.12, y: rect.maxY - h * 0.14))
        cg.strokePath()
        cg.restoreGState()
    }

    static func drawDndMoon(in cg: CGContext, rect: CGRect, color: UIColor) {
        cg.saveGState()
        cg.setFillColor(color.cgColor)
        drawMoon(in: cg, rect: rect)
        cg.restoreGState()
    }

    static func drawLock(in cg: CGContext, rect: CGRect, color: UIColor) {
        cg.saveGState()
        cg.setFillColor(color.cgColor)
        cg.setStrokeColor(color.cgColor)
        let w = rect.width
        let h = rect.height
        let body = CGRect(x: rect.minX + w * 0.16, y: rect.minY + h * 0.44, width: w * 0.68, height: h * 0.48)
        let bodyPath = UIBezierPath(roundedRect: body, cornerRadius: w * 0.12)
        cg.addPath(bodyPath.cgPath)
        cg.fillPath()
        cg.setLineWidth(max(1.2, w * 0.12))
        cg.addArc(
            center: CGPoint(x: rect.midX, y: rect.minY + h * 0.44),
            radius: w * 0.22,
            startAngle: .pi,
            endAngle: 0,
            clockwise: false
        )
        cg.strokePath()
        cg.restoreGState()
    }

    static func drawWeather(code: Int32, in cg: CGContext, rect: CGRect, tint: UIColor?) {
        cg.saveGState()
        let sunColor = tint ?? UIColor(red: 1.0, green: 0.79, blue: 0.24, alpha: 1.0)
        let cloudColor = tint ?? UIColor(red: 0.80, green: 0.84, blue: 0.90, alpha: 1.0)
        let rainColor = tint ?? UIColor(red: 0.35, green: 0.68, blue: 1.0, alpha: 1.0)
        let stormColor = tint ?? UIColor(red: 0.98, green: 0.82, blue: 0.25, alpha: 1.0)
        let snowColor = tint ?? UIColor(red: 0.90, green: 0.96, blue: 1.0, alpha: 1.0)

        switch code {
        case 0:
            drawSun(in: cg, rect: rect.insetBy(dx: rect.width * 0.08, dy: rect.height * 0.08), color: sunColor)
        case 1:
            let sunRect = CGRect(x: rect.minX + rect.width * 0.30, y: rect.minY + rect.height * 0.05, width: rect.width * 0.56, height: rect.height * 0.56)
            drawSun(in: cg, rect: sunRect, color: sunColor)
            drawCloud(in: cg, rect: CGRect(x: rect.minX + rect.width * 0.04, y: rect.minY + rect.height * 0.34, width: rect.width * 0.82, height: rect.height * 0.52), color: cloudColor)
        case 2:
            drawCloud(in: cg, rect: rect.insetBy(dx: rect.width * 0.05, dy: rect.height * 0.22), color: cloudColor)
        case 3, 7:
            drawCloud(in: cg, rect: CGRect(x: rect.minX + rect.width * 0.06, y: rect.minY + rect.height * 0.12, width: rect.width * 0.88, height: rect.height * 0.48), color: cloudColor)
            drawRainDrops(in: cg, rect: rect, count: code == 7 ? 3 : 2, color: rainColor)
        case 4:
            drawCloud(in: cg, rect: CGRect(x: rect.minX + rect.width * 0.06, y: rect.minY + rect.height * 0.10, width: rect.width * 0.88, height: rect.height * 0.48), color: cloudColor)
            drawBolt(in: cg, rect: rect, color: stormColor)
        case 6:
            drawCloud(in: cg, rect: CGRect(x: rect.minX + rect.width * 0.06, y: rect.minY + rect.height * 0.12, width: rect.width * 0.88, height: rect.height * 0.48), color: cloudColor)
            drawRainDrops(in: cg, rect: rect, count: 1, color: rainColor)
            drawSnowDots(in: cg, rect: rect, color: snowColor)
        case 13:
            drawCloud(in: cg, rect: CGRect(x: rect.minX + rect.width * 0.06, y: rect.minY + rect.height * 0.12, width: rect.width * 0.88, height: rect.height * 0.48), color: cloudColor)
            drawSnowDots(in: cg, rect: rect, color: snowColor)
        case 18:
            cg.setStrokeColor(cloudColor.cgColor)
            cg.setLineWidth(max(1.6, rect.height * 0.08))
            cg.setLineCap(.round)
            for row in 0..<3 {
                let y = rect.minY + rect.height * (0.28 + CGFloat(row) * 0.22)
                cg.move(to: CGPoint(x: rect.minX + rect.width * 0.12, y: y))
                cg.addLine(to: CGPoint(x: rect.maxX - rect.width * (row == 1 ? 0.22 : 0.12), y: y))
                cg.strokePath()
            }
        default:
            break
        }

        cg.restoreGState()
    }

    // MARK: - Private Shapes

    private static func drawSteps(in cg: CGContext, rect: CGRect) {
        let w = rect.width
        let h = rect.height
        cg.fillEllipse(in: CGRect(x: rect.minX + w * 0.16, y: rect.minY + h * 0.14, width: w * 0.28, height: h * 0.48))
        cg.fillEllipse(in: CGRect(x: rect.minX + w * 0.56, y: rect.minY + h * 0.36, width: w * 0.28, height: h * 0.48))
        cg.fillEllipse(in: CGRect(x: rect.minX + w * 0.20, y: rect.minY + h * 0.02, width: w * 0.20, height: h * 0.12))
        cg.fillEllipse(in: CGRect(x: rect.minX + w * 0.60, y: rect.minY + h * 0.24, width: w * 0.20, height: h * 0.12))
    }

    private static func drawHeart(in cg: CGContext, rect: CGRect) {
        let w = rect.width
        let h = rect.height
        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY + h * 0.88))
        path.addCurve(
            to: CGPoint(x: rect.minX + w * 0.08, y: rect.minY + h * 0.34),
            controlPoint1: CGPoint(x: rect.minX + w * 0.20, y: rect.minY + h * 0.68),
            controlPoint2: CGPoint(x: rect.minX + w * 0.08, y: rect.minY + h * 0.50)
        )
        path.addArc(withCenter: CGPoint(x: rect.minX + w * 0.29, y: rect.minY + h * 0.34), radius: w * 0.21, startAngle: .pi, endAngle: 0, clockwise: true)
        path.addArc(withCenter: CGPoint(x: rect.minX + w * 0.71, y: rect.minY + h * 0.34), radius: w * 0.21, startAngle: .pi, endAngle: 0, clockwise: true)
        path.addCurve(
            to: CGPoint(x: rect.midX, y: rect.minY + h * 0.88),
            controlPoint1: CGPoint(x: rect.minX + w * 0.92, y: rect.minY + h * 0.50),
            controlPoint2: CGPoint(x: rect.minX + w * 0.80, y: rect.minY + h * 0.68)
        )
        path.close()
        cg.addPath(path.cgPath)
        cg.fillPath()
    }

    private static func drawBattery(in cg: CGContext, rect: CGRect, fillRatio: CGFloat) {
        let capW = max(2, rect.width * 0.12)
        let bodyRect = CGRect(x: rect.minX + 1, y: rect.minY + 1, width: max(4, rect.width - capW - 2), height: max(4, rect.height - 2))
        let lineW = max(1.2, rect.height * 0.12)
        cg.setLineWidth(lineW)
        cg.addPath(UIBezierPath(roundedRect: bodyRect, cornerRadius: max(1.5, rect.height * 0.22)).cgPath)
        cg.strokePath()
        let fillRect = bodyRect.insetBy(dx: lineW + 1.0, dy: lineW + 1.0)
        if fillRect.width > 1, fillRect.height > 1 {
            cg.fill(CGRect(x: fillRect.minX, y: fillRect.minY, width: fillRect.width * fillRatio, height: fillRect.height))
        }
        let capH = rect.height * 0.42
        cg.fill(CGRect(x: bodyRect.maxX + 1, y: rect.midY - capH / 2, width: max(1.5, capW - 1), height: capH))
    }

    private static func drawFlame(in cg: CGContext, rect: CGRect) {
        let w = rect.width
        let h = rect.height
        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY + h * 0.08))
        path.addCurve(
            to: CGPoint(x: rect.maxX - w * 0.14, y: rect.minY + h * 0.60),
            controlPoint1: CGPoint(x: rect.maxX - w * 0.12, y: rect.minY + h * 0.24),
            controlPoint2: CGPoint(x: rect.maxX - w * 0.08, y: rect.minY + h * 0.46)
        )
        path.addArc(withCenter: CGPoint(x: rect.midX, y: rect.minY + h * 0.60), radius: w * 0.36, startAngle: 0, endAngle: .pi, clockwise: true)
        path.addCurve(
            to: CGPoint(x: rect.midX, y: rect.minY + h * 0.08),
            controlPoint1: CGPoint(x: rect.minX + w * 0.08, y: rect.minY + h * 0.44),
            controlPoint2: CGPoint(x: rect.minX + w * 0.20, y: rect.minY + h * 0.22)
        )
        path.close()
        cg.addPath(path.cgPath)
        cg.fillPath()
    }

    private static func drawDrop(in cg: CGContext, rect: CGRect) {
        let w = rect.width
        let h = rect.height
        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY + h * 0.10))
        path.addCurve(
            to: CGPoint(x: rect.midX + w * 0.30, y: rect.minY + h * 0.62),
            controlPoint1: CGPoint(x: rect.midX + w * 0.20, y: rect.minY + h * 0.32),
            controlPoint2: CGPoint(x: rect.midX + w * 0.30, y: rect.minY + h * 0.46)
        )
        path.addArc(withCenter: CGPoint(x: rect.midX, y: rect.minY + h * 0.62), radius: w * 0.30, startAngle: 0, endAngle: .pi, clockwise: true)
        path.addCurve(
            to: CGPoint(x: rect.midX, y: rect.minY + h * 0.10),
            controlPoint1: CGPoint(x: rect.midX - w * 0.30, y: rect.minY + h * 0.46),
            controlPoint2: CGPoint(x: rect.midX - w * 0.20, y: rect.minY + h * 0.32)
        )
        path.close()
        cg.addPath(path.cgPath)
        cg.fillPath()
    }

    private static func drawPulseWave(in cg: CGContext, rect: CGRect) {
        let w = rect.width
        let h = rect.height
        cg.setLineWidth(max(1.6, h * 0.12))
        let mid = rect.midY
        cg.move(to: CGPoint(x: rect.minX + w * 0.08, y: mid))
        cg.addLine(to: CGPoint(x: rect.minX + w * 0.28, y: mid))
        cg.addLine(to: CGPoint(x: rect.minX + w * 0.42, y: rect.minY + h * 0.18))
        cg.addLine(to: CGPoint(x: rect.minX + w * 0.58, y: rect.maxY - h * 0.18))
        cg.addLine(to: CGPoint(x: rect.minX + w * 0.72, y: mid))
        cg.addLine(to: CGPoint(x: rect.maxX - w * 0.08, y: mid))
        cg.strokePath()
    }

    private static func drawMoon(in cg: CGContext, rect: CGRect) {
        let r = min(rect.width, rect.height) * 0.38
        let c = CGPoint(x: rect.midX, y: rect.midY)
        cg.beginPath()
        cg.addArc(center: c, radius: r, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        cg.addArc(center: CGPoint(x: c.x + r * 0.42, y: c.y - r * 0.26), radius: r * 0.80, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        cg.fillPath(using: .evenOdd)
    }

    private static func drawPersonStanding(in cg: CGContext, rect: CGRect) {
        let w = rect.width
        let h = rect.height
        cg.fillEllipse(in: CGRect(x: rect.midX - w * 0.14, y: rect.minY + h * 0.06, width: w * 0.28, height: h * 0.24))
        let body = CGRect(x: rect.midX - w * 0.18, y: rect.minY + h * 0.34, width: w * 0.36, height: h * 0.54)
        cg.addPath(UIBezierPath(roundedRect: body, cornerRadius: w * 0.14).cgPath)
        cg.fillPath()
    }

    private static func drawThermometer(in cg: CGContext, rect: CGRect) {
        let w = rect.width
        let h = rect.height
        let bulbR = min(w, h) * 0.20
        let stem = CGRect(x: rect.midX - w * 0.10, y: rect.minY + h * 0.08, width: w * 0.20, height: h * 0.60)
        cg.addPath(UIBezierPath(roundedRect: stem, cornerRadius: w * 0.10).cgPath)
        cg.fillPath()
        cg.fillEllipse(in: CGRect(x: rect.midX - bulbR, y: rect.maxY - bulbR * 2.1, width: bulbR * 2, height: bulbR * 2))
    }

    private static func drawSun(in cg: CGContext, rect: CGRect, color: UIColor) {
        cg.setFillColor(color.cgColor)
        cg.setStrokeColor(color.cgColor)
        let r = min(rect.width, rect.height) * 0.26
        let c = CGPoint(x: rect.midX, y: rect.midY)
        cg.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        cg.setLineWidth(max(1.4, r * 0.24))
        cg.setLineCap(.round)
        for i in 0..<8 {
            let a = CGFloat(i) * (.pi / 4.0)
            let p1 = CGPoint(x: c.x + cos(a) * r * 1.45, y: c.y + sin(a) * r * 1.45)
            let p2 = CGPoint(x: c.x + cos(a) * r * 1.95, y: c.y + sin(a) * r * 1.95)
            cg.move(to: p1)
            cg.addLine(to: p2)
            cg.strokePath()
        }
    }

    private static func drawCloud(in cg: CGContext, rect: CGRect, color: UIColor) {
        cg.setFillColor(color.cgColor)
        let w = rect.width
        let h = rect.height
        let base = CGRect(x: rect.minX + w * 0.08, y: rect.minY + h * 0.42, width: w * 0.84, height: h * 0.54)
        cg.addPath(UIBezierPath(roundedRect: base, cornerRadius: h * 0.27).cgPath)
        cg.fillPath()
        cg.fillEllipse(in: CGRect(x: rect.minX + w * 0.20, y: rect.minY + h * 0.08, width: w * 0.44, height: h * 0.66))
        cg.fillEllipse(in: CGRect(x: rect.minX + w * 0.48, y: rect.minY + h * 0.20, width: w * 0.34, height: h * 0.54))
    }

    private static func drawRainDrops(in cg: CGContext, rect: CGRect, count: Int, color: UIColor) {
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(max(1.5, rect.width * 0.07))
        cg.setLineCap(.round)
        let startX = rect.minX + rect.width * (count == 3 ? 0.28 : 0.38)
        let stepX = rect.width * 0.22
        for i in 0..<count {
            let x = startX + CGFloat(i) * stepX
            cg.move(to: CGPoint(x: x, y: rect.minY + rect.height * 0.68))
            cg.addLine(to: CGPoint(x: x - rect.width * 0.06, y: rect.minY + rect.height * 0.88))
            cg.strokePath()
        }
    }

    private static func drawBolt(in cg: CGContext, rect: CGRect, color: UIColor) {
        cg.setFillColor(color.cgColor)
        let cx = rect.midX
        let path = UIBezierPath()
        path.move(to: CGPoint(x: cx + rect.width * 0.04, y: rect.minY + rect.height * 0.58))
        path.addLine(to: CGPoint(x: cx - rect.width * 0.14, y: rect.minY + rect.height * 0.78))
        path.addLine(to: CGPoint(x: cx + rect.width * 0.02, y: rect.minY + rect.height * 0.78))
        path.addLine(to: CGPoint(x: cx - rect.width * 0.06, y: rect.minY + rect.height * 0.96))
        path.addLine(to: CGPoint(x: cx + rect.width * 0.16, y: rect.minY + rect.height * 0.72))
        path.addLine(to: CGPoint(x: cx, y: rect.minY + rect.height * 0.72))
        path.close()
        cg.addPath(path.cgPath)
        cg.fillPath()
    }

    private static func drawSnowDots(in cg: CGContext, rect: CGRect, color: UIColor) {
        cg.setFillColor(color.cgColor)
        let r = max(1.4, rect.width * 0.06)
        let positions: [(CGFloat, CGFloat)] = [(0.34, 0.76), (0.64, 0.74), (0.50, 0.90)]
        for (fx, fy) in positions {
            let cx = rect.minX + rect.width * fx
            let cy = rect.minY + rect.height * fy
            cg.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        }
    }
}
