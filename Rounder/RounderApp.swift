//
//  RounderApp.swift
//  Rounder
//
//  Created by Nisesimadao on 2026/04/25.
//

import Cocoa
import SwiftUI
import QuartzCore

// MARK: - Constants
struct RounderAppConstants {
    static let maxInstances = 3
    static let firstLaunchWindowSize = NSSize(width: 600, height: 500)
    static let minWindowSize = NSSize(width: 500, height: 450)
    static let settingsMinWindowSize = NSSize(width: 700, height: 600)
    static let defaultCornerRadius: Double = 20.0
    static let cornerSizePadding: CGFloat = 0.01
    static let settingsWindowSize = NSSize(width: 860, height: 820)
    static let threadSleepInterval: TimeInterval = 0.001
    static let cornerRadiusMin: Double = 0
    static let cornerRadiusMax: Double = 40
    static let cornerRadiusStep: Double = 1
}

// MARK: - UserDefaults Keys
struct UserDefaultsKeys {
    static let hasLaunchedBefore = "hasLaunchedBefore"
    static let cornerRadius = "cornerRadius"
    static let cornerColor = "cornerColor"
    static let isEnabled = "isEnabled"
    static let superGamingMode = "superGamingMode"
    static let gamingSpeed = "gamingSpeed"
    static let glowIntensity = "glowIntensity"
    static let bloomWidth = "bloomWidth"
    static let cornerCutoutStyle = "cornerCutoutStyle"
    static let topLeftEnabled = "topLeftEnabled"
    static let topRightEnabled = "topRightEnabled"
    static let bottomLeftEnabled = "bottomLeftEnabled"
    static let bottomRightEnabled = "bottomRightEnabled"
    static let pinToScreen = "pinToScreen"
    static let pinToDesktop = "pinToDesktop"
    static let blackMenuBar = "blackMenuBar"
    static let excludeMenuBar = "excludeMenuBar"
    static let selectedDisplayIDs = "selectedDisplayIDs"
}

struct OverlayConfiguration {
    var isEnabled: Bool
    var radius: Double
    var color: NSColor
    var superGamingMode: Bool
    var gamingSpeed: Double
    var glowIntensity: Double
    var bloomWidth: Double
    var cutoutStyle: CornerCutoutStyle
    var topLeftEnabled: Bool
    var topRightEnabled: Bool
    var bottomLeftEnabled: Bool
    var bottomRightEnabled: Bool
    var selectedDisplayIDs: [CGDirectDisplayID]
    var pinToScreen: Bool = true
    var pinToDesktop: Bool = false
    var excludeMenuBar: Bool = false
    var blackMenuBar: Bool = false

    static func current() -> OverlayConfiguration {
        let defaults = UserDefaults.standard
        let selectedDisplayIDs = loadSelectedDisplayIDs(from: defaults)

        return OverlayConfiguration(
            isEnabled: defaults.bool(forKey: UserDefaultsKeys.isEnabled, defaultValue: true),
            radius: defaults.object(forKey: UserDefaultsKeys.cornerRadius) as? Double ?? RounderAppConstants.defaultCornerRadius,
            color: loadColor(from: defaults),
            superGamingMode: defaults.bool(forKey: UserDefaultsKeys.superGamingMode, defaultValue: false),
            gamingSpeed: defaults.object(forKey: UserDefaultsKeys.gamingSpeed) as? Double ?? PresetManagerConstants.defaultGamingSpeed,
            glowIntensity: defaults.object(forKey: UserDefaultsKeys.glowIntensity) as? Double ?? PresetManagerConstants.defaultGlowIntensity,
            bloomWidth: defaults.object(forKey: UserDefaultsKeys.bloomWidth) as? Double ?? PresetManagerConstants.defaultBloomWidth,
            cutoutStyle: CornerCutoutStyle(
                rawValue: defaults.string(forKey: UserDefaultsKeys.cornerCutoutStyle) ?? ""
            ) ?? .rounded,
            topLeftEnabled: defaults.bool(forKey: UserDefaultsKeys.topLeftEnabled, defaultValue: true),
            topRightEnabled: defaults.bool(forKey: UserDefaultsKeys.topRightEnabled, defaultValue: true),
            bottomLeftEnabled: defaults.bool(forKey: UserDefaultsKeys.bottomLeftEnabled, defaultValue: true),
            bottomRightEnabled: defaults.bool(forKey: UserDefaultsKeys.bottomRightEnabled, defaultValue: true),
            selectedDisplayIDs: selectedDisplayIDs,
            pinToScreen: defaults.bool(forKey: UserDefaultsKeys.pinToScreen, defaultValue: true),
            pinToDesktop: defaults.bool(forKey: UserDefaultsKeys.pinToDesktop),
            excludeMenuBar: defaults.bool(forKey: UserDefaultsKeys.excludeMenuBar),
            blackMenuBar: defaults.bool(forKey: UserDefaultsKeys.blackMenuBar)
        )
    }

    private static func loadColor(from defaults: UserDefaults) -> NSColor {
        guard let colorData = defaults.data(forKey: UserDefaultsKeys.cornerColor),
              let color = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: colorData) else {
            return .black
        }
        return color
    }

    private static func loadSelectedDisplayIDs(from defaults: UserDefaults) -> [CGDirectDisplayID] {
        let connected = NSScreen.screens.compactMap { $0.displayID }

        var saved: [CGDirectDisplayID]? = nil
        if let data = defaults.data(forKey: UserDefaultsKeys.selectedDisplayIDs),
           let displayIDs = try? JSONDecoder().decode([UInt32].self, from: data) {
            saved = displayIDs.map { CGDirectDisplayID($0) }
        } else if let displayIDs = defaults.array(forKey: UserDefaultsKeys.selectedDisplayIDs) as? [UInt32] {
            saved = displayIDs.map { CGDirectDisplayID($0) }
        }

        guard let saved else {
            // 未設定：接続中のすべてのディスプレイを対象にする
            return connected
        }

        // ユーザーが意図的にすべてのモニターを解除した場合（空の選択）は、その意思を尊重して
        // どこにも角を出さない。空＝「全部」ではない点に注意（保存パスと再作成パスの不一致を防ぐ）。
        if saved.isEmpty {
            return []
        }

        // ディスプレイID は再接続やGPU切り替えで変わり得る。保存済みIDが（空ではないのに）
        // 現在のどのディスプレイとも一致しない場合は、全ディスプレイから角が消えるのを避けるため、
        // 接続中のすべてを対象にフォールバックする。
        let connectedSet = Set(connected)
        let stillValid = saved.filter { connectedSet.contains($0) }
        return stillValid.isEmpty ? connected : stillValid
    }
}

extension UserDefaults {
    func bool(forKey key: String, defaultValue: Bool) -> Bool {
        object(forKey: key) == nil ? defaultValue : bool(forKey: key)
    }
}

@main
struct RounderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    /// SwiftUI の @NSApplicationDelegateAdaptor 環境では NSApp.delegate が
    /// 転送用ラッパーになり `NSApplication.shared.delegate as? AppDelegate` が nil になる。
    /// そのため確実に参照できる共有インスタンスを保持する。
    static weak var shared: AppDelegate?

    override init() {
        super.init()
        AppDelegate.shared = self
    }

    var overlayWindows: [CornerOverlayWindow] = []
    var overlayScreenFrames: [CGDirectDisplayID: NSRect] = [:]
    var overlayExcludesMenuBar = false
    let desktopTopCorners = DesktopTopCorners()
    let fullscreenSpaceCorners = FullscreenSpaceCorners()
    let fullscreenMenuCorners = FullscreenMenuCorners()
    let fullscreenMenuTracking = FullscreenMenuTracking()
    var desktopTopCornerWindows: [CornerOverlayWindow] { desktopTopCorners.windows }
    var temporaryScreenAttachments: [Int: (behavior: NSWindow.CollectionBehavior, level: NSWindow.Level)] = [:]
    var menuBarBackgroundWindows: [MenuBarBackgroundWindow] = []
    /// ゲーミングモードのふち発光ウィンドウ（1スクリーン1枚・GPU合成）
    var glowWindows: [GamingGlowWindow] = []
    private var overlayGeneration = 0
    private let missionControlMonitor = MissionControlMonitor()
    var settingsWindow: NSWindow?
    /// 初回起動セットアップ用ウィンドウ。settingsWindow とは別に保持しないと、
    /// 直後の setupSettingsWindow() で参照が上書きされ、閉じたときの処理ができなくなる。
    private var onboardingWindow: NSWindow?
    private var firstLaunchCompleted = false
    private var menuBarController = MenuBarController()

    private func preventMultipleInstances() -> Bool {
        let bundleIdentifier = Bundle.main.bundleIdentifier ?? ""
        let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        
        // 実行中のインスタンス数が最大数を超えている場合は終了
        if runningApps.count > RounderAppConstants.maxInstances {
            // 既存のインスタンスを前面に持ってくる
            if let oldestApp = runningApps.first {
                oldestApp.activate()
            }
            
            // このインスタンスを終了
            NSApplication.shared.terminate(nil)
            return true
        }
        
        return false
    }
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Read the Open Application Apple event at AppKit's did-finish-launching
        // callback. Apple marks login-item launches with keyAELaunchedAsLogInItem.
        let launchedAsLoginItem = MenuBarVisibilityPreference.wasLaunchedAsLoginItem

        // 多重起動を防止
        if preventMultipleInstances() {
            return
        }
        
        setupApplication()
        
        // 初回起動チェック
        if isFirstLaunch() {
            showFirstLaunchSetup()
        } else {
            createOverlayWindows()
            setupMenuBar()

            // A manual cold launch is an explicit request to open Rounder, so
            // show Settings regardless of menu-bar visibility. Login launches
            // remain silent.
            if !launchedAsLoginItem {
                DispatchQueue.main.async { [weak self] in
                    self?.showSettings()
                }
            }
        }
        
        ScreenMonitor.shared.startMonitoring(appDelegate: self)

        // フルスクリーンSpaceへの切替時、先に作られたオーバーレイが前面から外れる
        // ことがあるため、Space変更を監視して常に前面へ再表示する。
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeSpaceDidChange),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
    }

    /// Space変更後の再アタッチ処理（デバウンス用）
    private var spaceReassertWorkItem: DispatchWorkItem?

    @objc private func activeSpaceDidChange(_ notification: Notification) {
        refreshOverlayScreenGeometry(animated: true)
        // 遷移アニメーションの最中にウィンドウ操作をすると、逆に Space から外れて
        // 見えなくなることがある（フルスクリーン移行時など）。遷移が落ち着いてから、
        // 実際に画面へ載っていないウィンドウだけを再アタッチする。
        spaceReassertWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.refreshOverlayScreenGeometry(animated: true)
            self.reattachDetachedOverlays()
        }
        spaceReassertWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Repair missing desktop overlays without detaching screen-pinned windows.
    private func reattachDetachedOverlays() {
        let windows: [NSWindow] = overlayWindows + glowWindows
        guard !windows.isEmpty else { return }

        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return }
        let onscreenIDs = Set(info.compactMap { $0[kCGWindowNumber as String] as? Int })

        for window in windows where window.alphaValue > 0 && !onscreenIDs.contains(window.windowNumber) {
            // Screen-pinned windows already belong to the persistent overlay
            // Space. Never detach them or move them between Spaces on a switch.
            if !window.collectionBehavior.contains(.stationary) {
                window.orderOut(nil)
            }
            window.orderFrontRegardless()
        }
    }
    
    private func isFirstLaunch() -> Bool {
        return !UserDefaults.standard.bool(forKey: UserDefaultsKeys.hasLaunchedBefore)
    }
    
    private func setFirstLaunchComplete() {
        UserDefaults.standard.set(true, forKey: UserDefaultsKeys.hasLaunchedBefore)
    }
    
    private func showFirstLaunchSetup() {
        // Dockに表示されるように設定
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        
        let contentView = FirstLaunchSetupView()
        let hostingController = NSHostingController(rootView: contentView)
        
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: RounderAppConstants.firstLaunchWindowSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        
        window.title = String(localized: "window_title_setup")
        window.contentViewController = hostingController
        window.center()
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.minSize = RounderAppConstants.minWindowSize

        self.onboardingWindow = window
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
    }

    /// 初回セットアップ完了。再起動せずにそのままメニューバー常駐モードへ移行する。
    func completeFirstLaunchSetup() {
        firstLaunchCompleted = true
        setFirstLaunchComplete()

        onboardingWindow?.orderOut(nil)
        onboardingWindow?.close()
        onboardingWindow = nil

        createOverlayWindows()
        setupMenuBar()
        NSApp.setActivationPolicy(.accessory)
    }
    
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // すべてのオーバーレイウィンドウを明示的に閉じる
        closeOverlayWindows()
        
        // 設定ウィンドウも閉じる
        settingsWindow?.orderOut(nil)
        settingsWindow?.close()
        settingsWindow = nil
        
        // 画面監視を停止
        ScreenMonitor.shared.stopMonitoring()
        
        return .terminateNow
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        // 追加のクリーンアップ処理
        overlayWindows.removeAll()
        temporaryScreenAttachments.removeAll()
        settingsWindow = nil
    }
    
    private func setupApplication() {
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    func createOverlayWindows() {
        applyOverlayConfiguration(.current())
    }

    func applyOverlayConfiguration(_ configuration: OverlayConfiguration) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.applyOverlayConfiguration(configuration)
            }
            return
        }

        closeOverlayWindows()
        overlayScreenFrames = Dictionary(uniqueKeysWithValues: NSScreen.screens.compactMap { screen in
            screen.displayID.map { ($0, screen.frame) }
        })
        overlayExcludesMenuBar = configuration.excludeMenuBar

        guard configuration.isEnabled else { return }

        // すべてのスクリーンを取得
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        
        // Initial creation and live Radius/Shape updates must use the exact same
        // sizing rule (including Squircle's 1.8x backing window and pixel rounding).
        let cornerSize = CornerGeometry.cornerSize(
            radius: CGFloat(configuration.radius),
            style: configuration.cutoutStyle
        )
        
        let fullScreenDisplays = DisplaySpaceState.fullScreenDisplayIDs()
        // 選択されたディスプレイのみにオーバーレイを作成
        for screen in screens {
            // このスクリーンのディスプレイIDを取得
            guard let displayID = screen.displayID else { continue }
            
            // 選択されたディスプレイかチェック
            if !configuration.selectedDisplayIDs.contains(displayID) {
                continue
            }
            
            if configuration.blackMenuBar {
                let spaceIDs = DesktopSpaceMembership.spaceIDs(for: displayID) ?? []
                let targets: [UInt64?] = spaceIDs.isEmpty ? [nil] : spaceIDs.map { $0 }
                for spaceID in targets {
                    let background = MenuBarBackgroundWindow(screen: screen, displayID: displayID,
                        isFullScreen: fullScreenDisplays.contains(displayID), desktopSpaceID: spaceID)
                    background.setCornerColor(configuration.color)
                    background.setGamingMode(configuration.superGamingMode, speed: configuration.gamingSpeed,
                                             cornerSize: cornerSize)
                    menuBarBackgroundWindows.append(background)
                }
            }

            let frame = CornerGeometry.overlayFrame(
                screenFrame: screen.frame,
                visibleFrame: screen.visibleFrame,
                excludeMenuBar: configuration.excludeMenuBar && !fullScreenDisplays.contains(displayID)
            )

            // Keep physical corner identity separate from the unflipped AppKit
            // drawing corner. CornerGeometry owns placement; ScreenCorner owns the
            // drawing-corner and gaming-hue mappings used by both creation and live updates.
            let cornerStates: [(corner: ScreenCorner, enabled: Bool)] = [
                (.topLeft, configuration.topLeftEnabled),
                (.topRight, configuration.topRightEnabled),
                (.bottomLeft, configuration.bottomLeftEnabled),
                (.bottomRight, configuration.bottomRightEnabled)
            ]

            let attachmentModes = [(stationary: true, enabled: configuration.pinToScreen),
                                   (stationary: false, enabled: configuration.pinToDesktop)]
            for mode in attachmentModes where mode.enabled {
                // Desktop-attached overlays travel with app content, so keep
                // them above regular windows but below the Dock and menu bar.
                let overlayLevel: NSWindow.Level = mode.stationary
                    ? .screenSaver
                    : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
                for state in cornerStates where state.enabled {
                    let window = CornerOverlayWindow(
                        corner: CornerGeometry.windowOrigin(
                            in: frame,
                            corner: state.corner,
                            cornerSize: cornerSize
                        ),
                        size: cornerSize,
                        radius: CGFloat(configuration.radius),
                        color: configuration.color,
                        cutoutStyle: configuration.cutoutStyle,
                        cornerType: state.corner.drawingCorner
                    )
                    window.overlayDisplayID = displayID
                    window.level = overlayLevel
                    window.collectionBehavior = mode.stationary
                        ? [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
                        : [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
                    overlayWindows.append(window)
                    if configuration.superGamingMode {
                        window.setGamingMode(
                            true,
                            speed: configuration.gamingSpeed,
                            baseHue: state.corner.gamingBaseHue
                        )
                    }
                }

                // ゲーミングモードでは、四隅に加えて画面のふち全体をGPU合成で発光させる（1スクリーン1枚）
                if configuration.superGamingMode && mode.stationary == attachmentModes.first(where: { $0.enabled })?.stationary {
                    for edge in ScreenEdge.allCases {
                        let glow = GamingGlowWindow(
                            screenFrame: frame,
                            edge: edge,
                            speed: configuration.gamingSpeed,
                            glowIntensity: configuration.glowIntensity,
                            bloomWidth: configuration.bloomWidth,
                            cornerSize: cornerSize
                        )
                        glow.overlayDisplayID = displayID
                        glow.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
                        glow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
                        glowWindows.append(glow)
                    }
                }
            }
        }

        let fullscreenCornerConfiguration: FullscreenSpaceCorners.Configuration? = configuration.pinToDesktop || configuration.pinToScreen
            ? .init(radius: CGFloat(configuration.radius), style: configuration.cutoutStyle, color: configuration.color,
                    gaming: configuration.superGamingMode, speed: configuration.gamingSpeed,
                    corners: Set([(ScreenCorner.topLeft, configuration.topLeftEnabled),
                                  (.topRight, configuration.topRightEnabled),
                                  (.bottomLeft, configuration.bottomLeftEnabled),
                                  (.bottomRight, configuration.bottomRightEnabled)].filter { $0.1 }.map { $0.0 }),
                    displayIDs: Set(configuration.selectedDisplayIDs), excludeMenuBar: configuration.excludeMenuBar) : nil
        fullscreenSpaceCorners.configure(fullscreenCornerConfiguration, screens: screens)

        let desktopCornerConfiguration: DesktopTopCorners.Configuration? = (configuration.pinToDesktop || configuration.pinToScreen) && configuration.excludeMenuBar
            ? .init(radius: CGFloat(configuration.radius), style: configuration.cutoutStyle, color: configuration.color,
                    gaming: configuration.superGamingMode, speed: configuration.gamingSpeed,
                    topLeft: configuration.topLeftEnabled, topRight: configuration.topRightEnabled,
                    displayIDs: Set(configuration.selectedDisplayIDs)) : nil
        desktopTopCorners.configure(configuration.pinToDesktop ? desktopCornerConfiguration : nil, screens: screens, fullscreen: fullScreenDisplays)
        fullscreenMenuCorners.configure(desktopCornerConfiguration, fullscreen: fullScreenDisplays)
        fullscreenMenuTracking.shouldSample = { [weak self] in
            guard let self else { return false }
            return self.fullscreenSpaceCorners.hasVisibleMenuCorners ||
                self.fullscreenMenuCorners.shouldSampleMenu(at: NSEvent.mouseLocation)
        }
        fullscreenMenuTracking.onSnapshot = { [weak self] snapshot in
            self?.fullscreenMenuCorners.observe(snapshot, spaceOwnedDisplays: self?.fullscreenSpaceCorners.displaysWithMenuCorners ?? [])
            self?.fullscreenSpaceCorners.observeMenus(snapshot, screens: NSScreen.screens, pointer: NSEvent.mouseLocation)
        }
        refreshOverlayScreenGeometry()

        if !overlayWindows.isEmpty || !glowWindows.isEmpty || !menuBarBackgroundWindows.isEmpty {
            missionControlMonitor.start(onTick: { [weak self] in
                self?.fullscreenSpaceCorners.refresh(screens: NSScreen.screens)
            }) { [weak self] displays in
                guard let self else { return }
                self.refreshOverlayScreenGeometry(animated: true)
                self.applyMissionControlVisibility(displays)
            }
            applyMissionControlVisibility(missionControlMonitor.activeDisplayIDs, animated: false)
        }

        // アプリがアクティブ（設定ウィンドウが開いている等）な状態で close→再作成すると、
        // ウィンドウがどの Space にもアタッチされず、存在するのに表示されない状態になることがある。
        // 単なる orderFrontRegardless の再実行では復帰しないため、ランループ一巡後に
        // orderOut→orderFrontRegardless のサイクルで Space への再アタッチを強制する。
        let generation = invalidatePendingOverlayPresentation()
        DispatchQueue.main.async { [weak self] in
            guard let self, generation == self.overlayGeneration else { return }
            let windows = self.overlayWindows + self.glowWindows as [NSWindow]
            for window in windows {
                window.orderOut(nil)
                window.orderFrontRegardless()
            }
            // すべての Space に登録し、Space 遷移アニメーション中も両側に描画されるようにする
            OverlaySpace.pin(windows.filter { $0.collectionBehavior.contains(.stationary) })
        }
    }

    func refreshMenuBarBackgroundSpaces(fullScreenDisplays: Set<CGDirectDisplayID>) {
        fullscreenSpaceCorners.refresh(screens: NSScreen.screens, verifyMembership: true)
        desktopTopCorners.refresh(screens: NSScreen.screens, fullscreen: fullScreenDisplays)
        fullscreenMenuCorners.setFullscreenDisplays(fullScreenDisplays)
        fullscreenMenuTracking.setEnabled(fullscreenMenuCorners.requiresTracking)
        fullscreenMenuTracking.requestSample()
        menuBarBackgroundWindows = MenuBarBackgroundSpaces.reconcile(menuBarBackgroundWindows,
            screens: NSScreen.screens, fullScreenDisplays: fullScreenDisplays)
    }

    func updateFullscreenMenuMissionControl(_ displays: Set<CGDirectDisplayID>) {
        fullscreenMenuCorners.setMissionControlDisplays(displays)
        fullscreenMenuTracking.setEnabled(fullscreenMenuCorners.requiresTracking)
    }

    func recreateOverlayWindows() {
        createOverlayWindows()
    }

    @discardableResult
    private func invalidatePendingOverlayPresentation() -> Int {
        overlayGeneration &+= 1
        return overlayGeneration
    }

    private func closeOverlayWindows() {
        fullscreenSpaceCorners.close()
        fullscreenMenuTracking.setEnabled(false)
        fullscreenMenuCorners.close()
        desktopTopCorners.close()
        missionControlMonitor.stop()
        invalidatePendingOverlayPresentation()

        for window in overlayWindows {
            window.prepareForClose()
            window.orderOut(nil)
            window.close()
        }
        overlayWindows.removeAll()
        temporaryScreenAttachments.removeAll()

        for window in menuBarBackgroundWindows {
            window.prepareForClose()
            window.orderOut(nil)
            window.close()
        }
        menuBarBackgroundWindows.removeAll()

        for window in glowWindows {
            window.prepareForClose()
            window.orderOut(nil)
            window.close()
        }
        glowWindows.removeAll()
    }
    
    func setupMenuBar() {
        menuBarController.setupMenuBar(appDelegate: self)
    }
    
    /// 設定ウィンドウを生成する。SwiftUI のビュー階層はメモリを消費するため、
    /// 起動時ではなく最初に表示されるときに遅延生成する（showSettings から呼ばれる）。
    func setupSettingsWindow() {
        let settingsView = AdvancedSettingsView()
        let hostingController = NSHostingController(rootView: settingsView)
        
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: RounderAppConstants.settingsWindowSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        
        window.title = String(localized: "window_title_settings")
        window.contentViewController = hostingController
        // contentViewController を設定すると SwiftUI のフィットサイズ（最小寸法）に
        // 縮んでしまうため、意図した初期サイズへ明示的に戻してから中央配置する。
        window.setContentSize(RounderAppConstants.settingsWindowSize)
        window.center()
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.minSize = RounderAppConstants.settingsMinWindowSize

        // 半透明（vibrancy）が背後まで抜けるようにウィンドウを透過させ、
        // タイトルバーもコンテンツと一体化させたモダンな外観にする。
        window.isOpaque = false
        window.backgroundColor = .clear
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarSeparatorStyle = .none
        
        // ウィンドウが閉じられたときにDockから非表示にする
        window.delegate = self
        
                
        self.settingsWindow = window
    }
    
    func showSettings() {
        // 初回表示時に遅延生成（起動時のメモリ・時間を節約）。
        // 注意：必ずアクティベーションポリシー切替（.accessory→.regular）の前に生成する。
        // 切替の最中にウィンドウを作ると Space に紐付かず、isVisible=true なのに
        // 画面に表示されない状態になる（AppKit の罠）。
        if settingsWindow == nil {
            setupSettingsWindow()
        }

        // 設定ウィンドウを開くときはDockに表示
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // 設定を開いている間も画面監視は継続する。監視の再作成は保存済み設定を読むだけで、
        // メインスレッド上で 0.5 秒デバウンスされるため手動の「適用」と競合しない。
        // 停止してしまうと、設定を開いている間のディスプレイ着脱を取りこぼしてしまう。
        ScreenMonitor.shared.startMonitoring(appDelegate: self)

        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func updateSettingsWindowTitle(hasUnsavedChanges: Bool) {
        let baseTitle = String(localized: "window_title_settings")
        settingsWindow?.title = hasUnsavedChanges ? "\(baseTitle) *" : baseTitle
    }
    
    func hideSettings() {
        // 設定ウィンドウを閉じるときはDockから非表示
        NSApp.setActivationPolicy(.accessory)
        settingsWindow?.orderOut(nil)
        ScreenMonitor.shared.startMonitoring(appDelegate: self)
    }
    
    // MARK: - NSWindowDelegate
    
    func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow else { return }

        if closingWindow == settingsWindow {
            // 設定ウィンドウが閉じられたときにDockから非表示に戻す
            NSApp.setActivationPolicy(.accessory)
            // 画面変更監視を再開
            ScreenMonitor.shared.startMonitoring(appDelegate: self)
        } else if closingWindow == onboardingWindow {
            // 初期設定を完了せずに閉じた場合は、メニューバーもオーバーレイも未構築で
            // 操作不能になるため、アプリを終了する（次回起動で再度セットアップを表示）。
            if !firstLaunchCompleted {
                NSApplication.shared.terminate(nil)
            }
        }
    }
    
}
