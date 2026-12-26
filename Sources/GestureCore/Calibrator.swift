import CoreGraphics

/// Fits the settings to one person's hand, a step at a time.
public struct Calibrator: Sendable {
    public enum Step: Int, CaseIterable, Sendable { case fullHand, pinch, reach, done }

    public private(set) var step = Step.fullHand
    /// 0 to 1 within the current step.
    public private(set) var progress = 0.0
    public private(set) var settings: GestureSettings

    /// Screen height divided by width.
    private let screenRatio: CGFloat
    private var straightness: [CGFloat] = []
    private var openGap: [CGFloat] = []
    private var closedGap: [CGFloat] = []
    private var xs: [CGFloat] = []
    private var ys: [CGFloat] = []
    private var sweeps = 0

    private static let samples = 30
    private static let sweepSamples = 120

    public init(settings: GestureSettings, screenRatio: CGFloat) {
        self.settings = settings
        self.screenRatio = screenRatio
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
        case .reach:
            guard HandReading(hand, settings: settings).pose == .point, let knuckle = hand.points[.indexMCP] else { return }
            xs.append(knuckle.x / size)
            ys.append(knuckle.y / size)
            // Resting isn't reaching: the countdown starts after one hand of sideways travel.
            let travel = min(width(xs), 1)
            if travel >= 1 { sweeps += 1 }
            progress = 0.2 * Double(travel) + 0.8 * Double(sweeps) / Double(Self.sweepSamples)
            if sweeps >= Self.sweepSamples { finish() }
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
            step = .reach
        }
    }

    private mutating func finish() {
        // One comfortable sweep should cross the whole screen, both ways.
        let across = 1 / width(xs)
        let down = screenRatio / max(width(ys), 0.5)
        settings.cursorSpeed = clamp(max(across, down), 0.1...1.5)
        step = .done
    }

    /// Range without the few most extreme samples, so one bad frame can't skew it.
    private func width(_ values: [CGFloat]) -> CGFloat {
        let sorted = values.sorted(), cut = min(sorted.count / 20, 3)
        return sorted[sorted.count - 1 - cut] - sorted[cut]
    }

    private func median(_ values: [CGFloat]) -> CGFloat { values.sorted()[values.count / 2] }

    private func clamp(_ value: CGFloat, _ range: ClosedRange<Double>) -> Double {
        min(max(Double(value), range.lowerBound), range.upperBound)
    }
}
