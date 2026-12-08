// Draws Paneler's app icon: a window settled into its spot on a grid.
// Usage: swift make-icon.swift <out.png> [size]
import AppKit
import CoreGraphics

let args = CommandLine.arguments
let out = args[1]
let size = CGFloat(args.count > 2 ? Double(args[2])! : 1024)
let s = size / 1024

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.scaleBy(x: s, y: s)
ctx.translateBy(x: 0, y: 1024); ctx.scaleBy(x: 1, y: -1)

// macOS icon grid: an 824 pt rounded square centered on the 1024 canvas.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 28, color: rgb(0x0B1220, 0.25))
ctx.addPath(tilePath); ctx.setFillColor(rgb(0x1E293B)); ctx.fillPath()
ctx.restoreGState()

// Background gradient inside the tile.
ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
let gradient = CGGradient(colorsSpace: cs, colors: [rgb(0x334155), rgb(0x0F172A)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])

// The grid: thin lines dividing the screen into thirds.
ctx.setStrokeColor(rgb(0xFFFFFF, 0.12)); ctx.setLineWidth(6)
for t in [1.0 / 3, 2.0 / 3] {
    let x = 180 + 664 * t, y = 220 + 584 * t
    ctx.move(to: CGPoint(x: x, y: 220)); ctx.addLine(to: CGPoint(x: x, y: 804))
    ctx.move(to: CGPoint(x: 180, y: y)); ctx.addLine(to: CGPoint(x: 844, y: y))
}
ctx.strokePath()

// The window in its spot: the left two thirds, with a title bar.
let win = CGRect(x: 196, y: 236, width: 664 * 2 / 3 - 32, height: 552)
let winPath = CGPath(roundedRect: win, cornerWidth: 36, cornerHeight: 36, transform: nil)
ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 24, color: rgb(0x000000, 0.35))
ctx.addPath(winPath); ctx.setFillColor(rgb(0xF8FAFC)); ctx.fillPath()
ctx.setShadow(offset: .zero, blur: 0, color: nil)
ctx.addPath(CGPath(roundedRect: CGRect(x: win.minX, y: win.minY, width: win.width, height: 84), cornerWidth: 36, cornerHeight: 36, transform: nil))
ctx.setFillColor(rgb(0x38BDF8)); ctx.fillPath()
ctx.setFillColor(rgb(0x38BDF8)); ctx.fill(CGRect(x: win.minX, y: win.minY + 48, width: win.width, height: 36))
for (i, c) in [0xF87171, 0xFBBF24, 0x34D399].enumerated() {
    ctx.setFillColor(rgb(UInt32(c)))
    ctx.fillEllipse(in: CGRect(x: win.minX + 34 + CGFloat(i) * 48, y: win.minY + 26, width: 30, height: 30))
}
// The empty spot beside it, outlined.
let spot = CGRect(x: 196 + 664 * 2 / 3, y: 236, width: 664 / 3 - 32, height: 552)
ctx.addPath(CGPath(roundedRect: spot, cornerWidth: 36, cornerHeight: 36, transform: nil))
ctx.setStrokeColor(rgb(0x38BDF8, 0.8)); ctx.setLineWidth(10); ctx.setLineDash(phase: 0, lengths: [28, 20]); ctx.strokePath()
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
