// Genera el ícono de la app y el banner del README.
// Uso: swift scripts/make-art.swift  (desde la raíz del proyecto)
import AppKit

let bars: [CGFloat] = [0.28, 0.52, 0.80, 0.62, 1.0, 0.70, 0.44, 0.30]

func gradient() -> NSGradient {
    NSGradient(colors: [NSColor(red: 0.20, green: 0.16, blue: 0.55, alpha: 1),
                        NSColor(red: 0.45, green: 0.22, blue: 0.85, alpha: 1),
                        NSColor(red: 0.85, green: 0.30, blue: 0.75, alpha: 1)])!
}

/// Dibuja el ícono dentro de `rect` (cuadrado).
func drawIcon(in rect: NSRect) {
    let s = rect.width
    let inset = s * 0.09
    let body = rect.insetBy(dx: inset, dy: inset)
    let path = NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = s * 0.03
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
    shadow.set()
    gradient().draw(in: path, angle: -55)
    NSGraphicsContext.restoreGraphicsState()

    // Brillo sutil arriba
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    let gloss = NSBezierPath(ovalIn: NSRect(x: body.minX - body.width * 0.2, y: body.midY,
                                            width: body.width * 1.4, height: body.height))
    NSColor.white.withAlphaComponent(0.10).setFill()
    gloss.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Barras de onda
    let barW = body.width * 0.068
    let gap = body.width * 0.04
    let total = CGFloat(bars.count) * barW + CGFloat(bars.count - 1) * gap
    var x = body.midX - total / 2
    let maxH = body.height * 0.52
    let centerY = body.midY + body.height * 0.03
    NSColor.white.setFill()
    for b in bars {
        let h = maxH * b
        NSBezierPath(roundedRect: NSRect(x: x, y: centerY - h / 2, width: barW, height: h),
                     xRadius: barW / 2, yRadius: barW / 2).fill()
        x += barW + gap
    }

    // Punto de grabación
    let d = body.width * 0.20
    let dot = NSRect(x: body.maxX - d - body.width * 0.09, y: body.minY + body.width * 0.09, width: d, height: d)
    NSColor.white.setFill()
    NSBezierPath(ovalIn: dot.insetBy(dx: -d * 0.12, dy: -d * 0.12)).fill()
    NSColor(red: 0.95, green: 0.20, blue: 0.25, alpha: 1).setFill()
    NSBezierPath(ovalIn: dot).fill()
}

func render(width: Int, height: Int, _ draw: (NSRect) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(NSRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
try? fm.createDirectory(atPath: "assets", withIntermediateDirectories: true)

// Ícono 1024 + iconset
try! render(width: 1024, height: 1024, drawIcon).write(to: URL(fileURLWithPath: "assets/icon.png"))
let iconset = "build/AppIcon.iconset"
try? fm.removeItem(atPath: iconset)
try! fm.createDirectory(atPath: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = size * scale
        let name = scale == 1 ? "icon_\(size)x\(size).png" : "icon_\(size)x\(size)@2x.png"
        try! render(width: px, height: px, drawIcon).write(to: URL(fileURLWithPath: "\(iconset)/\(name)"))
    }
}

// Banner 1280x640 (también sirve como vista previa social de GitHub)
let banner = render(width: 1280, height: 640) { r in
    NSGradient(colors: [NSColor(red: 0.07, green: 0.06, blue: 0.16, alpha: 1),
                        NSColor(red: 0.16, green: 0.10, blue: 0.34, alpha: 1)])!.draw(in: r, angle: -30)

    // Onda decorativa de fondo
    NSColor.white.withAlphaComponent(0.05).setFill()
    var x: CGFloat = 0
    var i = 0
    while x < r.width {
        let h = 60 + 220 * abs(sin(CGFloat(i) * 0.37) * cos(CGFloat(i) * 0.11))
        NSBezierPath(roundedRect: NSRect(x: x, y: r.midY - h / 2, width: 10, height: h), xRadius: 5, yRadius: 5).fill()
        x += 22; i += 1
    }

    drawIcon(in: NSRect(x: 90, y: 170, width: 300, height: 300))

    let title: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 78, weight: .bold), .foregroundColor: NSColor.white]
    let sub: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 32, weight: .regular),
        .foregroundColor: NSColor.white.withAlphaComponent(0.78)]
    let tag: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 24, weight: .semibold),
        .foregroundColor: NSColor(red: 0.80, green: 0.70, blue: 1.0, alpha: 1)]
    ("Grabador de Audio" as NSString).draw(at: NSPoint(x: 430, y: 350), withAttributes: title)
    ("Graba solo el audio de una app en macOS." as NSString).draw(at: NSPoint(x: 434, y: 295), withAttributes: sub)
    ("Ideal para reuniones de Teams, Zoom o Meet." as NSString).draw(at: NSPoint(x: 434, y: 252), withAttributes: sub)
    ("SIN VIDEO  ·  ~28 MB POR HORA  ·  LISTO PARA TRANSCRIBIR CON IA" as NSString)
        .draw(at: NSPoint(x: 436, y: 190), withAttributes: tag)
}
try! banner.write(to: URL(fileURLWithPath: "assets/banner.png"))
print("Arte generado en assets/ y build/AppIcon.iconset")
