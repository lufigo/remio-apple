#if os(macOS)
import SwiftUI

/// A sheet of the notes boards (MacPoznamkyDialogy, MacPoznamkyVlozit): the title, the content and the buttons under a
/// line.
struct MacSheetFrame<Content: View, Actions: View>: View {
    let title: LocalizedStringKey
    var width: CGFloat = 320
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.headline).padding(.horizontal, 18).padding(.top, 14).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(.horizontal, 14).padding(.vertical, 12)
            Divider()
            HStack(spacing: 8) {
                Spacer()
                actions
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
        }
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
        .background(EK.ground)
    }
}

/// The search field over a picker's rows; Return takes the first of them.
struct MacPickerSearch: View {
    @Binding var query: String
    let submit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Find", text: $query).textFieldStyle(.plain).focused($focused).onSubmit(submit)
        }
        .padding(.horizontal, 9).frame(height: 28)
        .background(EK.cell, in: .rect(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(EK.line, lineWidth: 1) }
        .onAppear { focused = true }
    }
}

/// The rows of a picker: a card that scrolls once it is taller than the board's sheet.
struct MacPickerRows<Content: View>: View {
    var heading: LocalizedStringKey?
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            EKGroup(heading: heading) { content }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, 300))
    }
}

/// One row of a picker.
struct MacPickerRow<Label: View>: View {
    let action: () -> Void
    @ViewBuilder var label: Label
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            EKRow { label }
                .background(hover ? Color.accentColor.opacity(0.14) : .clear)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
#endif
