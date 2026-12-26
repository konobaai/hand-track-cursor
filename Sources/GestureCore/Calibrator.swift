import CoreGraphics

/// Fits the settings to one person's hand, a step at a time.
public struct Calibrator: Sendable {
    public enum Step: Int, CaseIterable, Sendable { case fullHand, pinch, corners, done }

    public private(set) var step = Step.fullHand
    /// 0 to 1 within the current step.
    public private(set) var progress = 0.0
    public private(set) var settings: GestureSettings

    /// Set so far, in order: upper right, upper left, lower left, lower right, as the user sees them.
    public private(set) var corners: [CGPoint] = []
    /// The last four corners didn't make a rectangle, so they have to be redone.
    public private(set) var cornersMissed = false

    private var straightness: [CGFloat] = []
    private var openGap: [CGFloat] = []
    private var closedGap: [CGFloat] = []
    private var steady: [CGPoint] = []

    private static let samples = 30

    public init(settings: GestureSettings) {
        self.settings = settings
    }

    /// Frames that don't show the requested pose are ignored, so progress just waits.
    public mutating func update(_ hand: Hand?) {
        guard let hand, let size = hand.size, let gap = hand.distance(.thumbTip, .indexTip).map({ $0 / size }) else { return }
        switch step {
        case .fullHand:
            let fingers = [hand.straightness(.indexTip, .indexPIP), hand.straightness(.middleTip, .middlePIP),
                           hand.straightness(.ringTip, .ringPIP), hand.straightness(.littleTip, .littlePIP)]
            guard let least = fingers.map({ $0 ?? 0 }).min(), least > 1.05, gap > 0.5,
                  hand.palmFacing == true || !settings.requirePalm else { return }
            straightness.append(least)
            openGap.append(gap)
            advance(openGap.count, of: Self.samples)
        case .pinch:
            guard gap < median(openGap) * 0.4, let reach = hand.distance(.indexTip, .indexMCP), reach > size * 0.35 else { return }
            closedGap.append(gap)
            advance(closedGap.count, of: Self.samples)
        case .corners:
            guard HandReading(hand, settings: settings).pose == .point, let point = hand.pointer else {
                steady = []
                return
            }
            addCorner(from: point, size: size)
        case .done: break
        }
    }

    private mutating func advance(_ count: Int, of needed: Int) {
        progress = Double(count) / Double(needed)
        guard count >= needed else { return }
        progress = 0
        if step == .fullHand {
            // Halfway between straight and level with the middle joint.
            settings.fingerStraight = clamp((1 + median(straightness)) / 2, 1.05...1.25)
            step = .pinch
        } else {
            let closed = median(closedGap), span = median(openGap) - closed
            settings.pinchClose = clamp(closed + span * 0.2, 0.15...0.45)
            settings.pinchOpen = clamp(closed + span * 0.35, settings.pinchClose + 0.08...0.7)
            step = .corners
        }
    }

    /// A corner counts once the hand rests there, far enough from the last one in the right direction.
    private mutating func addCorner(from point: CGPoint, size: CGFloat) {
        guard isNextCorner(point, size: size) else {
            steady = []
            progress = Double(corners.count) / 4
            return
        }
        steady.append(point)
        if steady.count > Self.samples { steady.removeFirst() }
        let xs = steady.map(\.x), ys = steady.map(\.y)
        let isResting = xs.max()! - xs.min()! < size * 0.2 && ys.max()! - ys.min()! < size * 0.2
        guard isResting else {
            steady = [point]
            progress = Double(corners.count) / 4
            return
        }
        progress = (Double(corners.count) + Double(steady.count) / Double(Self.samples)) / 4
        guard steady.count == Self.samples else { return }
        corners.append(CGPoint(x: median(xs), y: median(ys)))
        steady = []
        cornersMissed = false
        if corners.count == 4 { finish() }
    }

    // The camera image is unmirrored, so the user's left is a larger x.
    private func isNextCorner(_ point: CGPoint, size: CGFloat) -> Bool {
        guard let last = corners.last else { return true }
        return switch corners.count {
        case 1: point.x - last.x > size
        case 2: last.y - point.y > size * 0.6
        default: last.x - point.x > size
        }
    }

    private mutating func finish() {
        let right = (corners[0].x + corners[3].x) / 2, left = (corners[1].x + corners[2].x) / 2
        let top = (corners[0].y + corners[1].y) / 2, bottom = (corners[2].y + corners[3].y) / 2
        let area = CGRect(x: right, y: bottom, width: left - right, height: top - bottom)
        // Reject shapes that are nowhere near a rectangle, such as a first corner set by accident.
        let slantX = max(abs(corners[0].x - corners[3].x), abs(corners[1].x - corners[2].x))
        let slantY = max(abs(corners[0].y - corners[1].y), abs(corners[2].y - corners[3].y))
        guard left > right, top > bottom, slantX < area.width * 0.4, slantY < area.height * 0.4 else {
            restartCorners()
            cornersMissed = true
            return
        }
        settings.area = area
        step = .done
    }

    public mutating func restartCorners() {
        corners = []
        steady = []
        cornersMissed = false
        progress = 0
    }

    private func median(_ values: [CGFloat]) -> CGFloat { values.sorted()[values.count / 2] }

    private func clamp(_ value: CGFloat, _ range: ClosedRange<Double>) -> Double {
        min(max(Double(value), range.lowerBound), range.upperBound)
    }
}
