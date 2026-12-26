import CoreGraphics

/// Distances are in hand sizes (wrist to middle knuckle), times in seconds.
public struct GestureSettings: Codable, Equatable, Sendable {
    public var pinchClose = 0.25
    public var pinchOpen = 0.40
    public var fingerStraight = 1.15
    public var palmHold = 0.7
    public var poseHold = 0.25
    public var tapLength = 0.35
    public var tapGap = 0.40
    public var tapMovement = 0.15
    public var requirePalm = true
    /// Where the hand points to reach the screen's edges, in `Hand` coordinates. Nil until calibrated.
    public var area: CGRect?
    /// Screen heights the page travels per hand size moved.
    public var scrollSpeed = 0.8
    /// 0 follows the hand exactly, 1 is smoothest but lags most.
    public var steadiness = 0.6

    public init() {}

    public static let defaultArea = CGRect(x: 0.45, y: 0.3, width: 0.88, height: 0.55)

    /// Resizes the area around its center. Smaller means a faster cursor.
    public var areaWidth: Double {
        get { (area ?? Self.defaultArea).width }
        set {
            let old = area ?? Self.defaultArea
            let height = old.height * newValue / old.width
            area = CGRect(x: old.midX - newValue / 2, y: old.midY - height / 2, width: newValue, height: height)
        }
    }

    /// 0 to 1 across the screen, y down, stopping at the edges. The camera isn't mirrored, so x flips.
    func screenPoint(_ point: CGPoint) -> CGPoint {
        let area = area ?? Self.defaultArea
        return CGPoint(x: min(max((area.maxX - point.x) / area.width, 0), 1),
                       y: min(max((area.maxY - point.y) / area.height, 0), 1))
    }
}

public enum Pose: Sendable { case none, fullHand, point, cheese, threeFingers, pinch }

public enum GestureEvent: Equatable, Sendable {
    /// Fires once per hold; the pose must be dropped before it can fire again.
    case held(Pose)
    /// `count` is 1 for a single tap, 2 when a second tap follows quickly.
    case tap(count: Int)
    /// Where the hand points on the screen, 0 to 1 both ways, y down.
    case pointed(CGPoint)
    /// How far to push the page, in hand sizes, y up.
    case scrolled(dx: CGFloat, dy: CGFloat)
}

/// What one frame shows.
public struct HandReading: Equatable, Sendable {
    public var pose = Pose.none
    public var pinchRatio: CGFloat?
    public var palmFacing: Bool?
    public var thumb = false
    public var index = false
    public var middle = false
    public var ring = false
    public var little = false

    public init() {}

    public init(_ hand: Hand, settings: GestureSettings, wasPinching: Bool = false) {
        guard let size = hand.size else { return }

        func straight(_ tip: HandJoint, _ pip: HandJoint) -> Bool {
            hand.straightness(tip, pip).map { $0 > settings.fingerStraight } ?? false
        }
        index = straight(.indexTip, .indexPIP)
        middle = straight(.middleTip, .middlePIP)
        ring = straight(.ringTip, .ringPIP)
        little = straight(.littleTip, .littlePIP)
        if let tip = hand.distance(.littleMCP, .thumbTip), let joint = hand.distance(.littleMCP, .thumbIP) {
            thumb = tip > joint
        }
        palmFacing = hand.palmFacing
        pinchRatio = hand.distance(.thumbTip, .indexTip).map { $0 / size }

        // A fist also puts thumb and index together, but tucked against the knuckle.
        // Both limits are looser once pinched, so the pinch doesn't flicker.
        let limit = wasPinching ? max(settings.pinchOpen, settings.pinchClose) : settings.pinchClose
        if let pinchRatio, pinchRatio < limit,
           let reach = hand.distance(.indexTip, .indexMCP), reach > size * (wasPinching ? 0.25 : 0.35) {
            pose = .pinch
            return
        }

        switch (index, middle, ring, little) {
        case (true, true, true, true) where thumb && (palmFacing == true || !settings.requirePalm):
            pose = .fullHand
        case (true, false, false, false): pose = .point
        case (true, true, false, false): pose = .cheese
        case (true, true, true, false): pose = .threeFingers
        default: pose = .none
        }
    }
}

extension Hand {
    /// Wrist to middle knuckle, so gestures work at any distance from the camera.
    var size: CGFloat? {
        distance(.wrist, .middleMCP).flatMap { $0 > 0.01 ? $0 : nil }
    }

    /// What steers the cursor. The knuckle stays put while the fingertip bends into a pinch, so clicks don't slip.
    public var pointer: CGPoint? { points[.indexMCP] }

    /// About 1.3 for a straight finger, below 1 for a curled one.
    func straightness(_ tip: HandJoint, _ pip: HandJoint) -> CGFloat? {
        guard let t = distance(.wrist, tip), let p = distance(.wrist, pip), p > 0 else { return nil }
        return t / p
    }

    /// Nil when the camera can't tell which hand it is.
    var palmFacing: Bool? {
        guard let side, let wrist = points[.wrist],
              let index = points[.indexMCP], let little = points[.littleMCP] else { return nil }
        let cross = (index.x - wrist.x) * (little.y - wrist.y) - (index.y - wrist.y) * (little.x - wrist.x)
        return side == .right ? cross > 0 : cross < 0
    }

    var pinchPoint: CGPoint? {
        guard let a = points[.thumbTip], let b = points[.indexTip] else { return nil }
        return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}

/// Turns a stream of hands into gesture events.
public struct GestureRecognizer: Sendable {
    public var settings: GestureSettings
    public private(set) var reading = HandReading()
    public var isPinching: Bool { pinch != nil }

    private struct Pinch {
        var start: Double
        var origin: CGPoint
        var filter = PointFilter()
        var dragging = false
    }

    // Tracking often drops out for a frame or two; ignore gaps shorter than this.
    private static let dropout = 0.1

    private var pinch: Pinch?
    private var pinchSeen = 0.0
    private var lastTapEnd: Double?

    private var pointer = PointFilter()
    private var pointerSeen = 0.0

    private var scrollOrigin: CGFloat?
    private var lastUpdate = 0.0

    private var pose = Pose.none
    private var poseSince = 0.0
    private var poseSeen = 0.0
    private var poseFired = false

    public init(settings: GestureSettings = .init()) {
        self.settings = settings
    }

    public mutating func update(_ hand: Hand?, at time: Double) -> [GestureEvent] {
        reading = hand.map { HandReading($0, settings: settings, wasPinching: isPinching) } ?? HandReading()
        defer { lastUpdate = time }
        return updatePinch(hand, at: time) + updatePointer(hand, at: time)
            + updateHold(at: time) + updateThreeFingers(hand, at: time)
    }

    private mutating func updatePinch(_ hand: Hand?, at time: Double) -> [GestureEvent] {
        guard let hand, let size = hand.size, let point = hand.pinchPoint else {
            // Losing the hand is not a release, so it never counts as a tap.
            if time - pinchSeen > Self.dropout { pinch = nil }
            return []
        }
        pinchSeen = time

        guard reading.pose == .pinch else {
            guard let ended = pinch else { return [] }
            pinch = nil
            guard !ended.dragging, time - ended.start <= settings.tapLength else {
                lastTapEnd = nil
                return []
            }
            if let last = lastTapEnd, ended.start - last <= settings.tapGap {
                lastTapEnd = nil
                return [.tap(count: 2)]
            }
            lastTapEnd = time
            return [.tap(count: 1)]
        }

        guard var current = pinch else {
            pinch = Pinch(start: time, origin: point)
            return []
        }
        defer { pinch = current }
        if !current.dragging {
            // Hold still until this is clearly not a tap, so clicks land where you aimed.
            let travelled = hypot(point.x - current.origin.x, point.y - current.origin.y) / size
            current.dragging = travelled > settings.tapMovement || time - current.start > settings.tapLength
            return []
        }
        let move = current.filter.move(to: point, size: size, at: time, steadiness: settings.steadiness)
        return [.scrolled(dx: move.x, dy: move.y)]
    }

    private mutating func updatePointer(_ hand: Hand?, at time: Double) -> [GestureEvent] {
        guard let hand, let size = hand.size, reading.pose == .point, let point = hand.pointer else {
            if time - pointerSeen > Self.dropout { pointer = PointFilter() }
            return []
        }
        pointerSeen = time
        _ = pointer.move(to: point, size: size, at: time, steadiness: settings.steadiness)
        // Freeze as the thumb closes in: a click is probably coming.
        if let ratio = reading.pinchRatio, ratio < settings.pinchOpen { return [] }
        return [.pointed(settings.screenPoint(pointer.value ?? point))]
    }

    /// Works like a joystick: raise the hand to scroll up, lower it to scroll down.
    private mutating func updateThreeFingers(_ hand: Hand?, at time: Double) -> [GestureEvent] {
        guard pose == .threeFingers, poseFired else {
            scrollOrigin = nil
            return []
        }
        guard reading.pose == .threeFingers, let hand, let size = hand.size,
              let y = hand.points[.middleMCP]?.y else { return [] }
        guard let origin = scrollOrigin else {
            scrollOrigin = y
            return []
        }
        let offset = (y - origin) / size
        let deadZone = 0.15
        guard abs(offset) > deadZone else { return [] }
        let push = (abs(offset) - deadZone) * (offset > 0 ? 1 : -1)
        return [.scrolled(dx: 0, dy: -push * 3 * (time - lastUpdate))]
    }

    private mutating func updateHold(at time: Double) -> [GestureEvent] {
        if reading.pose == pose {
            poseSeen = time
        } else if time - poseSeen > Self.dropout {
            pose = reading.pose
            poseSince = time
            poseSeen = time
            poseFired = false
        }
        guard reading.pose == pose, pose != .none, pose != .pinch, !poseFired,
              time - poseSince >= (pose == .fullHand ? settings.palmHold : settings.poseHold) else { return [] }
        poseFired = true
        return [.held(pose)]
    }
}
