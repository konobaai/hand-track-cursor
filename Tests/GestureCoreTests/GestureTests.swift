import CoreGraphics
import Testing
@testable import GestureCore

/// A right hand, palm to the camera, with the chosen fingers up (0 = thumb, 4 = little).
private func makeHand(_ up: Set<Int> = [], pinched: Bool = false, at offset: CGPoint = .zero) -> Hand {
    var p: [HandJoint: CGPoint] = [.wrist: .zero]
    let fingers: [(HandJoint, HandJoint, HandJoint, HandJoint, CGPoint)] = [
        (.indexMCP, .indexPIP, .indexDIP, .indexTip, CGPoint(x: 0.25, y: 0.95)),
        (.middleMCP, .middlePIP, .middleDIP, .middleTip, CGPoint(x: 0.05, y: 1.0)),
        (.ringMCP, .ringPIP, .ringDIP, .ringTip, CGPoint(x: -0.12, y: 0.95)),
        (.littleMCP, .littlePIP, .littleDIP, .littleTip, CGPoint(x: -0.3, y: 0.85)),
    ]
    for (i, finger) in fingers.enumerated() {
        let (mcp, pip, dip, tip, base) = finger
        func along(_ k: CGFloat) -> CGPoint { CGPoint(x: base.x * k, y: base.y * k) }
        let isUp = up.contains(i + 1)
        p[mcp] = base
        p[pip] = along(isUp ? 1.45 : 1.35)
        p[dip] = along(isUp ? 1.7 : 1.15)
        p[tip] = along(isUp ? 1.95 : 0.9)
    }
    p[.thumbCMC] = CGPoint(x: 0.3, y: 0.25)
    p[.thumbMP] = CGPoint(x: 0.45, y: 0.5)
    p[.thumbIP] = up.contains(0) ? CGPoint(x: 0.65, y: 0.7) : CGPoint(x: 0.3, y: 0.6)
    p[.thumbTip] = up.contains(0) ? CGPoint(x: 0.85, y: 0.9) : CGPoint(x: 0.0, y: 0.6)
    if pinched {
        p[.thumbIP] = CGPoint(x: 0.6, y: 0.9)
        p[.thumbTip] = CGPoint(x: 0.55, y: 1.3)
        p[.indexTip] = CGPoint(x: 0.6, y: 1.35)
    }
    let scale = 0.25
    return Hand(points: p.mapValues { CGPoint(x: ($0.x + offset.x) * scale, y: ($0.y + offset.y) * scale) }, side: .right)
}

/// Plays frames at 30 fps. Each step is a hand (nil = not visible) and how long it lasts.
private func play(_ steps: [(Hand?, Double)]) -> [GestureEvent] {
    var recognizer = GestureRecognizer()
    var frame = 0
    var events: [GestureEvent] = []
    for (hand, seconds) in steps {
        for _ in 0..<Int((seconds * 30).rounded()) {
            events += recognizer.update(hand, at: 100 + Double(frame) / 30)
            frame += 1
        }
    }
    // Holding a point only lights the indicator; these tests check what moves and clicks.
    return events.filter { $0 != .held(.point) }
}

private let open = makeHand([0, 1, 2, 3, 4])
private let pinched = makeHand([2, 3, 4], pinched: true)
private let released = makeHand([1, 2, 3])

@Test func everyFingerCombinationHasOneExpectedPose() {
    for bits in 0..<32 {
        let up = Set((0..<5).filter { bits & (1 << $0) != 0 })
        let expected: Pose = switch up.subtracting([0]) {
        case [1, 2, 3, 4] where up.contains(0): .fullHand
        case [1]: .point
        case [1, 2]: .cheese
        case [1, 2, 3]: .threeFingers
        default: .none
        }
        #expect(HandReading(makeHand(up), settings: .init()).pose == expected, "fingers \(up.sorted())")
    }
}

@Test func backOfHandIsNotFullHand() {
    var back = open
    back.side = .left
    var settings = GestureSettings()
    #expect(HandReading(back, settings: settings).pose == .none)
    settings.requirePalm = false
    #expect(HandReading(back, settings: settings).pose == .fullHand)
}

@Test func fistIsNotPinch() {
    var fist = makeHand()
    fist.points[.thumbTip] = fist.points[.indexTip]
    #expect(HandReading(fist, settings: .init()).pose == .none)
}

@Test func pinchPoseIsRecognized() {
    #expect(HandReading(pinched, settings: .init()).pose == .pinch)
}

@Test func quickPinchIsOneTap() {
    #expect(play([(released, 0.1), (pinched, 0.15), (released, 0.1)]) == [.tap(count: 1)])
}

@Test func twoQuickPinchesAreADoubleTap() {
    #expect(play([(pinched, 0.15), (released, 0.15), (pinched, 0.15), (released, 0.1)])
        == [.tap(count: 1), .tap(count: 2)])
}

@Test func twoSlowPinchesAreSeparateTaps() {
    let events = play([(pinched, 0.15), (makeHand(), 0.8), (pinched, 0.15), (makeHand(), 0.1)])
    #expect(events == [.tap(count: 1), .tap(count: 1)])
}

@Test func longPinchIsNotATap() {
    let events = play([(pinched, 0.8), (released, 0.1)])
    #expect(!events.contains { if case .tap = $0 { true } else { false } })
}

/// Total movement, or nil if any event is not of the wanted kind.
private func total(_ events: [GestureEvent], scroll: Bool) -> CGPoint? {
    var sum = CGPoint.zero
    for event in events {
        switch event {
        case .scrolled(let dx, let dy) where scroll: sum.x += dx; sum.y += dy
        case .pointed(let dx, let dy) where !scroll: sum.x += dx; sum.y += dy
        default: return nil
        }
    }
    return sum
}

private func sweep(_ steps: Int, _ make: (CGPoint) -> Hand) -> [(Hand?, Double)] {
    (0..<steps).map { (make(CGPoint(x: Double($0) * 0.1, y: 0)), 1.0 / 30) }
}

@Test func heldPinchScrollsAndNeverClicks() throws {
    let events = play(sweep(20) { makeHand([2, 3, 4], pinched: true, at: $0) } + [(released, 0.1)])
    let moved = try #require(total(events, scroll: true))
    #expect(moved.x > 1 && moved.x < 2 && abs(moved.y) < 0.001)
}

@Test func pointingMovesTheCursorOnly() throws {
    let moved = try #require(total(play(sweep(20) { makeHand([1], at: $0) }), scroll: false))
    #expect(moved.x > 1.4 && moved.x < 2 && abs(moved.y) < 0.001)
}

@Test func cursorFreezesAsThePinchCloses() {
    let events = play(sweep(20) { offset in
        var hand = makeHand([1], at: offset)
        let tip = hand.points[.indexTip]!
        hand.points[.thumbTip] = CGPoint(x: tip.x + 0.3 * 0.25, y: tip.y)
        return hand
    })
    #expect(events.isEmpty)
}

@Test func raisedThreeFingersScrollUp() throws {
    let raised = makeHand([1, 2, 3], at: CGPoint(x: 0, y: 1))
    let events = play([(released, 0.5), (raised, 1)]).filter { $0 != .held(.threeFingers) }
    let moved = try #require(total(events, scroll: true))
    #expect(moved.y < -1 && moved.x == 0)
}

@Test func smoothingCalmsAJitteryHand() {
    let jitter = (0..<60).map { i in
        (Optional(makeHand([1], at: CGPoint(x: i % 2 == 0 ? 0.02 : 0, y: 0))), 1.0 / 30)
    }
    let largest = play(jitter).map { if case .pointed(let dx, _) = $0 { abs(dx) } else { 1 } }.max() ?? 1
    #expect(largest < 0.012)
}

@Test func losingTheHandMidPinchIsNotATap() {
    #expect(play([(pinched, 0.15), (nil, 0.3), (released, 0.1)]).isEmpty)
}

@Test func fullHandFiresOncePerHoldDespiteFlicker() {
    #expect(play([(open, 0.4)]).isEmpty)
    #expect(play([(open, 1), (nil, 0.07), (open, 1)]) == [.held(.fullHand)])
    #expect(play([(open, 1), (makeHand(), 0.4), (open, 1)]) == [.held(.fullHand), .held(.fullHand)])
}

@Test func calibrationFitsTheHand() {
    var calibrator = Calibrator(settings: .init(), screenRatio: 0.65)
    for _ in 0..<60 { calibrator.update(makeHand()) }
    #expect(calibrator.step == .fullHand && calibrator.progress == 0)

    for _ in 0..<30 { calibrator.update(open) }
    #expect(calibrator.step == .pinch)
    for _ in 0..<60 { calibrator.update(open) }
    #expect(calibrator.step == .pinch && calibrator.progress == 0)

    for _ in 0..<30 { calibrator.update(pinched) }
    #expect(calibrator.step == .reach)
    for _ in 0..<300 { calibrator.update(makeHand([1])) }
    #expect(calibrator.step == .reach)

    for i in 0..<600 where calibrator.step == .reach {
        let angle = Double(i) / 40 * 2 * .pi
        calibrator.update(makeHand([1], at: CGPoint(x: 1.5 * cos(angle), y: sin(angle))))
    }
    #expect(calibrator.step == .done)

    let fitted = calibrator.settings
    #expect(fitted.pinchClose < fitted.pinchOpen)
    #expect(fitted.cursorSpeed > 0.3 && fitted.cursorSpeed < 0.6)
    #expect(HandReading(open, settings: fitted).pose == .fullHand)
    #expect(HandReading(pinched, settings: fitted).pose == .pinch)
    #expect(HandReading(makeHand([1]), settings: fitted).pose == .point)
}
