import AppKit

// Draw at Finder points, including a second representation for Retina screens.
let size = NSSize(width: 680, height: 500)
let mint = NSColor(srgbRed: 1, green: 0.39, blue: 0.12, alpha: 1)

func label(_ text: String, y: CGFloat, font: NSFont, color: NSColor) {
    let line = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
    line.draw(at: NSPoint(x: round((size.width - line.size().width) / 2), y: y))
}

func paint() {
    let bounds = NSRect(origin: .zero, size: size)
    NSGradient(starting: NSColor(srgbRed: 0.09, green: 0.13, blue: 0.15, alpha: 1),
               ending: NSColor(srgbRed: 0.035, green: 0.045, blue: 0.07, alpha: 1))!
        .draw(in: bounds, angle: -90)
    NSGraphicsContext.current!.cgContext.translateBy(x: 0, y: 100)
    // Echo the response curve from the icon on either side of the title.
    for side in [-1.0, 1.0] {
        for band in 0...12 {
            let path = NSBezierPath()
            let i = Double(band)
            for x in 0...230 {
                let t = Double(x)
                let peak = exp(-pow((t - 111 + i * 3) / 32, 2))
                let dip = exp(-pow((t - 161 - i * 2) / 23, 2))
                let y = 325 + (34 - i * 2) * peak - 12 * dip - i * 1.7
                let p = NSPoint(x: 340 + side * (340 - t), y: y)
                if x == 0 { path.move(to: p) } else { path.line(to: p) }
            }
            mint.withAlphaComponent(band == 0 ? 0.85 : 0.25 - i * 0.016).setStroke()
            path.lineWidth = band == 0 ? 1.8 : 0.7
            path.stroke()
        }
    }
    label("Contour 1.11.0 Studio Edition", y: 300, font: .systemFont(ofSize: 29, weight: .semibold), color: .white)
    label("Drag Contour 1.11.0 to Applications", y: 267,
          font: .systemFont(ofSize: 17, weight: .medium), color: .init(white: 0.88, alpha: 1))
    // Finder chooses black or white text according to the system appearance.
    for center in [176.0, 504.0] {
        NSColor(srgbRed: 0.405, green: 0.478, blue: 0.49, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: center - 66, y: 119, width: 132, height: 34),
                     xRadius: 17, yRadius: 17).fill()
    }
    NSColor(srgbRed: 0.405, green: 0.478, blue: 0.49, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 244, y: -84, width: 192, height: 67),
                 xRadius: 16, yRadius: 16).fill()
    let arrow = NSBezierPath()
    arrow.move(to: .init(x: 292, y: 204))
    arrow.line(to: .init(x: 388, y: 204))
    arrow.move(to: .init(x: 372, y: 220))
    arrow.line(to: .init(x: 388, y: 204))
    arrow.line(to: .init(x: 372, y: 188))
    arrow.lineWidth = 3
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    mint.setStroke()
    arrow.stroke()
}

for scale in 1...2 {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 680 * scale,
        pixelsHigh: 500 * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    paint()
    NSGraphicsContext.restoreGraphicsState()
    let suffix = scale == 1 ? "" : "@2x"
    let url = URL(fileURLWithPath: ".build/release/background\(suffix).png")
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}
