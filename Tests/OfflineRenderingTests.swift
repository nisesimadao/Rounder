import AppKit
import QuartzCore

// No NSApplication.shared, windows, display links, screen queries or Space API
// mutations. Every clock and snapshot is injected; CALayers stay offscreen.
enum RounderAppConstants { static let cornerSizePadding: CGFloat = 0.01 }

@MainActor
final class RecordingAttachment: OverlayAttachmentWindow {
    var history: [NSWindow.CollectionBehavior] = []
    var collectionBehavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary] {
        didSet { history.append(collectionBehavior) }
    }
    var level = NSWindow.Level(rawValue: 1000)
}

@main
struct OfflineRenderingTests {
    @MainActor static func main() {
        var failures: [String] = []
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { failures.append(message) }
        }
        check(NSApp == nil, "Tests must not initialize an application")
        let clock = OverlayFrameClock(automaticallyStart: false)
        var appearance = MenuBarBackgroundAppearance()
        for color in [NSColor.black, .white, .red, .blue, NSColor(srgbRed: 0.2, green: 0.6, blue: 0.4, alpha: 0.5)] {
            appearance.cornerColor = color
            check(appearance.backgroundColor.isEqual(color), "Normal menu strip must use the corner color, including alpha")
            check(appearance.isOpaque == (color.alphaComponent >= 1), "Window opacity must match the selected color")
            appearance.gaming = true
            check(appearance.isOpaque, "Gaming's rainbow remains opaque")
            appearance.gaming = false
            check(appearance.backgroundColor.isEqual(color), "Leaving Gaming Mode must restore the selected corner color")
        }
        let gradient = CAGradientLayer()
        GamingGlowClock.addRainbowAnimation(to: gradient, baseHue: 0, speed: 2, menuBar: true)
        let animation = gradient.animation(forKey: "rainbow") as? CAKeyframeAnimation
        check(animation?.duration == 1.5, "Gaming speed must retain its original behavior")
        if let colors = animation?.values as? [[CGColor]] {
            for (index, frame) in colors.enumerated() {
                let expected = GamingGlowClock.gradientColors(baseHue: 0, phase: Double(index) / Double(GamingGlowClock.steps))
                    .map { GamingGlowClock.menuBarColor($0).components }
                check(frame.map(\.components) == expected, "The existing gaming palette must remain unchanged")
            }
        } else { check(false, "Gaming must retain its existing rainbow animation") }
        gradient.removeAllAnimations()
        var sampleCount = 0, deliveryCount = 0, hover = false, snapshotAvailable = true
        let tracking = FullscreenMenuTracking(clock: clock, snapshot: {
            sampleCount += 1
            return snapshotAvailable ? [] : nil
        })
        tracking.shouldSample = { hover }
        tracking.onSnapshot = { _ in deliveryCount += 1 }
        tracking.setEnabled(true)
        tracking.setEnabled(true)
        clock.advance(to: 100)
        check(sampleCount == 1 && deliveryCount == 1, "Discover an already visible fullscreen menu without requiring pointer hover")
        hover = true
        check(clock.observerCount == 1, "Repeated enabling must not create duplicate trackers")
        for frame in 1...120 { clock.advance(to: 101 + Double(frame) / 120) }
        check(sampleCount == 121 && deliveryCount == 121, "Menu tracking must run at 120 simulated frames, without a 10 fps cap")
        hover = false
        clock.advance(to: 103)
        check(sampleCount == 121, "No window scan is needed away from the menu")
        hover = true; snapshotAvailable = false
        clock.advance(to: 104)
        check(deliveryCount == 121, "A failed metadata query must not hide the current menu")
        tracking.setEnabled(false)
        clock.advance(to: 105)
        check(sampleCount == 122 && clock.observerCount == 0, "Leaving fullscreen must stop the fast sampler")
        let screen = CGRect(x: -1920, y: -100, width: 1920, height: 1080)
        check(FullscreenMenuCorners.pointerIsNearMenu(CGPoint(x: -1000, y: 970), screenFrame: screen), "Pointer gating must support displaced displays")
        check(!FullscreenMenuCorners.pointerIsNearMenu(CGPoint(x: 100, y: 970), screenFrame: screen), "Another display's pointer must not trigger a scan")
        check(!FullscreenMenuCorners.pointerIsNearMenu(CGPoint(x: -1000, y: 100), screenFrame: screen), "Interior pointers must not trigger a scan")

        // The active desktop is ordinary, but two inactive fullscreen Spaces
        // still need corners prepared before the gesture starts.
        let catalogs: [[String: Any]] = [
            ["Display Identifier": "A", "Current Space": ["ManagedSpaceID": 3, "type": 0],
             "Spaces": [["ManagedSpaceID": 3, "type": 0], ["ManagedSpaceID": 99, "type": 4],
                        ["ManagedSpaceID": 100, "type": 4], ["ManagedSpaceID": 99, "type": 4],
                        ["ManagedSpaceID": 101, "type": 5]]],
            ["Display Identifier": "B", "Spaces": [["ManagedSpaceID": 201, "type": 4]]]
        ]
        let aIDs = DisplaySpaceState.fullScreenSpaceIDs(in: catalogs, identifier: "A", isPrimary: true)
        let bIDs = DisplaySpaceState.fullScreenSpaceIDs(in: catalogs, identifier: "B", isPrimary: false)
        check(aIDs == [99, 100] && bIDs == [201], "Catalog must include inactive fullscreen Spaces and reject regular/tiled Spaces")
        check(DisplaySpaceState.fullScreenSpaceIDs(in: [["Display Identifier": "Main", "Current Space": ["ManagedSpaceID": 9, "type": 4]]],
            identifier: "A", isPrimary: true) == [9], "A newly created fullscreen Space must be found before Spaces is updated")
        check(DisplaySpaceState.fullScreenSpaceIDs(in: catalogs, identifier: "missing", isPrimary: false).isEmpty,
              "Another display's fullscreen Spaces must not be reused")
        let frames: [CGDirectDisplayID: NSRect] = [1: NSRect(x: 0, y: 0, width: 1680, height: 1050),
                                                  2: NSRect(x: -1920, y: -200, width: 1920, height: 1080)]
        let allCorners = Set(ScreenCorner.allCases)
        let fullscreenPlan = FullscreenSpaceCornerPlan.placements(spaces: [1: aIDs, 2: bIDs], frames: frames,
                                                                 corners: allCorners, size: 20)
        check(fullscreenPlan.count == 18 && Set(fullscreenPlan.map(\.key)).count == 18,
              "Every fullscreen Space must have four edge corners and two independent menu corners before activation")
        check(fullscreenPlan.filter { $0.key.displayID == 1 && $0.key.corner == .topLeft }.allSatisfy { $0.windowFrame.maxY == 1050 },
              "Hidden fullscreen Spaces must already have top corners at the physical screen edge")
        let insetKey = FullscreenSpaceCornerPlan.SpaceKey(displayID: 1, spaceID: 99)
        let menuPlan = FullscreenSpaceCornerPlan.placements(spaces: [1: aIDs, 2: bIDs], frames: frames,
            corners: allCorners, size: 20, menuInsets: [insetKey: 30])
        check(menuPlan.filter { $0.key.spaceID == 99 && $0.key.role == .menu && ($0.key.corner == .topLeft || $0.key.corner == .topRight) }
            .allSatisfy { $0.windowFrame.maxY == 1020 }, "Revealed menu corners must belong to their own fullscreen Space")
        check(menuPlan.filter { $0.key.spaceID == 100 && $0.key.corner == .topLeft }.allSatisfy { $0.windowFrame.maxY == 1050 },
              "Moving another Space's menu must not move the destination's corners")
        check(Set(menuPlan.map(\.key)) == Set(fullscreenPlan.map(\.key)),
              "Menu reveal must preserve all fullscreen window identities")
        let filtered = FullscreenSpaceCornerPlan.placements(spaces: [1: [100]], frames: frames,
            corners: [.topLeft, .bottomRight], size: 20)
        check(filtered.filter { $0.key.role == .edge }.count == 2 && filtered.allSatisfy { $0.key.spaceID == 100 },
              "Closed fullscreen Spaces and disabled corners must be removed without disturbing remaining Spaces")

        check(menuPlan.filter { $0.key.role == .edge }.allSatisfy { $0.isVisible },
              "Revealing the menu must not hide or move the physical edge corners")
        check(menuPlan.filter { $0.key.spaceID == 99 && $0.key.role == .edge && $0.key.corner == .topLeft }
            .allSatisfy { $0.windowFrame.maxY == 1050 }, "Physical corners must stay at the screen edge when menu corners move")
        check(menuPlan.filter { $0.key.spaceID == 99 && $0.key.role == .menu }.allSatisfy { $0.isVisible },
              "Menu corners must have independent persistent windows")
        check(menuPlan.filter { $0.key.spaceID == 100 && $0.key.role == .menu }.allSatisfy { !$0.isVisible },
              "An inactive Space's hidden menu must not borrow another Space's corners")
        check(FullscreenSpaceCornerPlan.pointerIsOverMenu(CGPoint(x: 100, y: 1040), screenFrame: frames[1]!, inset: 30),
              "The actual menu hover region should retain an outgoing Space's corners")
        check(!FullscreenSpaceCornerPlan.pointerIsOverMenu(CGPoint(x: 100, y: 1000), screenFrame: frames[1]!, inset: 30),
              "Moving below the menu must hide corners even inside the larger sampling region")
        var hoverInset: CGFloat = 30
        for _ in 0..<120 {
            hoverInset = FullscreenSpaceCornerPlan.retainedMenuInset(previous: hoverInset, observed: 0, pointerNearMenu: true)
            check(hoverInset == 30, "Swiping with the pointer hovering must retain outgoing menu corners through missing snapshots")
        }
        check(FullscreenSpaceCornerPlan.retainedMenuInset(previous: 30, observed: 0, pointerNearMenu: false) == 0,
              "Moving the pointer away must still allow the menu corners to hide")
        check(FullscreenSpaceCornerPlan.retainedMenuInset(previous: 30, observed: 15, pointerNearMenu: true) == 15,
              "Valid partially visible menu geometry must still be followed")

        let window = RecordingAttachment()
        let pinned = window.collectionBehavior
        let desktop: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        let restored = OverlayAttachmentRestoration.restore(window, behavior: desktop, level: .init(rawValue: 19), move: {
            check(!window.collectionBehavior.contains(.canJoinAllSpaces), "Remove sticky membership before moving out of the overlay Space")
            return true
        })
        check(restored && window.collectionBehavior == desktop && window.level.rawValue == 19,
              "Desktop glow must regain its original behavior and level")
        check(window.history.first?.contains(.canJoinAllSpaces) == false && window.history.last?.contains(.canJoinAllSpaces) == true,
              "AppKit must receive a real false-to-true all-Spaces transition")
        window.collectionBehavior = pinned
        window.level = .init(rawValue: 1000)
        check(!OverlayAttachmentRestoration.restore(window, behavior: desktop, level: .init(rawValue: 19), move: { false }),
              "Failed moves must remain retryable")
        check(window.collectionBehavior == pinned && window.level.rawValue == 1000, "Failed restoration must roll back the pinned state")
        check(clock.observerCount == 0, "All frame callbacks must stop when tracking stops")
        check(NSApp == nil, "Tests must leave the desktop untouched")
        if failures.isEmpty {
            print("PASS: normal corner-color matching, unchanged gaming palette, headless 120 Hz tracking, fullscreen attachment restoration and pre-created fullscreen Space corners")
        } else {
            for failure in failures { print("FAIL:", failure) }
            exit(1)
        }
    }
}
