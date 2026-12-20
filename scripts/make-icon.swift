// Mira uygulama simgesini çizer ve .iconset klasörüne (veya tek PNG olarak) yazar.
// Kullanım:
//   swift scripts/make-icon.swift <çıktı.iconset> [dark|light]
//   swift scripts/make-icon.swift <çıktı.png> [dark|light]
//
// Tasarım: Minimal 2 — Negatif alanlı yörüngeli küre & 4 köşeli Mira yıldızı.
// - dark:  derin gece laciverti squircle, beyaz-buz küre, Apple mavisi & turkuaz şerit ve yıldız
// - light: saf beyaz/gümüş squircle, siyah/grafit küre, beyaz negatif alan kesimi (monokrom siyah-beyaz)
import AppKit

enum Variant: String {
    case dark, light
}

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func gradient(_ stops: [(UInt32, CGFloat, CGFloat)]) -> CGGradient {
    CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: stops.map { color($0.0, $0.1) } as CFArray,
        locations: stops.map { $0.2 }
    )!
}

func squirclePath(in rect: CGRect, radius: CGFloat) -> CGPath {
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    let cgPath = CGMutablePath()
    var points = [NSPoint](repeating: .zero, count: 3)
    for i in 0..<path.elementCount {
        switch path.element(at: i, associatedPoints: &points) {
        case .moveTo: cgPath.move(to: points[0])
        case .lineTo: cgPath.addLine(to: points[0])
        case .curveTo, .cubicCurveTo: cgPath.addCurve(to: points[2], control1: points[0], control2: points[1])
        case .quadraticCurveTo: cgPath.addQuadCurve(to: points[1], control: points[0])
        case .closePath: cgPath.closeSubpath()
        @unknown default: break
        }
    }
    return cgPath
}

func taperedOrbit(center: CGPoint, rx: CGFloat, ry: CGFloat, tilt: CGFloat,
                  a0: CGFloat, a1: CGFloat, widthAt: (CGFloat) -> CGFloat) -> CGPath {
    let t = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: tilt)
    let steps = 180
    var outerPts: [CGPoint] = []
    var innerPts: [CGPoint] = []
    for i in 0...steps {
        let u = CGFloat(i) / CGFloat(steps)
        let a = a0 + (a1 - a0) * u
        let x = rx * cos(a)
        let y = ry * sin(a)
        let nx = cos(a) / rx
        let ny = sin(a) / ry
        let len = hypot(nx, ny)
        let w = widthAt(u) * 0.5
        outerPts.append(CGPoint(x: x + (nx / len) * w, y: y + (ny / len) * w).applying(t))
        innerPts.append(CGPoint(x: x - (nx / len) * w, y: y - (ny / len) * w).applying(t))
    }
    let path = CGMutablePath()
    path.move(to: outerPts[0])
    for pt in outerPts.dropFirst() { path.addLine(to: pt) }
    for pt in innerPts.reversed() { path.addLine(to: pt) }
    path.closeSubpath()
    return path
}

func fourPointStar(cx: CGFloat, cy: CGFloat, outer: CGFloat, inner: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: cx, y: cy + outer))
    p.addQuadCurve(to: CGPoint(x: cx + outer, y: cy), control: CGPoint(x: cx + inner, y: cy + inner))
    p.addQuadCurve(to: CGPoint(x: cx, y: cy - outer), control: CGPoint(x: cx + inner, y: cy - inner))
    p.addQuadCurve(to: CGPoint(x: cx - outer, y: cy), control: CGPoint(x: cx - inner, y: cy - inner))
    p.addQuadCurve(to: CGPoint(x: cx, y: cy + outer), control: CGPoint(x: cx - inner, y: cy + inner))
    p.closeSubpath()
    return p
}

func render(pixels: Int, variant: Variant) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    let small = pixels <= 64

    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = squirclePath(in: body, radius: 186)

    // macOS standart gövde gölgesi
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -12),
        blur: 28,
        color: variant == .dark ? color(0x000000, 0.36) : color(0x000000, 0.16)
    )
    ctx.addPath(shape)
    ctx.setFillColor(variant == .dark ? color(0x070D1D) : color(0xFFFFFF))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()

    // Zemin
    switch variant {
    case .dark:
        ctx.drawLinearGradient(
            gradient([(0x0C1A33, 1, 0), (0x060C18, 1, 1)]),
            start: CGPoint(x: 512, y: body.maxY),
            end: CGPoint(x: 512, y: body.minY),
            options: []
        )
    case .light:
        ctx.drawLinearGradient(
            gradient([(0xFFFFFF, 1, 0), (0xF2F3F5, 1, 1)]),
            start: CGPoint(x: 512, y: body.maxY),
            end: CGPoint(x: 512, y: body.minY),
            options: []
        )
    }

    let center = CGPoint(x: 492, y: 486)
    let r: CGFloat = 194
    let rx: CGFloat = 296, ry: CGFloat = 88, tilt: CGFloat = 25 * .pi / 180
    let cutScale: CGFloat = small ? 1.18 : 1.0
    let stripeScale: CGFloat = small ? 1.15 : 1.0

    // Ana küre + gerçek negatif alan kesimi (zemin degrade'i kesimin içinden birebir görünür)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.saveGState()
    ctx.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
    ctx.clip()
    switch variant {
    case .dark:
        ctx.drawLinearGradient(
            gradient([(0xFFFFFF, 1, 0), (0xCEF2FF, 1, 0.52), (0x54D4FF, 1, 1)]),
            start: CGPoint(x: center.x - 120, y: center.y + 180),
            end: CGPoint(x: center.x + 140, y: center.y - 180),
            options: []
        )
    case .light:
        ctx.drawLinearGradient(
            gradient([(0x26282E, 1, 0), (0x0D0E12, 1, 1)]),
            start: CGPoint(x: center.x - 120, y: center.y + 180),
            end: CGPoint(x: center.x + 140, y: center.y - 180),
            options: []
        )
    }
    ctx.restoreGState()
    let cutBand = taperedOrbit(center: center, rx: rx, ry: ry, tilt: tilt, a0: .pi - 0.15, a1: 2 * .pi + 0.15) { u in
        (62 + 24 * sin(u * .pi)) * cutScale
    }
    ctx.saveGState()
    ctx.setBlendMode(.clear)
    ctx.addPath(cutBand)
    ctx.fillPath()
    ctx.restoreGState()
    ctx.endTransparencyLayer()

    // Kesimin içinden geçen yörünge şeridi
    let stripe = taperedOrbit(center: center, rx: rx, ry: ry, tilt: tilt, a0: .pi - 0.08, a1: 2 * .pi + 0.08) { u in
        (20 + 26 * sin(u * .pi)) * stripeScale
    }
    ctx.saveGState()
    ctx.addPath(stripe)
    ctx.clip()
    switch variant {
    case .dark:
        ctx.drawLinearGradient(
            gradient([(0x0A84FF, 1, 0), (0x2CE8FF, 1, 0.5), (0x90F6FF, 1, 1)]),
            start: CGPoint(x: center.x - rx, y: center.y - 120),
            end: CGPoint(x: center.x + rx, y: center.y + 120),
            options: []
        )
    case .light:
        ctx.drawLinearGradient(
            gradient([(0x0A0A0D, 1, 0), (0x2D3036, 1, 0.55), (0x0A0A0D, 1, 1)]),
            start: CGPoint(x: center.x - rx, y: center.y - 120),
            end: CGPoint(x: center.x + rx, y: center.y + 120),
            options: []
        )
    }
    ctx.restoreGState()

    // Sağ üstte 4 köşeli Mira yıldızı
    ctx.saveGState()
    let starOuter: CGFloat = small ? 84 : 76
    let star = fourPointStar(cx: 738, cy: 734, outer: starOuter, inner: small ? 16 : 13)
    ctx.addPath(star)
    ctx.clip()
    switch variant {
    case .dark:
        ctx.drawLinearGradient(
            gradient([(0xFFFFFF, 1, 0), (0x4EE8FF, 1, 1)]),
            start: CGPoint(x: 680, y: 790),
            end: CGPoint(x: 795, y: 675),
            options: []
        )
    case .light:
        ctx.drawLinearGradient(
            gradient([(0x2B2E36, 1, 0), (0x0B0C0F, 1, 1)]),
            start: CGPoint(x: 680, y: 790),
            end: CGPoint(x: 795, y: 675),
            options: []
        )
    }
    ctx.restoreGState()

    ctx.restoreGState()

    // İnce dış/iç kenar bitişi
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.setStrokeColor(variant == .dark ? color(0xFFFFFF, 0.11) : color(0x000000, 0.08))
    ctx.setLineWidth(small ? 6 : 3)
    ctx.strokePath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let args = CommandLine.arguments
let outputPath = args.count > 1 ? args[1] : "AppIcon.iconset"
let variant = (args.count > 2 ? Variant(rawValue: args[2]) : nil) ?? .dark

if outputPath.hasSuffix(".png") {
    let url = URL(fileURLWithPath: outputPath)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try render(pixels: 1024, variant: variant).write(to: url)
    print("OK: \(outputPath)")
} else {
    let out = URL(fileURLWithPath: outputPath)
    try? FileManager.default.removeItem(at: out)
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let sizes: [(String, Int)] = [
        ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
    ]
    for (name, pixels) in sizes {
        try render(pixels: pixels, variant: variant).write(to: out.appending(path: name))
    }
    print("OK: \(outputPath) (\(variant.rawValue))")
}
