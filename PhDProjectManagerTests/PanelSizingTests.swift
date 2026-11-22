import AppKit
import Testing
@testable import PhDProjectManager

struct PanelSizingTests {
    @Test(arguments: [CGRect(x: 0, y: 0, width: 1440, height: 875),
                      CGRect(x: -900, y: 40, width: 900, height: 500)])
    func alignedPairFitsVisibleArea(_ area: CGRect) {
        for corner in PanelCorner.allCases {
            func frame(_ kind: DesktopWidget) -> CGRect {
                let placement = kind.alignedPlacement(at: .at(corner), in: area, unit: 170)
                return placement.frame(size: kind.size(in: area, unit: 170), in: area)
            }
            let week = frame(.week)
            let today = frame(.today)
            #expect(week.minY == today.minY && week.height == today.height)
            #expect(abs(today.minX - week.maxX - 12) < 0.01)
            #expect(area.contains(week) && area.contains(today))
            if area.width == 1440 {
                #expect(week.size == CGSize(width: 716, height: 534))
                #expect(today.size == CGSize(width: 352, height: 534))
            }
        }
    }
}
