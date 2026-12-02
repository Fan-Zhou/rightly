import AppKit
import RightlyCore
import SwiftUI

struct MenuIconPicker: View {
    @Binding var icon: IconSpec
    let app: AppReference?
    @State private var showingSymbols = false
    @State private var search = ""

    private static let symbols = [
        "doc", "doc.badge.plus", "doc.on.doc", "folder", "folder.badge.plus", "archivebox", "paperclip", "link",
        "textformat", "text.document", "text.alignleft", "terminal", "curlybraces", "chevron.left.forwardslash.chevron.right",
        "app", "hammer", "wrench", "gearshape", "square.and.pencil", "pencil", "scissors", "clipboard", "list.bullet",
        "magnifyingglass", "tag", "star", "heart", "flag", "bolt", "sparkles", "circle.grid.2x2", "square.grid.2x2",
        "photo", "camera", "film", "music.note", "waveform", "globe", "network", "externaldrive", "internaldrive",
        "icloud", "arrow.up.doc", "arrow.down.doc", "arrow.trianglehead.clockwise.rotate.90", "clock", "calendar",
        "envelope", "tray", "printer", "lock", "key", "checkmark.circle", "info.circle", "exclamationmark.triangle",
        "arrow.right", "square.and.arrow.up", "square.and.arrow.down", "trash", "eye", "bookmark", "terminal.fill",
    ]

    var body: some View {
        HStack {
            Text("Icon").fontWeight(.medium)
            Spacer()
            Button {
                search = ""
                showingSymbols = true
            } label: {
                switch icon {
                case .none: Text("No Icon")
                case .appIcon: Label("Target App", systemImage: "app")
                case .sfSymbol(let name): Label(name, systemImage: name).lineLimit(1)
                }
            }
            .accessibilityLabel("Choose Menu Icon")
            .accessibilityValue(iconName)
            .popover(isPresented: $showingSymbols, arrowEdge: .bottom) { choices }
        }
    }

    private var iconName: Text {
        switch icon {
        case .none: Text("No Icon")
        case .appIcon: Text("Target App")
        case .sfSymbol(let name): Text(verbatim: name)
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button("No Icon", systemImage: "nosign") { select(.none) }
                if let app {
                    Button("Target App", systemImage: "app") { select(.appIcon(app)) }
                }
            }
            Divider()
            TextField("Find an SF Symbol", text: $search, prompt: Text("Search or enter a symbol name"))
                .textFieldStyle(.roundedBorder)
            if matchingSymbols.isEmpty {
                Text("No matching symbols.").font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 29), spacing: 4)], spacing: 4) {
                        ForEach(matchingSymbols, id: \.self) { symbol in
                            Button { select(.sfSymbol(symbol)) } label: {
                                Image(systemName: symbol).frame(width: 23, height: 23)
                            }
                            .accessibilityLabel(symbol)
                            .help(symbol)
                        }
                    }
                }
                .frame(maxHeight: 150)
            }
        }
        .padding(12)
        .frame(width: 265)
    }

    private var matchingSymbols: [String] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let terms = query.split(whereSeparator: \.isWhitespace)
        let matches = Self.symbols.filter { name in
            terms.allSatisfy { name.contains($0) } && NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        }
        if !query.isEmpty, !matches.contains(query), NSImage(systemSymbolName: query, accessibilityDescription: nil) != nil {
            return [query] + matches
        }
        return matches
    }

    private func select(_ choice: IconSpec) {
        icon = choice
        showingSymbols = false
    }
}
