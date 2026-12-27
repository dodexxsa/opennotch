// Draws the app icon: swift Resources/icon.swift out.png
import AppKit
let n = 1024.0, rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let c = NSGraphicsContext.current!.cgContext
func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a) }
func gradient(_ cs: [CGColor]) -> CGGradient { CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cs as CFArray, locations: nil)! }
let tile = CGRect(x: 100, y: 100, width: 824, height: 824), plate = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
c.saveGState(); c.setShadow(offset: .init(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, 0.35)); c.addPath(plate); c.setFillColor(rgb(30, 40, 70)); c.fillPath(); c.restoreGState()
c.saveGState(); c.addPath(plate); c.clip()
c.drawLinearGradient(gradient([rgb(255, 176, 74), rgb(226, 92, 88), rgb(70, 52, 126), rgb(20, 24, 58)]), start: .init(x: 330, y: 100), end: .init(x: 640, y: 924), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
// The notch, curved into the top edge.
let l = 262.0, r = 762.0, top = 924.0, bottom = 560.0, e = 62.0, k = 120.0, p = CGMutablePath()
p.move(to: .init(x: l - e, y: top)); p.addQuadCurve(to: .init(x: l, y: top - e), control: .init(x: l, y: top)); p.addLine(to: .init(x: l, y: bottom + k))
p.addQuadCurve(to: .init(x: l + k, y: bottom), control: .init(x: l, y: bottom)); p.addLine(to: .init(x: r - k, y: bottom)); p.addQuadCurve(to: .init(x: r, y: bottom + k), control: .init(x: r, y: bottom))
p.addLine(to: .init(x: r, y: top - e)); p.addQuadCurve(to: .init(x: r + e, y: top), control: .init(x: r, y: top)); p.closeSubpath()
c.saveGState(); c.setShadow(offset: .init(width: 0, height: -18), blur: 50, color: rgb(0, 0, 0, 0.45)); c.addPath(p); c.setFillColor(rgb(10, 11, 16)); c.fillPath(); c.restoreGState()
// Notchi's eyes, looking down at your work.
for x in [420.0, 604.0] { c.setFillColor(rgb(255, 255, 255)); c.fillEllipse(in: .init(x: x - 46, y: 662, width: 92, height: 112)); c.setFillColor(rgb(10, 11, 16)); c.fillEllipse(in: .init(x: x - 24, y: 670, width: 48, height: 58)) }
// The amber ruler.
for i in 0..<17 { let tall = i % 4 == 0, x = 232.0 + Double(i) * 35, h = tall ? 96.0 : 54; c.setFillColor(rgb(255, 255, 255, tall ? 0.95 : 0.6)); c.addPath(CGPath(roundedRect: .init(x: x - 6, y: 250, width: 12, height: h), cornerWidth: 6, cornerHeight: 6, transform: nil)); c.fillPath() }
c.addPath(CGPath(roundedRect: .init(x: 503, y: 232, width: 18, height: 200), cornerWidth: 9, cornerHeight: 9, transform: nil)); c.setFillColor(rgb(255, 205, 96)); c.fillPath()
c.restoreGState()
c.addPath(CGPath(roundedRect: tile.insetBy(dx: 2, dy: 2), cornerWidth: 184, cornerHeight: 184, transform: nil)); c.setStrokeColor(rgb(255, 255, 255, 0.22)); c.setLineWidth(4); c.strokePath()
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
