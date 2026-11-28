import AppKit

/// Every fullscreen Space has physical-edge corners and separate menu-reveal
/// corners. Neither set is borrowed from the currently visible Space.
enum FullscreenSpaceCornerPlan {
    enum Role: Hashable { case edge, menu }
    struct SpaceKey: Hashable {
        let displayID: CGDirectDisplayID
        let spaceID: UInt64
    }
    struct Key: Hashable {
        let displayID: CGDirectDisplayID
        let spaceID: UInt64
        let corner: ScreenCorner
        var role: Role = .edge
    }
    struct Placement: Equatable {
        let key: Key
        let screenFrame: NSRect
        let windowFrame: NSRect
        let isVisible: Bool
    }

    /// While the pointer still hovers at the top, a missing global menu snapshot
    /// may mean its Space is sliding away. Preserve that Space's menu corners.
    static func pointerIsOverMenu(_ pointer: CGPoint, screenFrame: CGRect, inset: CGFloat) -> Bool {
        inset > 0 && pointer.x >= screenFrame.minX && pointer.x <= screenFrame.maxX &&
            pointer.y >= screenFrame.maxY - inset && pointer.y <= screenFrame.maxY
    }

    static func retainedMenuInset(previous: CGFloat, observed: CGFloat, pointerNearMenu: Bool) -> CGFloat {
        if observed > 0 { return observed }
        return pointerNearMenu ? previous : 0
    }

    static func placements(spaces: [CGDirectDisplayID: [UInt64]], frames: [CGDirectDisplayID: NSRect],
                           corners: Set<ScreenCorner>, size: CGFloat,
                           menuInsets: [SpaceKey: CGFloat] = [:]) -> [Placement] {
        var result: [Placement] = []
        for displayID in frames.keys.sorted() {
            guard let physicalFrame = frames[displayID] else { continue }
            for spaceID in Set(spaces[displayID] ?? []).sorted() {
                let inset = min(max(menuInsets[SpaceKey(displayID: displayID, spaceID: spaceID)] ?? 0, 0), physicalFrame.height)
                let menuFrame = NSRect(x: physicalFrame.minX, y: physicalFrame.minY,
                                       width: physicalFrame.width, height: physicalFrame.height - inset)
                for corner in ScreenCorner.allCases where corners.contains(corner) {
                    let edgeKey = Key(displayID: displayID, spaceID: spaceID, corner: corner)
                    result.append(Placement(key: edgeKey, screenFrame: physicalFrame,
                        windowFrame: NSRect(origin: CornerGeometry.windowOrigin(in: physicalFrame, corner: corner, cornerSize: size),
                                            size: NSSize(width: size, height: size)), isVisible: true))
                    if corner == .topLeft || corner == .topRight {
                        let menuKey = Key(displayID: displayID, spaceID: spaceID, corner: corner, role: .menu)
                        result.append(Placement(key: menuKey, screenFrame: menuFrame,
                            windowFrame: NSRect(origin: CornerGeometry.windowOrigin(in: menuFrame, corner: corner, cornerSize: size),
                                                size: NSSize(width: size, height: size)), isVisible: inset > 0))
                    }
                }
            }
        }
        return result
    }
}
