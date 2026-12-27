import BarBuddyCore
import FoundationModels
import ImageIO
import Observation
import SwiftUI

/// Answers questions and changes text with the AI built into macOS. Text being worked on never leaves this Mac.
/// Questions about facts are looked up on Wikipedia first, unless that's turned off.
@MainActor @Observable
final class Assistant {
    /// Something to work on: highlighted text, copied text or a picture.
    struct Material: Equatable {
        enum Origin: Equatable { case highlighted(String?), copied, picture, window(String?, isCut: Bool) }
        var origin: Origin
        var text: String?
        var picture: CGImage?
        /// Whether the answer can go back where the text came from.
        var canReplace = false
        /// Everything there is, when `text` has a title added or is cut short for the AI.
        var body: String?
        /// Whether there was too much in the window to read it all.
        var isPart = false
        var source: TextSource? { switch origin { case .highlighted: .highlighted; case .copied: .copied; case .window: .window; case .picture: nil } }

        /// For example "Using 84 words highlighted in Mail".
        var note: String {
            let isCut = if case .window(_, true) = origin { true } else { false }, words = Ask.words(isCut ? text ?? "" : body ?? text ?? "")
            return switch origin {
            case .highlighted(let app): "Using \(words) highlighted" + (app.map { " in \($0)" } ?? "")
            case .copied: "Using \(words) you copied"
            case .window(let app, let isCut): "Using \(isCut ? "the first " : "")\(words) in \(app ?? "the window")"
            case .picture: "Using your picture"
            }
        }
        var symbol: String { switch origin { case .highlighted: "text.cursor"; case .copied: "list.clipboard"; case .window: "macwindow"; case .picture: "photo" } }
    }

    /// Where the words a request is about can come from.
    enum TextSource: CaseIterable, Hashable {
        case highlighted, window, copied
        var name: String { switch self { case .highlighted: "Highlighted"; case .window: "On screen"; case .copied: "Clipboard" } }
        var symbol: String { switch self { case .highlighted: "text.cursor"; case .window: "macwindow"; case .copied: "list.clipboard" } }
    }

    enum Status: Equatable {
        case ready, turnedOff, gettingReady, notThisMac
        /// Nil when there's nothing to put right.
        var problem: String? {
            switch self {
            case .ready: nil
            case .turnedOff: "Apple Intelligence is turned off, and AI needs it. You can turn it on in System Settings."
            case .gettingReady: "macOS is still downloading its AI. Leave your Mac plugged in and on Wi-Fi, then try again later."
            case .notThisMac: "This Mac can't run Apple Intelligence, so AI isn't available."
            }
        }
    }

    /// What has been asked, while its answer is showing.
    private(set) var question: String?
    private(set) var answer = ""
    private(set) var isWorking = false
    private(set) var problem: String?
    private(set) var material: Material?
    /// The Wikipedia page an answer came from.
    private(set) var source: FactFinder.Page?
    /// A looked-up answer by itself, such as "28 July 1914", which is shown large. `answer` is then the context.
    private(set) var headline: String?
    private(set) var isLookingUp = false
    /// Whether the answer is a figure the Mac counted, rather than anything from the AI.
    var isCounted: Bool { counted != nil }
    private var counted: String?
    /// Whether this is the first answer, so it can be asked again of other text.
    private(set) var isFirst = true
    /// What Copy copies.
    var toCopy: String { headline ?? answer }
    /// Turns on for a moment after the answer is copied.
    var hasCopied = false
    var isDone: Bool { question != nil && !isWorking && problem == nil && (!answer.isEmpty || headline != nil) }

    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var session: LanguageModelSession?
    @ObservationIgnored private var isWarm = false
    /// Whether the AI remembers its last answer, so it can be followed up.
    @ObservationIgnored private var remembers = false

    // The checks swap these, so they don't depend on what the AI happens to say.
    @ObservationIgnored static var status: () -> Status = {
        switch SystemLanguageModel.default.availability {
        case .available: .ready
        case .unavailable(.appleIntelligenceNotEnabled): .turnedOff
        case .unavailable(.modelNotReady): .gettingReady
        case .unavailable: .notThisMac
        }
    }
    @ObservationIgnored var reply: ((_ prompt: String, _ picture: CGImage?) -> AsyncThrowingStream<String, Error>)?

    /// Changing someone's own words is allowed more freely than writing new ones.
    private static let editor = SystemLanguageModel(guardrails: .permissiveContentTransformations)
    static var seesPictures: Bool { SystemLanguageModel.default.capabilities.contains(.vision) }

    /// Loads the AI while the request is still being typed, so the answer starts sooner.
    func warm() {
        guard reply == nil, session == nil, !isWarm, Self.status() == .ready else { return }
        isWarm = true
        LanguageModelSession(model: Self.editor).prewarm()
    }

    func use(_ new: Material?) { if material != new { material = new } }

    func factAsk(_ typed: String) -> FactAsk? {
        guard Preferences.shared.looksUpFacts, material == nil, TextCount.read(typed) == nil, reply == nil || FactFinder.shared.isPretend else { return nil }
        return FactAsk.read(typed, about: isDone ? source?.title : nil)
    }

    /// Looks a fact up. Exact figures are worded here; for the rest the AI reads the page, as it's poor at sums but good at reading. Nil if it isn't there.
    private func lookUp(_ ask: FactAsk, _ question: String) async throws -> FactAnswer? {
        let finder = FactFinder.shared
        guard var found = try await finder.look(ask) else { return nil }
        try Task.checkCancellation()
        source = found.page
        if let answer = found.answer { return answer }
        var refused = false
        for attempt in 0..<3 {
            // The openings of the pages; then what the whole question finds, if only part was searched for; then the rest of the page.
            if attempt == 1 { guard ask.want != nil, let wider = try? await finder.look(FactAsk(search: question)) else { continue }; found = wider; source = wider.page }
            let facts = attempt == 2 ? (try? await finder.more(found.page, for: question)) ?? "" : found.facts
            try Task.checkCancellation()
            guard !facts.isEmpty else { continue }
            let prompt = Ask.factPrompt(question, facts: facts)
            var said = ""
            if let reply { for try await part in reply(prompt, nil) { said = part } } else {
                do { said = try await LanguageModelSession(model: Self.editor, instructions: Ask.factRules(today: Date())).respond(to: prompt, options: GenerationOptions(temperature: 0, maximumResponseTokens: 220)).content }
                catch is LanguageModelError { refused = true; break }
            }
            try Task.checkCancellation()
            let answer = Ask.factParts(said)
            if !Ask.foundNothing(answer.short) { return answer }
        }
        // Better the start of the page than nothing.
        if refused, let opening = found.page.text.split(separator: "\n").first { return FactAnswer(found.page.title, String(opening.prefix(300)) + (opening.count > 300 ? "…" : "")) }
        return nil
    }

    /// Asks something new, or follows up on the last answer.
    func ask(_ typed: String) {
        isFirst = !isDone
        // What was counted is still what's being talked about, not the figure.
        let before = counted
        counted = nil
        if let count = TextCount.read(typed), let text = before ?? (isDone ? [headline, answer].compactMap { $0 }.joined(separator: ". ") : material?.body ?? material?.text) {
            let isPart = !isDone && material?.isPart == true, found = count.answer(for: text)
            work?.cancel(); session = nil; remembers = false; isWorking = false; isLookingUp = false; problem = nil; note = nil; hasCopied = false; source = nil
            question = typed; headline = found.short; answer = found.context + (isPart ? " There was too much to read it all, so the full figure is higher." : ""); counted = text
            return
        }
        // "No, I meant..." starts again from the text itself, not from the answer that got it wrong.
        var request = typed, original: String?
        if isDone, let text = material?.text, let meant = Ask.correction(typed) { original = text; request = meant.isEmpty ? question ?? typed : meant }
        let fact = original == nil ? factAsk(typed) : nil
        let isFollowUp = isDone && remembers && original == nil && fact == nil
        // A looked-up answer isn't text to edit unless that's what is asked for.
        let earlier = isDone && source != nil && fact == nil && !Ask.mayUseText(typed) ? [headline, answer].compactMap { $0 }.joined(separator: ". ") : nil
        // An answer that was stopped, or worked out by a rule, isn't remembered, so it's handed over again.
        let last = isDone && original == nil && fact == nil && earlier == nil ? before.map { material?.text ?? $0 } ?? [headline, answer].compactMap { $0 }.joined(separator: ". ") : nil, text = original ?? last ?? material?.text
        let given = isFollowUp ? nil : text, isEditing = material?.text != nil || given != nil
        work?.cancel()
        if !isFollowUp { session = nil; remembers = false }
        question = typed; answer = ""; problem = nil; note = nil; hasCopied = false; isWorking = true
        source = nil; headline = nil; isLookingUp = fact != nil
        let picture = isFollowUp || last != nil ? nil : material?.picture
        work = Task {
            do {
                if let fact {
                    var said: FactAnswer?, why = "Wikipedia doesn't seem to say, so this is from the AI's memory"
                    do { said = try await lookUp(fact, request) } catch let error as URLError { why = "Wikipedia \(error.code == .badServerResponse ? "is busy" : "can't be reached"), so this is from the AI's memory" } catch is DecodingError {}
                    try Task.checkCancellation()
                    isLookingUp = false
                    if let said { headline = said.short; answer = said.context; session = nil; remembers = false; isWorking = false; return }
                    source = nil; note = why
                }
                if let text, picture == nil, let exact = await rule(request, for: text) {
                    try Task.checkCancellation()
                    answer = exact; session = nil; remembers = false; isWorking = false
                    return
                }
                try Task.checkCancellation()
                if let text, picture == nil, reply == nil, let short = try await shorten(request, text) {
                    try Task.checkCancellation()
                    answer = short; session = nil; remembers = false; isWorking = false
                    return
                }
                let prompt = isFollowUp ? Ask.followUp(request) : (earlier.map { "Your last answer was: \($0)\n\n" } ?? "") + Ask.prompt(request, text: given)
                for try await part in try await stream(prompt, picture, isEditing: isEditing) {
                    try Task.checkCancellation()
                    answer = Ask.tidy(part)
                }
                try Task.checkCancellation()
                // Handed back as it was: once more, more firmly, then own up.
                if let given, isEditing, Ask.isSame(answer, given), !Ask.mayChangeNothing(request) {
                    if reply == nil {
                        for try await part in try await stream("That is the same text again, without the change. Do it now, all the way through, and give only the result. What to do: \(request)", nil, isEditing: true) {
                            try Task.checkCancellation()
                            answer = Ask.tidy(part)
                        }
                        try Task.checkCancellation()
                    }
                    if Ask.isSame(answer, given) { note = "The AI couldn't find a way to do that. Try other words." }
                }
                if answer.isEmpty { problem = "The AI didn't have an answer. Try asking another way." } else { remembers = true }
            } catch {
                guard !Task.isCancelled else { return }
                isLookingUp = false; problem = Self.explain(error)
            }
            isWorking = false
        }
    }

    // MARK: Exact changes

    /// Carries out things like "a full stop after every word" exactly. The AI only works out what's meant, because it loses its way doing it.
    /// Nil if the request needs the writing to be understood.
    private func rule(_ request: String, for text: String) async -> String? {
        var changed = text
        for job in Recipe.jobs(request) {
            let before = changed
            if let done = await Task.detached(operation: { Recipe.plain(job, in: before)?.apply(to: before) }).value { changed = done; continue }
            guard reply == nil, Recipe.isWorthAsking(job), let recipe = await Self.plan(job, for: before), !Task.isCancelled,
                  let done = await Task.detached(operation: { recipe.apply(to: before) }).value else { return nil }
            changed = done
        }
        return changed == text ? nil : changed
    }

    /// A shorter version, with its words counted before it's shown. Nil if that isn't what was asked, or it can't be done.
    private func shorten(_ request: String, _ text: String) async throws -> String? {
        var best: String?
        for attempt in 0..<3 {
            guard let (rules, prompt) = Ask.shortening(request, of: text, attempt: attempt) else { return nil }
            guard try await Self.fits(prompt, Self.editor) else { throw TooLong() }
            let said = Ask.tidy(try await LanguageModelSession(model: Self.editor, instructions: rules).respond(to: prompt, options: GenerationOptions(temperature: 0.3)).content)
            try Task.checkCancellation()
            if !said.isEmpty, said.count < (best ?? text).count { best = said }
            if !said.isEmpty, Ask.isShortEnough(said, for: request, from: text) { return said }
        }
        return best
    }
    /// Whether there's room for the answer as well, which is often as long as the text.
    private static func fits(_ prompt: String, _ model: SystemLanguageModel) async throws -> Bool {
        Double(try await model.tokenCount(for: Prompt(prompt))) <= Double(model.contextSize) * 0.45
    }

    private static let form: GenerationSchema? = {
        func pick(_ name: String, _ choices: [String]) -> DynamicGenerationSchema { .init(name: name, anyOf: choices) }
        let text = DynamicGenerationSchema(type: String.self)
        // In this order, so it decides what the rule is before judging whether one will do.
        let fields = DynamicGenerationSchema(name: "Plan", properties: [
            .init(name: "piece", schema: pick("Piece", Recipe.Piece.allCases.map(\.rawValue))), .init(name: "phrase", schema: text),
            .init(name: "which", schema: pick("Which", Recipe.Which.allCases.map(\.rawValue))), .init(name: "action", schema: pick("Action", Recipe.Action.offered.map(\.rawValue))),
            .init(name: "value", schema: text), .init(name: "amount", schema: .init(type: Double.self)), .init(name: "kind", schema: pick("Kind", ["rule", "judgement"]))])
        return try? GenerationSchema(root: fields, dependencies: [])
    }()

    private static func plan(_ job: String, for text: String) async -> Recipe? {
        guard let form else { return nil }
        let question = await Task.detached { Recipe.question(job, about: text) }.value
        let options = GenerationOptions(temperature: 0, maximumResponseTokens: 120)
        guard let filled = try? await LanguageModelSession(model: editor, instructions: Recipe.lesson).respond(to: question, schema: form, options: options).content else { return nil }
        func field(_ name: String) -> String { (try? filled.value(String.self, forProperty: name)) ?? "" }
        guard let piece = Recipe.Piece(rawValue: field("piece")), let which = Recipe.Which(rawValue: field("which")), let action = Recipe.Action(rawValue: field("action")) else { return nil }
        let amount = (try? filled.value(Double.self, forProperty: "amount")) ?? 0
        guard let recipe = Recipe(piece: piece, which: which, action: action, phrase: field("phrase"), value: field("value"), amount: amount).settled(for: job) else { return nil }
        return field("kind") == "rule" || recipe.isPlain ? recipe : nil
    }

    private struct TooLong: Error {}

    private func stream(_ prompt: String, _ picture: CGImage?, isEditing: Bool) async throws -> AsyncThrowingStream<String, Error> {
        if let reply { return reply(prompt, picture) }
        let isNew = session == nil
        let model = isEditing ? Self.editor : SystemLanguageModel.default
        let session = session ?? LanguageModelSession(model: model, instructions: Ask.rules(editing: isEditing, today: Date()))
        self.session = session
        if isNew, isEditing, try await !Self.fits(prompt, model) { throw TooLong() }
        let options = GenerationOptions(temperature: 0.3)
        let parts = if let picture { session.streamResponse(options: options) { prompt; Attachment(picture) } } else { session.streamResponse(to: prompt, options: options) }
        return AsyncThrowingStream { continuation in
            let reading = Task {
                do {
                    for try await part in parts { continuation.yield(part.content) }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in reading.cancel() }
        }
    }

    static func explain(_ error: Error) -> String {
        if error is TooLong { return "That's too long for the AI on this Mac. Try a shorter piece." }
        switch error as? LanguageModelError {
        case .contextSizeExceeded: return "This has got too long for the AI on this Mac. Press Escape and start again with less."
        case .guardrailViolation, .refusal: return "The AI wouldn't answer that. Trying different words can help."
        case .unsupportedLanguageOrLocale: return "The AI on this Mac doesn't know that language."
        case .unsupportedCapability, .unsupportedTranscriptContent: return "The AI on this Mac can't use pictures."
        case .rateLimited, .timeout: return "The AI is busy. Try again in a moment."
        default: return status().problem ?? "Something went wrong with the AI. Try again."
        }
    }

    /// Shows a problem without asking anything.
    func fail(_ request: String, _ why: String) { reset(); question = request; problem = why }
    /// The highlighted text has gone or changed, so the answer can only be copied.
    func cannotReplace() { material?.canReplace = false; hasCopied = true; note = "The highlighted text has changed, so this was copied instead." }
    private(set) var note: String?

    /// Asks the same thing of different text.
    func askAgain(about new: Material) {
        guard let question else { return }
        reset(); material = new; ask(question)
    }

    /// Stops part way, keeping whatever has been written so far.
    func stop() {
        guard isWorking else { return }
        work?.cancel(); work = nil; session = nil; remembers = false; isWorking = false; isLookingUp = false
        if answer.isEmpty { question = nil }
    }

    func reset() {
        work?.cancel(); work = nil; session = nil; remembers = false; isWarm = false
        question = nil; answer = ""; isWorking = false; isLookingUp = false; source = nil; headline = nil; problem = nil; material = nil; note = nil; hasCopied = false; counted = nil; isFirst = true
    }

    /// A picture from the clipboard, small enough for the AI. Nil if words were copied instead.
    static func picture(on board: NSPasteboard) -> CGImage? {
        guard let types = board.types else { return nil }
        var data: Data?
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            guard urls.count == 1, ClipPreview.isPicture(urls[0]) else { return nil }
            data = try? Data(contentsOf: urls[0], options: .mappedIfSafe)
        } else if let kind = ClipPreview.pictures(in: types).first, Clip.isJustPicture(text: board.string(forType: .string), html: board.string(forType: .html)) {
            data = board.data(forType: kind)
        }
        guard let data, data.count <= ClipLibrary.largestImage * 4 else { return nil }
        func small(_ data: Data) -> CGImage? {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1536] as CFDictionary)
        }
        return small(data) ?? ClipPreview.png(data, isPNG: false).flatMap { small($0.data) }
    }
}

/// Keeps something at its own height, up to a limit. An ordinary frame would always fill the limit.
private struct AtMost: Layout {
    var height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: proposal.width ?? size.width, height: min(size.height, height))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// A request that's ready to send, or its answer.
struct AskCard: View {
    var model: BarModel
    var openSettings: () -> Void

    var body: some View {
        let ai = model.assistant
        if ai.question != nil { answer(ai) } else { ready(ai) }
    }

    private func ready(_ ai: Assistant) -> some View {
        let problem = Assistant.status().problem
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let problem { Text(problem).font(.bar(14)).fixedSize(horizontal: false, vertical: true) }
                else {
                    Text(ai.material?.picture != nil && !model.isAsking ? "Ask about your picture" : "Ask AI").font(.bar(19, .semibold))
                    if model.canSwitchSource { SourcePicker(model: model).padding(.vertical, 3) }
                    if let notice = model.sourceNotice { Text(notice).font(.bar(12.5)).foregroundStyle(.orange).lineLimit(1) }
                    else if model.isReadingText { Text("Reading…").font(.bar(12.5)).foregroundStyle(Theme.quiet) }
                    else if let material = ai.material {
                        HStack(spacing: 6) {
                            note(material)
                            if material.text != nil {
                                Button { model.ignoreText() } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Theme.quiet).contentShape(.circle) }
                                    .buttonStyle(.plain).accessibilityLabel("Don't use this text")
                            }
                        }
                    } else if model.cannotSeeText { Label("macOS isn't letting BarBuddy read highlighted text", systemImage: "exclamationmark.triangle.fill").font(.bar(12.5)).foregroundStyle(.orange).lineLimit(1) }
                    else { Text(model.isAsking ? model.willLookUp ? "Press Return to look it up on Wikipedia" : "Press Return to ask. It stays on this Mac" : "Type a question about it").font(.bar(12.5)).foregroundStyle(Theme.quiet) }
                }
            }
            Spacer(minLength: 8)
            if let picture = ai.material?.picture { Image(decorative: picture, scale: 2).resizable().aspectRatio(contentMode: .fill).frame(width: 52, height: 52).clipShape(.rect(cornerRadius: 10)) }
            if problem != nil { Button(action: openSettings) { Text("Open Settings").font(.bar(12.5)) }.buttonStyle(.glass).fixedSize() }
            else if model.isAsking { Button { model.submit() } label: { Label("Ask", systemImage: "return").font(.bar(13, .semibold)) }.buttonStyle(.glassProminent).tint(Theme.ask).fixedSize() }
        }
    }

    private func note(_ material: Assistant.Material) -> some View {
        Label(material.note, systemImage: material.symbol).font(.bar(12.5)).foregroundStyle(Theme.ask).lineLimit(1)
    }

    private func answer(_ ai: Assistant) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Label(ai.question ?? "", systemImage: "text.quote").font(.bar(12.5)).foregroundStyle(Theme.quiet).lineLimit(1)
                Spacer(minLength: 0)
                if model.canSwitchSource { SourcePicker(model: model, isSmall: true).layoutPriority(1) }
                else if let material = ai.material { note(material).layoutPriority(1) }
            }
            if let notice = model.sourceNotice { Text(notice).font(.bar(12.5)).foregroundStyle(.orange) }
            else if model.canSwitchSource, ai.isCounted, let material = ai.material { note(material) }
            if let problem = ai.problem { Text(problem).font(.bar(15)).fixedSize(horizontal: false, vertical: true) }
            else if let short = ai.headline {
                VStack(alignment: .leading, spacing: 4) {
                    Text(short).font(.bar(short.count > 40 ? 20 : 30, .semibold)).lineLimit(3).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true).accessibilityLabel("Answer: \(short)")
                    if !ai.answer.isEmpty { Text(ai.answer).font(.bar(14.5)).foregroundStyle(Theme.quiet).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            else if ai.answer.isEmpty { TypingDots(color: Theme.ask) }
            else {
                // As tall as the words, until there are too many to fit.
                AtMost(height: 340) { ViewThatFits(in: .vertical) { words(ai.answer); ScrollView { words(ai.answer) } } }
            }
            HStack(spacing: 8) {
                if let page = ai.source, let link = page.link, !model.isAsking, !ai.isWorking {
                    // Wikipedia asks for a link back.
                    Text("From Wikipedia: \(Text(page.title).underline())").font(.bar(11.5)).foregroundStyle(Theme.quiet).lineLimit(1)
                        .contentShape(.rect).onTapGesture { model.openLink(link) }.pointerStyle(.link).help("Open the page").accessibilityAddTraits(.isLink)
                } else { Text(hint(ai)).font(.bar(11.5)).foregroundStyle(Theme.quiet).lineLimit(1) }
                Spacer(minLength: 8)
                if ai.isWorking { Button { model.stopAsking() } label: { Label("Stop", systemImage: "stop.fill").font(.bar(13, .semibold)) }.buttonStyle(.glass).fixedSize() }
                else if ai.isDone { buttons(ai) }
            }
        }
    }

    private func words(_ text: String) -> some View {
        Text(text).font(.bar(16)).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true).accessibilityLabel("Answer: \(text)")
    }

    private func hint(_ ai: Assistant) -> String {
        if model.isAsking { return model.willLookUp ? "Press Return to look it up on Wikipedia" : "Press Return to ask" }
        if let note = ai.note { return note }
        if ai.isCounted { return "Counted by your Mac, not by AI" }
        if ai.problem != nil { return "Press Escape to clear this" }
        if ai.isWorking { return ai.isLookingUp ? "Looking it up on Wikipedia" : "This stays on your Mac" }
        return "AI can make mistakes. Type to follow up"
    }

    @ViewBuilder private func buttons(_ ai: Assistant) -> some View {
        let copy = Label(ai.hasCopied ? "Copied" : "Copy", systemImage: ai.hasCopied ? "checkmark" : model.canReplace || ai.source != nil ? "doc.on.doc" : "return").font(.bar(13, .semibold)).contentTransition(.symbolEffect(.replace))
        if model.canReplace {
            Button { model.copyAnswer() } label: { copy }.buttonStyle(.glass).fixedSize()
            Button { model.replaceHighlighted() } label: { Label("Replace", systemImage: "return").font(.bar(13, .semibold)) }.buttonStyle(.glassProminent).tint(Theme.ask).fixedSize()
        } else if ai.source?.link != nil {
            Button { model.copyAnswer() } label: { copy }.buttonStyle(.glass).fixedSize()
            Button { model.openSource() } label: { Label("Wikipedia", systemImage: "return").font(.bar(13, .semibold)) }.buttonStyle(.glassProminent).tint(Theme.ask).fixedSize()
        } else { Button { model.copyAnswer() } label: { copy }.buttonStyle(.glassProminent).tint(Theme.ask).fixedSize() }
    }
}

/// Where the text comes from: a row of choices with a highlight that slides between them.
struct SourcePicker: View {
    var model: BarModel
    /// Beside an answer, only the chosen one is named.
    var isSmall = false
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(model.textSources, id: \.self) { source in
                let isPicked = model.textSource == source
                Button { model.pickSource(source) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: source.symbol).font(.system(size: 11, weight: .semibold))
                        if !isSmall || isPicked { Text(source.name).font(.bar(12, isPicked ? .semibold : .regular)).lineLimit(1).fixedSize() }
                    }
                    .foregroundStyle(isPicked ? AnyShapeStyle(Theme.ask) : AnyShapeStyle(Theme.quiet))
                    .padding(.horizontal, 10).frame(height: 24)
                    .background { if isPicked { Capsule().fill(Theme.ask.opacity(0.2)).overlay { Capsule().strokeBorder(Theme.ask.opacity(0.35), lineWidth: 0.8) }.matchedGeometryEffect(id: "picked", in: space) } }
                    .contentShape(.capsule)
                }
                .buttonStyle(SpringPress()).help(help(source)).accessibilityLabel("Use text: \(source.name)").accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .padding(2.5).background(.primary.opacity(0.06), in: .capsule)
        .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.2), value: model.textSource)
    }

    private func help(_ source: Assistant.TextSource) -> String {
        switch source { case .highlighted: "Use the text you highlighted"; case .window: "Use the window behind the bar"; case .copied: "Use what you copied last" }
    }
}
