import GestureCore
import SwiftUI

struct TunerView: View {
    @State private var model = TunerModel()

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 12) {
                cameraArea
                gestureLights
                testPad
            }
            .padding()
            Divider()
            sidebar.frame(width: 340)
        }
        .frame(minWidth: 960, minHeight: 720)
        .task { await model.start() }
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
                           isPinching: model.reading.pose == .pinch)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// Lit while the camera sees the gesture; the count goes up once it is held long enough.
    private var gestureLights: some View {
        HStack(spacing: 8) {
            light("Full hand", .fullHand, count: model.triggers[.fullHand, default: 0])
            light("Point", .point, count: model.triggers[.point, default: 0])
            light("Pinch", .pinch, count: model.clicks + model.doubleClicks)
            light("Cheese", .cheese, count: model.triggers[.cheese, default: 0])
            light("Three fingers", .threeFingers, count: model.triggers[.threeFingers, default: 0])
        }
    }

    private func light(_ name: String, _ pose: Pose, count: Int) -> some View {
        let isSeen = model.reading.pose == pose
        return VStack(spacing: 2) {
            Label(name, systemImage: isSeen ? "checkmark.circle.fill" : "circle").font(.headline)
            Text("Triggered \(count)×").font(.callout).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .foregroundStyle(isSeen ? Color.black : .primary)
        .background(isSeen ? AnyShapeStyle(.green) : AnyShapeStyle(.quaternary.opacity(0.5)), in: .rect(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityValue(isSeen ? "Seen now" : "Not seen")
    }

    private var testPad: some View {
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
                .fill(model.reading.pose == .pinch ? Color.yellow : .accentColor)
                .frame(width: 18, height: 18)
                .position(x: model.dot.x * area.size.width, y: model.dot.y * area.size.height)
        }
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
        .overlay(alignment: .topLeading) {
            Text("Test pad: point to move the dot, hold a pinch to drag the page.")
                .font(.callout).foregroundStyle(.secondary).padding(10)
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: 24) {
                Text("Clicks: \(model.clicks)").bold(model.lastTap == 1)
                Text("Double clicks: \(model.doubleClicks)").bold(model.lastTap == 2)
                Button("Reset", action: model.resetCounts)
            }
            .monospacedDigit().padding(10)
        }
        .frame(height: 220)
    }

    private var sidebar: some View {
        Form {
            Section("Now") {
                LabeledContent("Gesture") { Text(poseName).font(.title3.bold()) }
                LabeledContent("Control", value: model.isOn ? "On" : "Off")
                LabeledContent("Fingers up", value: fingersUp)
                LabeledContent("Palm", value: palm)
                LabeledContent("Pinch distance", value: model.reading.pinchRatio.map { Double($0).formatted(.number.precision(.fractionLength(2))) } ?? "–")
                LabeledContent("Speed", value: "\(Int(model.fps)) fps, \(Int(model.latency * 1000)) ms delay")
                if let error = model.trackingError {
                    Text(error).foregroundStyle(.red)
                }
            }
            Section("Tuning") {
                slider("Pinch closes below", \.pinchClose, 0.1...0.6)
                slider("Pinch opens above", \.pinchOpen, 0.1...0.9)
                slider("Finger straightness", \.fingerStraight, 0.9...1.4)
                slider("Longest click pinch", \.tapLength, 0.1...0.8, "s")
                slider("Double click gap", \.tapGap, 0.1...1, "s")
                slider("Click movement allowed", \.tapMovement, 0.05...0.6)
                slider("Full hand hold", \.palmHold, 0.2...2, "s")
                slider("Other gesture hold", \.poseHold, 0.1...1, "s")
                Toggle("Full hand needs palm to camera", isOn: $model.settings.requirePalm)
                Button("Restore defaults") { model.settings = GestureSettings() }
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
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent(title, value: model.settings[keyPath: key].formatted(.number.precision(.fractionLength(2))) + unit)
            Slider(value: Binding(get: { model.settings[keyPath: key] },
                                  set: { model.settings[keyPath: key] = $0 }), in: range) { Text(title) }
                .labelsHidden()
        }
    }

    private var poseName: String {
        guard model.hand != nil else { return "No hand" }
        return switch model.reading.pose {
        case .none: "None"
        case .fullHand: "Full hand"
        case .point: "Point"
        case .cheese: "Cheese"
        case .threeFingers: "Three fingers"
        case .pinch: "Pinch"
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
