import CoreGraphics

/// One Euro filter: smooths hard when the hand is nearly still, barely when it moves fast.
struct PointFilter: Sendable {
    private(set) var value: CGPoint?
    private var speed: CGFloat = 0
    private var time = 0.0

    /// Returns the smoothed movement since the last call, in hand sizes. The first call only sets the start.
    mutating func move(to point: CGPoint, size: CGFloat, at now: Double, steadiness: Double) -> CGPoint {
        defer { time = now }
        guard let old = value, now > time else {
            value = point
            return .zero
        }
        func blend(_ cutoff: CGFloat) -> CGFloat {
            let k = 2 * .pi * cutoff * (now - time)
            return k / (k + 1)
        }
        let step = CGPoint(x: point.x - old.x, y: point.y - old.y)
        speed += (hypot(step.x, step.y) / size / (now - time) - speed) * blend(1)
        let amount = steadiness <= 0 ? 1 : blend(0.5 + 4 * (1 - steadiness) + 3 * speed)
        value = CGPoint(x: old.x + step.x * amount, y: old.y + step.y * amount)
        return CGPoint(x: step.x * amount / size, y: step.y * amount / size)
    }
}
