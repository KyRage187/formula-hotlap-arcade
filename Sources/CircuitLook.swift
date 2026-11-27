import AppKit

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 255) / 255,
                  green: CGFloat((hex >> 8) & 255) / 255,
                  blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

enum CircuitLook: String, CaseIterable {
    case evening = "Abendlicht"
    case floodlight = "Flutlicht"

    var next: Self { self == .evening ? .floodlight : .evening }

    var palette: CircuitPalette {
        switch self {
        case .evening:
            CircuitPalette(ground: 0x493037, shade: 0x211624, shadows: 0x271A2B,
                           rim: 0x625168, rail: 0xC6AEB6, asphalt: 0x3B3049,
                           curbStripe: 0xB78B57, timingMark: 0xC5A583, groundMark: 0x956764)
        case .floodlight:
            CircuitPalette(ground: 0x142B3D, shade: 0x0A1827, shadows: 0x0B1B2C,
                           rim: 0x355366, rail: 0xA7D0D6, asphalt: 0x294A64,
                           curbStripe: 0x8F8FD5, timingMark: 0xB7D8DD, groundMark: 0x558CA2)
        }
    }
}

struct CircuitPalette {
    let ground: UInt32
    let shade: UInt32
    let shadows: UInt32
    let rim: UInt32
    let rail: UInt32
    let asphalt: UInt32
    let curbStripe: UInt32
    let timingMark: UInt32
    let groundMark: UInt32
}
