import CoreGraphics
import simd

struct TrailCurve {
    private struct Sample {
        let point: Point
        let impact: Bool
    }

    private let spacing: Double
    private var path = CGMutablePath()
    private var prior: Sample?
    private var start: Sample?
    private var end: Sample?

    init(spacing: Double = 1.8) {
        self.spacing = spacing
    }

    @discardableResult
    mutating func append(_ position: Point, impact: Bool = false) -> Bool {
        let next = Sample(point: position, impact: impact)
        guard let end else {
            path.move(to: Self.cgPoint(position))
            self.end = next
            return true
        }

        let distance = simd_distance(end.point, position)
        if distance < 0.005 {
            if impact && !end.impact {
                self.end = next
                return true
            }
            return false
        }
        guard distance >= spacing || impact else { return false }

        // Keep one segment pending until the next sample defines its ending tangent.
        if let start {
            Self.drawSegment(into: path, prior: prior, start: start, end: end, next: next)
            prior = start
        }
        start = end
        self.end = next
        return true
    }

    func visible(endingAt tip: Point? = nil) -> CGPath? {
        guard let end, let visible = path.mutableCopy() else { return nil }
        let next = tip.flatMap { position -> Sample? in
            simd_distance_squared(end.point, position) > 0.01 ? Sample(point: position, impact: false) : nil
        }
        if let start {
            Self.drawSegment(into: visible, prior: prior, start: start, end: end, next: next)
        }
        if let next {
            Self.drawSegment(into: visible, prior: start, start: end, end: next, next: nil)
        }
        return visible
    }

    private static func drawSegment(into path: CGMutablePath, prior: Sample?, start: Sample, end: Sample, next: Sample?) {
        let chord = end.point - start.point
        let length = simd_length(chord)
        guard length > 0.005 else { return }
        let direction = chord / length
        let earlierDirection = prior.map { simd_normalize(start.point - $0.point) } ?? direction
        let laterDirection = next.map { simd_normalize($0.point - end.point) } ?? direction
        let outgoing = tangent(earlierDirection, direction, fallback: direction, impact: start.impact)
        let incoming = tangent(direction, laterDirection, fallback: direction, impact: end.impact)
        let handle = length / 3
        path.addCurve(to: cgPoint(end.point), control1: cgPoint(start.point + outgoing * handle),
                      control2: cgPoint(end.point - incoming * handle))
    }

    private static func tangent(_ before: Point, _ after: Point, fallback: Point, impact: Bool) -> Point {
        guard !impact, simd_dot(before, after) > 0.05 else { return fallback }
        return simd_normalize(before + after)
    }

    private static func cgPoint(_ point: Point) -> CGPoint {
        CGPoint(x: point.x, y: point.y)
    }
}
