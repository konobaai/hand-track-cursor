import AppKit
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
    private static let calibratedKey = "calibrated"
    static var hasCalibrated: Bool { UserDefaults.standard.bool(forKey: calibratedKey) }

    private(set) var camera = CameraState.starting
    private(set) var hand: Hand?
    private(set) var reading = HandReading()
    private(set) var aspect: CGFloat = 16 / 9
    private(set) var fps = 0.0
    private(set) var latency = 0.0
    private(set) var trackingError: String?

    /// While on, gestures drive the real Mac. The practice pad always works.
    private(set) var isOn = false
    private(set) var isDictating = false
    /// Something the user has to fix, in plain words.
    private(set) var problem: String?
    /// Set while the calibration steps are running.
    private(set) var calibrator: Calibrator?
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
    @ObservationIgnored private let mac = MacControl()
    @ObservationIgnored private let dictation = Dictation()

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

    func setOn(_ on: Bool) {
        if on, !MacControl.isAllowed(askUser: true) {
            problem = "Allow Hand Track Cursor in System Settings > Privacy & Security > Accessibility, then start again."
            return
        }
        problem = nil
        isOn = on
        if !on { dictation.stop() }
        add(on ? "Control started" : "Control stopped")
    }

    func startCalibration() {
        if isOn { setOn(false) }
        let screen = NSScreen.main?.frame.size ?? CGSize(width: 16, height: 10)
        calibrator = Calibrator(settings: settings, screenRatio: screen.height / screen.width)
    }

    func cancelCalibration() { calibrator = nil }

    private func toggleDictation() {
        guard !isDictating else { return dictation.stop() }
        isDictating = true
        problem = nil
        Task {
            var isFirst = true
            do {
                try await dictation.run {
                    add("Dictation listening")
                } onText: { text in
                    mac.type(isFirst || text.first?.isWhitespace == true ? text : " " + text)
                    isFirst = false
                }
            } catch {
                problem = error.localizedDescription
            }
            isDictating = false
            add("Dictation stopped")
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

        let events = recognizer.update(frame.hand, at: frame.time)
        reading = recognizer.reading

        guard calibrator == nil else {
            calibrator?.update(frame.hand)
            if let done = calibrator, done.step == .done {
                settings = done.settings
                UserDefaults.standard.set(true, forKey: Self.calibratedKey)
                calibrator = nil
                add("Calibration saved")
            }
            return
        }
        for event in events { handle(event) }
    }

    private func handle(_ event: GestureEvent) {
        if case .held(let pose) = event { triggers[pose, default: 0] += 1 }
        switch event {
        case .held(.fullHand):
            setOn(!isOn)
        case .held(.cheese):
            add("Cheese: dictation")
            if isOn { toggleDictation() }
        case .held(.point): add("Point: cursor")
        case .held(.threeFingers): add("Three fingers: scroll")
        case .held: break
        case .tap(let count):
            lastTap = count
            if isOn { mac.click(count: count) }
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
            if isOn { mac.move(dx: -dx * settings.cursorSpeed, dy: -dy * settings.cursorSpeed) }
            dot.x = min(max(dot.x - dx * settings.cursorSpeed, 0), 1)
            dot.y = min(max(dot.y - dy * settings.cursorSpeed * 1.6, 0), 1)
        case .scrolled(let dx, let dy):
            if isOn { mac.scroll(dx: -dx * settings.scrollSpeed, dy: -dy * settings.scrollSpeed) }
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
