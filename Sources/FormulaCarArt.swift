import AppKit

enum FormulaCarArt {
    struct Layer {
        let path: CGPath
        let fill: NSColor
        var stroke: NSColor = .clear
        var width: CGFloat = 0
    }

    private static let shadow = rounded(-14, -9, 27, 16, radius: 4)
    private static let tires = [-9.0, 6.0].flatMap { x in
        [-8.0, 4.0].map { y in rounded(x, y, 5, 4, radius: 1) }
    }
    private static let frontWing = rounded(8, -6.6, 3, 13.2, radius: 1)
    private static let rearWing = rounded(-12, -5.4, 3, 10.8, radius: 1)
    private static let cockpit = rounded(-4.2, -1.9, 5.8, 3.8, radius: 1.5)
    private static let stripe = CGPath(rect: CGRect(x: 4, y: -0.65, width: 5.3, height: 1.3), transform: nil)
    private static let chassis: CGPath = {
        let path = CGMutablePath()
        path.addLines(between: [CGPoint(x: -10, y: -3), CGPoint(x: -5, y: -4.3),
                                CGPoint(x: 0, y: -4), CGPoint(x: 10, y: -1.8),
                                CGPoint(x: 10, y: 1.8), CGPoint(x: 0, y: 4), CGPoint(x: -5, y: 4.3),
                                CGPoint(x: -10, y: 3)])
        path.closeSubpath()
        return path
    }()

    static func layers(paint: NSColor, wings: NSColor) -> [Layer] {
        [Layer(path: shadow, fill: NSColor.black.withAlphaComponent(0.48))]
        + tires.map { Layer(path: $0, fill: NSColor(hex: 0x151B23), stroke: NSColor(hex: 0x727B88), width: 1) }
        + [Layer(path: rearWing, fill: wings), Layer(path: frontWing, fill: wings),
           Layer(path: chassis, fill: paint, stroke: paint.highlight(withLevel: 0.25) ?? paint, width: 0.65),
           Layer(path: cockpit, fill: NSColor(hex: 0x23323D)), Layer(path: stripe, fill: wings)]
    }

    private static func rounded(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
                                radius: CGFloat) -> CGPath {
        CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height),
               cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
}
