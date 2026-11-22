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
}

enum PanelLayer: String, CaseIterable, Identifiable {
    /// 紧贴壁纸、在桌面图标之下，鼠标点击穿透
    case wallpaper
    /// 在桌面图标之上、普通窗口之下，可以点击
    case aboveIcons
    var id: Self { self }

    var title: String {
        switch self {
        case .wallpaper: return "壁纸层（不可点击）"
        case .aboveIcons: return "桌面图标之上（可点击）"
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

/// 负责桌面面板窗口：创建、层级、位置、显示 / 隐藏。内容由 DesktopPanelView 绘制。
@MainActor
final class DesktopPanelController {
    static let shared = DesktopPanelController()

    private var panel: NSPanel?
    private var effectView: NSVisualEffectView?
    private var contentSize = CGSize(width: 340, height: 200)
    private var started = false

    private let margin: CGFloat = 24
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
        let layer = PanelLayer(rawValue: defaults.string(forKey: Keys.panelLayer) ?? "") ?? .wallpaper
        if panel.level != layer.windowLevel { panel.level = layer.windowLevel }
        panel.ignoresMouseEvents = !layer.isInteractive
        effectView?.alphaValue = min(1, max(0.2, defaults.double(forKey: Keys.panelOpacity)))
        reposition()
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func resize(to size: CGSize) {
        guard size.width > 0, size.height > 0, size != contentSize else { return }
        contentSize = size
        reposition()
    }

    func reposition() {
        guard let panel, let screen = NSScreen.screens.first else { return }
        let area = screen.visibleFrame
        let corner = PanelCorner(rawValue: UserDefaults.standard.string(forKey: Keys.panelCorner) ?? "") ?? .topRight
        let w = contentSize.width, h = min(contentSize.height, area.height - 2 * margin)
        let x: CGFloat
        let y: CGFloat
        switch corner {
        case .topRight: x = area.maxX - w - margin; y = area.maxY - h - margin
        case .bottomRight: x = area.maxX - w - margin; y = area.minY + margin
        case .topLeft: x = area.minX + margin; y = area.maxY - h - margin
        case .bottomLeft: x = area.minX + margin; y = area.minY + margin
        }
        let frame = NSRect(x: x, y: y, width: w, height: h)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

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

        let root = DesktopPanelView { size in
            DesktopPanelController.shared.resize(to: size)
        }
        .environment(AppState.shared)
        .modelContainer(Persistence.container)
        let hosting = NSHostingView(rootView: root)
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
