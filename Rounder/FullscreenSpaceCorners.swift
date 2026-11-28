import AppKit

/// Independent windows travel with their fullscreen Space, including while it
/// is inactive or halfway through a swipe. Screen-pinned overlays remain a
/// separate user preference and fallback when explicit membership is unavailable.
final class FullscreenSpaceCorners {
    struct Configuration {
        var radius: CGFloat
        var style: CornerCutoutStyle
        var color: NSColor
        var gaming: Bool
        var speed: Double
        var corners: Set<ScreenCorner>
        var displayIDs: Set<CGDirectDisplayID>
        var excludeMenuBar: Bool
    }
    private struct Entry {
        let window: CornerOverlayWindow
        let membership: DesktopSpaceMembership
    }
    private var configuration: Configuration?
    private var entries: [FullscreenSpaceCornerPlan.Key: Entry] = [:]
    private var currentSpaces: [CGDirectDisplayID: UInt64] = [:]
    private var menuInsets: [FullscreenSpaceCornerPlan.SpaceKey: CGFloat] = [:]
    private var lastPlan: [FullscreenSpaceCornerPlan.Placement]?
    var windows: [CornerOverlayWindow] { entries.values.map(\.window) }

    var displaysWithMenuCorners: Set<CGDirectDisplayID> {
        guard let configuration else { return [] }
        let topCorners = configuration.corners.intersection([.topLeft, .topRight])
        guard !topCorners.isEmpty else { return [] }
        return Set(currentSpaces.compactMap { id, spaceID in
            topCorners.allSatisfy { entries[.init(displayID: id, spaceID: spaceID, corner: $0, role: .menu)] != nil } ? id : nil
        })
    }

    var hasVisibleMenuCorners: Bool {
        entries.contains { key, entry in
            key.role == .menu && currentSpaces[key.displayID] == key.spaceID && entry.window.alphaValue > 0
        }
    }

    func configure(_ configuration: Configuration?, screens: [NSScreen]) {
        close()
        self.configuration = configuration
        refresh(screens: screens)
    }

    func refresh(screens: [NSScreen], verifyMembership: Bool = false) {
        guard let configuration,
              let snapshot = DisplaySpaceState.fullScreenSpaceSnapshot(screens: screens) else { return }
        let catalog = snapshot.spaces
        currentSpaces = snapshot.current
        let frames = Dictionary(uniqueKeysWithValues: screens.compactMap { screen -> (CGDirectDisplayID, NSRect)? in
            guard let id = screen.displayID, configuration.displayIDs.contains(id) else { return nil }
            return (id, screen.frame)
        })
        // Preserve windows for a temporarily missing display rather than treating
        // an incomplete WindowServer snapshot as fullscreen Spaces being deleted.
        guard Set(frames.keys).isSubset(of: Set(catalog.keys)) else { return }
        let size = CornerGeometry.cornerSize(radius: configuration.radius, style: configuration.style)
        let plan = FullscreenSpaceCornerPlan.placements(spaces: catalog, frames: frames,
                                                       corners: configuration.corners, size: size, menuInsets: menuInsets)
        guard verifyMembership || plan != lastPlan else { return }
        var updated: [FullscreenSpaceCornerPlan.Key: Entry] = [:]
        for placement in plan {
            let key = placement.key
            if let entry = entries[key] {
                entry.window.updatePlacement(in: placement.screenFrame)
                entry.window.alphaValue = placement.isVisible ? 1 : 0
                if verifyMembership { entry.membership.attach(entry.window, spaceID: key.spaceID) }
                updated[key] = entry
            } else {
                let window = CornerOverlayWindow(corner: placement.windowFrame.origin, size: size,
                    radius: configuration.radius, color: configuration.color,
                    cutoutStyle: configuration.style, cornerType: key.corner.drawingCorner)
                window.overlayDisplayID = key.displayID
                window.alphaValue = placement.isVisible ? 1 : 0
                window.level = .screenSaver
                // No canJoinAllSpaces or transient: these corners belong to this
                // fullscreen Space, and must not vanish mid-gesture.
                window.collectionBehavior = [.stationary, .ignoresCycle, .fullScreenAuxiliary]
                window.setGamingMode(configuration.gaming, speed: configuration.speed, baseHue: key.corner.gamingBaseHue)
                let membership = DesktopSpaceMembership()
                if membership.attach(window, spaceID: key.spaceID) {
                    updated[key] = Entry(window: window, membership: membership)
                } else {
                    window.prepareForClose()
                    window.close()
                }
            }
        }
        for (key, entry) in entries where updated[key] == nil {
            entry.window.prepareForClose()
            entry.window.close()
        }
        entries = updated
        // Failed attachments are retried on the next settled Space notification,
        // not by recreating failed windows on every monitor tick.
        lastPlan = plan
        let validSpaces = Set(plan.map { FullscreenSpaceCornerPlan.SpaceKey(displayID: $0.key.displayID, spaceID: $0.key.spaceID) })
        menuInsets = menuInsets.filter { validSpaces.contains($0.key) }
    }

    func observeMenus(_ windows: [[String: Any]], screens: [NSScreen], pointer: CGPoint) {
        guard let configuration, configuration.excludeMenuBar, let primary = screens.first else { return }
        let bounds = Dictionary(uniqueKeysWithValues: screens.compactMap { screen -> (CGDirectDisplayID, CGRect)? in
            guard let id = screen.displayID else { return nil }
            return (id, CGRect(x: screen.frame.minX, y: primary.frame.maxY - screen.frame.maxY,
                              width: screen.frame.width, height: screen.frame.height))
        })
        let visible = FullscreenMenuCorners.visibleInsets(windows: windows, screens: bounds)
        for screen in screens {
            guard let id = screen.displayID, let spaceID = currentSpaces[id],
                  configuration.displayIDs.contains(id) else { continue }
            let key = FullscreenSpaceCornerPlan.SpaceKey(displayID: id, spaceID: spaceID)
            let inset = FullscreenSpaceCornerPlan.retainedMenuInset(previous: menuInsets[key] ?? 0,
                observed: visible[id] ?? 0,
                pointerNearMenu: FullscreenSpaceCornerPlan.pointerIsOverMenu(pointer, screenFrame: screen.frame, inset: menuInsets[key] ?? 0))
            guard menuInsets[key] != inset else { continue }
            menuInsets[key] = inset
            let frame = NSRect(x: screen.frame.minX, y: screen.frame.minY,
                               width: screen.frame.width, height: screen.frame.height - inset)
            // Only the current fullscreen Space's windows follow its menu.
            // Inactive Spaces keep their own last-known menu geometry.
            for (entryKey, entry) in entries where entryKey.displayID == id && entryKey.spaceID == spaceID && entryKey.role == .menu {
                entry.window.updatePlacement(in: frame)
                entry.window.alphaValue = inset > 0 ? 1 : 0
            }
            lastPlan = nil
        }
    }

    func updateGeometry(radius: CGFloat, style: CornerCutoutStyle) {
        configuration?.radius = radius
        configuration?.style = style
        for window in windows { window.updateGeometry(radius: radius, cutoutStyle: style) }
        lastPlan = nil
    }

    func close() {
        for entry in entries.values { entry.window.prepareForClose(); entry.window.close() }
        entries = [:]
        configuration = nil
        lastPlan = nil
        currentSpaces = [:]
        menuInsets = [:]
    }
}
