#if os(iOS)
import SwiftUI

/// Sign-in on iPhone and iPad (artifact page "Mobil · přihlášení"): the picture on top and the form on a sheet over it,
/// side by side on a wide screen. `compact` shrinks the picture to the mark, while typing or showing an error.
struct PhoneLoginShell<Content: View, Foot: View>: View {
    var compact = false
    /// The server step has less to show, so its sheet starts lower.
    var lower = false
    @ViewBuilder var content: Content
    @ViewBuilder var foot: Foot
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            if geo.size.width >= 900 && height >= 600 { wide }
            else { narrow(height: height, safeTop: geo.safeAreaInsets.top) }
        }
        .background(Color.loginSheet.ignoresSafeArea())
    }

    private func narrow(height: CGFloat, safeTop: CGFloat) -> some View {
        // no picture where it would push the form away: landscape phone and the largest text
        let plain = height < 500 || typeSize.isAccessibilitySize
        let top: CGFloat = plain ? safeTop : compact ? 124 : min(lower ? 330 : 286, height * (lower ? 0.4 : 0.36))
        return ZStack(alignment: .top) {
            if !plain {
                PhoneLoginArt(compact: compact, safeTop: safeTop)
                    .frame(height: top + 40)
                    .frame(maxWidth: .infinity)
                    .ignoresSafeArea()
            }
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        content
                        // on a low screen the foot scrolls with the form instead of covering it
                        if height < 500 { foot.padding(.top, 8) }
                    }
                    .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 16)
                    .readableColumn()
                }
                .scrollDismissesKeyboard(.interactively)
                .clipShape(corners(plain))
                if height >= 500 {
                    foot
                        .padding(.horizontal, 24).padding(.bottom, 8)
                        .readableColumn()
                }
            }
            .background {
                corners(plain).fill(Color.loginSheet)
                    .shadow(color: LoginPaint.rgb(0x020c28, plain ? 0 : 0.28), radius: 20, y: -6)
                    .ignoresSafeArea(edges: .bottom)
            }
            .padding(.top, max(0, top - safeTop))
        }
        .animation(.easeOut(duration: 0.25), value: compact)
    }

    private func corners(_ plain: Bool) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: plain ? 0 : 32, topTrailingRadius: plain ? 0 : 32)
    }

    private var wide: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                LoginMark().foregroundStyle(.primary).padding(.top, 18)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) { content }
                        .containerRelativeFrame(.vertical, alignment: .center) { h, _ in h }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                foot
            }
            .padding(.horizontal, 60).padding(.vertical, 20)
            .frame(width: 480)
            PadLoginArt()
                .padding([.vertical, .trailing], 8)
                .ignoresSafeArea()
        }
    }
}

extension Color {
    /// The sheet and the fields on it; raised off black in the dark, as on the boards.
    static let loginSheet = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.11, green: 0.11, blue: 0.122, alpha: 1) : .systemGroupedBackground })
    static let loginField = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.173, green: 0.173, blue: 0.184, alpha: 1) : .white })
}

struct LoginMark: View {
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(LinearGradient(colors: [LoginPaint.rgb(0x3b8bff), LoginPaint.rgb(0x0a64e8)], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 8))
                .accessibilityHidden(true)
            Text(verbatim: "remio").font(.system(size: 17, weight: .bold)).tracking(-0.3)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PhoneLoginArt: View {
    let compact: Bool
    let safeTop: CGFloat

    var body: some View {
        // an overlay, so that the picture running over the edge does not widen the screen
        Color.clear
            .overlay(alignment: .topTrailing) {
                if !compact { LoginShot(name: "LoginPhone", width: 190, radius: 26).padding(.trailing, 22).padding(.top, safeTop + 149) }
            }
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    LoginMark().foregroundStyle(.white).padding(.leading, 24).padding(.top, safeTop + 9)
                    if !compact {
                        LoginHeadline().padding(.leading, 24).padding(.top, safeTop + 63)
                        LoginCard(kind: .task).padding(.leading, 20).padding(.top, safeTop + 167)
                    }
                }
                .dynamicTypeSize(.large)
            }
            .background(LoginBackdrop())
            .clipped()
    }
}

private struct PadLoginArt: View {
    var body: some View {
        Color.clear
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    LoginShot(name: "LoginPhoneDark", width: 250, radius: 30).offset(x: 96, y: 270)
                    LoginShot(name: "LoginPhone", width: 270, radius: 32).offset(x: 310, y: 330)
                }
            }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 14) {
                    LoginHeadline(size: 32)
                    LoginSubtitle().frame(maxWidth: 390, alignment: .leading)
                }
                .padding(.horizontal, 44).padding(.top, 52)
            }
            .overlay(alignment: .topTrailing) { LoginCard(kind: .task).padding(.trailing, 30).padding(.top, 250) }
            .overlay(alignment: .bottomLeading) { LoginCard(kind: .event).padding(.leading, 30).padding(.bottom, 40) }
            .dynamicTypeSize(.large)
            .background(LoginBackdrop())
            .clipShape(.rect(cornerRadius: 24))
    }
}

/// The capsule of the boards: a blue gradient for the main action, a white one for the other.
struct LoginButtonStyle: ButtonStyle {
    var prominent = true

    func makeBody(configuration: Configuration) -> some View { Capsuled(configuration: configuration, prominent: prominent) }

    private struct Capsuled: View {
        @Environment(\.isEnabled) private var enabled
        let configuration: ButtonStyleConfiguration
        let prominent: Bool

        var body: some View {
            configuration.label
                .font(.body.weight(prominent ? .semibold : .medium))
                .foregroundStyle(prominent ? Color.white : .primary)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background {
                    if prominent {
                        Capsule().fill(LinearGradient(colors: [LoginPaint.rgb(0x1a7ae0), LoginPaint.rgb(0x0062c4)], startPoint: .top, endPoint: .bottom))
                            .shadow(color: LoginPaint.rgb(0x0062c4, enabled ? 0.45 : 0), radius: 8, y: 6)
                    } else {
                        Capsule().fill(Color.loginField).overlay { Capsule().strokeBorder(Color.separatorLine, lineWidth: 0.5) }
                    }
                }
                .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
                .contentShape(.capsule)
        }
    }
}
#endif
