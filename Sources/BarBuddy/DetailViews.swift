import BarBuddyCore
import EventKit
import SwiftUI

/// One button per detail. Each fills with colour once it has a value, whether
/// that came from typing or from the button itself.
struct DetailButtons: View {
    var model: BarModel
    var draft: Draft

    private var entry: Entry { draft.entry }
    private var isEvent: Bool { entry.kind == .event }

    var body: some View {
        FlowLayout {
            button(.times, .when, entry.whenText(model.settings) ?? "Date", "clock", isSet: entry.start != nil)
            containerMenu
            button(.place, .place, draft.place?.title ?? entry.location ?? (isEvent ? "Place" : entry.arrival?.place ?? "Place"), "mappin.and.ellipse",
                   isSet: draft.place != nil || (isEvent && entry.location != nil))
            repeatMenu
            if !isEvent { priorityMenu }
            if isEvent || entry.hasTime { alertMenu }
            if isEvent, draft.container?.supportedEventAvailabilities.contains(.free) == true { freeMenu }
            button(.notes, .notes, "Notes", "note.text", isSet: entry.notes != nil)
            button(.link, .link, "Link", "link", isSet: entry.link != nil)
        }
        .animation(.smooth(duration: 0.25), value: entry)
    }

    private func clear(_ meaning: Meaning, _ isSet: Bool) -> (() -> Void)? {
        isSet && model.canRemove(meaning) ? { model.remove(meaning) } : nil
    }

    private func button(_ panel: BarModel.Panel, _ meaning: Meaning, _ text: String, _ symbol: String, isSet: Bool) -> some View {
        Pill(name: text, color: Theme.color(meaning), isSet: isSet, isOpen: model.openPanel == panel, clear: clear(meaning, isSet)) {
            Button { model.toggle(panel) } label: { PillLabel(text: text, symbol: symbol, color: Theme.color(meaning), isSet: isSet, canClear: clear(meaning, isSet) != nil) }
                .buttonStyle(SpringPress())
        }
    }

    private func menu<Value: Hashable>(_ text: String, _ symbol: String, _ color: Color, isSet: Bool, clear: (() -> Void)?, _ value: Value,
                                       _ set: @escaping (Value) -> Void, _ options: [(Value, String)]) -> some View {
        Pill(name: text, color: color, isSet: isSet, isOpen: false, clear: clear) {
            Menu {
                Picker("", selection: Binding(get: { value }, set: { set($0) })) {
                    ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
                }
                .pickerStyle(.inline).labelsHidden()
            } label: { PillLabel(text: text, symbol: symbol, color: color, isSet: isSet, canClear: clear != nil) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        }
    }

    @ViewBuilder private var containerMenu: some View {
        let all = isEvent ? ItemStore.shared.calendars : ItemStore.shared.lists
        if let container = draft.container {
            menu(container.title, isEvent ? "calendar" : "list.bullet", Color(cgColor: container.cgColor), isSet: true, clear: clear(.container, true), container.calendarIdentifier,
                 { model.setContainer($0) }, all.map { ($0.calendarIdentifier, $0.title) })
        }
    }

    private var repeatMenu: some View {
        var options: [(Int, String, Repeat?)] = [(0, "Never", nil), (1, "Every day", Repeat(.day)), (2, "Every weekday", Repeat(.week, weekdays: Array(2...6))),
            (3, "Every week", Repeat(.week)), (4, "Every 2 weeks", Repeat(.week, interval: 2)), (5, "Every month", Repeat(.month)), (6, "Every year", Repeat(.year))]
        var base = entry.repeats
        base?.until = nil
        if !options.contains(where: { $0.2 == base }) { options.append((7, base?.text(model.settings) ?? "", base)) }
        let current = options.first { $0.2 == base }?.0 ?? 0
        return menu(entry.repeats?.text(model.settings) ?? "Repeat", "repeat", Theme.color(.repeats), isSet: entry.repeats != nil, clear: clear(.repeats, entry.repeats != nil), current, { pick in
            var rule = options.first { $0.0 == pick }?.2
            rule?.until = entry.repeats?.until
            model.setRepeat(rule)
        }, options.map { ($0.0, $0.1) })
    }

    private var priorityMenu: some View {
        menu(entry.priority.map { $0.name + " priority" } ?? "Priority", "exclamationmark", Theme.color(.priority), isSet: entry.priority != nil, clear: clear(.priority, entry.priority != nil),
             entry.priority?.rawValue ?? 0, { model.setPriority(Priority(rawValue: $0)) }, [(0, "None")] + Priority.allCases.map { ($0.rawValue, $0.name) })
    }

    private var alertMenu: some View {
        var minutes = [5, 10, 15, 30, 60, 120, 1440, 2880, 10080]
        if isEvent { minutes.insert(0, at: 0) }
        if let m = entry.alertMinutes, !minutes.contains(m) { minutes.append(m); minutes.sort() }
        return menu(entry.alertMinutes.map(Entry.alertText) ?? (isEvent ? "Alert" : "Early alert"), "bell", Theme.color(.alert), isSet: entry.alertMinutes != nil, clear: clear(.alert, entry.alertMinutes != nil),
                    entry.alertMinutes ?? -1, { model.setAlert($0 < 0 ? nil : $0) }, [(-1, "None")] + minutes.map { ($0, Entry.alertText($0)) })
    }

    private var freeMenu: some View {
        menu(draft.isFree ? "Free" : "Busy", "person.crop.circle", .mint, isSet: draft.isFree, clear: draft.isFree ? { model.setFree(false) } : nil, draft.isFree, { model.setFree($0) }, [(false, "Busy"), (true, "Free")])
    }
}

/// A detail's capsule, with an x to remove it once it has a value.
private struct Pill<Control: View>: View {
    var name: String
    var color: Color
    var isSet: Bool
    var isOpen: Bool
    var clear: (() -> Void)?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 0) {
            control
            if let clear {
                Button(action: clear) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(color.mix(with: .primary, by: 0.3))
                        .frame(width: 15, height: 15).background(color.opacity(0.24), in: .circle)
                        .padding(.leading, 5).padding(.trailing, 7).frame(height: 27).contentShape(.rect)
                }
                .buttonStyle(SpringPress()).transition(.scale.combined(with: .opacity)).help("Remove").accessibilityLabel("Remove \(name)")
            }
        }
        .background(isSet ? AnyShapeStyle(color.opacity(0.17)) : AnyShapeStyle(.quaternary.opacity(0.55)), in: .capsule)
        .overlay { Capsule().strokeBorder(color.opacity(isOpen ? 0.8 : 0), lineWidth: 1.2).allowsHitTesting(false) }
    }
}

private struct PillLabel: View {
    var text: String
    var symbol: String
    var color: Color
    var isSet: Bool
    var canClear: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(isSet ? color : Theme.quiet)
            Text(text).font(.bar(12.5, isSet ? .semibold : .regular)).lineLimit(1).contentTransition(.interpolate)
                .foregroundStyle(isSet ? color.mix(with: .primary, by: 0.3) : Theme.quiet)
        }
        .frame(maxWidth: 230).fixedSize()
        .padding(.leading, 10).padding(.trailing, canClear ? 0 : 10).frame(height: 27)
        .contentShape(.rect)
    }
}

/// The area that opens under the buttons for details needing more than a menu.
struct DetailEditor: View {
    @Bindable var model: BarModel
    var draft: Draft
    var panel: BarModel.Panel

    private var isEvent: Bool { draft.entry.kind == .event }

    var body: some View {
        Group {
            switch panel {
            case .times: times
            case .place: place
            case .notes: field("Notes", text: $model.notesText, lines: 1...4)
            case .link: field("Web address", text: $model.linkText, lines: 1...1)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 14))
    }

    private func field(_ prompt: String, text: Binding<String>, lines: ClosedRange<Int>) -> some View {
        HStack {
            TextField(prompt, text: text, axis: lines.upperBound > 1 ? .vertical : .horizontal).lineLimit(lines).textFieldStyle(.plain)
                .onSubmit { model.closePanel() }
            Button { model.closePanel() } label: { Text("Done").font(.bar(12.5)) }.buttonStyle(.glass)
        }
    }

    private var place: some View {
        VStack(alignment: .leading, spacing: 8) {
            field("Search for a place, address, postcode or contact", text: $model.placeText, lines: 1...1)
            if !isEvent {
                Picker("Remind me", selection: $model.isLeaving) {
                    Text("Arriving").tag(false)
                    Text("Leaving").tag(true)
                }
                .pickerStyle(.segmented).fixedSize()
            }
        }
    }

    private var times: some View {
        let t = model.editorTimes
        return HStack(alignment: .top, spacing: 20) {
            DatePicker("Date", selection: Binding(get: { t.start }, set: { model.moveStart(to: $0) }), displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden().fixedSize()
            VStack(alignment: .leading, spacing: 10) {
                if isEvent {
                    Toggle("All day", isOn: Binding(get: { t.isAllDay }, set: { model.setAllDay($0) }))
                    if !t.isAllDay {
                        DatePicker("Starts", selection: Binding(get: { t.start }, set: { model.setClock($0) }), displayedComponents: .hourAndMinute)
                    }
                    DatePicker("Ends", selection: Binding(get: { t.end }, set: { var n = t; n.end = $0; n.hasTime = !t.isAllDay; model.editorTimes = n }),
                               displayedComponents: t.isAllDay ? .date : [.date, .hourAndMinute])
                } else {
                    Toggle("Set a time", isOn: Binding(get: { t.hasTime }, set: { model.setHasTime($0) }))
                    if t.hasTime {
                        DatePicker("Time", selection: Binding(get: { t.start }, set: { model.setClock($0) }), displayedComponents: .hourAndMinute)
                    }
                }
                if let rule = draft.entry.repeats {
                    Toggle("Stop repeating", isOn: Binding(get: { rule.until != nil }, set: {
                        var r = rule; r.until = $0 ? Calendar.current.date(byAdding: .month, value: 1, to: t.start) : nil; model.setRepeat(r)
                    }))
                    if let until = rule.until {
                        DatePicker("After", selection: Binding(get: { until }, set: { var r = rule; r.until = $0; model.setRepeat(r) }), in: t.start..., displayedComponents: .date)
                    }
                }
                Button { model.closePanel() } label: { Text("Done").font(.bar(12.5)) }.buttonStyle(.glass)
            }
            .datePickerStyle(.stepperField).toggleStyle(.switch).controlSize(.small).fixedSize()
        }
    }
}
