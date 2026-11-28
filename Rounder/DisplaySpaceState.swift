import AppKit

/// Reads per-display Space types through the same optional SkyLight framework
/// used for screen-pinned overlays. A native fullscreen Space has type 4.
enum DisplaySpaceState {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CopyDisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private static let functions: (MainConnection, CopyDisplaySpaces)? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let main = dlsym(handle, "SLSMainConnectionID"),
              let copy = dlsym(handle, "SLSCopyManagedDisplaySpaces") else { return nil }
        return (unsafeBitCast(main, to: MainConnection.self),
                unsafeBitCast(copy, to: CopyDisplaySpaces.self))
    }()

    static func fullScreenDisplayIDs() -> Set<CGDirectDisplayID> {
        let screens = NSScreen.screens
        guard let functions,
              let value = functions.1(functions.0())?.takeRetainedValue(),
              let displays = value as? [[String: Any]] else {
            // Public fallback for the active display; visibleFrame handles the
            // other displays when the optional private API is unavailable.
            if NSApp.currentSystemPresentationOptions.contains(.fullScreen),
               let id = NSScreen.main?.displayID { return [id] }
            return []
        }
        let identifiers = fullScreenIdentifiers(in: displays)
        return Set(screens.compactMap { screen in
            guard let id = screen.displayID,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
            let identifier = CFUUIDCreateString(nil, uuid) as String
            let isMain = screen === screens.first
            return identifiers.contains(identifier) || (isMain && identifiers.contains("Main")) ? id : nil
        })
    }

    /// Includes inactive fullscreen Spaces so their overlays exist before a swipe.
    static func fullScreenSpaceIDs(in displays: [[String: Any]], identifier: String, isPrimary: Bool) -> [UInt64] {
        guard let display = displays.first(where: {
            let value = $0["Display Identifier"] as? String
            return value == identifier || (isPrimary && value == "Main")
        }) else { return [] }
        var spaces = display["Spaces"] as? [[String: Any]] ?? []
        if let current = display["Current Space"] as? [String: Any] { spaces.append(current) }
        return Array(Set(spaces.compactMap { space in
            guard space["type"] as? Int == 4 else { return nil }
            return (space["ManagedSpaceID"] as? NSNumber)?.uint64Value
        })).sorted()
    }

    static func fullScreenSpaceSnapshot(screens: [NSScreen]) -> (spaces: [CGDirectDisplayID: [UInt64]], current: [CGDirectDisplayID: UInt64])? {
        guard let functions,
              let displays = functions.1(functions.0())?.takeRetainedValue() as? [[String: Any]],
              !displays.isEmpty else { return nil }
        var result: [CGDirectDisplayID: [UInt64]] = [:]
        var active: [CGDirectDisplayID: UInt64] = [:]
        for screen in screens {
            guard let id = screen.displayID,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { continue }
            let identifier = CFUUIDCreateString(nil, uuid) as String
            // Missing or empty catalogs occur transiently during Space changes.
            // Do not interpret them as all fullscreen Spaces having been closed.
            guard let display = displays.first(where: {
                let value = $0["Display Identifier"] as? String
                return value == identifier || (screen === screens.first && value == "Main")
            }), let spaces = display["Spaces"] as? [[String: Any]], !spaces.isEmpty else { continue }
            result[id] = fullScreenSpaceIDs(in: displays, identifier: identifier, isPrimary: screen === screens.first)
            if let current = display["Current Space"] as? [String: Any],
                current["type"] as? Int == 4,
                let spaceID = current["ManagedSpaceID"] as? NSNumber {
                active[id] = spaceID.uint64Value
            }
        }
        return (result, active)
    }

    static func fullScreenIdentifiers(in displays: [[String: Any]]) -> Set<String> {
        Set(displays.compactMap { display in
            guard let current = display["Current Space"] as? [String: Any],
                  current["type"] as? Int == 4,
                  let identifier = display["Display Identifier"] as? String else { return nil }
            return identifier
        })
    }
}
