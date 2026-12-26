import SwiftUI

/// The one place for the app's look. Views use these, never raw colors, fonts or numbers.
enum Kit {
    /// Brand and "on" states. Lighter in dark mode so it stays readable.
    static let basil = adaptive(light: 0x17694A, dark: 0x5FD3A0)
    /// "The camera sees this right now." Always paired with `ink` text.
    static let yolk = Color(hex: 0xFFC42E)
    static let ink = Color(hex: 0x14231C)
    static let surface = adaptive(light: 0xF3F6F2, dark: 0x1D2621)
    static let problem = adaptive(light: 0xB3261E, dark: 0xFF9B8F)

    enum Space {
        static let small: CGFloat = 4
        static let medium: CGFloat = 8
        static let large: CGFloat = 16
    }

    static let corner: CGFloat = 12

    static let title = Font.system(.title2, design: .rounded, weight: .bold)
    static let heading = Font.system(.headline, design: .rounded)
    static let body = Font.system(.body)
    static let note = Font.system(.callout)

    private static func adaptive(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { look in
            NSColor(Color(hex: look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light))
        })
    }
}

private extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// A gesture and what it does. Lit while the camera sees it.
struct GestureTile: View {
    let name: String
    let action: String
    let count: Int
    let isSeen: Bool

    var body: some View {
        VStack(spacing: Kit.Space.small) {
            Label(name, systemImage: isSeen ? "checkmark.circle.fill" : "circle").font(Kit.heading)
            Text(action).font(Kit.note)
            Text("\(count)×").font(Kit.note).monospacedDigit()
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Kit.Space.medium)
        .foregroundStyle(isSeen ? Kit.ink : .primary)
        .background(isSeen ? Kit.yolk : Kit.surface, in: .rect(cornerRadius: Kit.corner))
        .accessibilityElement(children: .combine)
        .accessibilityValue(isSeen ? "Seen now" : "Not seen")
    }
}

struct ProblemNote: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(Kit.note)
            .foregroundStyle(Kit.problem)
    }
}
