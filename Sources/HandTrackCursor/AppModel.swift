import AVFoundation
import GestureCore
import Observation

@MainActor @Observable
final class AppModel {
    enum CameraState { case starting, running, failed(String) }

    struct LogEntry: Identifiable {
        let id: Int
        let text: String
    }

    private static let settingsKey = "settings"

    private(set) var camera = CameraState.starting
    private(set) var hand: Hand?
    private(set) var reading = HandReading()
    private(set) var aspect: CGFloat = 16 / 9
    private(set) var fps = 0.0
    private(set) var latency = 0.0
    private(set) var trackingError: String?

    private(set) var isOn = false
    private(set) var triggers: [Pose: Int] = [:]
    private(set) var clicks = 0
    private(set) var doubleClicks = 0
    private(set) var lastTap = 0
    private(set) var dot = CGPoint(x: 0.5, y: 0.5)
    /// How far the practice page has been dragged, in pad heights.
    private(set) var page = CGPoint.zero
    private(set) var log: [LogEntry] = []

    var settings: GestureSettings {
        didSet {
            recognizer.settings = settings
            if let data = try? JSONEncoder().encode(settings) {
                UserDefaults.standard.set(String(decoding: data, as: UTF8.self), forKey: Self.settingsKey)
            }
        }
    }

    private(set) var session: AVCaptureSession?
    @ObservationIgnored private var source: HandCamera?
    @ObservationIgnored private var recognizer: GestureRecognizer
    @ObservationIgnored private var lastTime: Double?
    @ObservationIgnored private var nextLogID = 0

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.settingsKey)
            .flatMap { try? JSONDecoder().decode(GestureSettings.self, from: Data($0.utf8)) }
        settings = saved ?? GestureSettings()
        recognizer = GestureRecognizer(settings: saved ?? GestureSettings())
    }

    func start() async {
        guard source == nil else { return }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            camera = .failed("Camera access is off. Turn it on in System Settings > Privacy & Security > Camera, then reopen Hand Track Cursor.")
            return
        }
        let source = HandCamera { [weak self] frame in
            DispatchQueue.main.async { self?.receive(frame) }
        }
        do {
            try source.start()
            self.source = source
            session = source.session
            camera = .running
        } catch {
            camera = .failed(error.localizedDescription)
        }
    }

    func resetCounts() {
        triggers = [:]
        clicks = 0
        doubleClicks = 0
        lastTap = 0
        dot = CGPoint(x: 0.5, y: 0.5)
        page = .zero
        log = []
    }

    private func receive(_ frame: HandFrame) {
        if let lastTime, frame.time > lastTime {
            fps += (1 / (frame.time - lastTime) - fps) * 0.1
        }
        lastTime = frame.time
        latency += (frame.latency - latency) * 0.1
        aspect = frame.aspect
        hand = frame.hand
        trackingError = frame.error

        for event in recognizer.update(frame.hand, at: frame.time) { handle(event) }
        reading = recognizer.reading
    }

    private func handle(_ event: GestureEvent) {
        if case .held(let pose) = event { triggers[pose, default: 0] += 1 }
        switch event {
        case .held(.fullHand):
            isOn.toggle()
            add(isOn ? "Full hand: start" : "Full hand: stop")
        case .held(.cheese): add("Cheese: dictation")
        case .held(.point): add("Point: cursor")
        case .held(.threeFingers): add("Three fingers: scroll")
        case .held: break
        case .tap(let count):
            lastTap = count
            if count == 2 {
                // The first tap was already counted as a click.
                clicks -= 1
                doubleClicks += 1
                add("2 pinches: double click")
            } else {
                clicks += 1
                add("1 pinch: click")
            }
        case .pointed(let dx, let dy):
            // The camera sees you unmirrored, so flip x; screen y points down.
            dot.x = min(max(dot.x - dx * settings.cursorSpeed, 0), 1)
            dot.y = min(max(dot.y - dy * settings.cursorSpeed * 1.6, 0), 1)
        case .scrolled(let dx, let dy):
            page.x -= dx * settings.scrollSpeed
            page.y -= dy * settings.scrollSpeed
        }
    }

    private func add(_ text: String) {
        log.insert(LogEntry(id: nextLogID, text: text), at: 0)
        nextLogID += 1
        if log.count > 50 { log.removeLast() }
    }
}
