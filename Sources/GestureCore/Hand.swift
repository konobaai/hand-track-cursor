import CoreGraphics

public enum HandJoint: Sendable {
    case wrist
    case thumbCMC, thumbMP, thumbIP, thumbTip
    case indexMCP, indexPIP, indexDIP, indexTip
    case middleMCP, middlePIP, middleDIP, middleTip
    case ringMCP, ringPIP, ringDIP, ringTip
    case littleMCP, littlePIP, littleDIP, littleTip
}

/// One tracked hand. Points use the unmirrored camera image, y up, in units of
/// image height on both axes so distances are not stretched by the aspect ratio.
public struct Hand: Sendable {
    public enum Side: Sendable { case left, right }

    public var points: [HandJoint: CGPoint]
    public var side: Side?

    public init(points: [HandJoint: CGPoint], side: Side?) {
        self.points = points
        self.side = side
    }

    public func distance(_ a: HandJoint, _ b: HandJoint) -> CGFloat? {
        guard let p = points[a], let q = points[b] else { return nil }
        return hypot(p.x - q.x, p.y - q.y)
    }
}
