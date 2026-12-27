import BarBuddyCore
import SwiftUI

struct BarView: View {
    @Bindable var model: BarModel
    var openSettings: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var font: BarFont { Preferences.shared.font }
    private var accent: Color { model.showsAssistant || model.quick != nil ? Theme.ask : model.weather != nil ? Theme.brightWeather : model.sport != nil ? Theme.brightSport : model.news != nil ? Theme.news : model.money != nil ? Theme.money : model.sum != nil ? Theme.sum : model.timer != nil ? Theme.timer : !model.apps.isEmpty ? Theme.apps : Theme.accent(model.mode, model.created?.draft.entry.kind ?? model.entry?.kind) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: BarPanel.gap) {
                    bar.frame(width: BarPanel.barWidth)
                    if !model.showsClips, !SideButton.shown.isEmpty {
                        HStack(alignment: .top, spacing: BarPanel.gap) {
                            // In front, so its label isn't hidden by the timers.
                            if Preferences.shared.clipsEnabled { ClipButton(model: model).zIndex(1) }
                            if Preferences.shared.timersEnabled { ButtonStack(model: model) }
                        }
                        .padding(.top, 2).transition(.scale(0.3, anchor: .leading).combined(with: .opacity))
                    }
                }
                .zIndex(1)
                if showsCard { card.id(model.boxNumber).modifier(Shake(count: model.shakes)).frame(width: BarPanel.barWidth).transition(.blurReplace.combined(with: .move(edge: .top)).combined(with: .scale(0.96, anchor: .top))) }
                Spacer(minLength: 0)
            }
            if model.isChoosingMode {
                Color.clear.contentShape(.rect).onTapGesture { model.toggleModes() }
                ModeMenu(model: model).offset(x: 14, y: 68).transition(.scale(0.8, anchor: .topLeading).combined(with: .opacity).combined(with: .blurReplace))
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.42, bounce: 0.24), value: model.showsClips)
        .animation(.spring(duration: 0.28, bounce: 0.28), value: model.isChoosingMode)
        .animation(.spring(duration: 0.32, bounce: 0.18), value: cardKey)
        .font(.bar(13))
        .padding(BarPanel.margin).padding(.top, BarPanel.headroom)
        // Pinned to the left, or the bar would drift right whenever the round buttons are stacked up.
        .frame(width: BarPanel.size.width, height: BarPanel.size.height, alignment: .topLeading)
    }

    // MARK: The bar

    /// One piece of glass that is the bar, and grows into the clipboard history.
    private var bar: some View {
        ZStack(alignment: .top) {
            if model.showsClips { ClipHistory(model: model, openSettings: openSettings).transition(.blurReplace.combined(with: .opacity)) }
            else { row.transition(.blurReplace.combined(with: .opacity)) }
        }
        .frame(height: model.showsClips ? ClipHistory.height : 60, alignment: .top)
        .clipShape(.rect(cornerRadius: 30))
        .glassPanel(radius: 30)
        .modifier(Shake(count: model.showsClips ? model.shakes : 0))
        // Apple's own tooltips only show for the app in front, which BarBuddy never is.
        .overlay(alignment: .topTrailing) {
            ZStack {
                if model.showsGearLabel { HoverLabel(text: "Settings").offset(y: 79) }
            }
            .frame(width: 58, height: 0)
            .animation(.spring(duration: 0.22, bounce: 0.35), value: model.showsGearLabel)
        }
        .overlay(alignment: .topTrailing) {
            ZStack {
                if model.showsBlurLabel { HoverLabel(text: "Blur Background").offset(y: 79) }
            }
            // Centred under its button.
            .frame(width: 122, height: 0)
            .animation(.spring(duration: 0.22, bounce: 0.35), value: model.showsBlurLabel)
        }
    }

    /// The blur button and the gear are exactly the same size.
    static let iconSize: CGFloat = 16.5

    private var row: some View {
        HStack(spacing: 14) {
            HStack(spacing: 7) {
                TabHint(presses: model.tabPresses) { model.cycleMode() }
                ModeBadge(model: model)
            }
            ZStack(alignment: .leading) {
                // Apple's own placeholder sits too high in fonts such as Futura.
                if model.input.isEmpty {
                    Text(model.placeholder).font(.bar(23)).foregroundStyle(Theme.quiet.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.leading, 2).allowsHitTesting(false).accessibilityHidden(true)
                        // Gone at once, so it never blurs the first letters typed.
                        .transition(.identity)
                }
                BarField(model: model, font: font).fixedSize(horizontal: false, vertical: true)
            }
            .offset(y: -font.opticalShift(23))
            HStack(spacing: 11) {
                let isDimmed = Preferences.shared.dimsScreen
                Button(action: model.toggleDimming) {
                    // The shape turns while the shine stays put, so the light always comes from above.
                    Theme.gearGradient.frame(width: 18, height: 18)
                        .mask { Image(systemName: "circle.lefthalf.filled").resizable().frame(width: BarView.iconSize, height: BarView.iconSize).rotationEffect(.degrees(isDimmed ? 180 : 0)) }
                        .shadow(color: .black.opacity(0.35), radius: 0.8, y: 0.8)
                        .opacity(isDimmed ? 1 : 0.5).animation(.spring(duration: 0.4, bounce: 0.25), value: isDimmed)
                        .frame(width: 22, height: 30).contentShape(.rect)
                }
                .buttonStyle(SpringPress()).onHover { model.hoverBlur($0) }
                .accessibilityLabel("Blur the background").accessibilityValue(isDimmed ? "On" : "Off")
                Button(action: openSettings) {
                    Image(systemName: "gearshape.fill").resizable().frame(width: BarView.iconSize, height: BarView.iconSize).foregroundStyle(Theme.gearGradient)
                        .shadow(color: .black.opacity(0.35), radius: 0.8, y: 0.8)
                        .symbolEffect(.rotate, value: model.gearSpins)
                        // Dims and brightens along with the button beside it.
                        .opacity(isDimmed ? 1 : 0.5).animation(.spring(duration: 0.4, bounce: 0.25), value: isDimmed)
                }
                .buttonStyle(SpringPress()).onHover { model.hoverGear($0) }
                .accessibilityLabel("Settings")
            }
        }
        .padding(.horizontal, 18).frame(height: 60)
    }

    // MARK: The card underneath

    private var showsCard: Bool { !model.showsClips && hasCard }
    private var hasCard: Bool { model.showsAssistant || model.quick != nil || model.weather != nil || model.sport != nil || model.news != nil || model.money != nil || model.sum != nil || !model.apps.isEmpty || model.created != nil || model.message != nil || model.entry != nil || model.timer != nil }

    private var cardKey: String {
        if model.showsClips { return "clips" }
        if let quick = model.quick { return "quick\(quick)" }
        if model.showsAssistant { return "ask\(model.isAsking)\(model.assistant.question ?? "")\(model.assistant.isWorking)\(model.assistant.answer.count / 40)\(model.assistant.headline ?? "")\(model.assistant.material != nil)\(model.canSwitchSource)\(model.sourceNotice ?? "")" }
        if model.weather != nil { return model.weatherKey }
        if model.sport != nil { return model.sportKey }
        if model.news != nil { return "news\(model.stories.map(\.id))\(model.selectedStory)\(NewsStore.shared.isFetching)" }
        if let money = model.money { return "money\(money.to?.code ?? "")\(model.moneyRows.count)" }
        if model.sum != nil { return "sum\(model.hasCopied)" }
        if !model.apps.isEmpty { return "apps\(model.apps.map(\.id))" }
        if model.created != nil { return "created" }
        if model.message != nil { return "message" }
        if let timer = model.timer { return "timer\(timer.kind)" }
        return "\(model.entry == nil)\(model.pending ?? "")\(model.openPanel.debugDescription)\(model.suggestions.count)"
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let quick = model.quick { QuickCard(model: model, quick: quick) }
            else if model.showsAssistant { AskCard(model: model, openSettings: openSettings) }
            else if let phrase = model.weather { WeatherCard(model: model, phrase: phrase) }
            else if let phrase = model.sport { SportCard(model: model, phrase: phrase) }
            else if let phrase = model.news { NewsCard(model: model, phrase: phrase) }
            else if let money = model.money { MoneyCard(model: model, money: money) }
            else if let sum = model.sum { answer(sum) }
            else if !model.apps.isEmpty { AppList(model: model) }
            else if let created = model.created { confirmation(created) }
            else if let message = model.message { notice(message) }
            else if let timer = model.timer { timerPreview(timer) }
            else if let draft = model.draft { preview(draft) }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(radius: 24)
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(LinearGradient(colors: [accent.opacity(0.65), accent.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
                .allowsHitTesting(false)
        }
        .animation(.easeInOut(duration: 0.3), value: accent)
    }

    private func confirmation(_ created: ItemStore.Created) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.white, .green)
                .scaleEffect(model.hasArrived ? 1 : 0.2).animation(.spring(duration: 0.4, bounce: 0.6), value: model.hasArrived)
            VStack(alignment: .leading, spacing: 3) {
                Text("Added “\(created.draft.entry.title)” to \(created.containerName)").font(.bar(16, .semibold)).lineLimit(1)
                coloured(created.draft.entry.segments(model.settings).filter { $0.meaning != .container }).font(.bar(13)).lineLimit(1)
            }
            Spacer()
            Button { model.undo() } label: { Text("Undo").font(.bar(12.5)) }.buttonStyle(.glass)
            Button { model.edit() } label: { Text("Edit").font(.bar(12.5)) }.buttonStyle(.glass)
        }
    }

    private func coloured(_ segments: [Segment]) -> Text {
        segments.enumerated().reduce(Text("")) { text, item in
            let dot = Text(item.offset == 0 ? "" : "  ·  ").foregroundStyle(.tertiary)
            return Text("\(text)\(dot)\(Text(item.element.text).foregroundStyle(Theme.color(item.element.meaning)))")
        }
    }

    private func notice(_ message: String) -> some View {
        HStack {
            Text(message).font(.bar(14))
            Spacer()
            if model.accessProblem { Button(action: openSettings) { Text("Open Settings").font(.bar(12.5)) }.buttonStyle(.glass) }
        }
    }

    private func answer(_ sum: Sum) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(sum.shown + (sum.value == nil ? "" : " =")).font(.bar(13)).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.head)
                Text(sum.answer ?? sum.problem ?? "").font(.bar(sum.value == nil ? 19 : 30, .semibold)).lineLimit(1).minimumScaleFactor(0.45)
                    .contentTransition(.numericText()).animation(.snappy(duration: 0.22), value: sum.answer)
                    .accessibilityLabel("Answer: \(sum.answer ?? sum.problem ?? "")")
                if sum.value != nil { Text("Press Return to copy it").font(.bar(12.5)).foregroundStyle(Theme.quiet) }
            }
            Spacer(minLength: 8)
            if sum.value != nil {
                Button { model.openInCalculator() } label: { Label("Calculator", systemImage: "arrow.up.forward.app").font(.bar(13, .semibold)) }
                    .buttonStyle(.glass).fixedSize()
                Button { model.copyAnswer() } label: {
                    Label(model.hasCopied ? "Copied" : "Copy", systemImage: model.hasCopied ? "checkmark" : "return").font(.bar(13, .semibold)).contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.glassProminent).tint(accent).fixedSize()
            }
        }
    }

    private func timerPreview(_ timer: TimerPhrase) -> some View {
        let isOpen = timer.kind != .timer && TimerCenter.shared.isOpen(timer.kind)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                if model.isThinking { TypingDots(color: accent).transition(.blurReplace) }
                else { Text(timer.name ?? (timer.isAlarm ? "Alarm" : timer.kind.name)).font(.bar(19, .semibold)).lineLimit(1).frame(height: 26).id("\(timer.kind)\(timer.name ?? "")").transition(LetterReveal()) }
                Text(model.isThinking ? " " : isOpen ? "Already open. Press Return to show it" : "Press Return to \(timer.kind == .timer && timer.seconds == nil ? "choose a time" : timer.target != nil ? "set it. Your Mac needs to be awake to ring" : "start it")")
                    .font(.bar(12.5)).foregroundStyle(Theme.quiet)
            }
            .animation(.smooth(duration: 0.28), value: model.isThinking)
            Spacer()
            if !isOpen, let length = timer.lengthText { Text(length).font(.bar(15, .semibold)).foregroundStyle(accent).lineLimit(1) }
            Button { model.submit() } label: { Label(isOpen ? "Show" : "Start", systemImage: "return").font(.bar(13, .semibold)) }
                .buttonStyle(.glassProminent).tint(accent)
        }
    }

    @ViewBuilder private func preview(_ draft: Draft) -> some View {
        if let text = model.pending {
            Label(text, systemImage: "text.quote").font(.bar(12.5)).foregroundStyle(Theme.quiet).lineLimit(1)
        }
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                if model.isThinking { TypingDots(color: accent).transition(.blurReplace) }
                else {
                    Text(draft.entry.title.isEmpty ? "Untitled" : draft.entry.title)
                        .font(.bar(19, .semibold)).lineLimit(1).frame(height: 26)
                        .id(draft.entry.title).transition(LetterReveal())
                }
                Text(model.isThinking ? " " : draft.entry.hint ?? "Press Return to add it").font(.bar(12.5)).foregroundStyle(Theme.quiet)
                    .contentTransition(.opacity)
            }
            .animation(.smooth(duration: 0.28), value: model.isThinking)
            Spacer()
            Button { model.submit() } label: { Label("Add", systemImage: "return").font(.bar(13, .semibold)) }
                .buttonStyle(.glassProminent).tint(accent).opacity(draft.entry.missing.isEmpty ? 1 : 0.45)
        }
        DetailButtons(model: model, draft: draft)
        if let panel = model.openPanel { DetailEditor(model: model, draft: draft, panel: panel).transition(.blurReplace) }
        if !model.suggestions.isEmpty { SuggestionList(model: model).transition(.blurReplace) }
    }
}

private struct SuggestionList: View {
    var model: BarModel

    var body: some View {
        VStack(spacing: 2) {
            ForEach(Array(model.suggestions.enumerated()), id: \.element.id) { i, place in
                Button { model.pick(place) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: place.symbol).font(.title3).foregroundStyle(.white, Theme.color(.place)).frame(width: 22)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(place.title).font(.bar(13.5)).lineLimit(1)
                            if !place.subtitle.isEmpty { Text(place.subtitle).font(.bar(11)).foregroundStyle(Theme.quiet).lineLimit(1) }
                        }
                        Spacer(minLength: 0)
                        if let distance = place.distance { Text(distance).font(.bar(11)).foregroundStyle(Theme.quiet).fixedSize() }
                    }
                    .padding(.horizontal, 8).frame(height: 36)
                    .background(Theme.color(.place).opacity(model.selectedSuggestion == i ? 0.22 : 0), in: .rect(cornerRadius: 10))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private extension TimerPhrase {
    /// For example "8 minutes", or "25:00 work, 5:00 rest".
    @MainActor var lengthText: String? {
        switch kind {
        case .stopwatch: nil
        case .timer:
            if let target {
                (Calendar.current.isDateInToday(target) ? "" : "Tomorrow, ") + target.formatted(date: .omitted, time: .shortened)
            } else { seconds.map(TimeText.words) }
        case .pomodoro: "\(TimeText.whole(seconds ?? Preferences.shared.workSeconds)) work, \(TimeText.whole(rest ?? Preferences.shared.restSeconds)) rest"
        }
    }
}

/// The name of a button, shown just below it.
private struct HoverLabel: View {
    var text: String

    var body: some View {
        Text(text).font(.bar(12)).fixedSize().padding(.horizontal, 10).frame(height: 24)
            .glassEffect(.regular, in: .capsule)
            .transition(.scale(0.7, anchor: .top).combined(with: .opacity)).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Opens the clipboard history. It stands by itself, and is always in full view.
private struct ClipButton: View {
    var model: BarModel

    var body: some View {
        let isHovered = model.hoveredButton == .clips
        Button { model.press(.clips) } label: {
            Image(systemName: "list.clipboard").font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.clips)
                .scaleEffect(isHovered ? 1.14 : 1).frame(width: BarPanel.buttonSize, height: BarPanel.buttonSize).contentShape(.circle)
        }
        .buttonStyle(SpringPress())
        .glassEffect(.regular, in: .circle).background { SoftShadow(shape: Circle()) }
        .overlay { Circle().stroke(Theme.clips, lineWidth: 2).opacity(isHovered ? 1 : 0).allowsHitTesting(false) }
        .overlay(alignment: .top) { if isHovered { HoverLabel(text: SideButton.clips.name).offset(y: BarPanel.buttonSize + 7) } }
        .onHover { if $0 { model.hoveredButton = .clips } else if isHovered { model.hoveredButton = nil } }
        .accessibilityLabel(SideButton.clips.name)
        .animation(.spring(duration: 0.22, bounce: 0.35), value: isHovered)
    }
}

/// The timer buttons: a stack that spreads out under the pointer.
private struct ButtonStack: View {
    var model: BarModel
    private let size = BarPanel.buttonSize

    var body: some View {
        let step = model.stackIsOpen ? size + BarPanel.gap : 13, buttons = SideButton.stack
        ZStack(alignment: .topLeading) {
            ForEach(Array(buttons.enumerated()), id: \.element) { i, button in
                let shape = StackedCircle(step: i == 0 ? size * 2 : step), isShown = i == 0 || model.stackIsOpen
                Button { model.press(button) } label: {
                    glyph(button).foregroundStyle(Theme.timer)
                        .scaleEffect(isShown ? (model.hoveredButton == button ? 1.14 : 1) : 0.5).opacity(isShown ? 1 : 0)
                        .frame(width: size, height: size).contentShape(shape)
                }
                .buttonStyle(SpringPress())
                .glassEffect(.regular, in: shape).background { SoftShadow(shape: shape) }
                .overlay { shape.stroke(Theme.timer, lineWidth: 2).opacity(isShown && model.hoveredButton == button ? 1 : 0).allowsHitTesting(false) }
                .overlay(alignment: .top) {
                    if model.stackIsOpen, model.hoveredButton == button {
                        HoverLabel(text: button.name).offset(y: size + 7)
                    }
                }
                .onHover { if $0 { model.hoveredButton = button } else if model.hoveredButton == button { model.hoveredButton = nil } }
                .accessibilityLabel(button.name)
                .offset(x: CGFloat(i) * step).zIndex(Double(-i))
            }
        }
        .frame(width: size + step * CGFloat(max(0, buttons.count - 1)), height: size, alignment: .topLeading)
        .contentShape(.rect)
        .onHover { model.stackIsOpen = $0 }
        .animation(.spring(duration: 0.36, bounce: 0.3), value: model.stackIsOpen)
        .animation(.spring(duration: 0.22, bounce: 0.35), value: model.hoveredButton)
    }

    @ViewBuilder private func glyph(_ button: SideButton) -> some View {
        if case .timer(let kind) = button { TimerGlyph(kind: kind, size: 19) }
    }
}

/// What an amount is worth in other currencies.
private struct MoneyCard: View {
    var model: BarModel
    var money: MoneyPhrase

    var body: some View {
        let rows = model.moneyRows, typed = money.from.write(money.amount)
        VStack(alignment: .leading, spacing: 8) {
            if rows.isEmpty { waiting }
            else if money.to != nil, let row = rows.first { single(typed, row) }
            else {
                Text("\(money.from.flag)  \(typed) =").font(.bar(13)).foregroundStyle(Theme.quiet)
                VStack(spacing: 2) { ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in line(i, row) } }.padding(.horizontal, -10)
            }
            if !rows.isEmpty {
                let used = [money.from] + rows.map(\.currency), more = used.filter(\.isMore)
                VStack(alignment: .leading, spacing: 3) {
                    if used.contains(where: { !$0.isMore && $0.code != "EUR" }) { note(.shared) }
                    if !more.isEmpty {
                        HStack(spacing: 8) {
                            Text(more.count > 3 ? "Others" : more.map(\.code).joined(separator: ", ")).fontWeight(.semibold)
                            note(.more)
                            Link(RateStore.credit.name, destination: RateStore.credit.url).underline().fixedSize()
                        }
                        .foregroundStyle(Theme.quiet)
                    }
                }
                .font(.bar(11.5))
            }
        }
    }

    private func note(_ store: RateStore) -> some View {
        Text(store.note).foregroundStyle(store.hasFailed ? AnyShapeStyle(.orange) : AnyShapeStyle(Theme.quiet)).lineLimit(1)
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 3) {
            let isWaiting = RateStore.shared.isFetching || RateStore.more.isFetching
            Text(isWaiting ? "Getting today's rates…" : "No exchange rates yet").font(.bar(17, .semibold))
            if !isWaiting { Text("Connect to the internet once, and they'll be kept for when you're offline.").font(.bar(12.5)).foregroundStyle(Theme.quiet) }
        }
        .task { await RateStore.refreshAll() }
    }

    private func single(_ typed: String, _ row: BarModel.MoneyRow) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(typed) =").font(.bar(13)).foregroundStyle(Theme.quiet).lineLimit(1)
                Text("\(row.currency.flag) \(row.text)").font(.bar(30, .semibold)).lineLimit(1).minimumScaleFactor(0.45)
                    .contentTransition(.numericText()).animation(.snappy(duration: 0.22), value: row.text)
                if let rate = model.moneyRate { Text(rate).font(.bar(12.5)).foregroundStyle(Theme.quiet) }
            }
            Spacer(minLength: 8)
            Button { model.copyMoney(row) } label: {
                let isCopied = model.copiedMoney == row.id
                Label(isCopied ? "Copied" : "Copy", systemImage: isCopied ? "checkmark" : "return").font(.bar(13, .semibold)).contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.glassProminent).tint(Theme.money).fixedSize()
        }
    }

    private func line(_ i: Int, _ row: BarModel.MoneyRow) -> some View {
        let isPicked = model.selectedMoney == i, isCopied = model.copiedMoney == row.id
        return Button { model.hoverMoney(i); model.copyMoney(row) } label: {
            HStack(spacing: 12) {
                Text(row.currency.flag).font(.system(size: 20)).frame(width: 28)
                Text(row.currency.name).font(.bar(14)).lineLimit(1)
                Text(row.currency.code).font(.bar(11.5)).foregroundStyle(Theme.quiet)
                Spacer(minLength: 8)
                if isCopied { Label("Copied", systemImage: "checkmark").font(.bar(12)).foregroundStyle(.green) }
                else if isPicked { Label("Copy", systemImage: "return").font(.bar(12)).foregroundStyle(Theme.quiet) }
                Text(row.text).font(.bar(17, .semibold)).monospacedDigit().lineLimit(1)
                    .contentTransition(.numericText()).animation(.snappy(duration: 0.22), value: row.text)
            }
            .padding(.horizontal, 10).frame(height: 38)
            .background(Theme.money.opacity(isPicked ? 0.18 : 0), in: .rect(cornerRadius: 11)).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { if $0 { model.hoverMoney(i) } }
        .accessibilityLabel("\(row.text), \(row.currency.name)").accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// Apps that match what's typed, with the one Return opens picked out.
private struct AppList: View {
    var model: BarModel

    var body: some View {
        VStack(spacing: 2) {
            ForEach(Array(model.apps.enumerated()), id: \.element.id) { i, app in
                let isPicked = model.selectedApp == i
                Button { model.launch(app) } label: {
                    HStack(spacing: 12) {
                        Image(nsImage: AppFinder.shared.icon(app)).resizable().frame(width: 32, height: 32)
                        Text(app.name).font(.bar(16, isPicked ? .semibold : .regular)).lineLimit(1)
                        Spacer(minLength: 0)
                        if isPicked { Label("Open", systemImage: "return").font(.bar(12.5)).foregroundStyle(Theme.quiet) }
                    }
                    .padding(.horizontal, 10).frame(height: 44)
                    .background(Theme.apps.opacity(isPicked ? 0.24 : 0), in: .rect(cornerRadius: 12))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .onHover { if $0 { model.hoverApp(i) } }
                .accessibilityLabel("Open \(app.name)").accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .padding(.horizontal, -10).padding(.vertical, -4)
    }
}

/// A circle with a bite taken out by the one on top of it, so stacked glass never overlaps.
private struct StackedCircle: Shape {
    var step: CGFloat
    var animatableData: CGFloat { get { step } set { step = newValue } }

    func path(in rect: CGRect) -> Path {
        let circle = Path(ellipseIn: rect)
        return step >= rect.width + 3 ? circle : circle.subtracting(Path(ellipseIn: rect.offsetBy(dx: -step, dy: 0).insetBy(dx: -2.5, dy: -2.5)))
    }
}

/// Every mode, in the Tab order chosen in Settings.
private struct ModeMenu: View {
    var model: BarModel

    var body: some View {
        VStack(spacing: 2) {
            ForEach(Array(Preferences.shared.modes.enumerated()), id: \.element) { i, mode in
                Button { model.choose(mode) } label: {
                    HStack(spacing: 10) {
                        ModeGlyph(mode: mode).frame(width: 22, height: 22)
                        Text(mode.name).font(.bar(14))
                        Spacer(minLength: 12)
                        if model.mode == mode { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.quiet) }
                    }
                    .padding(.horizontal, 10).frame(width: 186, height: 34)
                    .background(Theme.accent(mode, nil).opacity(model.highlightedMode == mode ? 0.2 : 0), in: .rect(cornerRadius: 11))
                    .contentShape(.rect)
                }
                .buttonStyle(SpringPress())
                .onHover { if $0 { model.highlightedMode = mode } }
                .accessibilityAddTraits(model.mode == mode ? .isSelected : [])
                .modifier(ArriveInTurn(place: i, isIn: model.hasArrived))
            }
        }
        .padding(7)
        .glassPanel(radius: 18)
        .animation(.easeOut(duration: 0.12), value: model.highlightedMode)
    }
}

struct ModeGlyph: View {
    var mode: EntryMode

    var body: some View {
        switch mode {
        case .auto: Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.autoGradient)
        case .calendar: CalendarGlyph()
        case .reminder: ReminderGlyph()
        case .stopwatch, .timer, .pomodoro: TimerGlyph(kind: mode.timer!, size: 15).foregroundStyle(Theme.timer)
        case .calculator: Image(systemName: "plus.forwardslash.minus").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.sum)
        case .currency: Image(systemName: "arrow.left.arrow.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.money)
        case .ask: Image(systemName: "siri").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ask)
        case .weather: Image(systemName: "cloud.sun.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.weather)
        case .sport: Image(systemName: "soccerball").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.sport)
        case .news: Image(systemName: "newspaper.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.news)
        case .apps: Image(systemName: "square.grid.2x2.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.apps)
        }
    }
}

extension EntryMode {
    @MainActor var name: String {
        switch self {
        case .auto: "Auto"
        case .calendar: "Calendar"
        case .reminder: "Reminder"
        case .stopwatch, .timer, .pomodoro: timer!.name
        case .calculator: "Calculator"
        case .currency: "Currency"
        case .weather: "Weather"
        case .sport: Preferences.shared.footballName
        case .news: "News"
        case .apps: "Apps"
        case .ask: "AI"
        }
    }
}

/// A little key beside the mode, showing that Tab switches it.
private struct TabHint: View {
    var presses: Int
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.right.to.line").font(.system(size: 10, weight: .bold))
            .symbolEffect(.bounce, value: presses)
            .foregroundStyle(Theme.quiet)
            .frame(width: 26, height: 20)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.18), lineWidth: 1) }
            .contentShape(.rect)
        }
        .buttonStyle(SpringPress())
        .help("Press Tab for the next mode, or Shift-Tab for the one before").accessibilityLabel("Press Tab to switch mode")
    }
}

private struct ModeBadge: View {
    var model: BarModel
    @ViewBuilder private var glyph: some View {
        ModeGlyph(mode: shown)
    }
    private var shown: EntryMode {
        if model.weather != nil { return .weather }
        if model.sport != nil { return .sport }
        if model.news != nil { return .news }
        if model.money != nil { return .currency }
        if model.sum != nil { return .calculator }
        if model.isAsking || model.quick != nil { return .ask }
        if !model.apps.isEmpty { return .apps }
        if let timer = model.timer { return EntryMode(rawValue: timer.kind.rawValue) ?? .timer }
        guard model.mode == .auto, let kind = model.entry?.kind else { return model.mode }
        return kind == .event ? .calendar : .reminder
    }
    /// The colour of anything that isn't an event or a reminder.
    private var tool: Color? { shown.makesEntry ? nil : Theme.accent(shown, nil) }

    var body: some View {
        Button { model.toggleModes() } label: {
            HStack(spacing: 7) {
                glyph.frame(width: 20, height: 20).id(shown).transition(.blurReplace.combined(with: .scale(0.4)))
                Text(model.modeName).font(.bar(13, .semibold)).fixedSize().contentTransition(.interpolate)
                    .foregroundStyle(tool.map { AnyShapeStyle($0) } ?? (model.mode == .auto ? AnyShapeStyle(Theme.autoGradient) : AnyShapeStyle(.primary)))
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.quiet)
                    .rotationEffect(.degrees(model.isChoosingMode ? 180 : 0))
            }
            .padding(.leading, 8).padding(.trailing, 10).frame(height: 32)
            .background((tool ?? Theme.accent(model.mode, nil)).opacity(0.13), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(SpringPress())
        .help("Choose a mode").accessibilityLabel("Mode: \(model.modeName)")
        .animation(.spring(duration: 0.3, bounce: 0.25), value: model.modeName)
        .animation(.spring(duration: 0.3, bounce: 0.3), value: model.isChoosingMode)
    }
}

/// Takes focus as soon as it appears, so the bar is ready to type in the first
/// time it opens as well as every time after.
final class FocusingField: NSTextField {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
        // Ready to carry on typing, rather than with everything selected.
        currentEditor()?.selectedRange = NSRange(location: (stringValue as NSString).length, length: 0)
    }
}

/// The main text field. It hands special keys to the model and colours the
/// words BarBuddy has understood.
private struct BarField: NSViewRepresentable {
    var model: BarModel
    var font: BarFont

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeNSView(context: Context) -> NSTextField {
        let field = FocusingField()
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.usesSingleLineMode = true; field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.stringValue = model.input
        field.setAccessibilityLabel("New event or reminder")
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        let wanted = font.nsFont(23)
        if field.font != wanted {
            field.font = wanted
            // An open editor holds on to the old font.
            if let editor = field.currentEditor() as? NSTextView { editor.font = wanted; editor.typingAttributes[.font] = wanted }
            field.invalidateIntrinsicContentSize()
        }
        if field.stringValue != model.input { field.stringValue = model.input }
        field.setAccessibilityPlaceholderValue(model.placeholder)
        context.coordinator.colour(field, model.highlights)
        if context.coordinator.focusSeen != model.focusRequests, !model.showsClips {
            context.coordinator.focusSeen = model.focusRequests
            DispatchQueue.main.async {
                guard field.currentEditor() == nil else { return }
                field.window?.makeFirstResponder(field)
                field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
            }
        }
    }

    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        let model: BarModel
        var focusSeen = 0
        init(_ model: BarModel) { self.model = model }

        func colour(_ field: NSTextField, _ highlights: [Highlight]) {
            // Leave text alone while an accent or emoji is being composed.
            guard let editor = field.currentEditor() as? NSTextView, !editor.hasMarkedText(), let storage = editor.textStorage else { return }
            let all = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.addAttribute(.foregroundColor, value: NSColor.labelColor, range: all)
            for h in highlights where NSMaxRange(h.range) <= storage.length {
                storage.addAttribute(.foregroundColor, value: Theme.nsColor(h.meaning), range: h.range)
            }
            storage.endEditing()
            editor.typingAttributes[.foregroundColor] = NSColor.labelColor
        }

        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { model.input = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)): model.submit()
            case #selector(NSResponder.insertTab(_:)): model.cycleMode()
            case #selector(NSResponder.insertBacktab(_:)): model.cycleMode(backwards: true)
            case #selector(NSResponder.cancelOperation(_:)): model.escape()
            case #selector(NSResponder.moveDown(_:)): return model.moveSelection(1)
            case #selector(NSResponder.moveUp(_:)): return model.moveSelection(-1)
            default: return false
            }
            // Update the field now, so fast typing can't land on the old text.
            if let field = control as? NSTextField, field.stringValue != model.input { field.stringValue = model.input }
            return true
        }
    }
}
