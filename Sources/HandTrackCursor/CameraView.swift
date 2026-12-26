import AVFoundation
import GestureCore
import SwiftUI

/// Mirrored camera picture with the tracked joints drawn on top.
struct CameraView: View {
    let session: AVCaptureSession
    let hand: Hand?
    let aspect: CGFloat
    let isPinching: Bool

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
                    guard let hand else { return }
                    let points = hand.points.mapValues {
                        CGPoint(x: (1 - $0.x / aspect) * size.width, y: (1 - $0.y) * size.height)
                    }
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
                }
            }
            .aspectRatio(aspect, contentMode: .fit)
            .clipShape(.rect(cornerRadius: Kit.corner))
            .accessibilityLabel(hand == nil ? "Camera, no hand found" : "Camera, hand found")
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
