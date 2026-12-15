import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: swift generate_mac_icon.swift <input.png> <output.png>\n", stderr)
    exit(1)
}

let inputPath = CommandLine.arguments[1]
let outputPath = CommandLine.arguments[2]

guard let nsImage = NSImage(contentsOfFile: inputPath),
      let cgSource = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load image at \(inputPath)\n", stderr)
    exit(1)
}

let srcW = cgSource.width
let srcH = cgSource.height
let bytesPerRow = srcW * 4
var pixels = [UInt8](repeating: 255, count: srcH * bytesPerRow)
let colorSpace = CGColorSpaceCreateDeviceRGB()

guard let scanCtx = CGContext(
    data: &pixels,
    width: srcW,
    height: srcH,
    bitsPerComponent: 8,
    bytesPerRow: bytesPerRow,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    exit(1)
}
scanCtx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
scanCtx.fill(CGRect(x: 0, y: 0, width: srcW, height: srcH))
scanCtx.draw(cgSource, in: CGRect(x: 0, y: 0, width: srcW, height: srcH))

// 1. Flood-fill exterior white pixels from top, left, and right borders
// so interior white hair highlights remain 100% opaque while exterior background becomes cleanly transparent.
var visited = [Bool](repeating: false, count: srcW * srcH)
var queue = [Int]()
queue.reserveCapacity(srcW * 4)

@inline(__always)
func isBgWhite(_ idx: Int) -> Bool {
    let off = idx * 4
    let r = Int(pixels[off])
    let g = Int(pixels[off + 1])
    let b = Int(pixels[off + 2])
    return r >= 238 && g >= 238 && b >= 238
}

for x in 0..<srcW {
    let topIdx = x
    if isBgWhite(topIdx) && !visited[topIdx] { visited[topIdx] = true; queue.append(topIdx) }
}
for y in 0..<srcH {
    let leftIdx = y * srcW
    if isBgWhite(leftIdx) && !visited[leftIdx] { visited[leftIdx] = true; queue.append(leftIdx) }
    let rightIdx = y * srcW + (srcW - 1)
    if isBgWhite(rightIdx) && !visited[rightIdx] { visited[rightIdx] = true; queue.append(rightIdx) }
}

var head = 0
while head < queue.count {
    let cur = queue[head]
    head += 1
    let off = cur * 4
    pixels[off] = 0
    pixels[off + 1] = 0
    pixels[off + 2] = 0
    pixels[off + 3] = 0

    let x = cur % srcW
    let y = cur / srcW
    if x > 0 {
        let n = cur - 1
        if !visited[n] && isBgWhite(n) { visited[n] = true; queue.append(n) }
    }
    if x + 1 < srcW {
        let n = cur + 1
        if !visited[n] && isBgWhite(n) { visited[n] = true; queue.append(n) }
    }
    if y > 0 {
        let n = cur - srcW
        if !visited[n] && isBgWhite(n) { visited[n] = true; queue.append(n) }
    }
    if y + 1 < srcH {
        let n = cur + srcW
        if !visited[n] && isBgWhite(n) { visited[n] = true; queue.append(n) }
    }
}

var feathered = pixels
for y in 1..<(srcH - 1) {
    for x in 1..<(srcW - 1) {
        let idx = y * srcW + x
        let off = idx * 4
        if pixels[off + 3] == 0 { continue }
        let neighborsTransparent =
            (pixels[(idx - 1) * 4 + 3] == 0 ? 1 : 0) +
            (pixels[(idx + 1) * 4 + 3] == 0 ? 1 : 0) +
            (pixels[(idx - srcW) * 4 + 3] == 0 ? 1 : 0) +
            (pixels[(idx + srcW) * 4 + 3] == 0 ? 1 : 0)
        if neighborsTransparent > 0 {
            let lum = (Int(pixels[off]) + Int(pixels[off + 1]) + Int(pixels[off + 2])) / 3
            if lum > 222 {
                feathered[off + 3] = 96
            }
        }
    }
}

var minX = srcW, maxX = -1, minY = srcH, maxY = -1
for y in 0..<srcH {
    for x in 0..<srcW {
        let a = feathered[(y * srcW + x) * 4 + 3]
        if a > 10 {
            if x < minX { minX = x }
            if x > maxX { maxX = x }
            if y < minY { minY = y }
            if y > maxY { maxY = y }
        }
    }
}

guard let alphaProvider = CGDataProvider(data: Data(feathered) as CFData),
      let cleanCG = CGImage(
          width: srcW,
          height: srcH,
          bitsPerComponent: 8,
          bitsPerPixel: 32,
          bytesPerRow: bytesPerRow,
          space: colorSpace,
          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
          provider: alphaProvider,
          decode: nil,
          shouldInterpolate: true,
          intent: .defaultIntent
      ) else {
    exit(1)
}

let cropRect = (maxX > minX && maxY > minY)
    ? CGRect(x: CGFloat(minX), y: CGFloat(minY), width: CGFloat(maxX - minX + 1), height: CGFloat(maxY - minY + 1))
    : CGRect(x: 0, y: 0, width: CGFloat(srcW), height: CGFloat(srcH))
let croppedArt = cleanCG.cropping(to: cropRect) ?? cleanCG

let canvasSize = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: canvasSize,
    pixelsHigh: canvasSize,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .calibratedRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
rep.size = NSSize(width: canvasSize, height: canvasSize)

NSGraphicsContext.saveGraphicsState()
let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = nsCtx
nsCtx.imageInterpolation = .high

let ctx = nsCtx.cgContext
ctx.clear(CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize))

let iconRect = NSRect(x: 100, y: 100, width: 824, height: 824)
let squirclePath = NSBezierPath(roundedRect: iconRect, xRadius: 185, yRadius: 185)

ctx.saveGState()
let shadow = NSShadow()
shadow.shadowOffset = NSSize(width: 0, height: -14)
shadow.shadowBlurRadius = 26
shadow.shadowColor = NSColor(calibratedWhite: 0.0, alpha: 0.28)
shadow.set()
NSColor.white.setFill()
squirclePath.fill()
ctx.restoreGState()

squirclePath.addClip()

// Soft Hydro pearl studio gradient for macOS squircle
let bgGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.97, green: 0.99, blue: 1.0, alpha: 1.0),
    NSColor(calibratedRed: 0.90, green: 0.95, blue: 1.0, alpha: 1.0),
    NSColor(calibratedRed: 0.81, green: 0.90, blue: 0.995, alpha: 1.0)
])!
bgGrad.draw(in: iconRect, angle: -75)

// Centered circular portrait frame (clips bottom bust & left jacket cleanly into a symmetric round emblem,
// while leaving upper hair/hat area crisp and optically centered inside the 824x824 squircle)
let badgeDiameter: CGFloat = 680.0
let badgeRect = NSRect(
    x: iconRect.midX - badgeDiameter * 0.5,
    y: iconRect.midY - badgeDiameter * 0.5,
    width: badgeDiameter,
    height: badgeDiameter
)
let badgeCircle = NSBezierPath(ovalIn: badgeRect)

// Subtle depth ring for the portrait badge
ctx.saveGState()
let badgeGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.99, green: 0.996, blue: 1.0, alpha: 0.96),
    NSColor(calibratedRed: 0.90, green: 0.955, blue: 1.0, alpha: 0.96)
])!
badgeGrad.draw(in: badgeCircle, relativeCenterPosition: NSPoint(x: 0, y: 0.25))
ctx.restoreGState()

ctx.saveGState()
badgeCircle.addClip()

// Scale art to fit comfortably inside badgeCircle with optical centering
let artAspect = cropRect.width / max(1.0, cropRect.height)
let targetH = badgeDiameter * 0.92
let targetW = targetH * artAspect
let drawX = badgeRect.midX - targetW * 0.475
let drawY = badgeRect.minY

ctx.interpolationQuality = .high
ctx.draw(croppedArt, in: CGRect(x: drawX, y: drawY, width: targetW, height: targetH))
ctx.restoreGState()

// Crisp Hydro rim around portrait medallion
NSColor(calibratedRed: 0.34, green: 0.72, blue: 0.98, alpha: 0.38).setStroke()
badgeCircle.lineWidth = 5.0
badgeCircle.stroke()

NSColor(calibratedWhite: 1.0, alpha: 0.65).setStroke()
let rimPath = NSBezierPath(roundedRect: iconRect.insetBy(dx: 1.5, dy: 1.5), xRadius: 183, yRadius: 183)
rimPath.lineWidth = 3.0
rimPath.stroke()

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    exit(1)
}
try pngData.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
print("Generated flooded-alpha centered squircle icon (\(Int(cropRect.width))x\(Int(cropRect.height)))")
