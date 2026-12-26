import AVFoundation
import GestureCore
import QuartzCore
import Vision

struct HandFrame: Sendable {
    var hand: Hand?
    var aspect: CGFloat
    var time: Double
    var latency: Double
    var error: String?
}

enum CameraError: LocalizedError {
    case notFound, unusable

    var errorDescription: String? {
        switch self {
        case .notFound: "No camera found."
        case .unusable: "The camera can't be used. Another app may be blocking it."
        }
    }
}

// Unchecked: after start(), mutable state is only touched on `queue`.
final class HandCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "hand-camera", qos: .userInteractive)
    private let request = VNDetectHumanHandPoseRequest()
    private let onFrame: @Sendable (HandFrame) -> Void

    init(onFrame: @escaping @Sendable (HandFrame) -> Void) {
        self.onFrame = onFrame
        request.maximumHandCount = 1
    }

    func start() throws {
        // Prefer the built-in camera so a nearby iPhone isn't picked instead.
        let builtIn = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified
        ).devices.first
        guard let device = builtIn ?? AVCaptureDevice.default(for: .video) else { throw CameraError.notFound }

        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)

        session.beginConfiguration()
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            throw CameraError.unusable
        }
        session.addInput(input)
        session.addOutput(output)
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        session.commitConfiguration()

        queue.async { self.session.startRunning() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let image = sample.imageBuffer else { return }
        let aspect = CGFloat(CVPixelBufferGetWidth(image)) / CGFloat(CVPixelBufferGetHeight(image))
        let time = sample.presentationTimeStamp.seconds

        var hand: Hand?
        var failure: String?
        do {
            try VNImageRequestHandler(cvPixelBuffer: image).perform([request])
            hand = try request.results?.first.map { try Hand($0, aspect: aspect) }
        } catch {
            failure = error.localizedDescription
        }
        onFrame(HandFrame(hand: hand, aspect: aspect, time: time,
                          latency: CACurrentMediaTime() - time, error: failure))
    }
}

private extension Hand {
    static let names: [VNHumanHandPoseObservation.JointName: HandJoint] = [
        .wrist: .wrist,
        .thumbCMC: .thumbCMC, .thumbMP: .thumbMP, .thumbIP: .thumbIP, .thumbTip: .thumbTip,
        .indexMCP: .indexMCP, .indexPIP: .indexPIP, .indexDIP: .indexDIP, .indexTip: .indexTip,
        .middleMCP: .middleMCP, .middlePIP: .middlePIP, .middleDIP: .middleDIP, .middleTip: .middleTip,
        .ringMCP: .ringMCP, .ringPIP: .ringPIP, .ringDIP: .ringDIP, .ringTip: .ringTip,
        .littleMCP: .littleMCP, .littlePIP: .littlePIP, .littleDIP: .littleDIP, .littleTip: .littleTip,
    ]

    init(_ observation: VNHumanHandPoseObservation, aspect: CGFloat) throws {
        var points: [HandJoint: CGPoint] = [:]
        for (name, point) in try observation.recognizedPoints(.all) where point.confidence > 0.3 {
            if let joint = Self.names[name] {
                points[joint] = CGPoint(x: point.location.x * aspect, y: point.location.y)
            }
        }
        let side: Side? = switch observation.chirality {
        case .left: .left
        case .right: .right
        default: nil
        }
        self.init(points: points, side: side)
    }
}
