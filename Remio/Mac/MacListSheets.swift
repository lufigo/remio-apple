#if os(macOS)
import RemioCore
import SwiftUI

/// New list or edit (MacSeznam): the list's badge and name, its colour and its Tabler icon.
struct MacListEditor: View {
    @Environment(\.dismiss) private var dismiss
    let list: TaskList?
    let save: (String, String, String?) -> Void
    @State private var name = ""
    @State private var color = listColors[0]
    @State private var icon: String?
    @State private var filter = ""
    @FocusState private var focused: Bool

    private var empty: Bool { name.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The often used icons first, then the rest by name; a filter looks through all the names.
    private var names: [String] {
        let words = filter.lowercased().split(separator: " ")
        if words.isEmpty { return TablerIcons.ordered }
        return TablerIcons.ordered.filter { n in words.allSatisfy { n.contains($0) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(list == nil ? "New List" : "Edit List").font(.headline)
                .padding(.horizontal, 18).padding(.top, 14).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                VStack(spacing: 10) {
                    ListBadge(color: color, icon: icon, size: 56)
                    TextField("List name", text: $name)
                        .textFieldStyle(.plain).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center)
                        .padding(.horizontal, 9).frame(height: 28)
                        .background(EK.cell, in: .rect(cornerRadius: 7))
                        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(EK.line, lineWidth: 1) }
                        .focused($focused)
                }
                .frame(maxWidth: .infinity)
                EKGroup(heading: "Colour") {
                    HStack {
                        ForEach(Array(listColors.enumerated()), id: \.element) { i, c in
                            if i > 0 { Spacer(minLength: 0) }
                            Button { color = c } label: {
                                Circle().fill(Color(hex: c)).frame(width: 28, height: 28)
                                    .padding(4)
                                    .overlay { if c == color { Circle().strokeBorder(Color(hex: c), lineWidth: 2) } }
                                    .contentShape(.circle)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(colorName(c)))
                            .accessibilityAddTraits(c == color ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                }
                EKGroup(heading: "Icon") {
                    VStack(spacing: 8) {
                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                                TextField("Search icons", text: $filter).textFieldStyle(.plain)
                            }
                            .padding(.horizontal, 9).frame(height: 28)
                            .background(EK.ground, in: .rect(cornerRadius: 7))
                            Button("No icon") { icon = nil }.disabled(icon == nil)
                        }
                        ScrollView {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 4) {
                                ForEach(names, id: \.self) { iconButton($0) }
                            }
                        }
                        .frame(height: 156)
                    }
                    .padding(8)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            Divider()
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done", action: done).keyboardShortcut(.defaultAction).disabled(empty)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
        }
        .frame(width: 420)
        .background(EK.ground)
        .onAppear {
            if let list { name = list.name; color = list.color ?? listColors[0]; icon = list.icon }
            focused = true
        }
    }

    private func iconButton(_ n: String) -> some View {
        Button { icon = n } label: {
            Group {
                if let image = TablerIcons.image(n) { Image(nsImage: image).resizable().scaledToFit().frame(width: 18, height: 18) }
            }
            .frame(maxWidth: .infinity, minHeight: 36)
            .foregroundStyle(icon == n ? Color.white : .primary)
            .background(icon == n ? Color(hex: color) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(n)
        .accessibilityLabel(Text(verbatim: n))
        .accessibilityAddTraits(icon == n ? .isSelected : [])
    }

    private func done() {
        guard !empty else { return }
        save(name, color, icon)
        dismiss()
    }
}

/// A list's coloured circle with its icon.
struct ListBadge: View {
    let color: String?
    let icon: String?
    var size: CGFloat = 20

    var body: some View {
        Group {
            if let icon, let image = TablerIcons.image(icon) {
                Image(nsImage: image).resizable().scaledToFit().frame(width: size * 0.6, height: size * 0.6)
            } else {
                Image(systemName: "list.bullet").font(.system(size: size * 0.46, weight: .bold))
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(Color(hex: color), in: .circle)
        .accessibilityHidden(true)
    }
}

/// Sharing a list (MacSdileni): the members with their role, the owner adds and removes, a member may leave.
struct MacShareList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let list: TaskList
    @Binding var query: String
    let found: [Person]
    let error: String?
    @Binding var leaving: Bool
    let add: (Person) -> Void
    let remove: (String) -> Void

    private var members: [ListMember] {
        // the owner first, as on the board
        (model.extras.members[list.id] ?? []).sorted { $0.isOwner && !$1.isOwner }
    }
    private var isOwner: Bool { model.extras.owner(of: list.id) == model.userId }
    private var candidates: [Person] { found.filter { p in !members.contains { $0.userId == p.id } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: list.name).font(.headline).padding(.horizontal, 18).padding(.top, 14)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                EKGroup(heading: "Members") {
                    ForEach(members, id: \.userId) { memberRow($0) }
                }
                if isOwner {
                    EKGroup(heading: "Add Person") {
                        TextField("Name", text: $query).textFieldStyle(.plain)
                            .padding(.horizontal, 10).frame(minHeight: 32)
                    }
                    if !candidates.isEmpty {
                        EKGroup {
                            ForEach(candidates) { p in
                                Button { add(p) } label: {
                                    EKRow {
                                        PeerAvatar(name: p.displayName, color: NotePalette.color(for: p.id), size: 22)
                                        Text(verbatim: p.displayName)
                                        Spacer()
                                        Image(systemName: "person.badge.plus").foregroundStyle(Color.accentColor)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    MacFootnote(text: Text("People on this server. They see the list at once, without having to accept."))
                } else if model.userId != nil {
                    EKGroup {
                        Button { leaving = true } label: {
                            EKRow { Text("Leave List").foregroundStyle(.red) }.contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let error { MacFootnote(text: Text(verbatim: error), color: .red) }
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
        }
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .background(EK.ground)
    }

    private func memberRow(_ m: ListMember) -> some View {
        let name = model.name(of: m.userId) ?? "…"
        return EKRow {
            PeerAvatar(name: name, color: NotePalette.color(for: m.userId), size: 22)
            Text(verbatim: name).lineLimit(1)
            if m.userId == model.userId { Text("(you)").foregroundStyle(.secondary) }
            Spacer()
            Text(m.isOwner ? "Owner" : "Member").foregroundStyle(.secondary)
            if isOwner && !m.isOwner {
                Button("Remove", systemImage: "xmark") { remove(m.userId) }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                    .help(Text("Remove"))
            }
        }
    }
}

/// The trash (MacKos): the list column's own heading and rows with Restore.
struct MacTrashList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            VStack(alignment: .leading, spacing: 2) {
                Text("Recently Deleted").font(.system(size: 26, weight: .heavy))
                Text("Deleted lists and tasks stay here for 30 days.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.top, 6).padding(.bottom, 4)
            .listRowSeparator(.hidden)
            .accessibilityAddTraits(.isHeader)
            ForEach(model.extras.trash) { item in
                HStack(spacing: 10) {
                    Image(systemName: item.kind == .list ? "list.bullet" : "circle")
                        .foregroundStyle(.secondary).frame(width: 18).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.title)
                        Text("Deleted for good in \(item.daysLeft) days").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Restore") { model.restore(item) }
                }
                .padding(.vertical, 3)
            }
        }
        .overlay {
            if model.extras.trash.isEmpty {
                ContentUnavailableView("Trash is empty", systemImage: "trash", description: Text("Deleted lists and tasks stay here for 30 days."))
            }
        }
        .navigationTitle("Recently Deleted")
    }
}
#endif
