import AppKit
import SwiftData
import SwiftUI
import Testing
@testable import PhDProjectManager

@MainActor
struct PanelSizingTests {
    /// 面板放进真实的 NSHostingView 后，应上报内容高度，让窗口贴合内容
    @Test func hostingViewReportsContentSize() async throws {
        let container = try Persistence.makeInMemoryContainer()
        var reported: [CGSize] = []
        let root = DesktopPanelView(onSizeChange: { reported.append($0) })
            .environment(AppState.shared)
            .modelContainer(container)
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 200),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        hosting.frame = NSRect(x: 0, y: 0, width: 340, height: 200)
        window.contentView = hosting
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        for _ in 0..<20 where !reported.contains(where: { $0.height > 0 }) {
            hosting.layoutSubtreeIfNeeded()
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let size = try #require(reported.last(where: { $0.height > 0 }), "没有上报非零尺寸：\(reported)")
        #expect(size.width == 340)
        #expect(size.height > 250, "高度 \(size.height)")
    }
}
