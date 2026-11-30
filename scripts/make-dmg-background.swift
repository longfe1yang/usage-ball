import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: make-dmg-background.swift <output.png>\n", stderr)
    exit(2)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let width = 660
let height = 400
let colorSpace = CGColorSpaceCreateDeviceRGB()

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        colorSpace: colorSpace,
        components: [red, green, blue, alpha]
    )!
}

func drawText(
    _ text: String,
    size: CGFloat,
    weight: String,
    color textColor: CGColor,
    centerX: CGFloat,
    baselineY: CGFloat,
    in context: CGContext
) {
    let font = CTFontCreateWithName(weight as CFString, size, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor
    ]
    let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: text, attributes: attributes)
    )
    let bounds = CTLineGetBoundsWithOptions(line, [.useOpticalBounds])
    context.textPosition = CGPoint(
        x: centerX - bounds.width / 2 - bounds.minX,
        y: baselineY - bounds.minY
    )
    CTLineDraw(line, context)
}

guard let context = CGContext(
    data: nil,
    width: width,
    height: height,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    throw NSError(domain: "UsageBallDMGBackground", code: 1)
}

let backgroundGradient = CGGradient(
    colorsSpace: colorSpace,
    colors: [
        color(0.96, 0.985, 1.0),
        color(0.91, 0.955, 0.98)
    ] as CFArray,
    locations: [0, 1]
)!
context.drawLinearGradient(
    backgroundGradient,
    start: CGPoint(x: 0, y: height),
    end: CGPoint(x: width, y: 0),
    options: []
)

context.setFillColor(color(0.15, 0.72, 0.58, 0.10))
context.fillEllipse(in: CGRect(x: -80, y: 180, width: 310, height: 310))
context.setFillColor(color(0.10, 0.48, 0.95, 0.09))
context.fillEllipse(in: CGRect(x: 455, y: -80, width: 300, height: 300))

drawText(
    "用量提示球",
    size: 30,
    weight: "SFProRounded-Bold",
    color: color(0.08, 0.14, 0.22),
    centerX: CGFloat(width) / 2,
    baselineY: 330,
    in: context
)
drawText(
    "将应用拖到 Applications 文件夹",
    size: 16,
    weight: "SFProText-Regular",
    color: color(0.30, 0.36, 0.43),
    centerX: CGFloat(width) / 2,
    baselineY: 295,
    in: context
)

let arrowY: CGFloat = 186
context.setStrokeColor(color(0.12, 0.48, 0.92, 0.72))
context.setFillColor(color(0.12, 0.48, 0.92, 0.72))
context.setLineWidth(5)
context.setLineCap(.round)
context.move(to: CGPoint(x: 275, y: arrowY))
context.addLine(to: CGPoint(x: 385, y: arrowY))
context.strokePath()
context.beginPath()
context.move(to: CGPoint(x: 385, y: arrowY))
context.addLine(to: CGPoint(x: 368, y: arrowY + 12))
context.addLine(to: CGPoint(x: 368, y: arrowY - 12))
context.closePath()
context.fillPath()

drawText(
    "拖拽安装",
    size: 13,
    weight: "SFProText-Medium",
    color: color(0.12, 0.42, 0.78),
    centerX: CGFloat(width) / 2,
    baselineY: 218,
    in: context
)

drawText(
    "首次打开如被系统拦截，请右键应用并选择“打开”",
    size: 12,
    weight: "SFProText-Regular",
    color: color(0.40, 0.45, 0.51),
    centerX: CGFloat(width) / 2,
    baselineY: 34,
    in: context
)

guard let image = context.makeImage() else {
    throw NSError(domain: "UsageBallDMGBackground", code: 2)
}
guard let destination = CGImageDestinationCreateWithURL(
    outputURL as CFURL,
    UTType.png.identifier as CFString,
    1,
    nil
) else {
    throw NSError(domain: "UsageBallDMGBackground", code: 3)
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else {
    throw NSError(domain: "UsageBallDMGBackground", code: 4)
}
