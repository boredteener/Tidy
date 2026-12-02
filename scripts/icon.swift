#!/usr/bin/env swift
import AppKit
let size = 1024
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ rad: CGFloat, _ c: NSColor) {
    c.setFill()
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: rad, yRadius: rad).fill()
}
color(0.89,0.84,0.97).setFill()
NSBezierPath(rect: NSRect(x: 0, y: 0, width: CGFloat(size), height: CGFloat(size))).fill()
rect(235, 208, 500, 590, 96, color(0.68,0.55,0.85))
rect(300, 265, 500, 590, 96, color(0.99,0.98,1.0))
let check = NSBezierPath()
check.move(to: NSPoint(x: 420,y: 550))
check.line(to: NSPoint(x: 518,y: 449))
check.line(to: NSPoint(x: 687,y: 650))
check.lineWidth = 55
check.lineCapStyle = .round
check.lineJoinStyle = .round
color(0.49,0.33,0.74).setStroke()
check.stroke()
NSGraphicsContext.restoreGraphicsState()
let folder = URL(fileURLWithPath: "Tidy/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
try bitmap.representation(using: NSBitmapImageRep.FileType.png, properties: [:])!.write(to: folder.appendingPathComponent("Icon.png"))
try Data(#"{"images":[{"filename":"Icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#.utf8).write(to: folder.appendingPathComponent("Contents.json"))
try Data(#"{"info":{"author":"xcode","version":1}}"#.utf8).write(to: folder.deletingLastPathComponent().appendingPathComponent("Contents.json"))
