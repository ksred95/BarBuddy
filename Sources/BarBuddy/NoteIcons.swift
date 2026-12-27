import AppKit

/// The icons a note or folder can be given.
enum NoteIcons {
    static let all: [(symbol: String, name: String)] = [
        ("star.fill", "Star"), ("heart.fill", "Heart"), ("bookmark.fill", "Bookmark"), ("flag.fill", "Flag"), ("pin.fill", "Pin"), ("lightbulb.fill", "Idea"), ("sparkles", "Sparkles"),
        ("checklist", "Checklist"), ("calendar", "Calendar"), ("clock.fill", "Clock"), ("bell.fill", "Bell"), ("envelope.fill", "Letter"), ("phone.fill", "Phone"), ("lock.fill", "Lock"),
        ("briefcase.fill", "Work"), ("building.2.fill", "Buildings"), ("person.fill", "Person"), ("person.2.fill", "People"), ("house.fill", "Home"), ("key.fill", "Key"), ("wrench.and.screwdriver.fill", "Tools"),
        ("cart.fill", "Shopping"), ("gift.fill", "Gift"), ("fork.knife", "Food"), ("cup.and.saucer.fill", "Drink"), ("creditcard.fill", "Card"), ("sterlingsign.circle.fill", "Money"), ("chart.bar.fill", "Chart"),
        ("airplane", "Travel"), ("car.fill", "Car"), ("map.fill", "Map"), ("figure.run", "Exercise"), ("cross.case.fill", "Health"), ("leaf.fill", "Leaf"), ("pawprint.fill", "Pet"),
        ("book.fill", "Book"), ("graduationcap.fill", "Study"), ("paintbrush.fill", "Art"), ("music.note", "Music"), ("film.fill", "Film"), ("camera.fill", "Camera"), ("gamecontroller.fill", "Games"),
    ]
}

/// A grid of icons that sits inside the right-click menu.
final class NoteIconGrid: NSView {
    private let pick: (String) -> Void
    private static let columns = 7, cell: CGFloat = 34, inset: CGFloat = 10

    init(current: String?, tint: NSColor, pick: @escaping (String) -> Void) {
        self.pick = pick
        let rows = (NoteIcons.all.count + Self.columns - 1) / Self.columns
        super.init(frame: NSRect(x: 0, y: 0, width: CGFloat(Self.columns) * Self.cell + Self.inset * 2, height: CGFloat(rows) * Self.cell + 8))
        for (i, icon) in NoteIcons.all.enumerated() {
            let button = IconButton(frame: NSRect(x: Self.inset + CGFloat(i % Self.columns) * Self.cell, y: 4 + CGFloat(i / Self.columns) * Self.cell, width: Self.cell, height: Self.cell))
            button.image = NSImage(systemSymbolName: icon.symbol, accessibilityDescription: icon.name)?.withSymbolConfiguration(.init(pointSize: 15, weight: .medium))
            button.isBordered = false; button.imagePosition = .imageOnly; button.contentTintColor = tint
            button.toolTip = icon.name; button.setAccessibilityLabel(icon.name)
            button.tag = i; button.target = self; button.action = #selector(chosen)
            button.isCurrent = icon.symbol == current
            addSubview(button)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    @objc private func chosen(_ sender: NSButton) {
        var top = enclosingMenuItem?.menu
        while let parent = top?.supermenu { top = parent }
        top?.cancelTracking()
        let symbol = NoteIcons.all[sender.tag].symbol
        // Let the menu finish closing before the list is rebuilt.
        DispatchQueue.main.async { [pick] in pick(symbol) }
    }
}

private final class IconButton: NSButton {
    var isCurrent = false { didSet { needsDisplay = true } }
    private var isHovered = false { didSet { needsDisplay = true } }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func draw(_ dirty: NSRect) {
        if isCurrent || isHovered {
            (isCurrent ? NSColor.systemPurple.withAlphaComponent(0.35) : NSColor.labelColor.withAlphaComponent(0.12)).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 8, yRadius: 8).fill()
        }
        super.draw(dirty)
    }
}
