import CoreGraphics
import Testing
@testable import PhDProjectManager

struct PanelPlacementTests {
    /// Visible area of a 1440 × 875 display after system insets.
    let area = CGRect(x: 0, y: 25, width: 1440, height: 875)
    let size = CGSize(width: 340, height: 400)
    let m = PanelPlacement.margin

    @Test func cornerDefaultsSitAtMargin() {
        let tr = PanelPlacement.at(.topRight).frame(size: size, in: area)
        #expect(tr.maxX == area.maxX - m && tr.maxY == area.maxY - m)
        let bl = PanelPlacement.at(.bottomLeft).frame(size: size, in: area)
        #expect(bl.minX == area.minX + m && bl.minY == area.minY + m)
    }

    @Test func dropInMiddleKeepsExactPosition() {
        // Place in the upper-left quadrant.
        let dropped = CGRect(x: 300, y: 450, width: size.width, height: size.height)
        let p = PanelPlacement.from(frame: dropped, in: area)
        #expect(p.corner == .topLeft)
        #expect(p.frame(size: size, in: area) == dropped)
    }

    @Test func dropNearEdgeSnapsToMargin() {
        // Both edges are within snapping distance.
        let dropped = CGRect(x: area.maxX - size.width - 10, y: area.minY + 30, width: size.width, height: size.height)
        let p = PanelPlacement.from(frame: dropped, in: area)
        #expect(p == PanelPlacement.at(.bottomRight))
    }

    @Test func draggedPastScreenEdgeIsClampedBack() {
        let dropped = CGRect(x: area.maxX - 100, y: area.maxY - 50, width: size.width, height: size.height)
        let p = PanelPlacement.from(frame: dropped, in: area)
        #expect(p == PanelPlacement.at(.topRight))
    }

    @Test func growsAwayFromAnchoredCorner() {
        let p = PanelPlacement(corner: .bottomLeft, offsetX: 200, offsetY: 120)
        let small = p.frame(size: CGSize(width: 340, height: 300), in: area)
        let tall = p.frame(size: CGSize(width: 340, height: 500), in: area)
        #expect(small.minY == tall.minY)            // The lower edge stays anchored as content grows.
        #expect(tall.maxY > small.maxY)
    }

    @Test func staysInsideSmallerScreen() {
        // Keep saved positions visible on a smaller screen.
        let p = PanelPlacement(corner: .topLeft, offsetX: 1300, offsetY: 700)
        let small = CGRect(x: 0, y: 0, width: 1024, height: 700)
        let f = p.frame(size: size, in: small)
        #expect(small.contains(f))
    }
}
