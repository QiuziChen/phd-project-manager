import AppKit
import SwiftUI

enum PanelCorner: String, CaseIterable, Identifiable {
    case topRight, bottomRight, topLeft, bottomLeft
    var id: Self { self }

    var title: String {
        switch self {
        case .topRight: return L10n.text("Top Right")
        case .bottomRight: return L10n.text("Bottom Right")
        case .topLeft: return L10n.text("Top Left")
        case .bottomLeft: return L10n.text("Bottom Left")
        }
    }

    var isRight: Bool { self == .topRight || self == .bottomRight }
    var isTop: Bool { self == .topRight || self == .topLeft }

    init(isRight: Bool, isTop: Bool) {
        switch (isRight, isTop) {
        case (true, true): self = .topRight
        case (true, false): self = .bottomRight
        case (false, true): self = .topLeft
        case (false, false): self = .bottomLeft
        }
    }
}

enum PanelLayer: String, CaseIterable, Identifiable {
    /// Below desktop icons and transparent to mouse events.
    case wallpaper
    /// Above desktop icons and below regular windows.
    case aboveIcons
    var id: Self { self }

    var title: String {
        switch self {
        case .wallpaper: return L10n.text("Wallpaper (click-through)")
        case .aboveIcons: return L10n.text("Desktop (interactive)")
        }
    }

    var isInteractive: Bool { self == .aboveIcons }

    var windowLevel: NSWindow.Level {
        switch self {
        case .wallpaper: return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        case .aboveIcons: return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        }
    }
}

/// Offsets from the nearest visible screen corner survive resolution changes.
struct PanelPlacement: Equatable {
    static let margin: CGFloat = 24
    /// Snap to the standard margin within this distance.
    static let snapDistance: CGFloat = 16

    var corner: PanelCorner
    /// Distance from the left or right edge.
    var offsetX: CGFloat
    /// Distance from the top or bottom edge.
    var offsetY: CGFloat

    static func at(_ corner: PanelCorner) -> PanelPlacement {
        PanelPlacement(corner: corner, offsetX: margin, offsetY: margin)
    }

    /// Clamp the frame to the visible area.
    func frame(size: CGSize, in area: CGRect) -> CGRect {
        let w = min(size.width, area.width)
        let h = min(size.height, area.height)
        let x = corner.isRight ? area.maxX - w - offsetX : area.minX + offsetX
        let y = corner.isTop ? area.maxY - h - offsetY : area.minY + offsetY
        return CGRect(
            x: min(max(x, area.minX), area.maxX - w),
            y: min(max(y, area.minY), area.maxY - h),
            width: w,
            height: h
        )
    }

    /// Anchor a dropped panel to the nearest corner and snap its margins.
    static func from(frame: CGRect, in area: CGRect) -> PanelPlacement {
        let corner = PanelCorner(isRight: frame.midX > area.midX, isTop: frame.midY > area.midY)
        let dx = corner.isRight ? area.maxX - frame.maxX : frame.minX - area.minX
        let dy = corner.isTop ? area.maxY - frame.maxY : frame.minY - area.minY
        return PanelPlacement(corner: corner, offsetX: snap(dx), offsetY: snap(dy))
    }

    /// Record a frame exactly (no margin snapping), anchored to the quadrant's corner.
    static func exact(frame: CGRect, in area: CGRect) -> PanelPlacement {
        let corner = PanelCorner(isRight: frame.midX > area.midX, isTop: frame.midY > area.midY)
        let dx = corner.isRight ? area.maxX - frame.maxX : frame.minX - area.minX
        let dy = corner.isTop ? area.maxY - frame.maxY : frame.minY - area.minY
        return PanelPlacement(corner: corner, offsetX: max(0, dx), offsetY: max(0, dy))
    }

    private static func snap(_ value: CGFloat) -> CGFloat {
        value < margin + snapDistance ? margin : value.rounded()
    }
}

/// Accept the first click even when the application is inactive.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Widget kinds

enum DesktopWidget: String, CaseIterable {
    case week, today, projects

    static let gap: CGFloat = 12
    static let defaultUnit: CGFloat = 170

    var title: String {
        switch self {
        case .week: return L10n.text("Week")
        case .today: return L10n.text("Today")
        case .projects: return L10n.text("Projects")
        }
    }

    var visibilityKey: String {
        switch self {
        case .week: return Keys.panelShowWeek
        case .today: return Keys.panelShowToday
        case .projects: return Keys.panelShowProjects
        }
    }

    /// Grid footprint in widget units (columns × rows).
    var columns: CGFloat { self == .today ? 2 : 4 }
    var rows: CGFloat { 3 }

    /// Effective unit side: the preferred unit, shrunk so a 4 + 2 column row and 3 rows fit the screen.
    static func side(in area: CGRect, unit: CGFloat) -> CGFloat {
        let margin = PanelPlacement.margin
        return max(1, min(unit, (area.width - 2 * margin - 5 * gap) / 6,
                          (area.height - 2 * margin - 2 * gap) / 3))
    }

    func size(in area: CGRect, unit: CGFloat) -> CGSize {
        let side = Self.side(in: area, unit: unit)
        return CGSize(width: columns * side + (columns - 1) * Self.gap,
                      height: rows * side + (rows - 1) * Self.gap)
    }

    func alignedPlacement(at anchor: PanelPlacement, in area: CGRect, unit: CGFloat) -> PanelPlacement {
        var placed = anchor
        if self == .week && anchor.corner.isRight {
            placed.offsetX += DesktopWidget.today.size(in: area, unit: unit).width + Self.gap
        } else if self == .today && !anchor.corner.isRight {
            placed.offsetX += DesktopWidget.week.size(in: area, unit: unit).width + Self.gap
        }
        return placed
    }
}

enum WidgetAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }

    var title: String {
        switch self {
        case .system: return L10n.text("Match App")
        case .light: return L10n.text("Light")
        case .dark: return L10n.text("Dark")
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

// MARK: - Magnetic layout

/// Snaps a dragged widget the way macOS desktop widgets do: onto the widget grid (counted from either
/// screen edge) or flush against another widget with the standard gap, never overlapping another widget.
struct WidgetSnapper {
    var area: CGRect
    var unit: CGFloat
    var gap: CGFloat = DesktopWidget.gap
    var margin: CGFloat = PanelPlacement.margin

    func snap(_ frame: CGRect, avoiding others: [CGRect]) -> CGRect {
        let w = frame.width, h = frame.height
        let xs = candidates(low: area.minX + margin, high: area.maxX - margin - w, length: w,
                            others: others.map { ($0.minX, $0.maxX) })
        let ys = candidates(low: area.minY + margin, high: area.maxY - margin - h, length: h,
                            others: others.map { ($0.minY, $0.maxY) })
        let blocked = others.map { $0.insetBy(dx: -(gap - 0.5), dy: -(gap - 0.5)) }
        var best: CGRect?, bestDistance = CGFloat.infinity
        var nearest: CGRect?, nearestDistance = CGFloat.infinity   // ignoring overlap, for a full screen
        for x in xs {
            for y in ys {
                let rect = CGRect(x: x, y: y, width: w, height: h)
                let distance = hypot(x - frame.minX, y - frame.minY)
                if distance < nearestDistance { nearest = rect; nearestDistance = distance }
                if blocked.contains(where: { $0.intersects(rect) }) { continue }
                if distance < bestDistance { best = rect; bestDistance = distance }
            }
        }
        return best ?? nearest ?? clamped(frame)
    }

    private func candidates(low: CGFloat, high: CGFloat, length: CGFloat, others: [(CGFloat, CGFloat)]) -> [CGFloat] {
        guard high >= low else { return [low] }
        let pitch = DesktopWidget.side(in: area, unit: unit) + gap
        var values: [CGFloat] = []
        var v = low
        while v <= high + 0.5 { values.append(v); v += pitch }      // grid counted from the low edge
        v = high
        while v >= low - 0.5 { values.append(v); v -= pitch }      // grid counted from the high edge
        for (a, b) in others {                                       // next to / aligned with other widgets
            values += [b + gap, a - gap - length, a, b - length]
        }
        return values.filter { $0 >= low - 0.5 && $0 <= high + 0.5 }
    }

    private func clamped(_ frame: CGRect) -> CGRect {
        var f = frame
        f.origin.x = min(max(f.minX, area.minX), max(area.minX, area.maxX - f.width))
        f.origin.y = min(max(f.minY, area.minY), max(area.minY, area.maxY - f.height))
        return f
    }
}

// MARK: - Backdrop

/// Solid fill over the blur; its opacity is the "Background opacity" setting.
private final class WidgetFillView: NSView {
    var fillOpacity: CGFloat = 0.85 { didSet { updateColors() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { updateColors() }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer?.backgroundColor = (dark ? NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: fillOpacity)
                                       : NSColor(srgbRed: 0.98, green: 0.98, blue: 0.99, alpha: fillOpacity)).cgColor
        layer?.borderColor = (dark ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 0, alpha: 0.08)).cgColor
        layer?.borderWidth = 1
    }
}

/// Outline shown at the snap target while a widget is dragged.
@MainActor
private enum SnapGhost {
    private static var window: NSPanel?

    static func show(_ frame: CGRect, level: NSWindow.Level, below panel: NSWindow) {
        let ghost = window ?? make()
        ghost.level = level
        ghost.setFrame(frame, display: true)
        ghost.order(.below, relativeTo: panel.windowNumber)
    }

    static func hide() { window?.orderOut(nil) }

    private static func make() -> NSPanel {
        let ghost = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        ghost.isOpaque = false
        ghost.backgroundColor = .clear
        ghost.hasShadow = false
        ghost.ignoresMouseEvents = true
        ghost.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = DesktopPanelController.cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.backgroundColor = NSColor(white: 1, alpha: 0.16).cgColor
        view.layer?.borderColor = NSColor(white: 1, alpha: 0.55).cgColor
        view.layer?.borderWidth = 1.5
        ghost.contentView = view
        window = ghost
        return ghost
    }
}

// MARK: - Controller

/// Manages one desktop widget window: placement, magnetic dragging, appearance and visibility.
@MainActor
final class DesktopPanelController {
    static let week = DesktopPanelController(.week)
    static let today = DesktopPanelController(.today)
    static let projects = DesktopPanelController(.projects)
    static let all = [week, today, projects]

    static let cornerRadius: CGFloat = 22

    private let kind: DesktopWidget

    private init(_ kind: DesktopWidget) { self.kind = kind }

    static func start() {
        all.forEach { $0.observePreferences() }
    }

    private var panel: NSPanel?
    private var fillView: WidgetFillView?
    private var started = false
    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?
    private var dragTarget: CGRect?

    private var unit: CGFloat {
        let value = UserDefaults.standard.double(forKey: Keys.smallWidgetSize)
        return value > 0 ? value : DesktopWidget.defaultUnit
    }

    private var isVisible: Bool {
        let d = UserDefaults.standard
        return d.bool(forKey: Keys.panelEnabled) && d.bool(forKey: kind.visibilityKey)
    }

    private func observePreferences() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in self.apply() }
        }
        center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in self.reposition() }
        }
        apply()
    }

    /// Apply the current desktop preferences.
    func apply() {
        guard isVisible else {
            panel?.orderOut(nil)
            return
        }
        let defaults = UserDefaults.standard
        let panel = self.panel ?? makePanel()
        let layer = currentLayer
        if panel.level != layer.windowLevel { panel.level = layer.windowLevel }
        panel.ignoresMouseEvents = !layer.isInteractive
        let appearance = WidgetAppearance(rawValue: defaults.string(forKey: Keys.widgetAppearance) ?? "") ?? .system
        if panel.appearance?.name != appearance.nsAppearance?.name { panel.appearance = appearance.nsAppearance }
        fillView?.fillOpacity = min(1, max(0, defaults.double(forKey: Keys.panelOpacity)))
        reposition()
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private var currentLayer: PanelLayer {
        PanelLayer(rawValue: UserDefaults.standard.string(forKey: Keys.panelLayer) ?? "") ?? .aboveIcons
    }

    // MARK: Placement

    private func key(_ base: String) -> String { "\(base).\(kind.rawValue)" }

    private var hasSavedPlacement: Bool {
        UserDefaults.standard.string(forKey: key(Keys.panelCorner)) != nil
    }

    /// Where this widget sits in `area`: its saved placement, or the default layout.
    fileprivate func frame(in area: CGRect) -> CGRect {
        let size = kind.size(in: area, unit: unit)
        let d = UserDefaults.standard
        if let raw = d.string(forKey: key(Keys.panelCorner)), let corner = PanelCorner(rawValue: raw) {
            return PanelPlacement(corner: corner, offsetX: d.double(forKey: key(Keys.panelOffsetX)),
                                  offsetY: d.double(forKey: key(Keys.panelOffsetY))).frame(size: size, in: area)
        }
        switch kind {
        case .week, .today:
            return pairPlacement(in: area).frame(size: size, in: area)
        case .projects:
            // Below the week widget (above it when anchored to the bottom), wherever there is room.
            let week = Self.week.frame(in: area)
            let today = Self.today.frame(in: area)
            let corner = PanelCorner(rawValue: d.string(forKey: Keys.panelCorner) ?? "") ?? .topRight
            let y = corner.isTop ? week.minY - DesktopWidget.gap - size.height : week.maxY + DesktopWidget.gap
            let desired = CGRect(origin: CGPoint(x: week.minX, y: y), size: size)
            return WidgetSnapper(area: area, unit: unit).snap(desired, avoiding: [week, today])
        }
    }

    /// Default week + today pair, anchored to the shared corner (also migrates the old single panel).
    private func pairPlacement(in area: CGRect) -> PanelPlacement {
        let d = UserDefaults.standard
        let corner = PanelCorner(rawValue: d.string(forKey: Keys.panelCorner) ?? "") ?? .topRight
        let pairSize = CGSize(width: DesktopWidget.week.size(in: area, unit: unit).width
                              + DesktopWidget.today.size(in: area, unit: unit).width + DesktopWidget.gap,
                              height: kind.size(in: area, unit: unit).height)
        var anchor = PanelPlacement.at(corner)
        let savedX = d.object(forKey: Keys.panelOffsetX) == nil ? PanelPlacement.margin : d.double(forKey: Keys.panelOffsetX)
        let savedY = d.object(forKey: Keys.panelOffsetY) == nil ? PanelPlacement.margin : d.double(forKey: Keys.panelOffsetY)
        anchor.offsetX = min(max(PanelPlacement.margin, savedX), max(0, area.width - pairSize.width))
        anchor.offsetY = min(max(PanelPlacement.margin, savedY), max(0, area.height - pairSize.height))
        return kind.alignedPlacement(at: anchor, in: area, unit: unit)
    }

    private func save(_ frame: CGRect, in area: CGRect, screen: NSScreen?) {
        let placement = PanelPlacement.exact(frame: frame, in: area)
        let d = UserDefaults.standard
        d.set(placement.corner.rawValue, forKey: key(Keys.panelCorner))
        d.set(Double(placement.offsetX), forKey: key(Keys.panelOffsetX))
        d.set(Double(placement.offsetY), forKey: key(Keys.panelOffsetY))
        if let id = screen?.displayID { d.set(Int(id), forKey: key(Keys.panelScreen)) }
    }

    private var targetScreen: NSScreen? {
        let d = UserDefaults.standard
        let id = d.object(forKey: key(Keys.panelScreen)) as? Int ?? d.integer(forKey: Keys.panelScreen)
        return NSScreen.screens.first { Int($0.displayID ?? 0) == id } ?? NSScreen.screens.first
    }

    func reposition() {
        guard let panel, dragStartMouse == nil, let screen = targetScreen else { return }
        let frame = frame(in: screen.visibleFrame)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    /// Frames of the other visible widgets on `screen`, used for magnetic snapping.
    private func otherFrames(on screen: NSScreen) -> [CGRect] {
        Self.all.filter { $0 !== self && $0.isVisible }.compactMap { other in
            guard let window = other.panel, window.isVisible, window.screen == screen else { return nil }
            return window.frame
        }
    }

    /// Snap to a screen corner, then nudge clear of the other widgets.
    func snap(to corner: PanelCorner) {
        guard let screen = panel?.screen ?? targetScreen else { return }
        let area = screen.visibleFrame
        let desired = PanelPlacement.at(corner).frame(size: kind.size(in: area, unit: unit), in: area)
        let target = WidgetSnapper(area: area, unit: unit).snap(desired, avoiding: otherFrames(on: screen))
        panel?.setFrame(target, display: true, animate: true)
        save(target, in: area, screen: screen)
    }

    /// Reset every widget to the default layout at `corner`.
    static func align(at corner: PanelCorner) {
        let d = UserDefaults.standard
        for controller in all {
            for base in [Keys.panelCorner, Keys.panelOffsetX, Keys.panelOffsetY, Keys.panelScreen] {
                d.removeObject(forKey: controller.key(base))
            }
        }
        d.set(corner.rawValue, forKey: Keys.panelCorner)
        d.set(Double(PanelPlacement.margin), forKey: Keys.panelOffsetX)
        d.set(Double(PanelPlacement.margin), forKey: Keys.panelOffsetY)
        if let id = NSScreen.main?.displayID { d.set(Int(id), forKey: Keys.panelScreen) }
        all.forEach { $0.reposition() }
    }

    // MARK: Dragging

    func dragChanged() {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        if dragStartMouse == nil {
            dragStartMouse = mouse
            dragStartOrigin = panel.frame.origin
            panel.orderFrontRegardless()
            NSCursor.closedHand.push()
        }
        guard let startMouse = dragStartMouse, let startOrigin = dragStartOrigin else { return }
        panel.setFrameOrigin(NSPoint(x: startOrigin.x + mouse.x - startMouse.x,
                                     y: startOrigin.y + mouse.y - startMouse.y))

        // Show where the widget will land.
        let center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? targetScreen else { return }
        let target = WidgetSnapper(area: screen.visibleFrame, unit: unit)
            .snap(CGRect(origin: panel.frame.origin, size: kind.size(in: screen.visibleFrame, unit: unit)),
                  avoiding: otherFrames(on: screen))
        dragTarget = target
        SnapGhost.show(target, level: panel.level, below: panel)
    }

    func dragEnded() {
        guard let panel, dragStartMouse != nil else { return }
        dragStartMouse = nil
        dragStartOrigin = nil
        NSCursor.pop()
        SnapGhost.hide()

        let center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? targetScreen else { return }
        let area = screen.visibleFrame
        let target = dragTarget ?? WidgetSnapper(area: area, unit: unit)
            .snap(panel.frame, avoiding: otherFrames(on: screen))
        dragTarget = nil
        if panel.frame != target { panel.setFrame(target, display: true, animate: true) }
        save(target, in: area, screen: screen)
    }

    // MARK: Window

    private func makePanel() -> NSPanel {
        let size = kind.size(in: targetScreen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900), unit: unit)
        // Not a non-activating panel: a click on a widget activates the app, so opening the main
        // window from a widget is a normal user-initiated activation.
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isExcludedFromWindowsMenu = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.wantsLayer = true
        container.layer?.cornerRadius = Self.cornerRadius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true

        let blur = NSVisualEffectView(frame: container.bounds)
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.autoresizingMask = [.width, .height]
        container.addSubview(blur)

        let fill = WidgetFillView(frame: container.bounds)
        fill.layer?.cornerRadius = Self.cornerRadius
        fill.layer?.cornerCurve = .continuous
        fill.autoresizingMask = [.width, .height]
        container.addSubview(fill)

        let kind = self.kind
        let root = DesktopPanelView(kind: kind,
                                    onDragChanged: { [weak self] in self?.dragChanged() },
                                    onDragEnded: { [weak self] in self?.dragEnded() },
                                    onSnap: { [weak self] in self?.snap(to: $0) })
        .environment(AppState.shared)
        .appLanguage()
        .modelContainer(Persistence.container)
        let hosting = FirstMouseHostingView(rootView: root)
        hosting.sizingOptions = []
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)

        panel.contentView = container
        self.panel = panel
        self.fillView = fill
        return panel
    }
}

private extension NSScreen {
    var displayID: UInt32? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
