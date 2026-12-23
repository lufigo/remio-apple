import SwiftUI

// The picture of the sign-in screens (artifact pages "Mac · přihlášení" and "Mobil · přihlášení"): blue light, rings,
// screenshots of the app and two cards. Hidden from VoiceOver except for its two lines of text.

enum LoginPaint {
    static func rgb(_ hex: Int, _ opacity: Double = 1) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: opacity)
    }
}

/// Gradient, two lights and the rings around a point near the top right corner.
struct LoginBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    private var dark: Bool { scheme == .dark }

    var body: some View {
        ZStack {
            LinearGradient(stops: [.init(color: LoginPaint.rgb(dark ? 0x070f26 : 0x0b1d45), location: 0),
                                   .init(color: LoginPaint.rgb(dark ? 0x0a2458 : 0x0a3f9e), location: 0.48),
                                   .init(color: LoginPaint.rgb(dark ? 0x0c4a94 : 0x1579e6), location: 1)],
                           startPoint: UnitPoint(x: 0.25, y: 0), endPoint: UnitPoint(x: 0.75, y: 1))
            EllipticalGradient(colors: [dark ? LoginPaint.rgb(0x4696eb, 0.45) : LoginPaint.rgb(0x7ac4ff, 0.75), .clear],
                               center: UnitPoint(x: 0.88, y: 0.06), startRadiusFraction: 0, endRadiusFraction: 0.5)
            EllipticalGradient(colors: [dark ? LoginPaint.rgb(0x6e50e6, 0.35) : LoginPaint.rgb(0x785cff, 0.55), .clear],
                               center: UnitPoint(x: 0.04, y: 1), startRadiusFraction: 0, endRadiusFraction: 0.48)
            Canvas { g, size in
                let c = CGPoint(x: size.width - 90, y: 60)
                for r in [90.0, 140, 190, 240, 279] {
                    g.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.14)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct LoginShot: View {
    @Environment(\.colorScheme) private var scheme
    let name: String
    let width: CGFloat
    var radius: CGFloat = 12

    var body: some View {
        Image(name).resizable().scaledToFit().frame(width: width)
            .fixedSize(horizontal: false, vertical: true) // full height even where it runs off the panel
            .clipShape(.rect(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(scheme == .dark ? 0.22 : 0.35), lineWidth: 0.5) }
            .shadow(color: LoginPaint.rgb(0x020c28, scheme == .dark ? 0.7 : 0.55), radius: 25, y: 22)
            .accessibilityHidden(true)
    }
}

/// A floating card over the screenshots: the urgent reminder or the lunch.
struct LoginCard: View {
    enum Kind { case task, event }
    @Environment(\.colorScheme) private var scheme
    let kind: Kind
    private var dark: Bool { scheme == .dark }

    var body: some View {
        HStack(spacing: 10) {
            if kind == .task {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 30, height: 30).background(LoginPaint.rgb(0x0a6cff), in: .rect(cornerRadius: 8))
            } else {
                RoundedRectangle(cornerRadius: 2).fill(LoginPaint.rgb(dark ? 0x4da3ff : 0x0066cc)).frame(width: 4, height: 30)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(kind == .task ? "Call the dentist" : "Lunch with Jane").font(.system(size: 12.5, weight: .semibold))
                Text(kind == .task ? "Urgent reminder · 9:00" : "12:00 – 13:00 · Personal").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(dark ? 0.16 : 0.7), lineWidth: 0.5) }
        .shadow(color: LoginPaint.rgb(0x020c28, dark ? 0.6 : 0.45), radius: 16, y: 14)
        .fixedSize()
        .accessibilityHidden(true)
    }
}

struct LoginHeadline: View {
    var size: CGFloat = 28

    var body: some View {
        Text("Nothing important\ngets past you.").font(.system(size: size, weight: .heavy)).tracking(-0.7)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

struct LoginSubtitle: View {
    var body: some View {
        Text("Tasks, calendar and notes on your own server. They work offline too.")
            .font(.system(size: 13.5)).lineSpacing(3).foregroundStyle(.white.opacity(0.82))
            .fixedSize(horizontal: false, vertical: true)
    }
}
