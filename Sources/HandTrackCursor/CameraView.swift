import AVFoundation
import GestureCore
import SwiftUI

/// Mirrored camera picture with the tracked joints drawn on top.
struct CameraView: View {
    let session: AVCaptureSession
    let hand: Hand?
    let aspect: CGFloat
    let isPinching: Bool
    /// The calibrated rectangle, whose edges are the screen's edges.
    let area: CGRect?
    /// Corners set so far, while calibrating. Nil otherwise.
    let corners: [CGPoint]?

    private static let bones: [[HandJoint]] = [
        [.wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip],
        [.wrist, .indexMCP, .indexPIP, .indexDIP, .indexTip],
        [.wrist, .middleMCP, .middlePIP, .middleDIP, .middleTip],
        [.wrist, .ringMCP, .ringPIP, .ringDIP, .ringTip],
        [.wrist, .littleMCP, .littlePIP, .littleDIP, .littleTip],
    ]

    var body: some View {
        CameraPreview(session: session)
            .overlay {
                Canvas { context, size in
                    func place(_ point: CGPoint) -> CGPoint {
                        CGPoint(x: (1 - point.x / aspect) * size.width, y: (1 - point.y) * size.height)
                    }
                    if let corners {
                        drawCorners(corners.map(place), in: context)
                    } else if let area {
                        let upperLeft = place(CGPoint(x: area.maxX, y: area.maxY)), lowerRight = place(CGPoint(x: area.minX, y: area.minY))
                        let box = CGRect(x: upperLeft.x, y: upperLeft.y, width: lowerRight.x - upperLeft.x, height: lowerRight.y - upperLeft.y)
                        context.stroke(Path(box), with: .color(Kit.yolk), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    }
                    guard let hand else { return }
                    let points = hand.points.mapValues(place)
                    for bone in Self.bones {
                        var path = Path()
                        path.addLines(bone.compactMap { points[$0] })
                        context.stroke(path, with: .color(.white.opacity(0.8)), lineWidth: 2)
                    }
                    for (joint, point) in points {
                        let pinching = isPinching && (joint == .thumbTip || joint == .indexTip)
                        let radius: CGFloat = pinching ? 9 : 5
                        let dot = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
                        context.fill(Path(ellipseIn: dot), with: .color(pinching ? Kit.yolk : Kit.basil))
                    }
                    // Ring the point that steers the cursor.
                    if let steer = hand.pointer.map(place) {
                        let ring = CGRect(x: steer.x - 11, y: steer.y - 11, width: 22, height: 22)
                        context.stroke(Path(ellipseIn: ring), with: .color(Kit.yolk), lineWidth: 3)
                    }
                }
            }
            .aspectRatio(aspect, contentMode: .fit)
            .clipShape(.rect(cornerRadius: Kit.corner))
            .accessibilityLabel(hand == nil ? "Camera, no hand found" : "Camera, hand found")
    }

    private func drawCorners(_ corners: [CGPoint], in context: GraphicsContext) {
        var path = Path()
        path.addLines(corners)
        context.stroke(path, with: .color(Kit.yolk), lineWidth: 2)
        for (i, corner) in corners.enumerated() {
            let badge = CGRect(x: corner.x - 12, y: corner.y - 12, width: 24, height: 24)
            context.fill(Path(ellipseIn: badge), with: .color(Kit.yolk))
            context.draw(Text("\(i + 1)").font(Kit.heading).foregroundStyle(Kit.ink), at: corner)
        }
    }
}

private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        if let connection = layer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
