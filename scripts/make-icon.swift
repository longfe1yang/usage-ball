import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: make-icon.swift <iconset-directory>\n", stderr)
    exit(2)
}

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(
    at: outputDirectory,
    withIntermediateDirectories: true
)

let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

func makeColor(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        colorSpace: CGColorSpaceCreateDeviceRGB(),
        components: [red, green, blue, alpha]
    )!
}

func renderIcon(pixels: Int, to outputURL: URL) throws {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw NSError(domain: "UsageBallIcon", code: 1)
    }

    context.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))

    let inset = CGFloat(pixels) * 0.07
    let circleRect = CGRect(
        x: inset,
        y: inset,
        width: CGFloat(pixels) - inset * 2,
        height: CGFloat(pixels) - inset * 2
    )
    context.saveGState()
    context.addEllipse(in: circleRect)
    context.clip()

    let colors = [
        makeColor(0.20, 0.78, 0.35),
        makeColor(0.12, 0.68, 0.72),
        makeColor(0.12, 0.43, 0.95)
    ] as CFArray
    let locations: [CGFloat] = [0, 0.52, 1]
    let gradient = CGGradient(
        colorsSpace: colorSpace,
        colors: colors,
        locations: locations
    )!
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: inset, y: CGFloat(pixels) - inset),
        end: CGPoint(x: CGFloat(pixels) - inset, y: inset),
        options: []
    )
    context.restoreGState()

    let ringInset = CGFloat(pixels) * 0.14
    context.setStrokeColor(makeColor(1, 1, 1, 0.84))
    context.setLineWidth(max(1, CGFloat(pixels) * 0.055))
    context.strokeEllipse(
        in: CGRect(
            x: ringInset,
            y: ringInset,
            width: CGFloat(pixels) - ringInset * 2,
            height: CGFloat(pixels) - ringInset * 2
        )
    )

    if pixels >= 64 {
        let font = CTFontCreateWithName(
            "SFProRounded-Heavy" as CFString,
            CGFloat(pixels) * 0.23,
            nil
        )
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): makeColor(1, 1, 1)
        ]
        let attributed = NSAttributedString(string: "88%", attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed)
        let bounds = CTLineGetBoundsWithOptions(line, [.useOpticalBounds])
        context.textPosition = CGPoint(
            x: (CGFloat(pixels) - bounds.width) / 2 - bounds.minX,
            y: (CGFloat(pixels) - bounds.height) / 2 - bounds.minY
        )
        CTLineDraw(line, context)
    }

    guard let image = context.makeImage() else {
        throw NSError(domain: "UsageBallIcon", code: 2)
    }
    guard let destination = CGImageDestinationCreateWithURL(
        outputURL as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw NSError(domain: "UsageBallIcon", code: 3)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw NSError(domain: "UsageBallIcon", code: 4)
    }
}

for variant in variants {
    try renderIcon(
        pixels: variant.pixels,
        to: outputDirectory.appendingPathComponent(variant.name)
    )
}
