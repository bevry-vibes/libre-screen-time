#!/usr/bin/env swift
import AppKit
import Foundation

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/icon_1024.png"
let size = 1024

guard let bitmap = NSBitmapImageRep(
	bitmapDataPlanes: nil,
	pixelsWide: size,
	pixelsHigh: size,
	bitsPerSample: 8,
	samplesPerPixel: 4,
	hasAlpha: true,
	isPlanar: false,
	colorSpaceName: .deviceRGB,
	bytesPerRow: 0,
	bitsPerPixel: 0
) else { fatalError("No bitmap") }
guard let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { fatalError("No graphics context") }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = graphics
let context = graphics.cgContext

let bounds = CGRect(x: 0, y: 0, width: size, height: size)
let cornerRadius: CGFloat = 228
let path = CGPath(roundedRect: bounds.insetBy(dx: 20, dy: 20), cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
context.addPath(path)
context.clip()

let colors = [
	CGColor(red: 0.10, green: 0.36, blue: 0.86, alpha: 1.0),
	CGColor(red: 0.22, green: 0.16, blue: 0.62, alpha: 1.0),
] as CFArray
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: CGFloat(size)), end: CGPoint(x: CGFloat(size), y: 0), options: [])

let plate = CGRect(x: 192, y: 236, width: 640, height: 468)
let platePath = CGPath(roundedRect: plate, cornerWidth: 64, cornerHeight: 64, transform: nil)
context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
context.addPath(platePath)
context.fillPath()
context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.92))
context.setLineWidth(22)
context.addPath(platePath)
context.strokePath()

context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.92))
context.fill(CGRect(x: 460, y: 150, width: 104, height: 86))
context.fill(CGRect(x: 356, y: 118, width: 312, height: 36))

let cx: CGFloat = 512
let cy: CGFloat = 470
let w: CGFloat = 150
let h: CGFloat = 210
let top = cy + h / 2
let bottom = cy - h / 2
context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
context.move(to: CGPoint(x: cx - w / 2, y: top))
context.addLine(to: CGPoint(x: cx + w / 2, y: top))
context.addLine(to: CGPoint(x: cx + 12, y: cy))
context.addLine(to: CGPoint(x: cx - 12, y: cy))
context.closePath()
context.fillPath()
context.move(to: CGPoint(x: cx - w / 2, y: bottom))
context.addLine(to: CGPoint(x: cx + w / 2, y: bottom))
context.addLine(to: CGPoint(x: cx + 12, y: cy))
context.addLine(to: CGPoint(x: cx - 12, y: cy))
context.closePath()
context.fillPath()
context.fill(CGRect(x: cx - w / 2 - 12, y: top - 6, width: w + 24, height: 20))
context.fill(CGRect(x: cx - w / 2 - 12, y: bottom - 14, width: w + 24, height: 20))

NSGraphicsContext.restoreGraphicsState()

guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Failed to encode icon") }
let url = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
try png.write(to: url)
print("wrote \(outputPath)")
