import CoreGraphics
import Foundation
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

/// Total scrolling, or nil if anything else happened.
private func scrolled(_ events: [GestureEvent]) -> CGPoint? {
    var sum = CGPoint.zero
    for event in events {
        guard case .scrolled(let dx, let dy) = event else { return nil }
        sum.x += dx
        sum.y += dy
    }
    return sum
}

/// Everywhere the cursor went, or nil if anything else happened.
private func cursorPath(_ events: [GestureEvent]) -> [CGPoint]? {
    var path: [CGPoint] = []
    for event in events {
        guard case .pointed(let point) = event else { return nil }
        path.append(point)
    }
    return path
}

/// A pointing hand whose tracked knuckle is exactly at `place`.
private func pointing(at place: CGPoint) -> Hand {
    let knuckle = makeHand([1]).pointer!
    return makeHand([1], at: CGPoint(x: (place.x - knuckle.x) / 0.25, y: (place.y - knuckle.y) / 0.25))
}

private func sweep(_ steps: Int, _ make: (CGPoint) -> Hand) -> [(Hand?, Double)] {
    (0..<steps).map { (make(CGPoint(x: Double($0) * 0.1, y: 0)), 1.0 / 30) }
}

@Test func heldPinchScrollsAndNeverClicks() throws {
    let events = play(sweep(20) { makeHand([2, 3, 4], pinched: true, at: $0) } + [(released, 0.1)])
    let moved = try #require(scrolled(events))
    #expect(moved.x > 1 && moved.x < 2 && abs(moved.y) < 0.001)
}

@Test func areaCornersReachScreenCorners() throws {
    let area = GestureSettings.defaultArea
    // The camera isn't mirrored: the user's right is the image's left.
    let corners: [(CGPoint, CGPoint)] = [
        (CGPoint(x: area.minX, y: area.maxY), CGPoint(x: 1, y: 0)),
        (CGPoint(x: area.maxX, y: area.maxY), CGPoint(x: 0, y: 0)),
        (CGPoint(x: area.maxX, y: area.minY), CGPoint(x: 0, y: 1)),
        (CGPoint(x: area.minX, y: area.minY), CGPoint(x: 1, y: 1)),
        (CGPoint(x: area.midX, y: area.midY), CGPoint(x: 0.5, y: 0.5)),
        (CGPoint(x: area.minX - 1, y: area.maxY + 1), CGPoint(x: 1, y: 0)),
    ]
    for (place, expected) in corners {
        let end = try #require(cursorPath(play([(pointing(at: place), 0.2)]))?.last)
        #expect(abs(end.x - expected.x) < 0.001 && abs(end.y - expected.y) < 0.001, "\(place) went to \(end)")
    }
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
    let moved = try #require(scrolled(events))
    #expect(moved.y < -1 && moved.x == 0)
}

@Test func smoothingCalmsAJitteryHand() throws {
    let jitter = (0..<60).map { i in
        (Optional(makeHand([1], at: CGPoint(x: i % 2 == 0 ? 0.02 : 0, y: 0))), 1.0 / 30)
    }
    let xs = try #require(cursorPath(play(jitter))).map(\.x)
    let largest = zip(xs, xs.dropFirst()).map { abs($0 - $1) }.max() ?? 1
    // Unsmoothed, each frame would jump by this much.
    #expect(largest < 0.02 * 0.25 / GestureSettings.defaultArea.width * 0.6)
}

@Test func losingTheHandMidPinchIsNotATap() {
    #expect(play([(pinched, 0.15), (nil, 0.3), (released, 0.1)]).isEmpty)
}

@Test func fullHandFiresOncePerHoldDespiteFlicker() {
    #expect(play([(open, 0.4)]).isEmpty)
    #expect(play([(open, 1), (nil, 0.07), (open, 1)]) == [.held(.fullHand)])
    #expect(play([(open, 1), (makeHand(), 0.4), (open, 1)]) == [.held(.fullHand), .held(.fullHand)])
}

/// A calibrator that has finished the hand shapes and waits for corners.
private func calibratorAtCorners() -> Calibrator {
    var calibrator = Calibrator(settings: .init())
    for _ in 0..<60 { calibrator.update(makeHand()) }
    #expect(calibrator.step == .fullHand && calibrator.progress == 0)
    for _ in 0..<30 { calibrator.update(open) }
    #expect(calibrator.step == .pinch)
    for _ in 0..<60 { calibrator.update(open) }
    #expect(calibrator.step == .pinch && calibrator.progress == 0)
    for _ in 0..<30 { calibrator.update(pinched) }
    #expect(calibrator.step == .corners)
    return calibrator
}

private let upperRight = CGPoint(x: 0.5, y: 0.9), upperLeft = CGPoint(x: 1.3, y: 0.92)
private let lowerLeft = CGPoint(x: 1.32, y: 0.4), lowerRight = CGPoint(x: 0.48, y: 0.38)

@Test func calibrationFitsTheHand() {
    var calibrator = calibratorAtCorners()
    for (i, corner) in [upperRight, upperLeft, lowerLeft, lowerRight].enumerated() {
        #expect(calibrator.corners.count == i)
        // Resting far longer than needed must not count the same corner twice.
        for _ in 0..<90 { calibrator.update(pointing(at: corner)) }
    }
    #expect(calibrator.step == .done)

    let fitted = calibrator.settings
    #expect(fitted.pinchClose < fitted.pinchOpen)
    #expect(HandReading(open, settings: fitted).pose == .fullHand)
    #expect(HandReading(pinched, settings: fitted).pose == .pinch)
    #expect(HandReading(makeHand([1]), settings: fitted).pose == .point)
    let corner = fitted.screenPoint(upperRight)
    #expect(corner.x > 0.97 && corner.y < 0.03)
}

@Test func movingHandSetsNoCorner() {
    var calibrator = calibratorAtCorners()
    for i in 0..<300 {
        let angle = Double(i) / 40 * 2 * .pi
        calibrator.update(pointing(at: CGPoint(x: 0.9 + 0.4 * cos(angle), y: 0.6 + 0.25 * sin(angle))))
    }
    #expect(calibrator.corners.isEmpty)
}

@Test func crookedCornersStartOver() {
    var calibrator = calibratorAtCorners()
    let accidental = CGPoint(x: 0.9, y: 0.6)
    for corner in [accidental, upperLeft, lowerLeft, lowerRight] {
        for _ in 0..<30 { calibrator.update(pointing(at: corner)) }
    }
    #expect(calibrator.step == .corners && calibrator.corners.isEmpty && calibrator.cornersMissed)
    #expect(calibrator.settings.area == nil)
}

@Test func settingsSavedBeforeCornersStillLoad() throws {
    var old = GestureSettings()
    old.pinchClose = 0.31
    let json = try JSONEncoder().encode(old)
    #expect(!String(decoding: json, as: UTF8.self).contains("area"))
    #expect(try JSONDecoder().decode(GestureSettings.self, from: json).pinchClose == 0.31)
}

@Test func resizingTheAreaKeepsItsCenterAndShape() {
    var settings = GestureSettings()
    let old = GestureSettings.defaultArea
    settings.areaWidth = old.width / 2
    #expect(settings.area == CGRect(x: old.midX - old.width / 4, y: old.midY - old.height / 4, width: old.width / 2, height: old.height / 2))
}
