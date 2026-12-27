import BarBuddyCore
import SwiftUI

/// The box under the bar for the news: a few headlines, each opening its article.
struct NewsCard: View {
    var model: BarModel
    var phrase: NewsPhrase

    var body: some View {
        let store = NewsStore.shared, stories = model.stories
        HStack {
            Text(phrase.topic.isEmpty ? phrase.section.name : "Latest on “\(phrase.topic)”").font(.bar(17, .semibold)).lineLimit(1)
            Spacer(minLength: 8)
            if store.hasFailed, !stories.isEmpty { Text("Couldn't update").font(.bar(11.5)).foregroundStyle(.orange) }
        }
        if !stories.isEmpty {
            VStack(spacing: 2) { ForEach(Array(stories.enumerated()), id: \.element.id) { i, story in row(i, story) } }.padding(.horizontal, -10).padding(.bottom, -4)
        } else if store.isReady(phrase) {
            HStack(spacing: 12) {
                Text("It isn't in the latest headlines from the Guardian or NPR.").font(.bar(13)).foregroundStyle(Theme.quiet)
                Spacer(minLength: 8)
                Button { model.openStory() } label: { Label("Search the web", systemImage: "return").font(.bar(13, .semibold)) }.buttonStyle(.glassProminent).tint(Theme.news).fixedSize()
            }
        } else if store.hasFailed, !store.isFetching { Text("I can't reach the news. Check your internet connection, then try again.").font(.bar(13)).foregroundStyle(Theme.quiet) }
        else { TypingDots(color: Theme.news) }
    }

    private func row(_ i: Int, _ story: Story) -> some View {
        let isPicked = model.selectedStory == i
        return Button { model.openStory(story) } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(story.title).font(.bar(14, .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    // Only the picked one says more, to keep the box short.
                    if isPicked, !story.about.isEmpty { Text(story.about).font(.bar(12)).foregroundStyle(Theme.quiet).lineLimit(2).multilineTextAlignment(.leading) }
                    Text("\(story.source)  ·  \(story.date.formatted(.relative(presentation: .named)))").font(.bar(11)).foregroundStyle(Theme.quiet).lineLimit(1)
                }
                Spacer(minLength: 0)
                if isPicked { Label("Open", systemImage: "return").font(.bar(12.5)).foregroundStyle(Theme.quiet).fixedSize() }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.news.opacity(isPicked ? 0.18 : 0), in: .rect(cornerRadius: 12)).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { if $0 { model.hoverStory(i) } }.accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}
