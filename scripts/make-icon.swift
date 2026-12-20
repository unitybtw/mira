// Mira uygulama simgesini çizer ve .iconset klasörüne PNG olarak yazar.
// Kullanım: swift scripts/make-icon.swift <çıktı.iconset>
//
// Simge: Mira yıldızı. Gece göğünde sıcak renkli bir küre, önünden geçen eğik bir yörünge
// ve yörüngede küçük bir ay. 1024'lük ızgarada çizilir (824'lük gövde, 100 kenar boşluğu).
import AppKit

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

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    let small = pixels <= 64 // küçük boyutlarda ince ayrıntılar okunmaz, çizgiler kalınlaşır

    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)

    // Gövde gölgesi
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    ctx.addPath(shape)
    ctx.setFillColor(color(0x15122E))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()

    // Gece göğü: üstte mor, kenarlara doğru derin lacivert
    ctx.drawRadialGradient(
        gradient([(0x2E2560, 1, 0), (0x1A1640, 1, 0.55), (0x0C0A1D, 1, 1)]),
        startCenter: CGPoint(x: 512, y: 620), startRadius: 0,
        endCenter: CGPoint(x: 512, y: 620), endRadius: 640, options: [.drawsAfterEndLocation]
    )

    // Uzak yıldızlar (büyük boyutlarda)
    if !small {
        let stars: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (228, 790, 5, 0.55), (318, 852, 3, 0.4), (690, 838, 4, 0.5), (812, 640, 3, 0.35),
            (196, 420, 3, 0.3), (792, 230, 4, 0.35), (268, 214, 3, 0.25), (604, 176, 3, 0.3),
        ]
        for (x, y, r, a) in stars {
            ctx.setFillColor(color(0xFFFFFF, a))
            ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
    }

    // Yörünge: merkez, yarıçaplar ve eğim
    let center = CGPoint(x: 512, y: 500)
    let rx: CGFloat = 338, ry: CGFloat = 108, tilt: CGFloat = 18 * .pi / 180
    let ringWidth: CGFloat = small ? 40 : 24
    func orbit(from start: CGFloat, to end: CGFloat) -> CGPath {
        let t = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: tilt)
        let path = CGMutablePath()
        let steps = 160
        for i in 0...steps {
            let a = start + (end - start) * CGFloat(i) / CGFloat(steps)
            let p = CGPoint(x: rx * cos(a), y: ry * sin(a))
            i == 0 ? path.move(to: p, transform: t) : path.addLine(to: p, transform: t)
        }
        return path
    }
    func point(at a: CGFloat) -> CGPoint {
        CGPoint(x: rx * cos(a), y: ry * sin(a))
            .applying(CGAffineTransform(rotationAngle: tilt))
            .applying(CGAffineTransform(translationX: center.x, y: center.y))
    }

    // Yörüngenin arka yarısı: kürenin arkasında, soluk
    ctx.saveGState()
    ctx.addPath(orbit(from: 0, to: .pi))
    ctx.setLineWidth(ringWidth)
    ctx.setLineCap(.butt)
    ctx.setStrokeColor(color(0xB9AEFF, 0.42))
    ctx.strokePath()
    ctx.restoreGState()

    // Küre: arkasında sıcak bir ışıma
    let sphere = CGPoint(x: 512, y: 512), radius: CGFloat = 196
    ctx.drawRadialGradient(
        gradient([(0xFF7A6B, 0.42, 0), (0xC048C8, 0.16, 0.5), (0x8B3FD9, 0, 1)]),
        startCenter: sphere, startRadius: radius * 0.7,
        endCenter: sphere, endRadius: radius * 1.9, options: []
    )
    ctx.saveGState()
    ctx.addEllipse(in: CGRect(x: sphere.x - radius, y: sphere.y - radius, width: radius * 2, height: radius * 2))
    ctx.clip()
    // Sol üstten vuran ışık: şeftaliden mercana, gölge tarafta mora
    let light = CGPoint(x: 452, y: 590)
    ctx.drawRadialGradient(
        gradient([(0xFFE2BD, 1, 0), (0xFF9C78, 1, 0.3), (0xF2557F, 1, 0.62), (0x7A35D0, 1, 1)]),
        startCenter: light, startRadius: 0,
        endCenter: light, endRadius: radius * 1.75, options: [.drawsAfterEndLocation]
    )
    // Kenarda ince parlak hale (atmosfer)
    ctx.addEllipse(in: CGRect(x: sphere.x - radius, y: sphere.y - radius, width: radius * 2, height: radius * 2))
    ctx.setLineWidth(6)
    ctx.setStrokeColor(color(0xFFD7C2, 0.12))
    ctx.strokePath()
    ctx.restoreGState()

    // Yörüngenin ön yarısı: kürenin önünden geçer, gölgesi küreye düşer
    let front = orbit(from: .pi, to: 2 * .pi)
    let frontShape = front.copy(strokingWithWidth: ringWidth, lineCap: .butt, lineJoin: .round, miterLimit: 10)
    // Gölge yalnızca kürenin üstüne düşer
    ctx.saveGState()
    ctx.addEllipse(in: CGRect(x: sphere.x - radius, y: sphere.y - radius, width: radius * 2, height: radius * 2))
    ctx.clip()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 18, color: color(0x1A0B3A, 0.55))
    ctx.addPath(frontShape)
    ctx.setFillColor(color(0xE9E4FF))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(frontShape)
    ctx.clip()
    ctx.drawLinearGradient(
        gradient([(0xB9AEFF, 0.42, 0), (0xD4CAFF, 1, 0.2), (0xFFFFFF, 1, 0.55), (0xE6DEFF, 1, 0.82), (0xB9AEFF, 0.42, 1)]),
        start: CGPoint(x: 176, y: 0), end: CGPoint(x: 848, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    ctx.restoreGState()

    // Yörüngedeki küçük ay
    let moon = point(at: 0.22 * .pi)
    let moonRadius: CGFloat = small ? 34 : 24
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 26, color: color(0xFFFFFF, 0.85))
    ctx.setFillColor(color(0xFFFFFF))
    ctx.fillEllipse(in: CGRect(x: moon.x - moonRadius, y: moon.y - moonRadius, width: moonRadius * 2, height: moonRadius * 2))
    ctx.restoreGState()

    // Camsı üst parlaklık
    ctx.drawLinearGradient(
        gradient([(0xFFFFFF, 0.13, 0), (0xFFFFFF, 0, 1)]),
        start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 640), options: []
    )
    ctx.restoreGState()

    // İnce iç kenar
    ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 3, dy: 3), cornerWidth: 183, cornerHeight: 183, transform: nil))
    ctx.setLineWidth(6)
    ctx.setStrokeColor(color(0xFFFFFF, 0.12))
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let sizes: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, pixels) in sizes {
    try render(pixels: pixels).write(to: output.appendingPathComponent("\(name).png"))
}
