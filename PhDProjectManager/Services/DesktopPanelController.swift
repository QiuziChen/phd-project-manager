import AppKit
import SwiftUI

enum PanelCorner: String, CaseIterable, Identifiable {
    case topRight, bottomRight, topLeft, bottomLeft
    var id: Self { self }

    var title: String {
        switch self {
        case .topRight: return "右上"
        case .bottomRight: return "右下"
        case .topLeft: return "左上"
        case .bottomLeft: return "左下"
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
    /// 紧贴壁纸、在桌面图标之下，鼠标点击穿透
    case wallpaper
    /// 在桌面图标之上、普通窗口之下（与系统小组件相同），可拖动、可点击
    case aboveIcons
    var id: Self { self }

    var title: String {
        switch self {
        case .wallpaper: return "壁纸层（点击穿透，不能拖动）"
        case .aboveIcons: return "桌面层（可拖动、可点击）"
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

/// 面板位置：相对最近的屏幕角落的偏移。内容变高时面板从该角向内生长，换分辨率也不会跑出屏幕。
struct PanelPlacement: Equatable {
    static let margin: CGFloat = 24
    /// 松手时距离标准边距小于这个值就吸附过去
    static let snapDistance: CGFloat = 16

    var corner: PanelCorner
    /// 距离角落所在竖边（左或右）的距离
    var offsetX: CGFloat
    /// 距离角落所在横边（上或下）的距离
    var offsetY: CGFloat

    static func at(_ corner: PanelCorner) -> PanelPlacement {
        PanelPlacement(corner: corner, offsetX: margin, offsetY: margin)
    }

    /// 在可用区域内的窗口位置（总会被限制在区域内）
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

    /// 根据拖放后的窗口位置计算：取面板中心所在象限的角落，并把贴近边距的偏移吸附到标准边距
    static func from(frame: CGRect, in area: CGRect) -> PanelPlacement {
        let corner = PanelCorner(isRight: frame.midX > area.midX, isTop: frame.midY > area.midY)
        let dx = corner.isRight ? area.maxX - frame.maxX : frame.minX - area.minX
        let dy = corner.isTop ? area.maxY - frame.maxY : frame.minY - area.minY
        return PanelPlacement(corner: corner, offsetX: snap(dx), offsetY: snap(dy))
    }

    private static func snap(_ value: CGFloat) -> CGFloat {
        value < margin + snapDistance ? margin : value.rounded()
    }
}

/// 让面板在应用未激活时也能直接响应第一次点击 / 拖动
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// 负责桌面面板窗口：创建、层级、位置、拖动、显示 / 隐藏。内容由 DesktopPanelView 绘制。
@MainActor
final class DesktopPanelController {
    static let shared = DesktopPanelController()

    private var panel: NSPanel?
    private var effectView: NSVisualEffectView?
    private var contentSize = CGSize(width: 340, height: 200)
    private var started = false

    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?

    private let cornerRadius: CGFloat = 16

    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in DesktopPanelController.shared.apply() }
        }
        center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in DesktopPanelController.shared.reposition() }
        }
        apply()
    }

    /// 根据设置更新面板
    func apply() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: Keys.panelEnabled) else {
            panel?.orderOut(nil)
            return
        }
        let panel = self.panel ?? makePanel()
        let layer = currentLayer
        if panel.level != layer.windowLevel { panel.level = layer.windowLevel }
        panel.ignoresMouseEvents = !layer.isInteractive
        effectView?.alphaValue = min(1, max(0.2, defaults.double(forKey: Keys.panelOpacity)))
        reposition()
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private var currentLayer: PanelLayer {
        PanelLayer(rawValue: UserDefaults.standard.string(forKey: Keys.panelLayer) ?? "") ?? .aboveIcons
    }

    // MARK: - 位置

    private var placement: PanelPlacement {
        let d = UserDefaults.standard
        let corner = PanelCorner(rawValue: d.string(forKey: Keys.panelCorner) ?? "") ?? .topRight
        return PanelPlacement(
            corner: corner,
            offsetX: CGFloat(d.double(forKey: Keys.panelOffsetX)),
            offsetY: CGFloat(d.double(forKey: Keys.panelOffsetY))
        )
    }

    private func save(_ placement: PanelPlacement, screen: NSScreen?) {
        let d = UserDefaults.standard
        d.set(placement.corner.rawValue, forKey: Keys.panelCorner)
        d.set(Double(placement.offsetX), forKey: Keys.panelOffsetX)
        d.set(Double(placement.offsetY), forKey: Keys.panelOffsetY)
        if let id = screen?.displayID { d.set(Int(id), forKey: Keys.panelScreen) }
    }

    /// 面板所在屏幕：记住的显示器；断开后回到主屏幕
    private var targetScreen: NSScreen? {
        let id = UserDefaults.standard.integer(forKey: Keys.panelScreen)
        return NSScreen.screens.first { Int($0.displayID ?? 0) == id } ?? NSScreen.screens.first
    }

    private func resize(to size: CGSize) {
        guard size.width > 0, size.height > 0, size != contentSize else { return }
        contentSize = size
        reposition()
    }

    func reposition() {
        guard let panel, dragStartMouse == nil, let screen = targetScreen else { return }
        let frame = placement.frame(size: contentSize, in: screen.visibleFrame)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    /// 贴靠到某个角落（设置页和右键菜单使用）
    func snap(to corner: PanelCorner) {
        save(.at(corner), screen: panel?.screen ?? targetScreen)
    }

    // MARK: - 拖动

    func dragChanged() {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        if dragStartMouse == nil {
            dragStartMouse = mouse
            dragStartOrigin = panel.frame.origin
            panel.alphaValue = 0.9
            NSCursor.closedHand.push()
        }
        guard let startMouse = dragStartMouse, let startOrigin = dragStartOrigin else { return }
        panel.setFrameOrigin(NSPoint(x: startOrigin.x + mouse.x - startMouse.x,
                                     y: startOrigin.y + mouse.y - startMouse.y))
    }

    func dragEnded() {
        guard let panel, dragStartMouse != nil else { return }
        dragStartMouse = nil
        dragStartOrigin = nil
        panel.alphaValue = 1
        NSCursor.pop()

        let center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? targetScreen else { return }
        let area = screen.visibleFrame
        let newPlacement = PanelPlacement.from(frame: panel.frame, in: area)
        let target = newPlacement.frame(size: contentSize, in: area)
        if panel.frame != target { panel.setFrame(target, display: true, animate: true) }
        save(newPlacement, screen: screen)
    }

    // MARK: - 菜单操作

    func hide() {
        UserDefaults.standard.set(false, forKey: Keys.panelEnabled)
    }

    func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }

    // MARK: - 窗口

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isExcludedFromWindowsMenu = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        // 圆角容器：底层是透出壁纸的毛玻璃（透明度可调），上层是 SwiftUI 内容（始终不透明）
        let container = NSView(frame: NSRect(origin: .zero, size: contentSize))
        container.wantsLayer = true
        container.layer?.cornerRadius = cornerRadius
        container.layer?.masksToBounds = true

        let effect = NSVisualEffectView(frame: container.bounds)
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.autoresizingMask = [.width, .height]
        container.addSubview(effect)

        let root = DesktopPanelView(
            onSizeChange: { DesktopPanelController.shared.resize(to: $0) },
            onDragChanged: { DesktopPanelController.shared.dragChanged() },
            onDragEnded: { DesktopPanelController.shared.dragEnded() }
        )
        .environment(AppState.shared)
        .modelContainer(Persistence.container)
        let hosting = FirstMouseHostingView(rootView: root)
        hosting.sizingOptions = []
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)

        panel.contentView = container
        self.panel = panel
        self.effectView = effect
        return panel
    }
}

private extension NSScreen {
    var displayID: UInt32? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
