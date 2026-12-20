// Draws Overpin's app icon: swift tools/make_icon.swift Source/icon.png
// A deep teal tile: a dim window at the back, and a bright live copy of part of it lifted above, glowing in the
// accent color and held by a pin.

import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let size: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
ctx.translateBy(x: 0, y: size); ctx.scaleBy(x: 1, y: -1) // top-left origin

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func rounded(_ r: CGRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }
func circle(_ c: CGPoint, _ r: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }

let accent = 0x0F9D8C as UInt32
let bright = 0x2FD8C2 as UInt32
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: rgb(0x000000, 0.3).cgColor)
rgb(0x0A1F1E).setFill(); rounded(tile, 185).fill()
ctx.restoreGState()
ctx.saveGState()
rounded(tile, 185).addClip()
NSGradient(colors: [rgb(0x12403C), rgb(0x061312)])!.draw(in: tile, angle: 90)
NSGradient(colors: [rgb(accent, 0.45), rgb(accent, 0)])!.draw(fromCenter: CGPoint(x: 600, y: 380), radius: 0,
                                                            toCenter: CGPoint(x: 600, y: 380), radius: 470, options: [])

// The source window at the back: dim, with title bar dots and content bars.
let back = CGRect(x: 190, y: 400, width: 560, height: 400)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: rgb(0x000000, 0.45).cgColor)
rgb(0x1C3A38).setFill(); rounded(back, 44).fill()
ctx.restoreGState()
rgb(0x24504C).setFill(); rounded(CGRect(x: back.minX, y: back.minY, width: back.width, height: 70), 44).fill()
rgb(0x1C3A38).setFill(); NSBezierPath(rect: CGRect(x: back.minX, y: back.minY + 44, width: back.width, height: 26)).fill()
for (i, c) in [0x4E6E6B, 0x4E6E6B, 0x4E6E6B].enumerated() {
    rgb(UInt32(c)).setFill(); circle(CGPoint(x: back.minX + 48 + CGFloat(i) * 40, y: back.minY + 36), 12).fill()
}
for (i, w) in [380.0, 300, 420, 260].enumerated() {
    rgb(0x2E5A56).setFill(); rounded(CGRect(x: back.minX + 48, y: back.minY + 120 + CGFloat(i) * 60, width: w, height: 26), 13).fill()
}
// The part being copied, outlined.
let part = CGRect(x: back.minX + 300, y: back.minY + 150, width: 220, height: 150)
let dash = rounded(part, 18); dash.lineWidth = 8
dash.setLineDash([22, 16], count: 2, phase: 0)
rgb(bright, 0.55).setStroke(); dash.stroke()

// The pin: a lifted, bright copy with an accent glow.
let pin = CGRect(x: 420, y: 210, width: 420, height: 290)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 0), blur: 70, color: rgb(bright, 0.85).cgColor)
rgb(0xF4FBFA).setFill(); rounded(pin, 40).fill()
ctx.restoreGState()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 30), blur: 46, color: rgb(0x000000, 0.5).cgColor)
rgb(0xF4FBFA).setFill(); rounded(pin, 40).fill()
ctx.restoreGState()
ctx.saveGState()
rounded(pin, 40).addClip()
NSGradient(colors: [rgb(0xFFFFFF), rgb(0xDDF3F0)])!.draw(in: pin, angle: -90)
// a little chart, live
rgb(accent).setFill()
for (i, h) in [70.0, 120, 95, 160, 135, 190].enumerated() {
    rounded(CGRect(x: pin.minX + 56 + CGFloat(i) * 54, y: pin.maxY - 46 - h, width: 34, height: h), 10).fill()
}
ctx.restoreGState()
let ring = rounded(pin.insetBy(dx: 3, dy: 3), 37); ring.lineWidth = 6
rgb(bright).setStroke(); ring.stroke()

// The pin head, top-left corner of the copy.
let head = CGPoint(x: pin.minX + 18, y: pin.minY + 10)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 6, height: 16), blur: 22, color: rgb(0x000000, 0.5).cgColor)
let needle = NSBezierPath()
needle.move(to: CGPoint(x: head.x + 8, y: head.y + 40)); needle.line(to: CGPoint(x: head.x + 58, y: head.y + 108))
needle.lineWidth = 16; needle.lineCapStyle = .round
rgb(0xB9C7C5).setStroke(); needle.stroke()
rgb(accent).setFill(); circle(head, 62).fill()
ctx.restoreGState()
NSGradient(colors: [rgb(bright), rgb(accent), rgb(0x0A6F63)])!.draw(in: circle(head, 62), angle: -60)
rgb(0xFFFFFF, 0.6).setFill(); circle(CGPoint(x: head.x - 20, y: head.y - 22), 16).fill()
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
