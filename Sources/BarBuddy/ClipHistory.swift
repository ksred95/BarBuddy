import AppKit
import BarBuddyCore
import SwiftUI

/// Narrows the history to one kind of thing.
enum ClipFilter: String, CaseIterable {
    case all = "All", text = "Text", images = "Images", links = "Links", files = "Files"

    var symbol: String {
        switch self {
        case .all: "square.stack"
        case .text: "text.alignleft"
        case .images: "photo"
        case .links: "link"
        case .files: "doc"
        }
    }

    func includes(_ clip: Clip) -> Bool {
        switch self {
        case .all: true
        case .text: clip.kind == .text && !clip.isLink
        case .links: clip.isLink
        // A picture copied as a file is still a picture, so it's under both.
        case .images: clip.kind == .image || clip.files?.contains { ClipPreview.isPicture(URL(filePath: $0)) } == true
        case .files: clip.kind == .files
        }
    }
}

extension Clip {
    var isLink: Bool { kind == .text && text.map { $0.hasPrefix("http") && !$0.contains(where: \.isWhitespace) } == true }
}

/// Everything copied lately. The bar turns into this when its round button is pressed.
struct ClipHistory: View {
    static let height: CGFloat = 540
    var model: BarModel
    var openSettings: () -> Void

    var body: some View {
        let found = model.foundClips
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { model.hideClips() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 15, weight: .bold)).frame(width: 34, height: 34)
                        .background(.primary.opacity(0.1), in: .circle).contentShape(.circle)
                }
                .buttonStyle(SpringPress()).accessibilityLabel("Back to the bar")
                ZStack(alignment: .leading) {
                    if model.clipSearch.isEmpty {
                        Text("Search Clipboard History").font(.bar(20)).foregroundStyle(Theme.quiet.opacity(0.75)).padding(.leading, 2).allowsHitTesting(false).accessibilityHidden(true)
                            .transition(.identity)
                    }
                    ClipSearch(model: model, font: Preferences.shared.font).fixedSize(horizontal: false, vertical: true)
                }
                .offset(y: -Preferences.shared.font.opticalShift(20))
                Text(found.count == 1 ? "1 item" : "\(found.count) items").font(.bar(12.5)).foregroundStyle(Theme.quiet).fixedSize().contentTransition(.numericText())
            }
            .padding(.leading, 14).padding(.trailing, 22).frame(height: 60)
            filters
            Divider().opacity(0.6)
            if found.isEmpty { nothing } else { list(found) }
            Divider().opacity(0.6)
            HStack(spacing: 18) {
                hint("return", "Copy"); hint("arrow.right.to.line", "Filter"); hint("command", "⌫", "Remove"); hint("shift", "⌘⌫", "Never remember"); hint(nil, "esc", "Back")
                Spacer()
                if let notice = model.clipNotice { Label(notice, systemImage: "eye.slash").foregroundStyle(.green).transition(.opacity) }
                else if let problem = Clipboard.shared.problem { Text(problem).lineLimit(1).foregroundStyle(.orange) }
                else if !Clipboard.shared.canRead, !found.isEmpty { Text("New copies aren't being saved").foregroundStyle(.orange) }
            }
            .font(.bar(12)).foregroundStyle(Theme.quiet).padding(.horizontal, 22).frame(height: 38)
        }
        .frame(height: Self.height)
    }

    private var filters: some View {
        HStack(spacing: 6) {
            ForEach(ClipFilter.allCases, id: \.self) { filter in
                let isOn = model.clipFilter == filter
                Button { model.filterClips(filter) } label: {
                    Label(filter.rawValue, systemImage: filter.symbol).font(.bar(12.5, isOn ? .semibold : .regular)).imageScale(.small)
                        .foregroundStyle(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.quiet))
                        .padding(.horizontal, 12).frame(height: 28)
                        .background(.primary.opacity(isOn ? 0.17 : 0.06), in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(SpringPress()).accessibilityAddTraits(isOn ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.bottom, 11)
        .animation(.easeOut(duration: 0.15), value: model.clipFilter)
    }

    private func hint(_ symbol: String?, _ keys: String, _ name: String) -> some View {
        HStack(spacing: 5) { HStack(spacing: 1) { if let symbol { Image(systemName: symbol) }; if !keys.isEmpty { Text(keys) } }.font(.system(size: 11, weight: .semibold)); Text(name) }
    }
    private func hint(_ symbol: String, _ name: String) -> some View { hint(symbol, "", name) }

    @ViewBuilder private var nothing: some View {
        VStack(spacing: 8) {
            Image(systemName: Clipboard.shared.canRead ? "list.clipboard" : "exclamationmark.triangle").font(.system(size: 34)).foregroundStyle(Theme.quiet.opacity(0.7))
            if !model.clipSearch.isEmpty { Text("Nothing matches “\(model.clipSearch)”").font(.bar(16)).lineLimit(1) }
            else if model.clipFilter != .all, Clipboard.shared.canRead { Text("No \(model.clipFilter.rawValue.lowercased()) in your history").font(.bar(16)) }
            else if Clipboard.shared.canRead {
                Text("Nothing copied yet").font(.bar(16))
                Text("Text, pictures and files you copy will appear here.").font(.bar(12.5)).foregroundStyle(Theme.quiet)
            } else {
                Text("macOS isn't letting BarBuddy see what you copy").font(.bar(16))
                Button { openSettings() } label: { Text("Open Settings").font(.bar(12.5)) }.buttonStyle(.glass)
            }
        }
        .padding(.horizontal, 30).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func list(_ found: [Clip]) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(Array(found.enumerated()), id: \.element.id) { i, clip in
                        ClipRow(model: model, clip: clip).modifier(ArriveInTurn(place: min(i, 8), isIn: model.hasArrived))
                    }
                }
                .padding(10)
                .animation(.spring(duration: 0.28, bounce: 0.15), value: found.map(\.id))
            }
            .scrollIndicators(.automatic)
            .onChange(of: model.selectedClip) { _, id in
                // Only as far as needed, so the list doesn't jump about. Not animated, because
                // an animated scroll to a row that isn't drawn yet can stop short.
                if let id, model.hoveredClip != id { reader.scrollTo(id) }
            }
        }
    }
}

private struct ClipRow: View {
    var model: BarModel
    var clip: Clip
    private var isPicked: Bool { model.selectedClip == clip.id }
    private var isHovered: Bool { model.hoveredClip == clip.id }
    private var isCopied: Bool { model.copiedClip == clip.id }

    var body: some View {
        Button { model.copy(clip) } label: { content }.buttonStyle(.plain)
            .overlay(alignment: .trailing) {
                if !isCopied, isPicked || isHovered {
                    HStack(spacing: 8) {
                        if isNever { Text("Never remember this copy").font(.bar(12)).foregroundStyle(Theme.quiet).fixedSize().transition(.opacity.combined(with: .move(edge: .trailing))) }
                        round("eye.slash", "Never remember this copy") { model.neverRemember(clip) }
                            .onHover { if $0 { model.hoveredNever = clip.id } else if isNever { model.hoveredNever = nil } }
                        round("xmark", "Remove from history") { model.remove(clip) }
                    }
                    .padding(.trailing, 12).animation(.spring(duration: 0.22, bounce: 0.2), value: isNever)
                }
            }
            .onHover { if $0 { model.hoveredClip = clip.id } else if isHovered { model.hoveredClip = nil } }
            .animation(.easeOut(duration: 0.12), value: isPicked)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: isCopied)
            .task { await Clipboard.shared.loadThumbnail(clip) }
            .accessibilityAddTraits(isPicked ? .isSelected : [])
            .accessibilityAction(named: "Remove") { model.remove(clip) }
            .accessibilityAction(named: "Never remember this copy") { model.neverRemember(clip) }
    }

    private var isNever: Bool { model.hoveredNever == clip.id }

    private func round(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).frame(width: 24, height: 24).background(.primary.opacity(0.12), in: .circle).contentShape(.circle)
        }
        .buttonStyle(SpringPress()).accessibilityLabel(name)
    }

    private var content: some View {
        HStack(spacing: 12) {
            picture
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.bar(14)).lineLimit(2).truncationMode(clip.kind == .files ? .middle : .tail)
                HStack(spacing: 0) {
                    if model.missingClip == clip.id { Text("That file isn't there any more").foregroundStyle(.orange) }
                    else {
                        if let app = clip.app { Text(app + "  ·  ") }
                        Text(clip.date, format: .relative(presentation: .named))
                    }
                }
                .font(.bar(11.5)).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            Spacer(minLength: 0)
            if isCopied {
                Label("Copied", systemImage: "checkmark.circle.fill").font(.bar(13, .semibold)).foregroundStyle(.green).transition(.scale(0.5).combined(with: .opacity))
            } else { Color.clear.frame(width: isNever ? 216 : 60, height: 1) }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(.primary.opacity(isPicked ? 0.13 : isHovered ? 0.06 : 0), in: .rect(cornerRadius: 14))
        .contentShape(.rect)
    }

    private var title: String {
        switch clip.kind {
        // Blank lines and indents would hide what the text says.
        case .text: String((clip.text ?? "").prefix(400)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        case .files:
            clip.files.map { $0.count == 1 ? name($0[0]) : "\($0.count) items: " + $0.prefix(4).map(name).joined(separator: ", ") } ?? ""
        case .image: "Image, \(clip.width ?? 0) × \(clip.height ?? 0)"
        }
    }
    private func name(_ path: String) -> String { (path as NSString).lastPathComponent }

    private func framed(_ image: some View) -> some View {
        image.frame(width: 96, height: 60).background(.primary.opacity(0.07), in: .rect(cornerRadius: 8)).clipShape(.rect(cornerRadius: 8))
    }

    @ViewBuilder private var picture: some View {
        switch clip.kind {
        case .image, .files:
            if let image = Clipboard.shared.thumbnails[clip.id] {
                framed(Image(nsImage: image).resizable().aspectRatio(contentMode: .fit))
            } else if clip.kind == .image { framed(Image(systemName: "photo").foregroundStyle(Theme.quiet)) }
            else { Image(nsImage: NSWorkspace.shared.icon(forFile: clip.files?.first ?? "")).resizable().frame(width: 34, height: 34) }
        case .text:
            Image(systemName: clip.isLink ? "link" : "text.alignleft").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.quiet)
                .frame(width: 34, height: 34).background(.primary.opacity(0.08), in: .rect(cornerRadius: 9))
        }
    }
}

/// The search box, which also passes on the arrow keys, Return and Escape.
final class ClipSearchField: NSTextField {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }
}

private struct ClipSearch: NSViewRepresentable {
    var model: BarModel
    var font: BarFont

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeNSView(context: Context) -> ClipSearchField {
        let field = ClipSearchField()
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.usesSingleLineMode = true; field.cell?.isScrollable = true
        field.font = font.nsFont(20); field.delegate = context.coordinator
        field.setAccessibilityLabel("Search clipboard history")
        return field
    }

    func updateNSView(_ field: ClipSearchField, context: Context) {
        if field.stringValue != model.clipSearch { field.stringValue = model.clipSearch }
        if context.coordinator.focusSeen != model.focusRequests, model.showsClips {
            context.coordinator.focusSeen = model.focusRequests
            DispatchQueue.main.async { if field.currentEditor() == nil { field.window?.makeFirstResponder(field) } }
        }
    }

    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        let model: BarModel
        var focusSeen = 0
        init(_ model: BarModel) { self.model = model }

        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { model.clipSearch = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)): model.copySelectedClip()
            case #selector(NSResponder.cancelOperation(_:)): model.hideClips()
            case #selector(NSResponder.moveDown(_:)): model.moveClip(1)
            case #selector(NSResponder.moveUp(_:)): model.moveClip(-1)
            // Command-Delete clears a search first, and removes the picked item when there's none.
            case #selector(NSResponder.deleteToBeginningOfLine(_:)) where textView.string.isEmpty: model.removeSelectedClip()
            case #selector(NSResponder.insertTab(_:)): model.cycleClipFilter(1)
            case #selector(NSResponder.insertBacktab(_:)): model.cycleClipFilter(-1)
            default: return false
            }
            return true
        }
    }
}
