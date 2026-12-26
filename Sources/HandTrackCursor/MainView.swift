import GestureCore
import SwiftUI

struct MainView: View {
    enum Tab { case calibrate, tune }

    @Bindable var model: AppModel
    @State var tab = AppModel.hasCalibrated ? Tab.tune : .calibrate

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: Kit.Space.large) {
                cameraArea
                gestureTiles
                practicePad
            }
            .padding(Kit.Space.large)
            Divider()
            VStack(spacing: 0) {
                controlBar
                Picker("View", selection: $tab) {
                    Text("Calibrate").tag(Tab.calibrate)
                    Text("Tune").tag(Tab.tune)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, Kit.Space.large)
                switch tab {
                case .calibrate: CalibrateView(model: model)
                case .tune: TuneView(model: model)
                }
            }
            .frame(width: 340)
        }
        .frame(minWidth: 1040, minHeight: 720)
        .font(Kit.body)
        .tint(Kit.basil)
        .onDisappear { model.cancelCalibration() }
    }

    private var controlBar: some View {
        VStack(alignment: .leading, spacing: Kit.Space.medium) {
            HStack {
                Text(model.isDictating ? "Dictating" : model.isOn ? "Control is on" : "Control is off").font(Kit.title)
                Spacer()
                Button(model.isOn ? "Stop" : "Start") { model.setOn(!model.isOn) }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.calibrator != nil)
            }
            Text("Or hold up a full hand, palm to the camera.").font(Kit.note).foregroundStyle(.secondary)
            if let problem = model.problem { ProblemNote(text: problem) }
        }
        .padding(Kit.Space.large)
    }

    @ViewBuilder private var cameraArea: some View {
        switch model.camera {
        case .starting:
            ProgressView("Starting camera…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView("No camera", systemImage: "video.slash", description: Text(message))
        case .running:
            if let session = model.session {
                CameraView(session: session, hand: model.hand, aspect: model.aspect,
                           isPinching: model.reading.pose == .pinch, area: model.settings.area,
                           corners: model.calibrator?.corners)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var gestureTiles: some View {
        HStack(spacing: Kit.Space.medium) {
            tile("Full hand", "Start or stop", .fullHand, model.triggers[.fullHand, default: 0])
            tile("Point", "Move cursor", .point, model.triggers[.point, default: 0])
            tile("Pinch", "Click, hold to drag", .pinch, model.clicks + model.doubleClicks)
            tile("Three fingers", "Scroll", .threeFingers, model.triggers[.threeFingers, default: 0])
            tile("Cheese", "Dictate", .cheese, model.triggers[.cheese, default: 0])
        }
    }

    private func tile(_ name: String, _ action: String, _ pose: Pose, _ count: Int) -> some View {
        GestureTile(name: name, action: action, count: count, isSeen: model.reading.pose == pose)
    }

    private var practicePad: some View {
        GeometryReader { area in
            Canvas { context, size in
                let gap: CGFloat = 40
                var lines = Path()
                for x in stride(from: (model.page.x * size.height).truncatingRemainder(dividingBy: gap), to: size.width, by: gap) {
                    lines.move(to: CGPoint(x: x, y: 0)); lines.addLine(to: CGPoint(x: x, y: size.height))
                }
                for y in stride(from: (model.page.y * size.height).truncatingRemainder(dividingBy: gap), to: size.height, by: gap) {
                    lines.move(to: CGPoint(x: 0, y: y)); lines.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(lines, with: .color(.secondary.opacity(0.3)))
            }
            Circle()
                .fill(model.reading.pose == .pinch ? Kit.yolk : Kit.basil)
                .frame(width: 18, height: 18)
                .position(x: model.dot.x * area.size.width, y: model.dot.y * area.size.height)
        }
        .background(Kit.surface)
        .clipShape(.rect(cornerRadius: Kit.corner))
        .overlay(alignment: .topLeading) {
            Text("Practice here: point to move the dot, hold a pinch to drag the page.")
                .font(Kit.note).foregroundStyle(.secondary).padding(Kit.Space.medium)
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: Kit.Space.large) {
                Text("Clicks: \(model.clicks)").bold(model.lastTap == 1)
                Text("Double clicks: \(model.doubleClicks)").bold(model.lastTap == 2)
                Button("Reset", action: model.resetCounts)
            }
            .monospacedDigit().padding(Kit.Space.medium)
        }
        .frame(height: 200)
    }
}

struct CalibrateView: View {
    let model: AppModel

    private static let steps: [(Calibrator.Step, String, String)] = [
        (.fullHand, "Show your full hand", "Palm to the camera, all fingers up. Sit where you normally eat."),
        (.pinch, "Pinch and hold", "Touch your thumb to your index finger."),
        (.corners, "Point to four corners", "With only your index finger up, mark the edges of your screen. Hold still at each corner."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Kit.Space.large) {
                ForEach(Self.steps, id: \.0) { step, title, detail in
                    row(step, title, detail)
                }
                if model.calibrator == nil {
                    Button(model.settings.area != nil ? "Calibrate again" : "Start calibration", action: model.startCalibration)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    if model.settings.area != nil {
                        Label("Calibration saved. Fine-tune it in Tune.", systemImage: "checkmark.circle.fill")
                            .font(Kit.note).foregroundStyle(Kit.basil)
                    }
                } else {
                    Button("Cancel", action: model.cancelCalibration).controlSize(.large)
                }
            }
            .padding(Kit.Space.large)
        }
        .frame(maxHeight: .infinity)
    }

    private func row(_ step: Calibrator.Step, _ title: String, _ detail: String) -> some View {
        let current = model.calibrator?.step
        let isNow = current == step
        let isDone = current.map { $0.rawValue > step.rawValue } ?? false
        return HStack(alignment: .top, spacing: Kit.Space.medium) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "\(step.rawValue + 1).circle")
                .font(Kit.title).foregroundStyle(Kit.basil)
                .accessibilityLabel(isDone ? "Done" : "Step \(step.rawValue + 1)")
            VStack(alignment: .leading, spacing: Kit.Space.small) {
                Text(title).font(Kit.heading)
                Text(detail).font(Kit.note).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if isNow { ProgressView(value: model.calibrator?.progress ?? 0) }
                if isNow, step == .corners, let calibrator = model.calibrator {
                    CornerGuide(done: calibrator.corners.count)
                    if calibrator.cornersMissed {
                        ProblemNote(text: "Those corners didn't make a rectangle. Start again at the upper right.")
                    }
                    Button("Redo corners", action: model.restartCorners).disabled(calibrator.corners.isEmpty)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Kit.Space.medium)
        .background(isNow ? Kit.surface : .clear, in: .rect(cornerRadius: Kit.corner))
    }
}

/// Shows which corner to point at next, as the user sees their screen.
private struct CornerGuide: View {
    let done: Int

    private static let corners: [(String, Alignment)] = [
        ("upper right", .topTrailing), ("upper left", .topLeading),
        ("lower left", .bottomLeading), ("lower right", .bottomTrailing),
    ]

    var body: some View {
        let next = Self.corners[min(done, 3)].0
        VStack(alignment: .leading, spacing: Kit.Space.medium) {
            Text("Point to the \(next)").font(Kit.heading)
            ZStack {
                RoundedRectangle(cornerRadius: Kit.corner).strokeBorder(Kit.basil, lineWidth: 2).padding(Kit.Space.medium)
                ForEach(0..<4) { i in
                    Image(systemName: i < done ? "checkmark.circle.fill" : "\(i + 1).circle.fill")
                        .font(Kit.title)
                        .foregroundStyle(i == done ? Kit.ink : .white, i == done ? Kit.yolk : i < done ? Kit.basil : .gray)
                        .symbolRenderingMode(.palette)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Self.corners[i].1)
                }
            }
            .frame(height: 120)
            .accessibilityElement()
            .accessibilityLabel("\(done) of 4 corners set")
        }
    }
}

struct TuneView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("Movement") {
                slider("Pointing area", \.areaWidth, 0.2...1.7)
                    .disabled(model.settings.area == nil)
                Text(model.settings.area == nil ? "Calibrate first to set your corners." : "Smaller makes the cursor faster.")
                    .font(Kit.note).foregroundStyle(.secondary)
                slider("Scroll speed", \.scrollSpeed, 0.2...3)
                slider("Steadiness", \.steadiness, 0...1)
            }
            Section("Pinch") {
                slider("Pinch closes below", \.pinchClose, 0.1...0.6)
                slider("Pinch opens above", \.pinchOpen, 0.1...0.9)
                slider("Longest click pinch", \.tapLength, 0.1...0.8, "s")
                slider("Double click gap", \.tapGap, 0.1...1, "s")
                slider("Click movement allowed", \.tapMovement, 0.05...0.6)
            }
            Section("Hand shapes") {
                slider("Finger straightness", \.fingerStraight, 0.9...1.4)
                slider("Full hand hold", \.palmHold, 0.2...2, "s")
                slider("Other gesture hold", \.poseHold, 0.1...1, "s")
                Toggle("Full hand needs palm to camera", isOn: $model.settings.requirePalm)
            }
            Section {
                Button("Restore defaults", action: model.restoreDefaults)
            }
            Section("Camera") {
                LabeledContent("Fingers up", value: fingersUp)
                LabeledContent("Palm", value: palm)
                LabeledContent("Pinch distance", value: model.reading.pinchRatio.map { Double($0).formatted(.number.precision(.fractionLength(2))) } ?? "–")
                LabeledContent("Speed", value: "\(Int(model.fps)) fps, \(Int(model.latency * 1000)) ms delay")
                if let error = model.trackingError { ProblemNote(text: error) }
            }
            Section("Events") {
                if model.log.isEmpty { Text("None yet").foregroundStyle(.secondary) }
                ForEach(model.log) { Text($0.text) }
            }
        }
        .formStyle(.grouped)
    }

    private func slider(_ title: String, _ key: WritableKeyPath<GestureSettings, Double>,
                        _ range: ClosedRange<Double>, _ unit: String = "") -> some View {
        VStack(alignment: .leading, spacing: Kit.Space.small) {
            LabeledContent(title, value: model.settings[keyPath: key].formatted(.number.precision(.fractionLength(2))) + unit)
            Slider(value: Binding(get: { model.settings[keyPath: key] },
                                  set: { model.settings[keyPath: key] = $0 }), in: range) { Text(title) }
                .labelsHidden()
        }
    }

    private var fingersUp: String {
        let r = model.reading
        let up = [("Thumb", r.thumb), ("Index", r.index), ("Middle", r.middle), ("Ring", r.ring), ("Little", r.little)]
            .filter(\.1).map(\.0)
        return up.isEmpty ? "–" : up.joined(separator: ", ")
    }

    private var palm: String {
        switch model.reading.palmFacing {
        case true?: "Facing camera"
        case false?: "Facing away"
        case nil: "Unknown"
        }
    }
}
