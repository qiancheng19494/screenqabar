// Renders the 1024x1024 app icon with CoreGraphics (no GUI session required).
// usage: swift scripts/make-icon.swift <output.png>
import Foundation
import CoreGraphics
import ImageIO
import CoreText

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let size = 1024
let sizeF = CGFloat(size)

let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let context = CGContext(data: nil,
                              width: size,
                              height: size,
                              bitsPerComponent: 8,
                              bytesPerRow: 0,
                              space: colorSpace,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("cannot create bitmap context")
}

// Background: rounded square with a blue → violet gradient.
let inset: CGFloat = 52
let rounded = CGPath(roundedRect: CGRect(x: inset, y: inset, width: sizeF - inset * 2, height: sizeF - inset * 2),
                     cornerWidth: 220,
                     cornerHeight: 220,
                     transform: nil)
context.saveGState()
context.addPath(rounded)
context.clip()
let colors = [
    CGColor(red: 0.16, green: 0.42, blue: 1.00, alpha: 1.0),
    CGColor(red: 0.52, green: 0.24, blue: 0.97, alpha: 1.0)
] as CFArray
let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0])!
context.drawLinearGradient(gradient,
                           start: CGPoint(x: 0, y: sizeF),
                           end: CGPoint(x: sizeF, y: 0),
                           options: [])
context.restoreGState()

// Screen frame.
let screenRect = CGRect(x: 150, y: 250, width: 724, height: 524)
let screenPath = CGPath(roundedRect: screenRect, cornerWidth: 58, cornerHeight: 58, transform: nil)
context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
context.addPath(screenPath)
context.fillPath()
context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.92))
context.setLineWidth(26)
context.addPath(screenPath)
context.strokePath()

// Stand.
context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.92))
context.fill(CGRect(x: 458, y: 196, width: 108, height: 54))
context.fill(CGRect(x: 356, y: 150, width: 312, height: 46))

// Question mark inside the screen.
let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 380, nil)
let attributes: [NSAttributedString.Key: Any] = [
    NSAttributedString.Key(kCTFontAttributeName as String): font,
    NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: 1.0)
]
let text = NSAttributedString(string: "?", attributes: attributes)
let line = CTLineCreateWithAttributedString(text)
let bounds = CTLineGetBoundsWithOptions(line, [])
let markX = screenRect.midX - bounds.width / 2 - bounds.minX
let markY = screenRect.midY - bounds.height / 2 - bounds.minY
context.textPosition = CGPoint(x: markX, y: markY)
CTLineDraw(line, context)

guard let image = context.makeImage() else { fatalError("cannot create image") }
let url = URL(fileURLWithPath: outputPath)
guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
    fatalError("cannot create image destination")
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("cannot write png") }
print("wrote \(outputPath)")
