import BarBuddyCore
import SwiftUI

/// The time somewhere, days until a date, or one unit in another: things the Mac works out by itself.
struct QuickCard: View {
    var model: BarModel
    var quick: QuickAnswer

    var body: some View {
        // Clocks keep going while the bar is open.
        TimelineView(.everyMinute) { _ in
            let lines = quick.lines()
            HStack(alignment: lines.count > 1 ? .bottom : .center, spacing: 12) {
                if let line = lines.first, lines.count == 1 { single(line) } else { several(lines) }
                Spacer(minLength: 8)
                Button { model.copyAnswer() } label: {
                    Label(model.hasCopied ? "Copied" : "Copy", systemImage: model.hasCopied ? "checkmark" : "return").font(.bar(13, .semibold)).contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.glassProminent).tint(Theme.ask).fixedSize()
            }
        }
    }

    private func single(_ line: QuickAnswer.Line) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(line.title).font(.bar(13)).foregroundStyle(Theme.quiet).lineLimit(1)
            Text(line.value).font(.bar(30, .semibold)).lineLimit(1).minimumScaleFactor(0.45).contentTransition(.numericText())
            if !line.detail.isEmpty { Text(line.detail).font(.bar(12.5)).foregroundStyle(Theme.quiet).lineLimit(1) }
        }
        .accessibilityElement(children: .combine)
    }

    private func several(_ lines: [QuickAnswer.Line]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
            ForEach(lines, id: \.title) { line in
                GridRow {
                    Text(line.value).font(.bar(19, .semibold)).monospacedDigit().gridColumnAlignment(.trailing)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(line.title).font(.bar(14, .semibold))
                        Text(line.detail).font(.bar(12)).foregroundStyle(Theme.quiet).lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
