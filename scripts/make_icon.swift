// Uygulama ikonunu çizer: swift scripts/make_icon.swift <çıktı.iconset>
// Krem zemin üzerinde siyah bir plak: oluklar, sabit ışık yansıması, kırmızı etiket ve orta delik.
// Renkler sitedeki (docs/index.html) --vinyl, --label ve --cream değerleriyle aynı.
import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
let creamTop = rgb(0xF7F0E4), creamBottom = rgb(0xE9DDC8)
let vinyl = rgb(0x141211), label = rgb(0xE0482D), labelDark = rgb(0xB8371F)

func circle(_ c: CGPoint, _ r: CGFloat) -> CGRect { CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r) }

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let space = CGColorSpace(name: CGColorSpace.sRGB)!

    // Zemin: macOS ikon ızgarasına uygun yuvarlatılmış kare
    let inset = s * 0.098
    let tile = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: tile.width * 0.225, cornerHeight: tile.width * 0.225, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.008), blur: s * 0.02, color: rgb(0x000000, 0.35))
    ctx.addPath(tilePath); ctx.setFillColor(creamBottom); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    let bg = CGGradient(colorsSpace: space, colors: [creamTop, creamBottom] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])

    // Plak
    let c = CGPoint(x: s / 2, y: s / 2)
    let R = tile.width * 0.40
    let labelR = R * 0.36
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: rgb(0x000000, 0.30))
    ctx.setFillColor(vinyl); ctx.fillEllipse(in: circle(c, R))
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addEllipse(in: circle(c, R)); ctx.clip()
    // Oluklar (küçük boyutlarda çizgiler bulanıklaşacağı için atlanır)
    if px >= 64 {
        let step = max(R / 26, 1.2)
        var r = labelR * 1.18
        var i = 0
        while r < R * 0.97 {
            ctx.setStrokeColor(rgb(0xFFFFFF, i % 3 == 0 ? 0.075 : 0.035))
            ctx.setLineWidth(max(s / 1024, 0.5))
            ctx.strokeEllipse(in: circle(c, r))
            r += step; i += 1
        }
    }
    // Işık yansıması: karşılıklı iki parlak dilim (plak dönse de yerinde duran yansıma)
    // Yumuşak kenar için 1 derecelik dilimler, ortadan kenara doğru sönen saydamlıkla
    let half = 16.0, peak = 0.15
    for base in [50.0, 230.0] {
        var a = -half
        while a < half {
            let alpha = peak * (1 - abs(a + 0.5) / half)
            let a0 = CGFloat((base + a) * .pi / 180), a1 = CGFloat((base + a + 1.05) * .pi / 180)
            ctx.move(to: c)
            ctx.addArc(center: c, radius: R, startAngle: a0, endAngle: a1, clockwise: false)
            ctx.closePath()
            ctx.setFillColor(rgb(0xFFFFFF, CGFloat(alpha)))
            ctx.fillPath()
            a += 1
        }
    }
    // Dış kenar parıltısı
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.10)); ctx.setLineWidth(max(s / 256, 0.5))
    ctx.strokeEllipse(in: circle(c, R - max(s / 512, 0.25)))
    ctx.restoreGState()

    // Etiket
    let labelGrad = CGGradient(colorsSpace: space, colors: [label, labelDark] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    ctx.addEllipse(in: circle(c, labelR)); ctx.clip()
    ctx.drawRadialGradient(labelGrad, startCenter: CGPoint(x: c.x - labelR * 0.3, y: c.y + labelR * 0.3), startRadius: 0,
                           endCenter: c, endRadius: labelR * 1.1, options: [.drawsAfterEndLocation])
    if px >= 128 {
        ctx.setStrokeColor(rgb(0xF7F0E4, 0.55)); ctx.setLineWidth(s / 400)
        ctx.strokeEllipse(in: circle(c, labelR * 0.78))
    }
    ctx.restoreGState()

    // Orta delik
    ctx.setFillColor(creamTop)
    ctx.fillEllipse(in: circle(c, max(labelR * 0.14, 0.8)))

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let sizes: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in sizes {
    try! render(px).write(to: URL(fileURLWithPath: "\(outDir)/\(name).png"))
}
