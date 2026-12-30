import SwiftUI

// Small motion rules shared by the app (docs/APPLE.md, Pohyb):
// - a click that succeeds answers with a short pulse, a state change of an icon crossfades with scale and blur;
// - what is done often, from the keyboard above all, does not animate beyond the icon swap;
// - Reduce Motion turns all of it off.

/// The completion circle of a task or subtask, moving as on the web (TaskRow.svelte): a click fills the circle, the
/// check mark pops in and a ring pulses out of it. The task is completed only after that, as a completed task leaves
/// most lists at once and the confirmation would not be seen; a change from elsewhere (keyboard, sync) is immediate.
struct CheckCircle: View {
    let done: Bool
    var font: Font = .title3
    let toggle: () -> Void
    /// Grows by one per click, animated.
    @State private var pulse = 0.0
    /// Clicked and shown as done, completed after the pulse.
    @State private var completing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: Bool { done || completing }

    var body: some View {
        Button {
            guard !completing else { return }
            if done || reduceMotion { toggle(); return }
            completing = true
            withAnimation(.linear(duration: CheckPulse.length)) { pulse += 1 }
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                toggle()
                // The change comes back through the database: until then the check stays, or it would blink off. A
                // recurring task never gets done, it only moves on, so the wait has an end.
                try? await Task.sleep(for: .milliseconds(400))
                completing = false
            }
        } label: {
            Image(systemName: "circle")
                .font(font)
                .foregroundStyle(platformMac ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint.secondary))
                .opacity(shown ? 0 : 1)
                // always there, only hidden: a view inserted by the click would have nothing to animate from
                .overlay { CheckPulse(target: pulse, pulse: pulse, font: font).opacity(shown ? 1 : 0).animation(nil, value: shown) }
                // the circle is small: the whole square around it takes the click (Fitts)
                .padding(6).contentShape(.rect).padding(-6)
        }
        .buttonStyle(CheckButtonStyle())
        .accessibilityLabel(Text(shown ? "Mark as Not Completed" : "Mark as Completed"))
    }
}

/// Gives way a little under the finger. The system styles dim the label while pressed, which would wash out the pulse.
private struct CheckButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The filled circle with its check mark and, during a pulse, the ring growing out of it. Everything is computed from one
/// animated number, with the durations and curves of the web.
private struct CheckPulse: View, Animatable {
    static let length = 0.5
    private static let easeOut = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.23, y: 1), endControlPoint: UnitPoint(x: 0.32, y: 1))
    private static let overshoot = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.34, y: 1.56), endControlPoint: UnitPoint(x: 0.64, y: 1))

    /// Where the animation goes; `pulse` follows from one less, so the distance left tells the time.
    let target: Double
    var pulse: Double
    let font: Font
    var animatableData: Double { get { pulse } set { pulse = newValue } }

    var body: some View {
        let time = max(0, 1 - (target - pulse)) * Self.length
        let pop = Self.overshoot.value(at: min(1, time / 0.36))
        let ring = Self.easeOut.value(at: time / Self.length)
        ZStack {
            Circle().stroke(.tint, lineWidth: 1.5).scaleEffect(1 + 0.9 * ring).opacity(0.7 * (1 - ring))
            Image(systemName: "circle.fill").font(font).foregroundStyle(.tint).opacity(min(1, time / 0.14))
            Image(systemName: "checkmark").font(font.weight(.heavy)).foregroundStyle(.white)
                .scaleEffect(0.5 * (0.3 + 0.7 * pop)).opacity(min(1, pop))
        }
        // the click's animation moves only the number: on the values below it would add up with what they compute
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A copy button that says Copied for a moment: the two labels crossfade with scale and blur, and the button keeps
/// the width of the longer one so nothing beside it moves.
struct CopyButton: View {
    let title: LocalizedStringKey
    var symbol: String? = "doc.on.doc"
    let action: () -> Void
    @State private var copied = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            action()
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { copied = true }
            Task {
                try? await Task.sleep(for: .seconds(1.6))
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { copied = false }
            }
        } label: {
            ZStack {
                label(title, symbol).swapped(out: copied)
                label("Copied", symbol == nil ? nil : "checkmark").swapped(out: !copied)
            }
        }
        .accessibilityLabel(Text(copied ? "Copied" : title))
    }

    @ViewBuilder private func label(_ text: LocalizedStringKey, _ symbol: String?) -> some View {
        if let symbol { Label(text, systemImage: symbol) } else { Text(text) }
    }
}

extension View {
    /// One side of a crossfade with scale and blur: hidden (`out`) it is smaller, blurred and transparent.
    func swapped(out: Bool) -> some View {
        opacity(out ? 0 : 1).scaleEffect(out ? 0.8 : 1).blur(radius: out ? 3 : 0)
    }
}
