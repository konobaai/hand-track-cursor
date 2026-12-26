import SwiftUI

@main
struct HandTrackCursorApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Hand Track Cursor", id: "main") {
            MainView(model: delegate.model)
        }
        // First run goes straight to calibration; after that the app stays in the menu bar.
        .defaultLaunchBehavior(AppModel.hasCalibrated ? .suppressed : .presented)
        .restorationBehavior(.disabled)

        MenuBarExtra {
            MenuContent(model: delegate.model)
        } label: {
            MenuIcon(model: delegate.model)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var activity: (any NSObjectProtocol)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Without this macOS slows the app down in the background, where it does its work.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Tracking hand")
        Task { await model.start() }
        if !AppModel.hasCalibrated { NSApp.activate() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

private struct MenuIcon: View {
    let model: AppModel

    private static let on = icon("MenuOn")
    private static let off = icon("MenuOff")

    private static func icon(_ name: String) -> NSImage {
        let image = Bundle.main.image(forResource: name) ?? NSImage()
        // A template follows the menu bar's light or dark color.
        image.isTemplate = true
        return image
    }

    var body: some View {
        if model.isDictating {
            Image(systemName: "mic.fill").accessibilityLabel("Hand Track Cursor, dictating")
        } else {
            Image(nsImage: model.isOn ? Self.on : Self.off)
                .accessibilityLabel(model.isOn ? "Hand Track Cursor, on" : "Hand Track Cursor, off")
        }
    }
}

private struct MenuContent: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let problem = model.problem { Text(problem) }
        if case .failed(let message) = model.camera { Text(message) }
        Button(model.isOn ? "Stop control" : "Start control") { model.setOn(!model.isOn) }
        Button("Calibrate and tune…") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Divider()
        Button("Quit Hand Track Cursor") { NSApp.terminate(nil) }
    }
}
