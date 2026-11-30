#!/usr/bin/env swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count > 1 else {
    fputs("Usage: generate-icon.swift <output-icns-path>\n", stderr)
    exit(1)
}

let outputICNSPath = CommandLine.arguments[1]

// Standard macOS ICNS chunk types wrapping PNG payloads
let icnsEntries: [(String, Int)] = [
    ("icp4", 16),   // 16x16
    ("ic11", 32),   // 16x16@2x
    ("icp5", 32),   // 32x32
    ("ic12", 64),   // 32x32@2x
    ("ic07", 128),  // 128x128
    ("ic13", 256),  // 128x128@2x
    ("ic08", 256),  // 256x256
    ("ic14", 512),  // 256x256@2x
    ("ic09", 512),  // 512x512
    ("ic10", 1024), // 512x512@2x
]

func renderIconPNG(pixelSize: Int) throws -> Data {
    let size = CGFloat(pixelSize)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw NSError(domain: "IconGen", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create CGContext"])
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let inset = size * 0.08
    let cardRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = cardRect.width * 0.225
    let roundedPath = CGPath(roundedRect: cardRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Background gradient (deep indigo -> midnight slate)
    ctx.saveGState()
    ctx.addPath(roundedPath)
    ctx.clip()

    let colors = [
        CGColor(colorSpace: colorSpace, components: [0.16, 0.26, 0.62, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.08, 0.12, 0.28, 1.0])!
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: size / 2, y: cardRect.maxY),
            end: CGPoint(x: size / 2, y: cardRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Subtle glass border
    ctx.addPath(roundedPath)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.22])!)
    ctx.setLineWidth(max(1.0, size * 0.015))
    ctx.strokePath()

    // Timer track ring
    let center = CGPoint(x: size / 2, y: size / 2)
    let ringRadius = size * 0.27
    let ringWidth = max(1.5, size * 0.068)

    ctx.addArc(center: center, radius: ringRadius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.18])!)
    ctx.setLineWidth(ringWidth)
    ctx.strokePath()

    // Active progress arc (mint emerald)
    ctx.addArc(
        center: center,
        radius: ringRadius,
        startAngle: .pi / 2,
        endAngle: -.pi * 0.92,
        clockwise: true
    )
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.32, 0.88, 0.68, 1.0])!)
    ctx.setLineWidth(ringWidth)
    ctx.setLineCap(.round)
    ctx.strokePath()

    // Crisp white checkmark
    ctx.beginPath()
    ctx.move(to: CGPoint(x: center.x - size * 0.105, y: center.y - size * 0.005))
    ctx.addLine(to: CGPoint(x: center.x - size * 0.025, y: center.y - size * 0.085))
    ctx.addLine(to: CGPoint(x: center.x + size * 0.115, y: center.y + size * 0.085))
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.98])!)
    ctx.setLineWidth(max(1.5, size * 0.062))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()

    guard let image = ctx.makeImage() else {
        throw NSError(domain: "IconGen", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to create CGImage"])
    }

    let mutableData = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "IconGen", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to create PNG destination"])
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "IconGen", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize PNG"])
    }
    return mutableData as Data
}

func appendBigEndianUInt32(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    Swift.withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

var body = Data()
var cache: [Int: Data] = [:]

for (fourCC, px) in icnsEntries {
    let pngData: Data
    if let cached = cache[px] {
        pngData = cached
    } else {
        let rendered = try renderIconPNG(pixelSize: px)
        cache[px] = rendered
        pngData = rendered
    }
    body.append(contentsOf: fourCC.utf8)
    appendBigEndianUInt32(UInt32(8 + pngData.count), to: &body)
    body.append(pngData)
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
appendBigEndianUInt32(UInt32(8 + body.count), to: &icns)
icns.append(body)

try icns.write(to: URL(fileURLWithPath: outputICNSPath), options: .atomic)
