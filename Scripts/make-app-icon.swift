// Draws the Walkaround app icon (1024 x 1024 PNG).
//
//   swiftc -O -o /tmp/make-app-icon Scripts/make-app-icon.swift
//   /tmp/make-app-icon Walkaround/Assets.xcassets/AppIcon.appiconset/AppIcon.png
//   /tmp/make-app-icon Walkaround/Assets.xcassets/AppIcon.appiconset/AppIcon-dark.png dark
//   /tmp/make-app-icon Walkaround/Assets.xcassets/AppIcon.appiconset/AppIcon-tinted.png tinted
//
// The dark and tinted variants have a transparent background: iOS draws
// its own dark tile behind them, like it does for the system apps.

import AppKit
import CoreGraphics

let size: CGFloat = 1024
let out = CommandLine.arguments[1]
let mode = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "light"
let dark = mode == "dark"
let tinted = mode == "tinted"
let transparent = dark || tinted
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: (transparent ? CGImageAlphaInfo.premultipliedLast
                                                     : CGImageAlphaInfo.noneSkipLast).rawValue)!

func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}

// Background: diagonal green gradient, lighter top-left. Only the light
// icon has one; the others are left transparent.
if !transparent {
    let gradient = CGGradient(colorsSpace: space,
                              colors: [rgb(0.33, 0.84, 0.52), rgb(0.10, 0.58, 0.35)] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

// Everything else is drawn on a street grid tilted by 14°.
ctx.translateBy(x: size / 2, y: size / 2)
ctx.rotate(by: 14 * .pi / 180)
ctx.translateBy(x: -size / 2, y: -size / 2)

func stroke(_ points: [CGPoint], width: CGFloat, color: CGColor) {
    ctx.setStrokeColor(color)
    ctx.setLineWidth(width)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.beginPath()
    ctx.addLines(between: points)
    ctx.strokePath()
}

let far: CGFloat = 400
let columns: [CGFloat] = [250, 512, 774]
let rows: [CGFloat] = [250, 512, 774]

// Faint streets, drawn as one translucent layer so crossings do not
// look brighter than the streets.
ctx.setAlpha(transparent ? 0.16 : 0.24)
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
for x in columns { stroke([CGPoint(x: x, y: -far), CGPoint(x: x, y: size + far)], width: 40, color: rgb(1, 1, 1)) }
for y in rows { stroke([CGPoint(x: -far, y: y), CGPoint(x: size + far, y: y)], width: 40, color: rgb(1, 1, 1)) }
ctx.endTransparencyLayer()
ctx.setAlpha(1)

let routeColor = dark ? rgb(0.25, 0.82, 0.48) : rgb(1, 1, 1)
let dotCenter = dark ? rgb(1, 1, 1) : tinted ? rgb(0.45, 0.45, 0.45) : rgb(0.12, 0.62, 0.37)

// Walked route along the grid.
let route = [CGPoint(x: 250, y: -far), CGPoint(x: 250, y: 512), CGPoint(x: 512, y: 512), CGPoint(x: 512, y: 774)]
stroke(route, width: 64, color: routeColor)

// Location dot at the end of the route.
let dot = route.last!
ctx.setFillColor(routeColor)
ctx.fillEllipse(in: CGRect(x: dot.x - 96, y: dot.y - 96, width: 192, height: 192))
ctx.setFillColor(dotCenter)
ctx.fillEllipse(in: CGRect(x: dot.x - 58, y: dot.y - 58, width: 116, height: 116))

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
