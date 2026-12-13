import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                        bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

func gradient(_ top: CGColor, _ bottom: CGColor) {
    let colors = [top, bottom] as CFArray
    let paint = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1])!
    context.drawLinearGradient(paint, start: CGPoint(x: 220, y: 840),
                               end: CGPoint(x: 820, y: 160),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: tile, cornerWidth: 190, cornerHeight: 190, transform: nil)
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -16), blur: 44, color: color(0, 0, 0, alpha: 0.34))
context.setFillColor(color(0.05, 0.08, 0.10))
context.addPath(shape)
context.fillPath()
context.restoreGState()

context.saveGState()
context.addPath(shape)
context.clip()
gradient(color(0.17, 0.22, 0.25), color(0.043, 0.063, 0.081))
context.setStrokeColor(color(0.76, 0.91, 0.94, alpha: 0.22))
context.setLineWidth(5)
context.addPath(shape)
context.strokePath()
context.restoreGState()

let center = CGPoint(x: 512, y: 512)
func ring(radius: CGFloat, width: CGFloat, progress: CGFloat, top: CGColor, bottom: CGColor) {
    context.setLineWidth(width)
    context.setStrokeColor(color(0.56, 0.69, 0.72, alpha: 0.20))
    context.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius,
                                     width: radius * 2, height: radius * 2))
    context.saveGState()
    context.setLineCap(.round)
    context.addArc(center: center, radius: radius, startAngle: .pi / 2,
                   endAngle: .pi / 2 - 2 * .pi * progress, clockwise: true)
    context.replacePathWithStrokedPath()
    context.clip()
    gradient(top, bottom)
    context.restoreGState()
}

ring(radius: 243, width: 32, progress: 0.72,
     top: color(0.62, 1, 0.86), bottom: color(0.16, 0.72, 0.62))
ring(radius: 171, width: 27, progress: 0.46,
     top: color(0.97, 0.98, 0.99), bottom: color(0.58, 0.75, 0.81))

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let png = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(png, context.makeImage()!, nil)
if !CGImageDestinationFinalize(png) { exit(EXIT_FAILURE) }
