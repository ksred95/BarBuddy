import BarBuddyCore
import SwiftUI

extension Theme {
    /// The orange used for everything about timers.
    static let timer = Color(red: 1, green: 0.62, blue: 0.04)
    static let nsTimer = NSColor(srgbRed: 1, green: 0.62, blue: 0.04, alpha: 1)
}

struct PillView: View {
    var pill: TimerPill
    var resized: (CGSize) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Every size is multiplied by this, so text stays sharp at any scale.
    private var k: CGFloat { Preferences.shared.scale(pill.kind) * Preferences.normalPill }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 23 * k) }

    var body: some View {
        ZStack { if pill.isSettingUp { setUp.transition(.blurReplace) } else { live.transition(.blurReplace) } }
            .animation(.spring(duration: 0.34, bounce: 0.2), value: pill.isSettingUp)
            .animation(.spring(duration: 0.34, bounce: 0.25), value: pill.stopwatch.laps.count)
            .background(.black, in: shape)
            .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 1) }
            .overlay { flash }
            .overlay(alignment: .topLeading) {
                if pill.isHovering {
                    Button { pill.close() } label: {
                        Image(systemName: "xmark").font(.system(size: 8 * k, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 18 * k, height: 18 * k).background(Color(white: 0.27), in: .circle)
                            .overlay { Circle().strokeBorder(.white.opacity(0.2), lineWidth: 1) }.contentShape(.circle)
                    }
                    .buttonStyle(.plain).offset(x: -5 * k, y: -5 * k).help("Stop and close").accessibilityLabel("Close").transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.15), value: pill.isHovering)
            .padding(7 * k)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { resized($0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: pill.isOnRight ? .topTrailing : .topLeading)
            .environment(\.colorScheme, .dark)
    }

    private var flash: some View {
        // Made afresh for every flash, so it never depends on a paused animation waking up.
        ZStack {
            if pill.isFlashing {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { t in
                    // A slow glow, a little over once a second.
                    let wave = reduceMotion ? 1 : (1 + cos(t.date.timeIntervalSince(pill.flashBegan) * 2 * .pi * 1.2)) / 2
                    shape.strokeBorder(Theme.timer, lineWidth: 2.5 * k).opacity(0.15 + 0.85 * wave)
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    // MARK: Counting

    private var live: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7 * k) {
                VStack(alignment: .leading, spacing: -1 * k) {
                    if !pill.label.isEmpty {
                        Text(pill.label).font(.system(size: 10.5 * k, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1).truncationMode(.tail).frame(maxWidth: 130 * k, alignment: .leading).fixedSize()
                    }
                    Text(pill.time).font(.system(size: (pill.label.isEmpty ? 21 : 19) * k, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(Theme.timer).fixedSize()
                        // Countdown digits roll over. A stopwatch is far too quick for that.
                        .contentTransition(pill.kind == .stopwatch ? .identity : .numericText(countsDown: true))
                        .animation(pill.kind == .stopwatch || reduceMotion ? nil : .smooth(duration: 0.3), value: pill.time)
                }
                .contentShape(.rect)
                .onTapGesture { pill.edit() }
                .help(pill.isRunning ? "" : "Click to change the time")
                .accessibilityElement(children: .combine).accessibilityAction(named: "Change the time") { pill.edit() }
                Spacer(minLength: 4 * k)
                RoundButton(symbol: pill.isRunning ? "pause.fill" : pill.isDone ? "arrow.counterclockwise" : "play.fill",
                            name: pill.isRunning ? "Pause" : pill.isDone ? "Start again" : pill.hasStarted ? "Resume" : "Start", k: k) { pill.toggle() }
                if pill.kind == .stopwatch {
                    RoundButton(symbol: pill.isRunning || !pill.hasStarted ? "flag.fill" : "arrow.counterclockwise",
                                name: pill.isRunning || !pill.hasStarted ? "Lap" : "Reset", k: k, isQuiet: true) { pill.lapOrReset() }
                        .disabled(!pill.hasStarted).opacity(pill.hasStarted ? 1 : 0.4)
                }
            }
            .padding(.leading, 16 * k).padding(.trailing, 8 * k).frame(height: 46 * k)
            if !pill.stopwatch.laps.isEmpty { laps }
        }
        .fixedSize()
    }

    private var laps: some View {
        let all = pill.stopwatch.laps, row = 20 * k
        return VStack(spacing: 0) {
            Rectangle().fill(.white.opacity(0.14)).frame(height: 1).padding(.horizontal, 14 * k)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(all) { lap in
                        HStack(spacing: 0) {
                            Text("\(lap.number)").foregroundStyle(.white.opacity(0.55)).frame(width: 24 * k, alignment: .leading)
                            Text(TimeText.stopwatch(lap.time)).foregroundStyle(.white)
                            Spacer(minLength: 8 * k)
                            Text(lap.delta.map(TimeText.delta) ?? "–")
                                .foregroundStyle(lap.delta.map { abs($0) < 0.005 ? Color.gray : $0 < 0 ? .green : .red } ?? .gray)
                        }
                        .font(.system(size: 11.5 * k, weight: .medium, design: .rounded)).monospacedDigit().lineLimit(1).frame(height: row)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Lap \(lap.number), \(TimeText.stopwatch(lap.time))" + (lap.delta.map { ", \(TimeText.delta($0))" } ?? ""))
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 16 * k)
            }
            .scrollIndicators(.never).defaultScrollAnchor(.bottom).scrollDisabled(all.count <= 8)
            .frame(height: row * CGFloat(min(8, all.count))).padding(.top, 5 * k).padding(.bottom, 10 * k)
        }
        // As wide as the row above, however long the numbers are.
        .frame(minWidth: 190 * k)
    }

    // MARK: Choosing times

    @ViewBuilder private var setUp: some View {
        if pill.kind == .pomodoro {
            HStack(spacing: 14 * k) {
                VStack(spacing: 7 * k) { minutes("Work", \.work, first: true); minutes("Rest", \.rest) }
                RoundButton(symbol: "play.fill", name: "Start", k: k * 1.3, isStrong: true) { pill.toggle() }.disabled(!pill.canStart).opacity(pill.canStart ? 1 : 0.4)
            }
            .padding(.leading, 17 * k).padding(.trailing, 14 * k).padding(.vertical, 12 * k)
        } else {
            VStack(spacing: 8 * k) {
                if pill.kind == .timer {
                    PillEntry(text: pill.name, prompt: "Name (optional)", size: 12.5 * k, isNumber: false, changed: { pill.name = $0 }, pill: pill)
                        .frame(width: 176 * k, height: 18 * k).padding(.vertical, 4 * k).background(.white.opacity(0.1), in: .capsule)
                }
                HStack(spacing: 14 * k) {
                    HStack(spacing: 3 * k) {
                        column("Hours", \.hours, digits: 1); colon; column("Minutes", \.minutes, digits: 2, first: true); colon; column("Seconds", \.seconds, digits: 2)
                    }
                    RoundButton(symbol: "play.fill", name: "Start", k: k * 1.3, isStrong: true) { pill.toggle() }.disabled(!pill.canStart).opacity(pill.canStart ? 1 : 0.4)
                }
            }
            .padding(.horizontal, 15 * k).padding(.vertical, 12 * k)
        }
    }

    private var colon: some View { Text(":").font(.system(size: 21 * k, weight: .semibold, design: .rounded)).foregroundStyle(Theme.timer.opacity(0.6)).offset(y: -1.5 * k) }

    /// One of H, MM and SS, with + above and − below.
    private func column(_ name: String, _ part: ReferenceWritableKeyPath<TimerPill, Int>, digits: Int, first: Bool = false) -> some View {
        VStack(spacing: 4 * k) {
            HoldButton(pill: pill, part: part, amount: 1, name: "More \(name.lowercased())", k: k)
            PillEntry(text: String(format: "%0\(digits)d", pill[keyPath: part]), prompt: "0", size: 21 * k, isNumber: true, changed: {
                pill[keyPath: part] = min(99, Int($0) ?? 0)
            }, ended: { pill.tidyParts() }, step: { pill.step(part, by: $0) }, takesFirstFocus: first, label: name, pill: pill)
                .frame(width: 34 * k, height: 27 * k)
            HoldButton(pill: pill, part: part, amount: -1, name: "Fewer \(name.lowercased())", k: k)
        }
    }

    /// Work or Rest, with − and + either side.
    private func minutes(_ name: String, _ part: ReferenceWritableKeyPath<TimerPill, Int>, first: Bool = false) -> some View {
        HStack(spacing: 6 * k) {
            Text(name).font(.system(size: 12.5 * k, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.75)).frame(width: 36 * k, alignment: .leading)
            HoldButton(pill: pill, part: part, amount: -1, name: "Less \(name.lowercased())", k: k)
            PillEntry(text: TimeText.whole(pill[keyPath: part]), prompt: "0", size: 19 * k, isNumber: true, changed: {
                pill[keyPath: part] = min(10 * 3600, TimeText.read($0) ?? 0)
            }, step: { pill.step(part, by: $0) }, takesFirstFocus: first, label: "\(name) time", pill: pill)
                .frame(width: 76 * k, height: 25 * k)
            HoldButton(pill: pill, part: part, amount: 1, name: "More \(name.lowercased())", k: k)
        }
    }
}

private struct RoundButton: View {
    var symbol: String, name: String, k: CGFloat
    var isQuiet = false, isStrong = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11.5 * k, weight: .bold)).foregroundStyle(isStrong ? .black : isQuiet ? .white : Theme.timer)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 29 * k, height: 29 * k)
                .background(isStrong ? AnyShapeStyle(Theme.timer) : AnyShapeStyle((isQuiet ? Color.white : Theme.timer).opacity(0.2)), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(SpringPress()).help(name).accessibilityLabel(name)
    }
}

/// A round + or −. A click changes it once; holding it carries on at a steady speed.
private struct HoldButton: View {
    var pill: TimerPill
    var part: ReferenceWritableKeyPath<TimerPill, Int>
    var amount: Int, name: String, k: CGFloat

    var body: some View {
        Image(systemName: amount > 0 ? "plus" : "minus").font(.system(size: 9 * k, weight: .bold)).foregroundStyle(Theme.timer)
            .frame(width: 21 * k, height: 21 * k).background(Theme.timer.opacity(0.2), in: .circle).contentShape(.circle)
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in pill.startHold(part, by: amount) }.onEnded { _ in pill.stopHold() })
            .help(name).accessibilityElement().accessibilityLabel(name).accessibilityAddTraits(.isButton)
            .accessibilityAction { pill.step(part, by: amount) }
    }
}

final class PillTextField: NSTextField {
    var takesFirstFocus = false
    static func all(in view: NSView?) -> [PillTextField] {
        guard let view else { return [] }
        return (view as? PillTextField).map { [$0] } ?? view.subviews.flatMap { all(in: $0) }
    }
    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok, let editor = currentEditor() as? NSTextView { editor.insertionPointColor = Theme.nsTimer; editor.selectedTextAttributes = [.backgroundColor: Theme.nsTimer.withAlphaComponent(0.35)] }
        return ok
    }
}

/// A number or name typed straight into the pill.
private struct PillEntry: NSViewRepresentable {
    var text: String, prompt: String, size: CGFloat, isNumber: Bool
    var changed: (String) -> Void
    var ended: () -> Void = {}
    var step: (Int) -> Void = { _ in }
    var takesFirstFocus = false
    var label = "Name"
    var pill: TimerPill

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> PillTextField {
        let field = PillTextField()
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.usesSingleLineMode = true; field.cell?.isScrollable = true; field.alignment = .center
        field.textColor = isNumber ? Theme.nsTimer : .white
        field.delegate = context.coordinator
        field.setAccessibilityLabel(label)
        return field
    }

    func updateNSView(_ field: PillTextField, context: Context) {
        context.coordinator.view = self
        field.takesFirstFocus = takesFirstFocus
        let base = isNumber ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold) : .systemFont(ofSize: size, weight: .medium)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        if field.font != font {
            field.font = font
            field.placeholderAttributedString = NSAttributedString(string: prompt, attributes: [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.4),
                .paragraphStyle: { let p = NSMutableParagraphStyle(); p.alignment = .center; return p }()])
        }
        // Don't rewrite what is being typed.
        if field.stringValue != text, !context.coordinator.isTyping { field.stringValue = text }
    }

    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var view: PillEntry
        var isTyping = false
        init(_ view: PillEntry) { self.view = view }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else { return }
            isTyping = true
            if view.isNumber {
                let allowed = String(field.stringValue.filter { ("0"..."9").contains($0) || (view.label.hasSuffix("time") && $0 == ":") }.prefix(view.label.hasSuffix("time") ? 8 : 2))
                if allowed != field.stringValue { field.stringValue = allowed }
            }
            view.changed(field.stringValue)
        }

        func controlTextDidEndEditing(_ note: Notification) {
            guard isTyping else { return }
            isTyping = false
            view.ended()
            (note.object as? NSTextField)?.stringValue = view.text
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let window = control.window
            func move(_ by: Int) {
                let fields = PillTextField.all(in: window?.contentView).sorted {
                    let a = $0.convert($0.bounds, to: nil), b = $1.convert($1.bounds, to: nil)
                    return abs(a.midY - b.midY) > 4 ? a.midY > b.midY : a.minX < b.minX
                }
                guard let i = fields.firstIndex(where: { $0 === control }) else { return }
                window?.makeFirstResponder(fields[(i + by + fields.count) % fields.count])
            }
            func nudge(_ by: Int) {
                isTyping = false; view.step(by)
                DispatchQueue.main.async { textView.selectAll(nil) }
            }
            switch selector {
            case #selector(NSResponder.insertNewline(_:)): isTyping = false; view.pill.toggle()
            case #selector(NSResponder.cancelOperation(_:)): view.pill.cancelSetUp()
            case #selector(NSResponder.insertTab(_:)): move(1)
            case #selector(NSResponder.insertBacktab(_:)): move(-1)
            case #selector(NSResponder.moveUp(_:)) where view.isNumber: nudge(1)
            case #selector(NSResponder.moveDown(_:)) where view.isNumber: nudge(-1)
            default: return false
            }
            return true
        }
    }
}
