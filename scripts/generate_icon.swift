import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output.iconset>\n", stderr)
    exit(1)
}

let iconsetPath = CommandLine.arguments[1]
let fm = FileManager.default
try? fm.removeItem(atPath: iconsetPath)
try fm.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Failed to create CGContext")
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // macOS 规范留白 (约 9.8% 边距)
    let inset = s * 0.098
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.225

    // 外阴影
    ctx.saveGState()
    let bgPath = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.036,
        color: CGColor(red: 0.03, green: 0.12, blue: 0.30, alpha: 0.32)
    )
    ctx.addPath(bgPath)
    ctx.setFillColor(CGColor(red: 0.08, green: 0.42, blue: 0.96, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // 渐变背景
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let colors = [
        CGColor(red: 0.05, green: 0.64, blue: 0.98, alpha: 1.0), // 明亮天青蓝
        CGColor(red: 0.12, green: 0.36, blue: 0.95, alpha: 1.0), // 苹果主蓝
        CGColor(red: 0.31, green: 0.18, blue: 0.86, alpha: 1.0)  // 深靛紫
    ] as CFArray
    let locations: [CGFloat] = [0.0, 0.52, 1.0]
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }

    // 顶部柔和光晕
    let glowColors = [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.26),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0, 1]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: rect.midX - rect.width * 0.15, y: rect.maxY),
            startRadius: 0,
            endCenter: CGPoint(x: rect.midX, y: rect.midY),
            endRadius: rect.width * 0.72,
            options: []
        )
    }

    // 内描边质感
    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.setLineWidth(max(1, s * 0.008))
    ctx.strokePath()
    ctx.restoreGState()

    // 居中纯白“分流双轨箭头”图形（使用透明度图层统一投影，确保交汇处浑然一体无接缝）
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.014),
        blur: s * 0.028,
        color: CGColor(red: 0.04, green: 0.08, blue: 0.28, alpha: 0.30)
    )
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)

    let strokeWidth = max(2.0, s * 0.064)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1.0))
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1.0))
    ctx.setLineWidth(strokeWidth)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    let cx = rect.midX
    let cy = rect.midY
    let w = rect.width
    let h = rect.height

    let startX = cx - w * 0.27
    let splitX = cx - w * 0.04
    let endX = cx + w * 0.25
    let topY = cy + h * 0.175
    let bottomY = cy - h * 0.175

    // 左侧入口干道
    ctx.beginPath()
    ctx.move(to: CGPoint(x: startX, y: cy))
    ctx.addLine(to: CGPoint(x: splitX, y: cy))
    ctx.strokePath()

    // 入口圆点
    let dotR = strokeWidth * 0.80
    ctx.fillEllipse(in: CGRect(x: startX - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2))

    // 上分支贝塞尔曲线
    ctx.beginPath()
    ctx.move(to: CGPoint(x: splitX, y: cy))
    ctx.addCurve(
        to: CGPoint(x: endX, y: topY),
        control1: CGPoint(x: splitX + w * 0.12, y: cy),
        control2: CGPoint(x: endX - w * 0.14, y: topY)
    )
    ctx.strokePath()

    // 下分支贝塞尔曲线
    ctx.beginPath()
    ctx.move(to: CGPoint(x: splitX, y: cy))
    ctx.addCurve(
        to: CGPoint(x: endX, y: bottomY),
        control1: CGPoint(x: splitX + w * 0.12, y: cy),
        control2: CGPoint(x: endX - w * 0.14, y: bottomY)
    )
    ctx.strokePath()

    // 箭头头部
    func drawArrowHead(tip: CGPoint) {
        let len = w * 0.105
        let spread = w * 0.082
        ctx.beginPath()
        ctx.move(to: CGPoint(x: tip.x - len, y: tip.y + spread))
        ctx.addLine(to: tip)
        ctx.addLine(to: CGPoint(x: tip.x - len, y: tip.y - spread))
        ctx.strokePath()
    }

    drawArrowHead(tip: CGPoint(x: endX + w * 0.02, y: topY))
    drawArrowHead(tip: CGPoint(x: endX + w * 0.02, y: bottomY))

    ctx.endTransparencyLayer()
    ctx.restoreGState()

    guard let cgImage = ctx.makeImage() else {
        fatalError("Failed to make CGImage")
    }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    rep.size = NSSize(width: size, height: size)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to encode PNG")
    }
    return png
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    let data = renderIcon(size: px)
    let dest = (iconsetPath as NSString).appendingPathComponent(filename)
    try data.write(to: URL(fileURLWithPath: dest))
}

print("Generated iconset at \(iconsetPath)")
