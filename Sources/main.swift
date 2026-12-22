import AppKit
import Darwin
import Foundation
import UniformTypeIdentifiers

private final class MenuClosureItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, key: String = "", perform: @escaping () -> Void) {
        self.handler = perform
        super.init(title: title, action: #selector(invoke), keyEquivalent: key)
        target = self
    }
    @objc private func invoke() { handler() }
    required init(coder: NSCoder) { fatalError() }
}

private final class ClosurePopUpButton: NSPopUpButton {
    var onSelectionChange: ((Int) -> Void)?
    override init(frame buttonFrame: NSRect, pullsDown flag: Bool) {
        super.init(frame: buttonFrame, pullsDown: flag)
        target = self
        action = #selector(selectionChanged)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func selectionChanged() {
        onSelectionChange?(indexOfSelectedItem)
    }
}

private final class EndpointField: NSTextField {
    var onEdit: (() -> Void)?
    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        onEdit?()
    }
}

private final class ClosureSmallButton: NSButton {
    var onClick: (() -> Void)?
    init(title: String = "", symbol: String? = nil, toolTip: String? = nil, action: @escaping () -> Void) {
        self.onClick = action
        super.init(frame: .zero)
        bezelStyle = .rounded
        controlSize = .small
        if let symbol, let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title.isEmpty ? toolTip : title) {
            image = img.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
            imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        }
        self.title = title
        font = .systemFont(ofSize: 11.5, weight: .medium)
        self.toolTip = toolTip
        target = self
        self.action = #selector(handleClick)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func handleClick() { onClick?() }
}

private final class ClosureCheckBox: NSButton {
    var onToggle: ((Bool) -> Void)?
    init(title: String, on: Bool) {
        super.init(frame: .zero)
        setButtonType(.switch)
        self.title = title
        controlSize = .small
        font = .systemFont(ofSize: 12)
        state = on ? .on : .off
        target = self
        action = #selector(handleToggle)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func handleToggle() { onToggle?(state == .on) }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let surface = LaunchpadBackdropView(frame: NSRect(x: 0, y: 0, width: 700, height: 396))
    private let readSnapshot: (NetworkProbeSnapshot) -> SystemEnvironmentSnapshot
    private let defaults: UserDefaults
    private let pasteboard: NSPasteboard
    private let manualDoneKey = "manualCompletedStepsV11"
    private let lastPCCRefreshKey = "lastPCCRefreshTimestamp"
    private let seenAIRouteGuideKey = "seenAIRouteGuideV13"
    private let windowFrameName = "MacOverseasLaunchpadWindowV11"

    private var heading: NSTextField!
    private var statusBadge: GlassBadgePill!
    private var batchAIButton: LaunchActionButton!
    private var recoveryButton: LaunchActionButton!
    private var locationButton: LaunchActionButton!
    private var localButton: LaunchActionButton!
    private var routeGuideButton: LaunchActionButton!
    private var networkButton: LaunchActionButton!
    private var languageButton: LaunchActionButton!
    private var moreButton: LaunchActionButton!
    private var tiles: [LaunchpadTileID: LaunchTileButton] = [:]
    private var ipQuery: URLSessionDataTask?
    private(set) var overlay: GlassModalOverlay?
    private(set) var window: NSWindow!
    private(set) var state: LaunchpadState?

    private var recheckQwenBridgeOnReturn = false
    private var checking = false
    private var busyOperation = false
    private var recheckOnReturn: ScenarioID?
    private var lastChecked = Date.distantPast
    private var refreshToken = 0
    #if LAUNCHPAD_TEST
    var lastLaunchedTarget: ScenarioLaunchTarget?
    #endif

    init(defaults: UserDefaults = .standard, pasteboard: NSPasteboard = .general,
         readSnapshot: @escaping (NetworkProbeSnapshot) -> SystemEnvironmentSnapshot = LocalSystemInspector.readSnapshot(probes:)) {
        self.readSnapshot = readSnapshot
        self.defaults = defaults
        self.pasteboard = pasteboard
        AppLanguageManager.syncFromDefaults(defaults)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        prepareWindow()
        setupMainMenu()
        if GlassMotion.enabled {
            window.alphaValue = 0
            surface.layoutSubtreeIfNeeded()
            let controls: [NSView] = [locationButton, localButton, networkButton, languageButton, moreButton, heading, statusBadge]
            for (index, control) in controls.enumerated() {
                GlassMotion.enter(control, delay: Double(index) * 0.012)
            }
            for (index, id) in LaunchpadTileID.allCases.enumerated() {
                if let tile = tiles[id] { GlassMotion.enter(tile, delay: 0.028 + Double(index) * 0.024) }
            }
        }
        window.makeKeyAndOrderFront(nil)
        if window.alphaValue < 1 {
            GlassMotion.animate(0.16) { self.window.animator().alphaValue = 1 }
        }
        NSApp.activate(ignoringOtherApps: true)
        refreshAll()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if busyOperation {
            NSSound.beep()
            return false
        }
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            window?.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if busyOperation { NSSound.beep(); return .terminateCancel }
        return .terminateNow
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard state != nil, !checking, !busyOperation else { return }
        if let scene = recheckOnReturn {
            recheckOnReturn = nil
            refreshAll(resume: scene)
        } else if recheckQwenBridgeOnReturn {
            recheckQwenBridgeOnReturn = false
            refreshAll()
        } else if overlay == nil && Date().timeIntervalSince(lastChecked) > 45 {
            refreshAll()
        }
    }

    func prepareWindow() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(motionPreferenceChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
        window = NSWindow(
            contentRect: surface.bounds,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = L("Mac外区伴侣 纯净版", ja: "MacOverseas Clean", en: "MacOverseas Clean")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = surface
        window.setFrameAutosaveName(windowFrameName)
        if window.setFrameUsingName(windowFrameName) {
            let currentContent = window.contentRect(forFrameRect: window.frame).size
            if abs(currentContent.width - surface.bounds.width) > 0.5 ||
               abs(currentContent.height - surface.bounds.height) > 0.5 {
                window.setContentSize(surface.bounds.size)
            }
        } else {
            window.center()
        }

        let grid = surface.grid
        recoveryButton = grid.place(
            LaunchActionButton(ScenarioID.devAndSafety.tileCaption, symbol: "arrow.counterclockwise") { [weak self] _ in
                self?.openRecoveryCard()
            }, 82, 8, 108, 29
        )
        locationButton = grid.place(
            LaunchActionButton(L("定位", ja: "位置", en: "Location"), symbol: "location.fill", symbolTint: .systemBlue) { [weak self] _ in
                self?.showLocations()
            }, 196, 8, 96, 29
        )
        localButton = grid.place(
            LaunchActionButton(L("本机检查", ja: "本体を確認", en: "Local check"), symbol: "arrow.clockwise", symbolTint: .controlAccentColor) { [weak self] _ in
                self?.refreshAll()
            }, 298, 8, 117, 29
        )
        networkButton = grid.place(
            LaunchActionButton(L("网络检测", ja: "回線診断", en: "Network"), symbol: "network", symbolTint: .controlAccentColor) { [weak self] _ in
                self?.showNetworkCheck()
            }, 421, 8, 124, 29
        )
        for button in [recoveryButton, locationButton, localButton, networkButton] {
            button?.font = .systemFont(ofSize: 12, weight: .medium)
        }
        recoveryButton.isEnabled = false
        routeGuideButton?.isEnabled = false
        networkButton.isEnabled = false
        networkButton.setLoading(true)
        languageButton = grid.place(
            LaunchActionButton(
                "中/日/EN",
                symbol: "globe",
                symbolTint: .systemIndigo
            ) { [weak self] _ in
                self?.toggleLanguageQuickly()
            },
            551, 8, 97, 29
        )
        languageButton.font = .systemFont(ofSize: 12, weight: .medium)
        languageButton.contextMenuBuilder = { [weak self] in
            self?.buildLanguageMenu() ?? NSMenu()
        }
        updateLanguageButtonMetadata()

        moreButton = grid.place(
            LaunchActionButton(L("更多", ja: "その他", en: "More"), symbol: "ellipsis", iconOnly: true) { [weak self] sender in
                self?.showMoreMenu(sender)
            },
            654, 8, 32, 29
        )
        heading = grid.addText(L("Mac 外区伴侣 · 纯净版", ja: "MacOverseas Clean", en: "MacOverseas Clean"), 28, 46, 440, 34, size: 23, weight: .bold, alignment: .left)
        statusBadge = GlassBadgePill(text: L("正在体检…", ja: "診断中…", en: "Checking…"), tint: .secondaryLabelColor, fontSize: 10.5)
        grid.place(statusBadge, 28, 80, 110, 20)
        statusBadge.setLoading(true)

        routeGuideButton = grid.place(
            LaunchActionButton(
                L("路线怎么选？", ja: "ルート比較", en: "Compare Routes"),
                symbol: "arrow.triangle.branch",
                symbolTint: .controlAccentColor
            ) { [weak self] _ in
                self?.showAIRouteGuideModal(originScenario: nil)
            },
            146, 80, 108, 20
        )
        routeGuideButton.font = .systemFont(ofSize: 10.5, weight: .semibold)
        routeGuideButton.toolTip = L(
            "对比「免关 SIP 千问换任意模型」与「恢复模式全套海外解锁」两条路线，随时可互换",
            ja: "「SIP 不要 Qwen 橋」と「リカバリ海外フル解除」の 2 ルートを比較（いつでも切替可）",
            en: "Compare the Zero-SIP Qwen Bridge route vs. the Full Overseas Recovery route (switchable anytime)"
        )
        routeGuideButton.isHidden = true
        routeGuideButton.isEnabled = false

        batchAIButton = grid.place(
            LaunchActionButton(L("预览排障文本", ja: "診断テキスト", en: "Preview report"), symbol: "doc.text", primary: true) { [weak self] _ in
                self?.handoffToAI(nil)
            },
            518, 48, 154, 36
        )
        batchAIButton.toolTip = L("预览待办和诊断信息，手动选择是否复制 (⇧⌘P)", ja: "手順と診断情報のプレビュー (⇧⌘P)", en: "Preview troubleshooting steps and choose whether to copy them (⇧⌘P)")
        batchAIButton.isEnabled = false
        batchAIButton.setVisible(false)

        for (i, tileID) in LaunchpadTileID.allCases.enumerated() {
            let tile = LaunchTileButton(tileID, index: i) { [weak self] in self?.openTile(tileID) }
            tile.toolTip = tileID.tileCaption
            grid.place(tile, 28 + CGFloat(i % 4) * 164, 114 + CGFloat(i / 4) * 134, 152, 122)
            tiles[tileID] = tile
        }
    }

    @objc private func motionPreferenceChanged() {
        for tile in tiles.values { tile.updateLoading() }
        statusBadge.setLoading(statusBadge.isLoading)
        networkButton.setLoading(networkButton.isLoading)
        overlay?.updateBusyIndicator()
    }

    private func updateLanguageButtonMetadata() {
        languageButton?.setAccessibilityLabel(
            L(
                "切换语言：中/日/EN（当前简体中文）",
                ja: "言語切替：中/日/EN（現在日本語）",
                en: "Switch Language: 中/日/EN (Current: English)"
            )
        )
        languageButton?.toolTip = L(
            "一键切换语言：中文 → 日本語 → English（当前：简体中文；右键或在「…」菜单可设为跟随系统）",
            ja: "ワンクリックで言語切替：中文 → 日本語 → English（現在：日本語・右クリックまたは「…」でシステム言語連動）",
            en: "Click to cycle language: 中文 → 日本語 → English (Current: English; right-click or use '…' for Follow System)"
        )
    }

    private func toggleLanguageQuickly() {
        let next: AppLanguagePreference
        switch AppLanguageManager.current {
        case .zhHans: next = .ja
        case .ja: next = .en
        case .en: next = .zhHans
        }
        setLanguagePreference(next)
    }

    private func buildLanguageMenu() -> NSMenu {
        let currentPref = AppLanguageManager.loadPreference(from: defaults)
        let currentLang = AppLanguageManager.current
        let menu = NSMenu(title: L("界面语言 / 言語", ja: "表示言語 / 语言", en: "Language"))
        menu.autoenablesItems = false
        for pref in AppLanguagePreference.allCases {
            let item = MenuClosureItem(pref.menuTitle(current: currentLang)) { [weak self] in
                self?.setLanguagePreference(pref)
            }
            item.state = (currentPref == pref) ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    func setLanguagePreference(_ preference: AppLanguagePreference) {
        guard !busyOperation else { NSSound.beep(); return }
        _ = AppLanguageManager.apply(preference: preference, defaults: defaults)
        if overlay != nil {
            dismissOverlay()
        }
        window?.title = L("Mac外区伴侣 纯净版", ja: "MacOverseas Clean", en: "MacOverseas Clean")
        recoveryButton?.updateAppearance(title: ScenarioID.devAndSafety.tileCaption)
        locationButton?.updateAppearance(title: L("定位", ja: "位置", en: "Location"))
        localButton?.updateAppearance(title: L("本机检查", ja: "本体を確認", en: "Local check"))
        networkButton?.updateAppearance(title: L("网络检测", ja: "回線診断", en: "Network"))
        updateLanguageButtonMetadata()
        moreButton?.setAccessibilityLabel(L("更多", ja: "その他", en: "More"))
        moreButton?.toolTip = L("更多", ja: "その他", en: "More")
        batchAIButton?.updateAppearance(title: L("预览排障文本", ja: "診断テキスト", en: "Preview report"))
        batchAIButton?.toolTip = L("预览待办和诊断信息，手动选择是否复制 (⇧⌘P)", ja: "手順と診断情報のプレビュー (⇧⌘P)", en: "Preview troubleshooting steps and choose whether to copy them (⇧⌘P)")
        for tile in tiles.values { tile.refreshLocalization() }
        setupMainMenu()

        if let currentState = state, !checking {
            apply(snapshot: currentState.snapshot, confirmed: currentState.manualConfirmed)
        } else {
            heading?.stringValue = L("Mac 外区伴侣 · 纯净版", ja: "MacOverseas Clean", en: "MacOverseas Clean")
            networkButton?.updateAppearance(title: L("网络检测", ja: "回線診断", en: "Network"))
            statusBadge?.update(text: L("正在体检…", ja: "診断中…", en: "Checking…"), tint: .secondaryLabelColor, width: 110...250)
        }
    }

    private func setupMainMenu() {
        let bar = NSMenu()
        func submenu(_ name: String) -> NSMenu {
            let m = NSMenu(title: name)
            bar.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = m
            return m
        }
        let appName = L("Mac外区伴侣", ja: "MacOverseas", en: "MacOverseas Clean")
        let app = submenu(appName)
        app.addItem(MenuClosureItem(L("关于 Mac外区伴侣", ja: "MacOverseas について", en: "About MacOverseas Clean")) { [weak self] in self?.showAbout() })
        app.addItem(.separator())
        app.addItem(withTitle: L("隐藏 Mac外区伴侣", ja: "MacOverseas を隠す", en: "Hide MacOverseas Clean"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: L("退出 Mac外区伴侣", ja: "MacOverseas を終了", en: "Quit MacOverseas Clean"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = submenu(L("编辑", ja: "編集", en: "Edit"))
        edit.addItem(withTitle: L("剪切", ja: "カット", en: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("复制", ja: "コピー", en: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("粘贴", ja: "ペースト", en: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("全选", ja: "すべてを選択", en: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let launch = submenu(L("功能", ja: "機能", en: "Features"))
        for (i, sc) in ScenarioID.allCases.enumerated() {
            launch.addItem(MenuClosureItem(sc.tileCaption, key: String(i + 1)) { [weak self] in self?.openTile(sc) })
        }

        let tools = submenu(L("操作", ja: "操作", en: "Actions"))
        tools.addItem(MenuClosureItem(L("本机检查", ja: "本体を確認", en: "Local check"), key: "r") { [weak self] in self?.refreshAll() })
        tools.addItem(MenuClosureItem(L("网络检测…", ja: "回線診断…", en: "Network check…"), key: "k") { [weak self] in self?.showNetworkCheck() })
        let aiAll = MenuClosureItem(L("预览排障文本", ja: "診断テキスト", en: "Preview report"), key: "p") { [weak self] in self?.handoffToAI(nil) }
        aiAll.keyEquivalentModifierMask = [.command, .shift]
        tools.addItem(aiAll)
        tools.addItem(MenuClosureItem(L("定位…", ja: "位置…", en: "Location…"), key: "l") { [weak self] in self?.showLocations() })
        tools.addItem(.separator())
        let langTitle = L("界面语言 / 言語", ja: "表示言語 / 语言", en: "Language")
        tools.addItem(withTitle: langTitle, action: nil, keyEquivalent: "").submenu = buildLanguageMenu()

        let windows = submenu(L("窗口", ja: "ウインドウ", en: "Window"))
        windows.addItem(withTitle: L("最小化", ja: "しまう", en: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: L("关闭", ja: "閉じる", en: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
    }

    private func showMoreMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let reload = MenuClosureItem(checking ? L("正在体检…", ja: "診断中…", en: "Checking…") : L("重新检测", ja: "再診断", en: "Recheck"), key: "r") { [weak self] in self?.refreshAll() }
        reload.isEnabled = !checking && !busyOperation
        menu.addItem(reload)

        let langTitle = L("界面语言 / 言語", ja: "表示言語 / 语言", en: "Language")
        menu.addItem(withTitle: langTitle, action: nil, keyEquivalent: "").submenu = buildLanguageMenu()

        if let state, !checking {
            menu.addItem(.separator())
            menu.addItem(MenuClosureItem(L("网络检测…", ja: "回線診断…", en: "Network check…"), key: "k") { [weak self] in self?.showNetworkCheck() })
            menu.addItem(MenuClosureItem(L("IP 纯净度…", ja: "IP リスク…", en: "IP reputation…")) { [weak self] in self?.showIPReputation() })
            menu.addItem(MenuClosureItem(L("模型下载与 CDN", ja: "モデル配信と CDN", en: "Model downloads and CDN")) { [weak self] in self?.showAppleCDNSpeedupModal() })
        if state.snapshot.isEligibleForQwenBridgeUI {
                menu.addItem(MenuClosureItem(L("千问借壳换大模型（免关 SIP · 27.3+）…", ja: "Qwen ブリッジでモデル切替（SIP 不要 · 27.3+）…", en: "Qwen Bridge: Any AI Model (No SIP · 27.3+)…")) { [weak self] in
                    self?.showQwenBridgeModal()
                })
                menu.addItem(MenuClosureItem(L("路线怎么选（免 SIP vs 全套海外）…", ja: "2つのAIルートの選び方…", en: "Compare AI Routes (No SIP vs. Full Overseas)…")) { [weak self] in
                    self?.showAIRouteGuideModal(originScenario: nil)
                })
            }
            menu.addItem(MenuClosureItem(L("查看脱敏体检详情", ja: "匿名化診断レポートを表示", en: "View Redacted Diagnostic Report")) { [weak self] in
                self?.showDocument(title: L("脱敏体检详情（不含坐标与 IP）", ja: "匿名化診断レポート（座標・実IPなし）", en: "Redacted Report (No Coordinates or IP)"), text: state.sanitizedReport)
            })
            menu.addItem(MenuClosureItem(L("代理规则…", ja: "プロキシルール…", en: "Proxy Rules…")) { [weak self] in
                self?.showProxyRules()
            })

            if !state.manualConfirmed.isEmpty {
                menu.addItem(MenuClosureItem(L("重置手动确认项", ja: "手動確認済み項目をリセット", en: "Reset Manual Confirmations")) { [weak self] in
                    guard let self else { return }
                    self.defaults.set([String](), forKey: self.manualDoneKey)
                    self.apply(snapshot: state.snapshot, confirmed: [])
                })
            }
        }
        menu.addItem(.separator())
        menu.addItem(MenuClosureItem(L("关于与开源致谢", ja: "このアプリと謝辞", en: "About & Open-Source Credits")) { [weak self] in self?.showAbout() })
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
    }

    private enum CheckMode { case local, apple, appleAndChatGPT }

    func refreshAll(resume scenario: ScenarioID? = nil) {
        refreshAll(resume: scenario, mode: .local)
    }

    private func refreshAll(resume scenario: ScenarioID?, mode: CheckMode) {
        guard !checking, !busyOperation else { return }
        recheckOnReturn = nil
        recheckQwenBridgeOnReturn = false
        refreshToken += 1
        let token = refreshToken
        dismissOverlay()
        checking = true
        batchAIButton.isEnabled = false
        batchAIButton.setVisible(false)
        routeGuideButton?.isEnabled = false
        networkButton.isEnabled = false
        networkButton.setLoading(true)
        recoveryButton.isEnabled = false
        localButton.isEnabled = false
        let activity = mode == .local ? L("本机检查中…", ja: "本体を確認中…", en: "Checking Mac…") : L("联网检测中…", ja: "回線診断中…", en: "Checking network…")
        statusBadge.update(text: activity, tint: .secondaryLabelColor, width: 110...250)
        statusBadge.setLoading(true)
        for tile in tiles.values { tile.setStatus(.checking) }

        let readSnapshot = self.readSnapshot
        let finish: (NetworkProbeSnapshot) -> Void = { [weak self] probes in
            DispatchQueue.global(qos: .userInitiated).async {
                let snap = readSnapshot(probes)
                DispatchQueue.main.async { [weak self] in
                    guard let self, token == self.refreshToken else { return }
                    let saved = self.defaults.stringArray(forKey: self.manualDoneKey) ?? []
                    self.apply(snapshot: snap, confirmed: Set(saved))
                    if let scenario {
                        self.openManualStep(scenario)
                    } else if mode != .local {
                        self.showNetworkCheck()
                    }
                }
            }
        }
        switch mode {
        case .local:
            DispatchQueue.global(qos: .userInitiated).async {
                finish(.local(proxyMode: LocalSystemInspector.detectProxyMode()))
            }
        case .apple, .appleAndChatGPT:
            LiveNetworkProber.runAllProbes(includeChatGPT: mode == .appleAndChatGPT, completion: finish)
        }
    }

    func apply(snapshot: SystemEnvironmentSnapshot, confirmed: Set<String>) {
        checking = false
        lastChecked = Date()
        let nextState = LaunchpadState(snapshot: snapshot, manualConfirmed: confirmed)
        self.state = nextState

        for (index, tileID) in LaunchpadTileID.allCases.enumerated() {
            tiles[tileID]?.setStatus(nextState.status(forTile: tileID), delay: Double(index) * 0.026)
        }
        if let qbTile = tiles[.qwenBridge] {
            if snapshot.qwenBridge.running && !snapshot.qwenBridge.model.isEmpty {
                qbTile.toolTip = "\(LaunchpadTileID.qwenBridge.tileCaption) · \(snapshot.qwenBridge.model)"
            } else {
                qbTile.toolTip = LaunchpadTileID.qwenBridge.tileCaption
            }
        }

        recoveryButton.isEnabled = overlay == nil
        localButton.isEnabled = overlay == nil
        networkButton.setLoading(false)
        networkButton.isEnabled = overlay == nil
        networkButton.updateAppearance(title: L("网络检测", ja: "回線診断", en: "Network"), symbol: "network", symbolTint: .controlAccentColor)
        let badgeTint: NSColor = !snapshot.probes.wasTested ? .secondaryLabelColor
            : (snapshot.probes.pepGcc == "CN" || snapshot.probes.pepGcc == nil ? .systemOrange : .controlAccentColor)
        statusBadge.setLoading(false)
        let badgeTargetW = statusBadge.update(text: nextState.compactStatusChipText, tint: badgeTint, width: 110...250)

        let showRouteGuide = nextState.shouldOfferAIRouteGuide
        routeGuideButton.updateAppearance(title: L("路线怎么选？", ja: "ルート比較", en: "Compare Routes"))
        routeGuideButton.isHidden = !showRouteGuide
        routeGuideButton.isEnabled = overlay == nil && showRouteGuide
        if showRouteGuide {
            let guideTitle = L("路线怎么选？", ja: "ルート比較", en: "Compare Routes")
            let guideFont = routeGuideButton.font ?? NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            let textW = ceil((guideTitle as NSString).size(withAttributes: [.font: guideFont]).width)
            let iconW = routeGuideButton.image?.size.width ?? 14
            let guideW = min(136, max(84, textW + iconW + 28))
            let guideX = min(424 - guideW, 28 + badgeTargetW + 8)
            routeGuideButton.frame = NSRect(x: guideX.rounded(), y: 80, width: guideW.rounded(), height: 20)
        }

        let hasPending = !nextState.pendingScenarios.isEmpty
        batchAIButton.isEnabled = overlay == nil && hasPending
        batchAIButton.setVisible(hasPending)
        let title = L("Mac 外区伴侣 · 纯净版", ja: "MacOverseas Clean", en: "MacOverseas Clean")
        if heading.stringValue != title {
            GlassMotion.crossfade(heading)
            heading.stringValue = title
        }
    }

    // MARK: - Modal Overlay Presentation

    private func dismissOverlay() {
        guard !busyOperation else { return }
        ipQuery?.cancel()
        ipQuery = nil
        let departing = overlay
        overlay = nil
        departing?.dismissAnimated()
        if departing != nil { surface.setDimmed(false) }
        surface.grid.setAccessibilityHidden(false)
        for tile in tiles.values { tile.isEnabled = true }
        locationButton.isEnabled = true
        recoveryButton.isEnabled = !checking
        localButton.isEnabled = !checking
        networkButton.isEnabled = !checking
        languageButton.isEnabled = true
        moreButton.isEnabled = true
        batchAIButton.isEnabled = !checking && state?.pendingScenarios.isEmpty == false
        routeGuideButton.isEnabled = !checking && state?.shouldOfferAIRouteGuide == true
        window.makeFirstResponder(nil)
    }

    private func presentPopover(width: CGFloat, height: CGFloat, allowDismiss: Bool = true) -> FlippedView {
        ipQuery?.cancel()
        ipQuery = nil
        if let previous = overlay {
            window.makeFirstResponder(nil)
            previous.dismissAnimated()
        } else {
            surface.setDimmed(true)
        }
        for tile in tiles.values { tile.isEnabled = false }
        batchAIButton.isEnabled = false
        locationButton.isEnabled = false
        recoveryButton.isEnabled = false
        localButton.isEnabled = false
        routeGuideButton?.isEnabled = false
        networkButton.isEnabled = false
        languageButton.isEnabled = false
        moreButton.isEnabled = false
        surface.grid.setAccessibilityHidden(true)
        let modal = GlassModalOverlay(over: surface, width: width, height: height, allowDismiss: allowDismiss) { [weak self] in
            if allowDismiss { self?.dismissOverlay() }
        }
        overlay = modal
        return modal.body
    }

    private func showBusyModal(title: String, detail: String) {
        let body = presentPopover(width: 372, height: 158, allowDismiss: false)
        overlay?.addBusyIndicator()
        let headline = body.addText(title, 20, 68, 332, 24, size: 16, weight: .semibold)
        let subtitle = body.addText(detail, 20, 96, 332, 38, size: 12.5, secondary: true)
        GlassMotion.enter(headline, scale: 1, drop: 4, delay: 0.025)
        GlassMotion.enter(subtitle, scale: 1, drop: 4, delay: 0.055)
    }

    private func showNotice(
        title: String,
        details: String,
        glyph: String,
        tint: NSColor = .controlAccentColor,
        primaryTitle: String? = nil,
        primaryAction: (() -> Void)? = nil,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil,
        secondaryButtonAction: ((NSButton) -> Void)? = nil
    ) {
        let resolvedPrimaryTitle = primaryTitle ?? L("好的", ja: "OK", en: "OK")
        let detailW: CGFloat = 362
        let measureField = NSTextField(wrappingLabelWithString: details)
        measureField.font = .systemFont(ofSize: 12.5, weight: .regular)
        let measuredH = ceil(measureField.sizeThatFits(NSSize(width: detailW, height: 180)).height)
        let detailH = min(140, max(54, measuredH + 4))
        let buttonY = 94 + detailH + 12
        let modalH = min(334, buttonY + 34 + 18)
        let body = presentPopover(width: 406, height: modalH)
        let img = NSImageView()
        img.image = NSImage(systemSymbolName: glyph, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 34, weight: .medium))
        img.contentTintColor = tint
        body.place(img, 181, 16, 44, 42)
        body.addText(title, 18, 64, 370, 26, size: 17.5, weight: .semibold)
        body.addText(details, 22, 94, detailW, detailH, size: 12.5, secondary: true)
        if let secondaryTitle, (secondaryAction != nil || secondaryButtonAction != nil) {
            body.place(LaunchActionButton(secondaryTitle) { sender in
                if let secondaryButtonAction { secondaryButtonAction(sender) } else { secondaryAction?() }
            }, 28, buttonY, 170, 34)
            body.place(LaunchActionButton(resolvedPrimaryTitle, primary: true) { [weak self] _ in
                if let primaryAction { primaryAction() } else { self?.dismissOverlay() }
            }, 208, buttonY, 170, 34)
        } else {
            body.place(LaunchActionButton(resolvedPrimaryTitle, primary: true) { [weak self] _ in
                if let primaryAction { primaryAction() } else { self?.dismissOverlay() }
            }, 133, buttonY, 140, 34)
        }
    }

    // MARK: - Tile Flows

    func showAIRouteGuideModal(originScenario: ScenarioID? = nil) {
        guard !checking, !busyOperation else { NSSound.beep(); return }
        let modalW: CGFloat = 544
        let modalH: CGFloat = 326
        let body = presentPopover(width: modalW, height: modalH)

        body.addText(
            L("两条路线怎么选？", ja: "2つのAIルートの選び方", en: "Choose Your AI Route"),
            22, 16, 460, 24,
            size: 17, weight: .bold, alignment: .left
        )
        body.addText(
            L(
                "国行 macOS 27.3+ 两种方案同一时刻二选一；装完随时可在「安全回退（⌘0）」一键卸载互换，不会锁死。",
                ja: "中国版 macOS 27.3+ では同時にどちらか一方のみ有効。「安全な復元（⌘0）」でいつでも解除・切替できます。",
                en: "On China macOS 27.3+, pick one route at a time. You can uninstall and switch anytime via Restore (⌘0)."
            ),
            22, 41, 500, 30,
            size: 11.5, secondary: true, alignment: .left
        )

        let cardY: CGFloat = 78
        let cardW: CGFloat = 244
        let cardH: CGFloat = 230
        let leftCard = FeedbackCardView(cornerRadius: 14, tone: .accent)
        let rightCard = FeedbackCardView(cornerRadius: 14, tone: .neutral)
        body.place(leftCard, 22, cardY, cardW, cardH)
        body.place(rightCard, 278, cardY, cardW, cardH)

        func addRouteCard(
            _ card: FeedbackCardView,
            badgeText: String,
            badgeTint: NSColor,
            title: String,
            bullets: [(text: String, caution: Bool)],
            buttonTitle: String,
            buttonSymbol: String,
            primary: Bool,
            action: @escaping () -> Void
        ) {
            let pill = GlassBadgePill(text: badgeText, tint: badgeTint, fontSize: 10)
            let pillW = min(cardW - 28, max(96, ceil(pill.fittingSize.width) + 12))
            card.place(pill, 14, 14, pillW, 20)
            card.addText(title, 14, 42, cardW - 28, 22, size: 14, weight: .semibold, alignment: .left)

            var by: CGFloat = 70
            for item in bullets {
                let lbl = NSTextField(wrappingLabelWithString: item.text)
                lbl.font = .systemFont(ofSize: 11.5, weight: .regular)
                lbl.textColor = item.caution ? .secondaryLabelColor : .labelColor
                lbl.isSelectable = false
                card.place(lbl, 14, by, cardW - 28, 32)
                by += 36
            }

            let btn = LaunchActionButton(buttonTitle, symbol: buttonSymbol, primary: primary) { _ in action() }
            btn.font = .systemFont(ofSize: 12.5, weight: primary ? .semibold : .medium)
            card.place(btn, 14, cardH - 46, cardW - 28, 32)
        }

        addRouteCard(
            leftCard,
            badgeText: L("推荐 · 免关 SIP", ja: "推奨 · SIP 不要", en: "Recommended · No SIP"),
            badgeTint: .systemGreen,
            title: L("千问换任意模型", ja: "Qwen 橋で任意モデル", en: "Any AI via Qwen Bridge"),
            bullets: [
                (L("✓ 不进恢复模式，Mac 照常开 iOS App", ja: "✓ リカバリ不要・iOS アプリも動作", en: "✓ No Recovery Mode; iOS apps stay working"), false),
                (L("✓ 国行自带 Apple 智能 + Siri 换任意模型", ja: "✓ Apple Intelligence + 任意の LLM へ接続", en: "✓ Built-in CN AI + Claude / GPT / DeepSeek"), false),
                (L("△ 不含海外原生 ChatGPT / News / 国际地图", ja: "△ 海外純正 ChatGPT / News / 地図は対象外", en: "△ Excludes native ChatGPT, News & Global Maps"), true),
            ],
            buttonTitle: L("选免 SIP 路线", ja: "SIP 不要ルートを選ぶ", en: "Use No-SIP Route"),
            buttonSymbol: "bolt.shield.fill",
            primary: true
        ) { [weak self] in
            guard let self else { return }
            self.defaults.set(true, forKey: self.seenAIRouteGuideKey)
            self.showQwenBridgeModal()
        }

        let overseasTarget = originScenario ?? .appleIntelligence
        addRouteCard(
            rightCard,
            badgeText: L("进阶 · 需恢复模式", ja: "上級 · リカバリ必要", en: "Advanced · Recovery"),
            badgeTint: .systemOrange,
            title: L("全套海外解锁", ja: "海外フル解除", en: "Full Overseas Unlock"),
            bullets: [
                (L("✓ 解锁海外 Apple 智能 + 原生 ChatGPT", ja: "✓ 海外 Apple Intelligence + 純正 ChatGPT", en: "✓ Global Apple Intelligence + native ChatGPT"), false),
                (L("✓ 同步畅用 Apple News、国际版 3D 地图", ja: "✓ Apple News・海外 3D マップも利用可", en: "✓ Includes Apple News & Global 3D Maps"), false),
                (L("△ 需恢复模式放行 kext（暂不可开 iOS App）", ja: "△ kext 許可が必要（iOS アプリ一時停止）", en: "△ Needs kext unlock (pauses iOS apps on Mac)"), true),
            ],
            buttonTitle: L("选全套海外路线", ja: "海外フル解除を選ぶ", en: "Use Overseas Route"),
            buttonSymbol: "globe",
            primary: false
        ) { [weak self] in
            guard let self else { return }
            self.defaults.set(true, forKey: self.seenAIRouteGuideKey)
            self.openTile(overseasTarget, bypassRouteGuide: true)
        }
    }

    private func openRecoveryCard() {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        showRecoveryCard(state.snapshot)
    }

    private func openTile(_ tileID: LaunchpadTileID) {
        if let scenario = tileID.scenario {
            openTile(scenario)
            return
        }
        openQwenBridgeTile()
    }

    private func openQwenBridgeTile(bypassRouteGuide: Bool = false) {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        if !bypassRouteGuide && state.shouldOfferAIRouteGuide && !defaults.bool(forKey: seenAIRouteGuideKey) {
            showAIRouteGuideModal(originScenario: nil)
            return
        }
        switch state.status(forTile: .qwenBridge) {
        case .bridgeRunning, .bridgeNeedsUpgrade, .bridgeNeedsQwen, .bridgeStopped, .bridgeReady:
            showQwenBridgeModal()
        case .bridgeOSOnly:
            showNotice(
                title: L("Siri 使用任何模型 · macOS 27.3+ 专有", ja: "Siri で任意モデル · macOS 27.3+ 専用", en: "Siri Any Model · macOS 27.3+ Only"),
                details: L(
                    "「Siri 使用任何模型」利用 macOS 27.3+ 国行千问入口实现免关 SIP 替换为 GPT / Claude / Gemini / DeepSeek 等大模型，仅适用于 Apple Silicon 且运行 macOS 27.3+ 的 Mac；当前系统切外区后直接使用原生 ChatGPT 扩展即可。",
                    ja: "「Siri で任意モデル」は macOS 27.3+ の中国 Qwen 枠から SIP 不要で GPT / Claude / Gemini / DeepSeek 等へ接続する機能です（Apple シリコン・macOS 27.3+ 専用）。現在の環境では海外切替後に純正 ChatGPT 拡張をそのまま利用できます。",
                    en: "\"Siri Any Model\" bridges macOS 27.3+'s China Qwen extension to GPT, Claude, Gemini, DeepSeek, or any model without disabling SIP (Apple silicon, macOS 27.3+ only). On this system, switch region and use the native ChatGPT extension directly."
                ),
                glyph: "bolt.shield",
                tint: .secondaryLabelColor
            )
        case .bridgeNotNeeded:
            showNotice(
                title: L("Siri 使用任何模型 · 外区无需启用", ja: "Siri で任意モデル · 海外枠のため不要", en: "Siri Any Model · Not Needed"),
                details: L(
                    "当前 Mac 已处于海外轨道，可直接使用原生 ChatGPT 扩展，无需通过千问入口桥接。",
                    ja: "この Mac はすでに海外枠（RoW）のため、純正 ChatGPT 拡張をそのまま利用できます。ブリッジは不要です。",
                    en: "This Mac is already on the overseas track and can use the native ChatGPT extension directly — no Qwen Bridge needed."
                ),
                glyph: "checkmark.shield",
                tint: .systemGreen,
                secondaryTitle: L("仍要查看设置", ja: "設定画面を開く", en: "View Settings Anyway"),
                secondaryAction: { [weak self] in self?.showQwenBridgeModal() }
            )
        default:
            showQwenBridgeModal()
        }
    }

    private func openTile(_ scenario: ScenarioID, bypassRouteGuide: Bool = false, bypassBridgeCovered: Bool = false) {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        if !bypassRouteGuide
            && (scenario == .appleIntelligence || scenario == .chatgptExtension)
            && state.shouldOfferAIRouteGuide
            && !defaults.bool(forKey: seenAIRouteGuideKey) {
            showAIRouteGuideModal(originScenario: scenario)
            return
        }
        let tileStatus = state.status(for: scenario)
        if tileStatus == .bridgeCovered && !bypassBridgeCovered {
            let siriTarget = state.availableLaunchTarget(for: .appleIntelligence)
            showNotice(
                title: L("Apple 智能 · 桥接无需解锁", ja: "Apple Intelligence · 解除不要", en: "Apple Intelligence · Not Needed"),
                details: L(
                    "当前正在使用免关 SIP 千问桥接（国行 27.3+ 原生自带 Apple 智能），无需改区码或进恢复模式。\n\n仅当你想改走全套海外解锁时，再点下方切换（建议先在「安全回退」停用桥接）。",
                    ja: "現在 SIP 不要の Qwen ブリッジで任意モデルを利用中のため、地域コード解除やリカバリ設定は不要です（中国版 27.3+ は標準で Apple Intelligence 対応）。\n\n海外フル解除へ切替えたい場合のみ下から続行してください。",
                    en: "You're already on Zero-SIP Qwen Bridge (macOS 27.3+ China includes native Apple Intelligence), so no region unlock or Recovery Mode is needed.\n\nOnly continue below if you want to switch to the full overseas unlock."
                ),
                glyph: "checkmark.shield.fill",
                tint: .systemGreen,
                primaryTitle: siriTarget?.buttonTitle,
                primaryAction: siriTarget.map { target in { [weak self] in self?.launchAvailableTarget(target) } },
                secondaryTitle: L("仍要切海外版", ja: "海外版へ切替", en: "Switch to Overseas"),
                secondaryAction: { [weak self] in self?.openTile(scenario, bypassRouteGuide: true, bypassBridgeCovered: true) }
            )
            return
        }
        switch tileStatus {
        case .checking:
            return
        case .needsNetwork:
            showNetworkCheck(resume: scenario)
        case .needsAppleIntelligence:
            showNotice(title: L("先检查 Apple 智能", ja: "Apple Intelligence の確認", en: "Check Apple Intelligence first"),
                       details: L("ChatGPT 扩展依赖 Apple 智能。请先确认系统资格和相关设置。", ja: "ChatGPT 拡張には Apple Intelligence が必要です。利用資格と設定をご確認ください。", en: "The ChatGPT extension requires Apple Intelligence. Check eligibility and settings first."),
                       glyph: "apple.intelligence", primaryTitle: L("查看 Apple 智能", ja: "設定を確認", en: "Check Apple AI"),
                       primaryAction: { [weak self] in self?.openTile(ScenarioID.appleIntelligence) })
        case .unknownEligibility:
            showNotice(title: L("未能读取系统资格", ja: "利用資格を取得できません", en: "Eligibility unknown"),
                       details: L("请到系统设置中确认 Apple 智能是否可用。", ja: "システム設定で Apple Intelligence の状態をご確認ください。", en: "Check Apple Intelligence availability in System Settings."),
                       glyph: "questionmark.circle", primaryTitle: L("打开系统设置", ja: "システム設定を開く", en: "Open Settings"),
                       primaryAction: { [weak self] in self?.openExternalURL("x-apple.systempreferences:com.apple.Siri-Settings.extension") })
        case .bridgeRunning, .bridgeNeedsUpgrade, .bridgeNeedsQwen, .bridgeStopped, .bridgeReady, .bridgeOSOnly, .bridgeNotNeeded:
            openQwenBridgeTile()
            return
        case .available:
            let launchTarget = state.availableLaunchTarget(for: scenario)
            let launchAction: (() -> Void)? = launchTarget.map { target in
                { [weak self] in self?.launchAvailableTarget(target) }
            }
            if scenario == .appleIntelligence && state.shouldShowAppleCDNNotice {
                let cdn = state.snapshot.probes.appleCDN
                let spd = state.snapshot.appleCDNSpeedup
                let extraNote: String
                let secondaryLabel: String
                if cdn.status.isSlowProxied {
                    extraNote = L(
                        "\n\n注意：检测到 Apple 模型 CDN 疑似误走慢速代理（\(cdn.status.shortText)），下载大模型易卡 13%（普通 Siri 仍可用）。",
                        ja: "\n\n注意：Apple モデル CDN が低速プロキシ経由（\(cdn.status.shortText)）になっているため、モデル取得が 13% で止まりやすくなっています。",
                        en: "\n\nNote: Apple Model CDN appears routed through a slow proxy (\(cdn.status.shortText)), which often stalls model downloads at 13% (basic Siri still works)."
                    )
                    secondaryLabel = L("模型卡 13%？去提速", ja: "13%停止対策を見る", en: "Stuck at 13%? Fix")
                } else if spd.hostsSpeedupActive {
                    extraNote = L(
                        "\n\n提示：本机 Apple CDN 临时加速生效中（\(cdn.status.shortText)）；下载完或带出门前记得一键还原。",
                        ja: "\n\nヒント：一時 Apple CDN 高速化が有効です（\(cdn.status.shortText)）。完了後や外出前に復元してください。",
                        en: "\n\nNote: Temporary Apple CDN speedup is active (\(cdn.status.shortText)). Restore it once downloads finish or before switching networks."
                    )
                    secondaryLabel = L("管理临时 CDN 加速", ja: "一時高速化を管理", en: "Manage CDN Speedup")
                } else {
                    extraNote = L(
                        "\n\n检测到系统正在后台下载 \(spd.activeUAFDownloadCount) 项 Apple 智能模型（CDN：\(cdn.status.shortText)）。",
                        ja: "\n\nバックグラウンドで \(spd.activeUAFDownloadCount) 件の Apple Intelligence モデルを取得中です（CDN：\(cdn.status.shortText)）。",
                        en: "\n\nmacOS is downloading \(spd.activeUAFDownloadCount) Apple Intelligence model(s) in the background (CDN: \(cdn.status.shortText))."
                    )
                    secondaryLabel = L("查看模型下载加速", ja: "CDN 高速化を見る", en: "View CDN Speedup")
                }
                showNotice(
                    title: L("\(scenario.tileCaption) · 检查通过", ja: "\(scenario.tileCaption) · 確認済み", en: "\(scenario.tileCaption) · Checks passed"),
                    details: state.availableNote(for: scenario) + extraNote,
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: launchTarget?.buttonTitle,
                    primaryAction: launchAction,
                    secondaryTitle: secondaryLabel,
                    secondaryAction: { [weak self] in self?.showAppleCDNSpeedupModal() }
                )
                return
            }
            if (scenario == .appleIntelligence || scenario == .chatgptExtension) && state.snapshot.qwenBridge.installed {
                let qb = state.snapshot.qwenBridge
                let qbNote = qb.running
                    ? L("\n\n免关 SIP 千问桥接运行中（\(qb.provider.uppercased()) · \(qb.model)），已覆盖 Siri 对话、写作工具、视觉智能与画图。", ja: "\n\nSIP 不要 Qwen ブリッジが稼働中（\(qb.provider.uppercased()) · \(qb.model)）。Siri・作文・視覚・画像生成に対応しています。", en: "\n\nNo-SIP Qwen Bridge is active (\(qb.provider.uppercased()) · \(qb.model)), powering Siri chat, Writing Tools, Visual Intelligence, and image generation.")
                    : L("\n\n检测到已安装免关 SIP 千问桥接（当前未运行），可点击下方管理或彻底清理。", ja: "\n\nSIP 不要 Qwen ブリッジが導入済み（停止中）です。下から管理または削除できます。", en: "\n\nNo-SIP Qwen Bridge is installed (currently stopped). Click below to manage or completely remove it.")
                showNotice(
                    title: L("\(scenario.tileCaption) · 已可用", ja: "\(scenario.tileCaption) · 利用可能", en: "\(scenario.tileCaption) · Ready"),
                    details: state.availableNote(for: scenario) + qbNote,
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: launchTarget?.buttonTitle,
                    primaryAction: launchAction,
                    secondaryTitle: L("管理千问桥接", ja: "Qwen 橋を管理", en: "Manage Bridge"),
                    secondaryAction: { [weak self] in self?.showQwenBridgeModal() }
                )
                return
            }
            showNotice(
                title: L("\(scenario.tileCaption) · 检查通过", ja: "\(scenario.tileCaption) · 確認済み", en: "\(scenario.tileCaption) · Checks passed"),
                details: state.availableNote(for: scenario),
                glyph: "checkmark.circle.fill",
                tint: .systemGreen,
                primaryTitle: launchTarget?.buttonTitle,
                primaryAction: launchAction,
                secondaryTitle: L("预览排障文本", ja: "診断テキスト", en: "Preview report"),
                secondaryAction: { [weak self] in self?.copyTroubleshootingFallback(for: scenario) }
            )
        case .unsupported:
            showNotice(
                title: L("\(scenario.tileCaption) · 暂不支持", ja: "\(scenario.tileCaption) · 非対応", en: "\(scenario.tileCaption) · Unsupported"),
                details: state.unsupportedReason(for: scenario),
                glyph: "desktopcomputer",
                tint: .secondaryLabelColor
            )
        case .recovery:
            showRecoveryCard(state.snapshot)
        case .remaining, .overseasRemaining, .confirm, .bridgeCovered:
            let todo = state.remainingSteps(for: scenario)
            guard let first = todo.first else { return }
            if scenario == .chatgptExtension
                && todo.count == 1
                && first.id == "gpt.step2"
                && state.snapshot.qwenBridge.isHealthy
                && state.snapshot.systemQwenExtension == .disabled {
                openManualStep(scenario)
                return
            }
            let action = state.nextAction(for: first)
            let done = state.completedCount(for: scenario)
            let total = state.totalSteps(for: scenario)
            let progressText = done > 0
                ? L("（已完成 \(done)/\(total) 步）", ja: "（\(done)/\(total) 完了）", en: "(\(done)/\(total) done)")
                : L("（共 \(total) 步）", ja: "（全 \(total) ステップ）", en: "(\(total) steps)")

            let showCDNFooter = (scenario == .appleIntelligence && state.shouldShowAppleCDNNotice)
            let showQwenBridgeChoice = (scenario == .appleIntelligence || scenario == .chatgptExtension)
                && state.snapshot.isEligibleForQwenBridgeUI
            if showQwenBridgeChoice {
                let qb = state.snapshot.qwenBridge
                let qbTitle: String
                let qbSymbol: String
                if qb.running {
                    qbTitle = L("管理千问桥接", ja: "Qwen 橋を管理", en: "Manage Bridge")
                    qbSymbol = "checkmark.shield.fill"
                } else if qb.installed {
                    qbTitle = L("重新启用千问桥接", ja: "Qwen 橋を再起動", en: "Restart Bridge")
                    qbSymbol = "exclamationmark.shield.fill"
                } else {
                    qbTitle = L("免 SIP 换大模型", ja: "SIP 不要モデル切替", en: "Any AI (No SIP)")
                    qbSymbol = "bolt.shield.fill"
                }
                let needsRecoveryBrake = (action.destination == .builtInRecoveryGuide && !qb.installed)
                let summaryText = needsRecoveryBrake
                    ? L(
                        "仅用免 SIP 桥接换 Siri 模型无需点此项，选左侧即可；仅解锁海外版需进恢复模式。",
                        ja: "Siri モデル切替（ブリッジ）だけなら左を選択（本項目不要）。海外版フル解除のみリカバリ必要。",
                        en: "Skip this for Zero-SIP Siri Bridge—pick left instead. Recovery Mode is only for full overseas unlock."
                    )
                    : action.summary

                let body = presentPopover(width: 520, height: showCDNFooter ? 270 : 236)
                body.place(NSImageView(image: scenario.launchIcon), 18, 16, 54, 54).imageScaling = .scaleProportionallyUpOrDown
                body.addText(L("\(scenario.tileCaption) · 差 \(todo.count) 步", ja: "\(scenario.tileCaption) · 残り \(todo.count) 件", en: "\(scenario.tileCaption) · \(todo.count) Left"), 82, 16, 388, 24, size: 17, weight: .semibold, alignment: .left)
                body.addText(summaryText + " " + progressText, 82, 42, 416, 48, size: 12.5, secondary: true, alignment: .left)

                let qbTile = makeChoiceTile(qbTitle, symbol: qbSymbol, primary: true, symbolTint: nil) { [weak self] _ in
                    self?.showQwenBridgeModal()
                }
                qbTile.toolTip = L(
                    "macOS 27.3+ 及以上版本可通过千问桥接使用其他模型，无需更改 SIP",
                    ja: "macOS 27.3+ 専用：SIP・Surge 不要で Qwen 枠を GPT / Claude / Gemini へ切替",
                    en: "macOS 27.3+ only: Bridge China Qwen to GPT, Claude, Gemini, or any model without disabling SIP or using Surge"
                )
                let aiTile = makeChoiceTile(L("预览排障文本", ja: "診断テキスト", en: "Preview report"), symbol: "doc.text", primary: false) { [weak self] _ in
                    self?.handoffToAI(scenario)
                }
                let ownLabel: String
                if first.isManualCheckable && todo.count == 1 {
                    ownLabel = L("确认设置", ja: "設定を確認", en: "Confirm settings")
                } else if needsRecoveryBrake {
                    ownLabel = L("进恢复模式解锁", ja: "リカバリで解除", en: "Recovery Unlock")
                } else {
                    ownLabel = L("开始设置", ja: "設定を開始", en: "Start setup")
                }
                let ownTile = makeChoiceTile(ownLabel, symbol: needsRecoveryBrake ? "exclamationmark.shield" : "wand.and.stars", primary: false) { [weak self] _ in
                    self?.openManualStep(scenario)
                }

                let group = FlippedView(frame: NSRect(x: 0, y: 0, width: 484, height: 116))
                group.place(qbTile, 0, 0, 154, 116)
                group.place(aiTile, 165, 0, 154, 116)
                group.place(ownTile, 330, 0, 154, 116)
                if #available(macOS 26.0, *) {
                    let glass = NSGlassEffectContainerView()
                    glass.spacing = 6
                    glass.contentView = group
                    body.place(glass, 18, 102, 484, 116)
                } else {
                    body.place(group, 18, 102, 484, 116)
                }
                if showCDNFooter {
                    let cdnTitle = state.snapshot.appleCDNSpeedup.hostsSpeedupActive
                        ? L("Apple 模型 CDN 临时加速生效中 · 点击管理或还原", ja: "Apple モデル CDN 一時高速化が有効 · 管理・復元", en: "Apple CDN Speedup Active · Click to Manage or Restore")
                        : L("模型下载卡 13%？查看 CDN 直连国内满速方案", ja: "モデル取得が 13% で停止？CDN 直結高速化を見る", en: "Download Stuck at 13%? View Direct CDN Speedup")
                    let cdnBtn = LaunchActionButton(cdnTitle, symbol: "bolt.horizontal.circle", symbolTint: .systemOrange) { [weak self] _ in
                        self?.showAppleCDNSpeedupModal()
                    }
                    cdnBtn.font = .systemFont(ofSize: 12, weight: .medium)
                    body.place(cdnBtn, 18, 226, 484, 30)
                }
                window.makeFirstResponder(qbTile)
                return
            }

            let body = presentPopover(width: 468, height: showCDNFooter ? 264 : 228)
            body.place(NSImageView(image: scenario.launchIcon), 18, 16, 54, 54).imageScaling = .scaleProportionallyUpOrDown
            body.addText(L("\(scenario.tileCaption) · 差 \(todo.count) 步", ja: "\(scenario.tileCaption) · 残り \(todo.count) 件", en: "\(scenario.tileCaption) · \(todo.count) Left"), 82, 16, 336, 24, size: 17, weight: .semibold, alignment: .left)
            body.addText(action.summary + " " + progressText, 82, 42, 364, 48, size: 12.5, secondary: true, alignment: .left)

            let aiTile = makeChoiceTile(L("预览排障文本", ja: "診断テキスト", en: "Preview report"), symbol: "doc.text", primary: false) { [weak self] _ in
                self?.handoffToAI(scenario)
            }
            let ownLabel = first.isManualCheckable ? L("确认设置", ja: "設定を確認", en: "Confirm setup") : L("开始设置", ja: "設定を始める", en: "Start setup")
            let ownTile = makeChoiceTile(ownLabel, symbol: "slider.horizontal.3", primary: true) { [weak self] _ in
                self?.openManualStep(scenario)
            }

            let group = FlippedView(frame: NSRect(x: 0, y: 0, width: 432, height: 112))
            group.place(ownTile, 0, 0, 211, 112)
            group.place(aiTile, 221, 0, 211, 112)
            if #available(macOS 26.0, *) {
                let glass = NSGlassEffectContainerView()
                glass.spacing = 6
                glass.contentView = group
                body.place(glass, 18, 98, 432, 112)
            } else {
                body.place(group, 18, 98, 432, 112)
            }
            if showCDNFooter {
                let cdn = state.snapshot.probes.appleCDN
                let spd = state.snapshot.appleCDNSpeedup
                let footerLabel: String
                let footerTint: NSColor
                if cdn.status.isSlowProxied {
                    footerLabel = L("模型 CDN 误走慢速代理（易卡 13%）· 点此提速", ja: "モデル CDN が低速プロキシ経由（13%停止注意）· 高速化を見る", en: "Model CDN on Slow Proxy (13% Risk) · Speed Up")
                    footerTint = .systemOrange
                } else if spd.hostsSpeedupActive {
                    footerLabel = L("Apple CDN 临时加速生效中 · 点此查看或还原", ja: "Apple CDN 一時高速化が有効 · 管理・復元を開く", en: "Apple CDN Speedup Active · Manage or Restore")
                    footerTint = .systemBlue
                } else {
                    footerLabel = L("检测到正在下载 \(spd.activeUAFDownloadCount) 项模型 · 查看 CDN 加速", ja: "\(spd.activeUAFDownloadCount) 件のモデルを取得中 · CDN 高速化を見る", en: "Downloading \(spd.activeUAFDownloadCount) Model(s) · View CDN Speedup")
                    footerTint = .controlAccentColor
                }
                let cdnBtn = LaunchActionButton(footerLabel, symbol: "bolt.horizontal.circle.fill", symbolTint: footerTint) { [weak self] _ in
                    self?.showAppleCDNSpeedupModal()
                }
                cdnBtn.font = .systemFont(ofSize: 12, weight: .medium)
                body.place(cdnBtn, 18, 220, 432, 30)
            }
            window.makeFirstResponder(ownTile)
        }
    }

    private func openManualStep(_ scenario: ScenarioID) {
        guard let state else { return }
        switch state.status(for: scenario) {
        case .remaining, .overseasRemaining, .bridgeCovered, .confirm: break
        default: openTile(scenario); return
        }
        guard let step = state.remainingSteps(for: scenario).first else {
            openTile(scenario)
            return
        }
        let action = state.nextAction(for: step)
        let done = state.completedCount(for: scenario)
        let total = state.totalSteps(for: scenario)
        let hasExtra = action.canCopyProxyAI || action.canRefreshPCC
        let height: CGFloat = hasExtra ? 268 : 228

        let body = presentPopover(width: 434, height: height)
        body.addText(L("\(scenario.tileCaption) · 第 \(step.number)/\(total) 步", ja: "\(scenario.tileCaption) · ステップ \(step.number)/\(total)", en: "\(scenario.tileCaption) · Step \(step.number)/\(total)"), 38, 18, 358, 26, size: 17, weight: .semibold)
        let subHint = done > 0
            ? L("已完成 \(done) 步已自动跳过", ja: "完了済み \(done) ステップは自動スキップ", en: "\(done) completed step(s) skipped automatically")
            : L("全程无需跳转外部项目", ja: "外部ツール不要でアプリ内完結", en: "All handled in-app — no external tools needed")
        body.addText(subHint, 24, 44, 386, 18, size: 11.5, secondary: true)
        body.addText(action.summary, 22, 66, 390, 50, size: 12.5)

        let btnSymbol: String
        switch action.destination {
        case .builtInLocation: btnSymbol = "location.fill"
        case .builtInSwitchRegionToUS: btnSymbol = "globe"
        case .builtInResetMapsCache: btnSymbol = "trash.circle"
        case .builtInRegionSpoofInstall, .builtInRegionSpoofRefresh, .builtInRegionSpoofUnlockAndRefresh: btnSymbol = "bolt.shield.fill"
        case .builtInRecoveryGuide: btnSymbol = "list.number"
        case .copyBootArgsCleanup: btnSymbol = "terminal"
        case .settings: btnSymbol = "gearshape"
        case .networkApp: btnSymbol = "network"
        }

        body.place(
            LaunchActionButton(action.buttonLabel, symbol: btnSymbol, primary: true) { [weak self] _ in
                self?.performDestination(action.destination, for: scenario)
            },
            79, 122, 276, 36
        )

        body.place(
            LaunchActionButton(
                step.isManualCheckable ? L("我已确认完成", ja: "完了を確認しました", en: "I've Completed This") : L("我改好了，重新检测", ja: "設定完了・再診断", en: "Done, Recheck Now"),
                symbol: step.isManualCheckable ? "checkmark" : "arrow.clockwise"
            ) { [weak self] _ in
                guard let self else { return }
                if step.isManualCheckable {
                    var updated = state.manualConfirmed
                    updated.insert(step.id)
                    self.defaults.set(Array(updated), forKey: self.manualDoneKey)
                    self.apply(snapshot: state.snapshot, confirmed: updated)
                    self.openManualStep(scenario)
                } else {
                    if step.relatedProxySection { self.showNetworkCheck(resume: scenario) }
                    else { self.refreshAll(resume: scenario) }
                }
            },
            79, 166, 276, 35
        )

        if hasExtra {
            if action.canCopyProxyAI && action.canRefreshPCC {
                body.place(
                    LaunchActionButton(L("预览代理配置建议", ja: "プロキシ設定のヒント", en: "Review proxy settings"), symbol: "sparkles") { [weak self] _ in
                        self?.handoffProxyToAI(for: scenario)
                    },
                    26, 212, 188, 32
                )
                body.place(
                    LaunchActionButton(L("刷新 PCC 服务", ja: "PCC サービスを更新", en: "Refresh PCC"), symbol: "network") { [weak self] _ in
                        self?.refreshPCCDaemons()
                    },
                    220, 212, 188, 32
                )
            } else if action.canCopyProxyAI {
                body.place(
                    LaunchActionButton(L("预览代理配置建议", ja: "プロキシ設定のヒント", en: "Review proxy settings"), symbol: "sparkles") { [weak self] _ in
                        self?.handoffProxyToAI(for: scenario)
                    },
                    79, 212, 276, 32
                )
            } else if action.canRefreshPCC {
                body.place(
                    LaunchActionButton(L("刷新 Siri / PCC 服务", ja: "Siri / PCC サービスを更新", en: "Refresh Siri / PCC Services"), symbol: "network") { [weak self] _ in
                        self?.refreshPCCDaemons()
                    },
                    79, 212, 276, 32
                )
            }
        }
    }

    // MARK: - Built-In CH/A Recovery Guide & One-Click RegionSpoof Flow

    private func showRecoveryModeGuideModal(for scenario: ScenarioID) {
        let offerBridgeEscape = (state?.snapshot.isEligibleForQwenBridgeUI == true && state?.snapshot.qwenBridge.installed != true)
        let body = presentPopover(width: 486, height: offerBridgeEscape ? 344 : 304)
        body.addText(L("国行解锁前 · 恢复模式 3 步（仅需做 1 次）", ja: "中国本土版解除前 · リカバリモード 3 ステップ（初回のみ）", en: "Before CH/A Unlock · Recovery Mode (3 Steps)"), 34, 16, 418, 24, size: 15.5, weight: .semibold)
        let steps = L(
            """
            1. 关机后长按电源键进入「选项」→ 顶部菜单栏「实用工具 → 启动安全性实用工具」→ 选「降低安全性」，勾选「允许用户管理来自被认可开发者的内核扩展」。
            2. 在同一次恢复模式打开「终端」，执行下面这行命令（顺序不能反）：
               csrutil enable --without kext
            3. 输入 reboot 重启回到桌面，再次点这里就能直接「一键安装国行区码解锁」。
            """,
            ja: """
            1. システム終了後、電源ボタン長押しで「オプション」→ メニューバー「ユーティリティ → 起動セキュリティユーティリティ」→「低セキュリティ」を選び、「確認済みの開発元からのカーネル機能拡張のユーザ管理を許可」にチェック。
            2. 同じリカバリモードで「ターミナル」を開き、次を実行（順序厳守）：
               csrutil enable --without kext
            3. reboot で再起動し、デスクトップへ戻ったら本アプリでワンクリック導入できます。
            """,
            en: """
            1. Shut down, hold Power for Options → Utilities → Startup Security Utility → choose Reduced Security and check "Allow user management of kernel extensions from identified developers".
            2. In the same Recovery session, open Terminal and run (in this exact order):
               csrutil enable --without kext
            3. Run reboot to return to macOS, then click here to install RegionSpoof in one click.
            """
        )
        body.addText(steps, 22, 46, 442, 142, size: 12, alignment: .left)
        body.addText(
            L(
                "提示：放行第三方扩展后本机将无法运行 iPhone/iPad 版 App，随时可在「安全回退」一键卸载还原。",
                ja: "注意：カーネル拡張を許可すると Mac 上で iPhone/iPad アプリは起動できなくなります。「安全な復元」からいつでもアンインストール可能です。",
                en: "Note: Allowing third-party kexts disables iPhone/iPad apps on this Mac. You can uninstall anytime via Safe Restore."
            ),
            22, 190, 442, 32, size: 11.5, secondary: true, alignment: .left
        )

        var actionY: CGFloat = 232
        if offerBridgeEscape {
            let bridgeBtn = LaunchActionButton(
                L("只想给 Siri 换模型？无需关 SIP，点此改用免 SIP 桥接", ja: "Siri モデル切替だけ？リカバリ不要の SIP 不要ブリッジへ", en: "Just want Any AI for Siri? Skip Recovery → No-SIP Bridge"),
                symbol: "bolt.shield.fill",
                symbolTint: .systemGreen
            ) { [weak self] _ in
                self?.showQwenBridgeModal()
            }
            bridgeBtn.font = .systemFont(ofSize: 12, weight: .semibold)
            body.place(bridgeBtn, 24, 228, 438, 30)
            actionY = 266
        }

        body.place(
            LaunchActionButton(L("复制恢复模式命令", ja: "リカバリ用コマンドをコピー", en: "Copy Recovery Command"), symbol: "doc.on.doc", primary: true) { [weak self] sender in
                if self?.copyToPasteboard("csrutil enable --without kext") == true {
                    sender.title = L("已复制命令", ja: "コピー済み", en: "Command Copied")
                }
            },
            24, actionY, 212, 34
        )
        body.place(
            LaunchActionButton(L("我已重启，重新检测", ja: "再起動済み・再診断", en: "Restarted, Recheck"), symbol: "arrow.clockwise") { [weak self] _ in
                self?.refreshAll(resume: scenario)
            },
            250, actionY, 212, 34
        )
        body.place(
            LaunchActionButton(L("已完成上述 2 步？直接一键安装", ja: "手順 1・2 完了済み？直接導入する", en: "Steps 1–2 Done? Install Now"), symbol: "bolt.shield") { [weak self] _ in
                self?.confirmAndRunRegionSpoof(.install, for: scenario)
            },
            108, actionY + 38, 270, 24
        )
    }

    static func copiedEligibilityUnlockDetails(for unlockCmd: String, lockedCount: Int) -> String {
        if unlockCmd.count <= 140 {
            return L(
                "已在剪贴板放入：\n\(unlockCmd)\n\n解除锁定后回到软件重新检测即可。",
                ja: "クリップボードにコピーしました：\n\(unlockCmd)\n\nロック解除後にアプリで再診断してください。",
                en: "Copied to clipboard:\n\(unlockCmd)\n\nRun it in Terminal to unlock, then return here and recheck."
            )
        }
        return L(
            "已复制涉及 \(max(1, lockedCount)) 处官方资格文件的 chflags 解锁命令。请粘贴到终端执行（需完全磁盘访问权限；若仍提示 Operation not permitted，需在恢复模式解除），完成后回到软件重新检测即可。",
            ja: "公式資格ファイル \(max(1, lockedCount)) 件分の chflags 解除コマンドをコピーしました。ターミナル（フルディスクアクセス許可済み）で実行し、Operation not permitted が出る場合はリカバリモードで解除してから再診断してください。",
            en: "Copied the chflags unlock command for \(max(1, lockedCount)) official eligibility files. Run it in Terminal with Full Disk Access (if Operation not permitted persists, unlock in Recovery Mode), then return and recheck."
        )
    }

    private func confirmAndRunRegionSpoof(_ command: RegionSpoofCommand, for scenario: ScenarioID?) {
        let title: String
        let desc: String
        let btnTitle: String
        switch command {
        case .install:
            title = L("一键安装国行区码解锁", ja: "地域コード解除をワンクリック導入", en: "Install CH/A Region Unlock")
            desc = L(
                "RegionSpoof.kext 将以内核权限运行，把设备区码改为 LL/A，并配置开机加载。降低启动安全性后，部分 iOS App 可能无法运行。\n\n卸载后仍需在恢复模式手动还原安全设置。",
                ja: "RegionSpoof.kext は起動時にカーネル権限で動作し、地域を LL/A に変更します。セキュリティを下げると一部の iOS アプリが動作しない場合があります。\n\n削除後も復旧環境でのセキュリティ設定の復元が必要です。",
                en: "RegionSpoof.kext runs with kernel privileges at startup and sets the region to LL/A. Lowering startup security can affect iOS apps. Restore security settings in Recovery after removal."
            )
            btnTitle = L("确认并输入密码安装", ja: "管理者承認して導入", en: "Install with Password")
        case .refresh:
            title = L("一键刷新 Apple 智能资格", ja: "Apple Intelligence 資格を更新", en: "Refresh Apple Intelligence")
            desc = L(
                "将在不改动 SIP 的前提下，重新计算本机 Apple 智能资格缓存。",
                ja: "SIP を変更せず、この Mac の Apple Intelligence 資格キャッシュを再計算します。",
                en: "Recalculates Apple Intelligence eligibility cache on this Mac without modifying SIP."
            )
            btnTitle = L("确认刷新", ja: "更新を実行", en: "Refresh Now")
        case .unlockAndRefresh:
            title = L("一键解锁旧锁并刷新资格", ja: "ロック解除して資格を更新", en: "Unlock & Refresh Eligibility")
            let lockedItems = state?.snapshot.eligibilityLockedFiles ?? []
            let locked: String = {
                if lockedItems.isEmpty {
                    return "/private/var/db/eligibilityd/eligibility.plist (uchg)"
                }
                if lockedItems.count <= 2 {
                    return lockedItems.map(\.shortDisplay).joined(separator: "\n")
                }
                return lockedItems.prefix(2).map(\.shortDisplay).joined(separator: "\n")
                    + L(
                        "\n等共 \(lockedItems.count) 处官方资格文件",
                        ja: "\nほか計 \(lockedItems.count) 件の公式資格ファイル",
                        en: "\n(\(lockedItems.count) official eligibility files total)"
                    )
            }()
            desc = L(
                "将仅对下列旧方案遗留锁定的官方 eligibility 资格文件执行 chflags nouchg 解锁，然后重新刷新 Apple 智能资格缓存：\n\n\(locked)",
                ja: "旧方式でロックされた以下の公式 eligibility ファイルのみ chflags nouchg で解除し、Apple Intelligence 資格キャッシュを再計算します：\n\n\(locked)",
                en: "Removes chflags nouchg only from the legacy-locked official eligibility files below, then refreshes Apple Intelligence eligibility:\n\n\(locked)"
            )
            btnTitle = L("确认解锁并刷新", ja: "解除して更新", en: "Unlock & Refresh")
        case .uninstall:
            title = L("一键卸载国行区码解锁", ja: "地域コード解除をアンインストール", en: "Uninstall Region Unlock")
            desc = L(
                "将移除 RegionSpoof.kext 与开机自启守护进程；重启 Mac 后恢复原厂状态（如需重开完整 SIP 可在恢复模式执行 csrutil enable）。",
                ja: "RegionSpoof.kext と起動デーモンを削除します。Mac を再起動すると元の状態に戻ります（完全な SIP へ戻す場合はリカバリモードで csrutil enable）。",
                en: "Removes RegionSpoof.kext and its LaunchDaemon. Restart your Mac to restore factory state (run csrutil enable in Recovery to re-enable full SIP)."
            )
            btnTitle = L("确认卸载", ja: "アンインストール", en: "Uninstall")
        default:
            title = L("执行操作", ja: "操作を実行", en: "Run Action")
            desc = L("需要管理员授权执行。", ja: "管理者権限の承認が必要です。", en: "Administrator authorization is required.")
            btnTitle = L("继续", ja: "続ける", en: "Continue")
        }

        showNotice(
            title: title,
            details: desc,
            glyph: command == .uninstall ? "trash.circle.fill" : "bolt.shield.fill",
            tint: command == .uninstall ? .systemOrange : .controlAccentColor,
            primaryTitle: btnTitle,
            primaryAction: { [weak self] in
                self?.executeRegionSpoof(command, for: scenario)
            },
            secondaryTitle: L("取消", ja: "キャンセル", en: "Cancel"),
            secondaryAction: { [weak self] in
                self?.dismissOverlay()
            }
        )
    }

    private func executeRegionSpoof(_ command: RegionSpoofCommand, for scenario: ScenarioID?) {
        let wasChinaTrack = state?.snapshot.isChinaAITrackBlockingChatGPT ?? false
        busyOperation = true
        showBusyModal(
            title: command == .uninstall ? L("正在卸载区码解锁…", ja: "地域コード解除を削除中…", en: "Uninstalling Region Unlock…") : L("正在运行内置解锁组件…", ja: "内蔵コンポーネントを実行中…", en: "Running Built-In Unlocker…"),
            detail: L("请在弹出的系统密码窗口完成授权，完成后自动显示结果。", ja: "システムのパスワードダイアログで承認してください。完了後に結果を表示します。", en: "Authorize in the system password prompt. Results will appear automatically.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = BuiltInRegionSpoofRunner.run(command)
            if case .succeeded = outcome,
               command == .install || command == .refresh || command == .unlockAndRefresh {
                // Nudge user-session generativeexperiencesd (zero sudo) so macOS 27.3+ ExternalProviderService
                // re-evaluates Eligibility region and resets Qwen -> ChatGPT promptly.
                _ = Self.kickstartUserServices(["gui/\(getuid())/com.apple.generativeexperiencesd"])
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                self.presentRegionSpoofOutcome(outcome, command: command, for: scenario, wasChinaTrack: wasChinaTrack)
            }
        }
    }

    func presentRegionSpoofOutcome(
        _ outcome: RegionSpoofOutcome,
        command: RegionSpoofCommand,
        for scenario: ScenarioID?,
        wasChinaTrack: Bool
    ) {
        switch outcome {
        case .cancelled:
            dismissOverlay()
        case .succeeded(let summary, let log):
            let detailText = wasChinaTrack
                ? summary + L(" 如系统设置仍显示千问（27.3+），重启 1 次 Mac 后重进设置即可自动重置为 ChatGPT。", ja: " macOS 27.3 以降で設定に Qwen が残る場合は、Mac を 1 回再起動して設定を開き直すと ChatGPT へ切り替わります。", en: " If System Settings still shows Qwen (macOS 27.3+), restart your Mac once and reopen Settings to reset it to ChatGPT.")
                : summary
            showNotice(
                title: L("已完成！", ja: "完了しました！", en: "All Done!"),
                details: detailText,
                glyph: "checkmark.circle.fill",
                tint: .systemGreen,
                primaryTitle: L("刷新启动台", ja: "ホームを再診断", en: "Refresh Launchpad"),
                primaryAction: { [weak self] in self?.refreshAll() },
                secondaryTitle: L("查看日志", ja: "ログを表示", en: "View Log"),
                secondaryAction: { [weak self] in self?.showDocument(title: L("执行日志", ja: "実行ログ", en: "Execution Log"), text: log) }
            )
        case .needsPrivacyApproval(_, let log):
            showNotice(
                title: L("请去系统设置批准系统扩展", ja: "システム設定で拡張機能を許可", en: "Approve System Extension"),
                details: Self.privacyApprovalNoticeDetails(),
                glyph: "hand.raised.fill",
                tint: .systemOrange,
                primaryTitle: L("打开隐私与安全性", ja: "プライバシー設定を開く", en: "Open Privacy Settings"),
                primaryAction: { [weak self] in
                    self?.recheckOnReturn = scenario
                    self?.openExternalURL("x-apple.systempreferences:com.apple.preference.security?General")
                },
                secondaryTitle: L("查看日志", ja: "ログを表示", en: "View Log"),
                secondaryAction: { [weak self] in self?.showDocument(title: L("执行日志", ja: "実行ログ", en: "Execution Log"), text: log) }
            )
        case .needsRecoveryMode(let summary, let log):
            showNotice(
                title: L("恢复模式设置尚未就绪", ja: "リカバリ設定が未完了です", en: "Recovery Setup Incomplete"),
                details: summary,
                glyph: "exclamationmark.shield.fill",
                tint: .systemOrange,
                primaryTitle: L("查看恢复模式 3 步", ja: "リカバリ手順を見る", en: "View 3-Step Guide"),
                primaryAction: { [weak self] in
                    self?.showRecoveryModeGuideModal(for: scenario ?? .appleIntelligence)
                },
                secondaryTitle: L("查看日志", ja: "ログを表示", en: "View Log"),
                secondaryAction: { [weak self] in
                    self?.showDocument(title: L("执行日志", ja: "実行ログ", en: "Execution Log"), text: log)
                }
            )
        case .needsReboot(let summary, let log):
            showNotice(
                title: L("已就绪，请重启 Mac", ja: "準備完了・Mac を再起動", en: "Ready — Restart Your Mac"),
                details: summary,
                glyph: "restart.circle.fill",
                tint: .systemGreen,
                primaryTitle: L("知道了", ja: "了解", en: "Got It"),
                primaryAction: { [weak self] in self?.refreshAll() },
                secondaryTitle: L("查看日志", ja: "ログを表示", en: "View Log"),
                secondaryAction: { [weak self] in self?.showDocument(title: L("执行日志", ja: "実行ログ", en: "Execution Log"), text: log) }
            )
        case .needsEligibilityUnlock(let summary, let lockedFiles, let hasSystemImmutable, let log):
            let unlockCmd = EligibilityUnlockCommandBuilder.shellCommand(
                for: lockedFiles,
                includeSystemFlag: hasSystemImmutable
            )
            if !hasSystemImmutable && command != .unlockAndRefresh {
                showNotice(
                    title: L("检测到旧方案资格文件锁（uchg）", ja: "旧方式の資格ファイルロック（uchg）を検出", en: "Eligibility File Locked (uchg)"),
                    details: summary,
                    glyph: "lock.open.fill",
                    tint: .systemOrange,
                    primaryTitle: L("一键解锁并刷新资格", ja: "ロック解除して更新", en: "Unlock & Refresh"),
                    primaryAction: { [weak self] in
                        self?.executeRegionSpoof(.unlockAndRefresh, for: scenario)
                    },
                    secondaryTitle: L("复制解锁命令", ja: "解除コマンドをコピー", en: "Copy Unlock Cmd"),
                    secondaryAction: { [weak self] in
                        _ = self?.copyToPasteboard(unlockCmd)
                        self?.showNotice(
                            title: L("已复制解锁命令", ja: "解除コマンドをコピーしました", en: "Unlock Command Copied"),
                            details: Self.copiedEligibilityUnlockDetails(for: unlockCmd, lockedCount: lockedFiles.count),
                            glyph: "terminal.fill",
                            tint: .controlAccentColor,
                            primaryTitle: L("知道了", ja: "了解", en: "Got It"),
                            secondaryTitle: L("查看日志", ja: "ログを表示", en: "View Log"),
                            secondaryAction: { [weak self] in self?.showDocument(title: L("错误日志", ja: "エラーログ", en: "Error Log"), text: log) }
                        )
                    }
                )
            } else {
                showNotice(
                    title: hasSystemImmutable
                        ? L("资格文件带有系统锁（schg）", ja: "資格ファイルにシステムロック（schg）あり", en: "System Lock Detected (schg)")
                        : L("资格文件仍处于锁定状态", ja: "資格ファイルがロックされたままです", en: "Eligibility File Still Locked"),
                    details: summary,
                    glyph: "lock.shield.fill",
                    tint: .systemRed,
                    primaryTitle: L("复制解锁命令", ja: "解除コマンドをコピー", en: "Copy Unlock Cmd"),
                    primaryAction: { [weak self] in
                        _ = self?.copyToPasteboard(unlockCmd)
                        self?.showNotice(
                            title: L("已复制解锁命令", ja: "解除コマンドをコピーしました", en: "Unlock Command Copied"),
                            details: Self.copiedEligibilityUnlockDetails(for: unlockCmd, lockedCount: lockedFiles.count),
                            glyph: "terminal.fill",
                            tint: .controlAccentColor,
                            primaryTitle: L("知道了", ja: "了解", en: "Got It")
                        )
                    },
                    secondaryTitle: L("查看日志", ja: "ログを表示", en: "View Log"),
                    secondaryAction: { [weak self] in self?.showDocument(title: L("错误日志", ja: "エラーログ", en: "Error Log"), text: log) }
                )
            }
        case .failed(let message, let log):
            showNotice(
                title: L("未能完成", ja: "完了できませんでした", en: "Action Failed"),
                details: message,
                glyph: "exclamationmark.triangle.fill",
                tint: .systemRed,
                primaryTitle: L("查看完整日志", ja: "詳細ログを表示", en: "View Full Log"),
                primaryAction: { [weak self] in self?.showDocument(title: L("错误日志", ja: "エラーログ", en: "Error Log"), text: log) },
                secondaryTitle: L("关闭", ja: "閉じる", en: "Close"),
                secondaryAction: { [weak self] in self?.dismissOverlay() }
            )
        }
    }

    // MARK: - Built-In One-Click Location & Recovery Flows

    static func privacyApprovalNoticeDetails() -> String {
        L(
            "驱动文件已安装！请到「系统设置 → 隐私与安全性」底部点「允许」或「详细信息…」批准，再重启 Mac（未显示请先 ⌘Q 重开系统设置）。",
            ja: "ドライバを配置しました！「システム設定 → プライバシーとセキュリティ」下部で「許可」または「詳細…」をクリックして再起動してください（未表示時は ⌘Q で再起動）。",
            en: "Driver installed! Go to System Settings → Privacy & Security, scroll down to click Allow or Details…, then restart your Mac (press ⌘Q to reopen Settings if missing)."
        )
    }

    private func confirmAndApplyBuiltInLocation(preset: BuiltInLocationPreset, switchRegionToUS: Bool) {
        let extra = switchRegionToUS ? L("，并将系统地区切为 US（保留中文界面）", ja: "・システム地域を US へ切替（表示言語は維持）", en: ", switch system region to US (keeping display language)") : ""
        showNotice(
            title: L("软件内一键切海外定位", ja: "海外ロケーションをワンクリック適用", en: "One-Click Overseas Location"),
            details: L(
                "将直接应用「\(preset.displayName)」定位、锁定国家码 \(preset.countryCode)\(extra) 并清理地图缓存（自动备份原配置，与 MacGPS 备份互通，随时可一键还原）。",
                ja: "「\(preset.displayName)」を適用して国コード \(preset.countryCode) をロックし\(extra)、マップキャッシュを削除します（元の設定は自動バックアップされ、MacGPS と共通でいつでも復元可能です）。",
                en: "Applies \"\(preset.displayName)\" location, locks country code \(preset.countryCode)\(extra), and clears Maps cache (original config backed up automatically, shared with MacGPS, restorable anytime)."
            ),
            glyph: "location.fill",
            tint: .controlAccentColor,
            primaryTitle: L("确认并输入密码", ja: "管理者承認して適用", en: "Apply with Password"),
            primaryAction: { [weak self] in
                self?.executeBuiltInLocationApply(preset: preset, switchRegionToUS: switchRegionToUS)
            },
            secondaryTitle: L("取消", ja: "キャンセル", en: "Cancel"),
            secondaryAction: { [weak self] in self?.dismissOverlay() }
        )
    }

    private func executeBuiltInLocationApply(preset: BuiltInLocationPreset, switchRegionToUS: Bool) {
        busyOperation = true
        showBusyModal(
            title: L("正在应用海外定位…", ja: "海外位置情報を適用中…", en: "Applying Overseas Location…"),
            detail: L("请在系统密码窗口授权，完成后会自动清理地图缓存。", ja: "システムパスワードで承認してください。完了後にマップキャッシュを自動削除します。", en: "Authorize in the password prompt. Maps cache will be cleared automatically.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = BuiltInLocationRunner.apply(preset: preset, switchRegionToUS: switchRegionToUS)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                switch result {
                case .cancelled:
                    self.dismissOverlay()
                case .applied(let detail):
                    self.showNotice(
                        title: L("定位已应用 · 请重启 Mac", ja: "適用完了・Mac を再起動", en: "Location Applied · Restart Mac"),
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新检测", ja: "再診断", en: "Recheck"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .restored(let detail):
                    self.showNotice(title: L("已恢复", ja: "復元完了", en: "Restored"), details: detail, glyph: "checkmark.circle.fill", tint: .systemGreen)
                case .partialWarning(let title, let detail):
                    self.showNotice(
                        title: title,
                        details: detail,
                        glyph: "exclamationmark.triangle.fill",
                        tint: .systemOrange,
                        primaryTitle: L("刷新检测", ja: "再診断", en: "Recheck"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .failed(let err):
                    self.showNotice(title: L("定位操作失败", ja: "位置設定に失敗しました", en: "Location Update Failed"), details: err, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    private func executeBuiltInLocationRestore() {
        busyOperation = true
        showBusyModal(
            title: L("正在恢复原始定位与国家码…", ja: "元の位置情報と国コードを復元中…", en: "Restoring Original Location…"),
            detail: L("请在系统密码窗口授权，将自动还原原始备份。", ja: "システムパスワードで承認してください。オリジナルバックアップから復元します。", en: "Authorize in the password prompt to restore from your original backup.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = BuiltInLocationRunner.restore()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                switch result {
                case .cancelled:
                    self.dismissOverlay()
                case .restored(let detail), .applied(let detail):
                    self.showNotice(
                        title: L("已一键恢复 · 建议重启 Mac", ja: "復元完了・再起動を推奨", en: "Restored · Restart Recommended"),
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新状态", ja: "状態を再確認", en: "Refresh Status"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .partialWarning(let title, let detail):
                    self.showNotice(
                        title: title,
                        details: detail,
                        glyph: "exclamationmark.triangle.fill",
                        tint: .systemOrange,
                        primaryTitle: L("刷新状态", ja: "状態を再確認", en: "Refresh Status"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .failed(let err):
                    self.showNotice(title: L("恢复失败", ja: "復元に失敗しました", en: "Restore Failed"), details: err, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    private func showRecoveryCard(_ snap: SystemEnvironmentSnapshot) {
        let hasKext = snap.hasRegionSpoofKext
        let hasCDNSpeedup = snap.appleCDNSpeedup.hostsSpeedupActive
        let hasQwenBridge = snap.qwenBridge.installed
        let hasLocaleBackup = BuiltInLocaleHelper.hasBackedUpLocale(defaults: defaults)
        let extraCount = (hasKext ? 1 : 0) + (hasCDNSpeedup ? 1 : 0) + (hasQwenBridge ? 1 : 0) + (hasLocaleBackup ? 1 : 0)
        var notes: [String] = []
        if snap.countrydLocked {
            notes.append(L("国家码已锁定（升级 macOS 前建议先一键恢复）", ja: "国コードがロック中です（macOS 更新前に復元をおすすめします）", en: "Country code is locked (restore before updating macOS)"))
        }
        if hasLocaleBackup, let origLocale = BuiltInLocaleHelper.backedUpLocaleDisplay(defaults: defaults) {
            notes.append(L("系统地区（AppleLocale）已修改并备份原值（\(origLocale)），可免密码随时还原", ja: "システム地域（AppleLocale）を変更済み（バックアップ：\(origLocale)）。パスワード不要でいつでも復元できます", en: "System region (AppleLocale) changed (backup: \(origLocale)); restorable without password"))
        }
        if hasQwenBridge {
            notes.append(L("已安装免关 SIP 千问桥接（含 3 域名限定 CA 与 hosts，可随时一键彻底清理）", ja: "SIP 不要 Qwen ブリッジ導入済み（3 ドメイン限定 CA＋hosts、ワンクリックで完全削除可能）", en: "No-SIP Qwen Bridge installed (3-domain CA + hosts; one-click removable)"))
        }
        if hasKext {
            notes.append(L("已安装国行区码扩展（每次系统大版本/Beta 升级后可能需重刷资格；完全还原请先卸载并在恢复模式切回完整安全性）", ja: "地域コード拡張が導入済みです（大型 OS／Beta 更新後に資格再更新が必要な場合があります。完全復元はアンインストール後にリカバリで完全セキュリティへ戻してください）", en: "RegionSpoof kext installed (major/beta macOS updates may need re-refresh; uninstall and restore Full Security in Recovery to fully revert)"))
        }
        if hasCDNSpeedup {
            notes.append(L("检测到 /etc/hosts 存在旧版 Apple CDN 临时加速（升级系统或带出门前务必先一键还原）", ja: "/etc/hosts に旧 Apple CDN 一時高速化が残っています（OS 更新や外出前に復元してください）", en: "Legacy Apple CDN hosts speedup detected (restore before macOS updates or switching networks)"))
        }
        if snap.isBetaOS {
            notes.append(L("当前为测试版系统（Beta 更新频繁，升级前建议先一键恢复定位）", ja: "Beta 版 macOS です（更新前に位置を復元することをおすすめします）", en: "Running macOS Beta (restore location before installing updates)"))
        }
        if notes.isEmpty {
            notes.append(L("当前未检测到国家码锁定、区码扩展或 hosts 临时加速，可安心升级 macOS", ja: "国コードロック・地域コード拡張・hosts 一時設定は検出されませんでした。安心して macOS を更新できます", en: "No country code lock, region kext, or hosts speedup detected — safe to update macOS"))
        }
        let noteText = notes.joined(separator: L("；", ja: "。", en: "; ")) + L("。", ja: "。", en: ".")
        let noteH: CGFloat = noteText.count > 68 ? 64 : 46
        let modalH: CGFloat = min(384, 182 + noteH + CGFloat(extraCount) * 42)
        let body = presentPopover(width: 432, height: modalH)
        body.addText(L("安全回退与系统升级准备", ja: "安全な復元・macOS 更新準備", en: "Safe Restore & macOS Update Prep"), 34, 18, 364, 26, size: 17, weight: .semibold)
        body.addText(noteText, 22, 50, 388, noteH, size: 12, secondary: true)

        var y: CGFloat = 58 + noteH
        body.place(
            LaunchActionButton(L("一键恢复定位与国家码", ja: "位置・国コードをワンクリック復元", en: "Restore Location & Country Code"), symbol: "arrow.counterclockwise", primary: true) { [weak self] _ in
                self?.executeBuiltInLocationRestore()
            },
            81, y, 270, 36
        )
        if hasLocaleBackup {
            y += 42
            body.place(
                LaunchActionButton(L("仅还原系统地区（免密码）", ja: "システム地域のみ復元（パスワード不要）", en: "Restore System Region (No Password)"), symbol: "globe") { [weak self] _ in
                    guard let self else { return }
                    let restored = BuiltInLocaleHelper.restoreIfBackedUp(defaults: self.defaults)
                    self.showNotice(
                        title: L("系统地区已还原", ja: "システム地域を復元しました", en: "System Region Restored"),
                        details: restored.map {
                            L("已免密码将 AppleLocale 还原为 \($0)。", ja: "パスワード不要で AppleLocale を \($0) へ復元しました。", en: "Restored AppleLocale to \($0) without needing a password.")
                        } ?? L("未检测到地区修改备份。", ja: "システム地域の変更バックアップは見つかりませんでした。", en: "No system region backup was found."),
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新状态", ja: "状態を再確認", en: "Refresh Status"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                },
                81, y, 270, 34
            )
        }
        y += 42
        body.place(
            LaunchActionButton(L("仅重置地图缓存（会重启地图）", ja: "マップキャッシュのみリセット", en: "Reset Maps Cache (Restarts Maps)"), symbol: "trash") { [weak self] _ in
                self?.runMapsCacheResetAsync()
            },
            81, y, 270, 34
        )
        if hasCDNSpeedup {
            y += 42
            body.place(
                LaunchActionButton(L("一键还原 Apple CDN 临时加速", ja: "Apple CDN 一時高速化を復元", en: "Restore Apple CDN Speedup"), symbol: "bolt.horizontal.circle") { [weak self] _ in
                    self?.executeAppleCDNSpeedupRestore()
                },
                81, y, 270, 34
            )
        }
        if hasQwenBridge {
            y += 42
            body.place(
                LaunchActionButton(L("一键停用并清理千问桥接", ja: "Qwen ブリッジを停止・削除", en: "Stop & Remove Qwen Bridge"), symbol: "lock.slash") { [weak self] _ in
                    self?.executeQwenBridgeUninstall()
                },
                81, y, 270, 34
            )
        }
        if hasKext {
            y += 42
            body.place(
                LaunchActionButton(L("一键卸载国行区码解锁（RegionSpoof）", ja: "RegionSpoof をアンインストール", en: "Uninstall RegionSpoof"), symbol: "bolt.slash") { [weak self] _ in
                    self?.confirmAndRunRegionSpoof(.uninstall, for: nil)
                },
                81, y, 270, 34
            )
        }
    }

    // MARK: - Built-In Zero-SIP Qwen Bridge Modal & Actions

    func showQwenBridgeModal() {
        let snap = state?.snapshot
        let status = snap?.qwenBridge ?? .notInstalled
        let body = presentPopover(width: 560, height: 356)

        body.addText(
            L("Siri 模型桥接 · macOS 27.3+", ja: "Qwen ブリッジでモデル切替（SIP 不要 · 27.3+）", en: "Qwen Bridge · Any AI Model (No SIP · 27.3+)"),
            22, 14, 490, 22, size: 15.5, weight: .semibold, alignment: .left
        )

        let needsHelperUpgrade = status.installed && (snap?.qwenBridgeHelperOutdated == true)
        let needsSystemQwenEnable = !needsHelperUpgrade && status.isHealthy && snap?.systemQwenExtension == .disabled
        let subtitle: String
        let subColor: NSColor
        if needsHelperUpgrade {
            subtitle = L(
                "⚠ 检测到新版桥接组件，点下方「升级并热更新」原地替换（保留配置与 CA）",
                ja: "⚠ 新版コンポーネントあり。「更新して反映」で設定と CA を維持したまま更新",
                en: "⚠ Bridge update available — click \"Upgrade & Reload\" below (keeps config & CA)"
            )
            subColor = .systemOrange
        } else if needsSystemQwenEnable {
            subtitle = L(
                "⚠ 桥接已运行，还差 1 步：去系统设置开启并登录「千问」",
                ja: "⚠ 稼働中・あと 1 歩：設定で Qwen をオン＆サインイン",
                en: "⚠ Running · 1 step left: Enable & sign in to Qwen"
            )
            subColor = .systemOrange
        } else if status.running {
            subtitle = L(
                "● 运行中（PID \(status.pid ?? 0)）· \(status.provider.uppercased()) / \(status.model) · X.509 域名锁死 CA（仅限千问 3 域名）",
                ja: "● 稼働中（PID \(status.pid ?? 0)）· \(status.provider.uppercased()) / \(status.model) · Qwen 3 ドメイン限定 CA",
                en: "● Running (PID \(status.pid ?? 0)) · \(status.provider.uppercased()) / \(status.model) · 3-Domain CA"
            )
            subColor = .systemGreen
        } else if let snap, !snap.isEligibleForQwenBridgeUI {
            subtitle = L(
                "提示：本机已在海外轨（直接用原生 ChatGPT）；千问桥接仅在 27.3 国行千问轨生效。",
                ja: "ヒント：この Mac はすでに海外枠です。Qwen ブリッジは 27.3 中国本土枠専用です。",
                en: "Note: Already on overseas track (use native ChatGPT); Qwen Bridge is for 27.3 CN track."
            )
            subColor = .systemOrange
        } else {
            subtitle = L(
                "免关 SIP、免 Surge，仅转发千问 3 域名；启用后去系统设置开启并登录「千问」即可生效。",
                ja: "SIP・Surge 不要。有効化後、システム設定で「Qwen」をオン＆サインインすれば完了。",
                en: "No SIP or Surge needed; routes 3 Qwen domains. Enable Qwen in Settings after setup."
            )
            subColor = .secondaryLabelColor
        }
        let subField = NSTextField(labelWithString: subtitle)
        subField.font = .systemFont(ofSize: 11.5, weight: (status.running || needsSystemQwenEnable || needsHelperUpgrade) ? .medium : .regular)
        subField.textColor = subColor
        subField.lineBreakMode = .byTruncatingTail
        body.place(subField, 22, 39, needsSystemQwenEnable ? 380 : 516, 18)
        if needsSystemQwenEnable {
            let openSiriBtn = ClosureSmallButton(
                title: L("打开 Siri 设置", ja: "Siri 設定を開く", en: "Siri Settings"),
                symbol: "gearshape",
                toolTip: L("前往「Apple 智能与 Siri → 扩展 → 千问」开启并登录", ja: "「Apple Intelligence と Siri → 機能拡張 → Qwen」を開く", en: "Open Apple Intelligence & Siri → Extensions → Qwen to enable and sign in")
            ) { [weak self] in
                self?.recheckQwenBridgeOnReturn = true
                self?.openExternalURL("x-apple.systempreferences:com.apple.Siri-Settings.extension")
            }
            body.place(openSiriBtn, 408, 37, 130, 21)
        }

        func makeLabel(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat) {
            let lbl = NSTextField(labelWithString: text)
            lbl.font = .systemFont(ofSize: 12, weight: .medium)
            lbl.textColor = .secondaryLabelColor
            lbl.alignment = .right
            body.place(lbl, x, y + 3, w, 18)
        }

        func makeModelCombo(value: String, items: [String], placeholder: String) -> NSComboBox {
            let cb = NSComboBox(frame: .zero)
            cb.controlSize = .small
            cb.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
            cb.usesDataSource = false
            cb.completes = true
            cb.numberOfVisibleItems = 10
            cb.placeholderString = placeholder
            if !items.isEmpty { cb.addItems(withObjectValues: items) }
            cb.stringValue = value
            return cb
        }

        let providers = QwenBridgeProviderID.allCases
        let formats = QwenBridgeAPIFormat.allCases
        let imageModes: [QwenBridgeImageMode] = [.followChat, .openai, .gemini, .grok, .disabled]

        let rawSavedProvider = QwenBridgeProviderID(rawValue: status.provider) ?? .openai
        // If a saved official provider used a non-official relay URL, show it under Custom/Relay so the URL stays editable.
        let savedBaseClean = status.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let officialBaseClean = rawSavedProvider.defaultBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let currentProvider: QwenBridgeProviderID = (rawSavedProvider != .custom && !savedBaseClean.isEmpty && savedBaseClean != officialBaseClean)
            ? .custom
            : rawSavedProvider
        let currentFormat = QwenBridgeAPIFormat(rawValue: status.apiFormat) ?? currentProvider.defaultAPIFormat
        let rawSavedImageMode = QwenBridgeImageMode(rawValue: status.imageMode) ?? .followChat
        let currentImageMode: QwenBridgeImageMode = (!status.enableImage)
            ? .disabled
            : (rawSavedImageMode == .custom ? .followChat : rawSavedImageMode)

        makeLabel(L("服务商", ja: "提供元", en: "Provider"), 16, 66, 56)
        let providerPopup = ClosurePopUpButton(frame: .zero, pullsDown: false)
        providerPopup.controlSize = .small
        providerPopup.font = .systemFont(ofSize: 12)
        for p in providers {
            let title = (p == .custom) ? L("自定义 / 中转站", ja: "カスタム / 中継 API", en: "Custom / Relay API") : p.displayName
            providerPopup.addItem(withTitle: title)
        }
        providerPopup.selectItem(at: providers.firstIndex(of: currentProvider) ?? 0)
        body.place(providerPopup, 78, 65, 186, 24)

        makeLabel(L("协议", ja: "形式", en: "Format"), 270, 66, 56)
        let formatPopup = ClosurePopUpButton(frame: .zero, pullsDown: false)
        formatPopup.controlSize = .small
        formatPopup.font = .systemFont(ofSize: 12)
        let formatTitles: [QwenBridgeAPIFormat: String] = [
            .openaiResponses: "OpenAI Responses",
            .openaiChat: "OpenAI Chat (/v1)",
            .anthropic: "Anthropic (/messages)",
            .gemini: "Google Gemini",
        ]
        for f in formats { formatPopup.addItem(withTitle: formatTitles[f] ?? f.rawValue) }
        formatPopup.selectItem(at: formats.firstIndex(of: currentFormat) ?? 0)
        body.place(formatPopup, 330, 65, 208, 24)

        makeLabel(L("接口地址", ja: "API URL", en: "API URL"), 16, 98, 56)
        let initialBaseURL = (currentProvider == .custom)
            ? status.baseURL
            : currentProvider.defaultBaseURL
        let baseURLField = EndpointField(string: initialBaseURL)
        baseURLField.controlSize = .small
        baseURLField.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        body.place(baseURLField, 78, 97, currentProvider == .custom ? 460 : 362, 23)

        var switchToRelayHandler: (() -> Void)?
        let switchRelayBtn = ClosureSmallButton(
            title: L("切换中转站", ja: "中継 API へ", en: "Use Relay"),
            toolTip: L("官方服务商锁定官方地址；使用第三方中转站或自定义地址请点此切换", ja: "公式提供元は公式 URL 固定です。中継・カスタム API を使う場合はこちら", en: "Official providers lock their official URL. Click here for a third-party relay or custom endpoint.")
        ) {
            switchToRelayHandler?()
        }
        body.place(switchRelayBtn, 446, 97, 92, 23)

        makeLabel("API Key", 16, 130, 56)
        let apiKeyField = NSSecureTextField(string: "")
        apiKeyField.controlSize = .small
        apiKeyField.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        apiKeyField.placeholderString = status.hasAPIKey
            ? L("已保存（留空沿用旧 Key）", ja: "保存済み（空欄で維持）", en: "Saved (leave blank to keep)")
            : L("粘贴你的 API Key", ja: "API Key を入力", en: "Paste your API Key")
        body.place(apiKeyField, 78, 129, 186, 23)

        makeLabel(L("对话模型", ja: "モデル", en: "Model"), 270, 130, 56)
        let modelCombo = makeModelCombo(
            value: status.model.isEmpty ? currentProvider.defaultModel : status.model,
            items: currentProvider.presetChatModels,
            placeholder: currentProvider == .custom ? L("手动输入或点刷新", ja: "自動取得または手入力", en: "Enter model or refresh") : currentProvider.defaultModel
        )
        body.place(modelCombo, 330, 129, 178, 23)

        var fetchModelsHandler: (() -> Void)?
        let fetchModelsBtn = ClosureSmallButton(
            symbol: "arrow.clockwise",
            toolTip: L("从当前接口获取可用模型", ja: "API から利用可能なモデル一覧を自動取得", en: "Fetch available models from the endpoint into the dropdown")
        ) {
            fetchModelsHandler?()
        }
        body.place(fetchModelsBtn, 512, 129, 26, 23)

        makeLabel(L("AI 绘图", ja: "画像生成", en: "Images"), 16, 162, 56)
        let imageModePopup = ClosurePopUpButton(frame: .zero, pullsDown: false)
        imageModePopup.controlSize = .small
        imageModePopup.font = .systemFont(ofSize: 12)
        let imgModeTitles: [QwenBridgeImageMode: String] = [
            .followChat: L("跟随对话服务商", ja: "会話提供元と同じ", en: "Same as Chat Provider"),
            .openai: "OpenAI (gpt-image)",
            .gemini: "Google Gemini",
            .grok: "xAI Grok",
            .disabled: L("关闭画图", ja: "画像生成オフ", en: "Disable Image Gen"),
        ]
        for m in imageModes { imageModePopup.addItem(withTitle: imgModeTitles[m] ?? m.rawValue) }
        imageModePopup.selectItem(at: imageModes.firstIndex(of: currentImageMode) ?? 0)
        body.place(imageModePopup, 78, 161, 186, 24)

        makeLabel(L("绘图模型", ja: "画像モデル", en: "Model"), 270, 162, 56)
        let initialImgPresets: [String] = {
            switch currentImageMode {
            case .followChat: return currentProvider.presetImageModels
            case .openai: return QwenBridgeProviderID.openai.presetImageModels
            case .gemini: return QwenBridgeProviderID.gemini.presetImageModels
            case .grok: return QwenBridgeProviderID.grok.presetImageModels
            case .custom, .disabled: return []
            }
        }()
        let imageModelCombo = makeModelCombo(
            value: currentImageMode == .disabled ? "" : (status.imageModel.isEmpty ? currentProvider.defaultImageModel : status.imageModel),
            items: initialImgPresets,
            placeholder: L("留空按服务商默认", ja: "空欄で既定モデル", en: "Leave blank for default")
        )
        imageModelCombo.isEnabled = (currentImageMode != .disabled)
        body.place(imageModelCombo, 330, 161, 208, 23)

        func setComboItems(_ combo: NSComboBox, items: [String]) {
            let current = combo.stringValue
            combo.removeAllItems()
            if !items.isEmpty { combo.addItems(withObjectValues: items) }
            combo.stringValue = current
        }

        func makeCheck(_ title: String, on: Bool, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat) -> ClosureCheckBox {
            let cb = ClosureCheckBox(title: title, on: on)
            body.place(cb, x, y, w, 19)
            return cb
        }

        let chatCB = makeCheck(L("Siri 对话与追问", ja: "Siri 会話・追質問", en: "Siri Chat & Follow-up"), on: status.enableChat, 22, 196, 166)
        let composeCB = makeCheck(L("写作工具「撰写」", ja: "作文ツール「作成」", en: "Writing Tools Compose"), on: status.enableCompose, 196, 196, 166)
        let visionCB = makeCheck(L("视觉智能识图", ja: "ビジュアル認識", en: "Visual Intelligence"), on: status.enableVision, 370, 196, 168)
        let imageCB = makeCheck(L("AI 画图与改图", ja: "AI 画像生成・編集", en: "AI Image Gen & Edit"), on: currentImageMode != .disabled, 22, 220, 166)
        let webCB = makeCheck(L("联网搜索引用", ja: "Web 検索・出典", en: "Web Search Citations"), on: status.enableWebSearch, 196, 220, 166)
        let acctCB = makeCheck(L("设置页显示模型名", ja: "設定にモデル名表示", en: "Show Model in Settings"), on: status.enableAccountLabel, 370, 220, 168)

        let testLabel = NSTextField(wrappingLabelWithString: "")
        testLabel.font = .systemFont(ofSize: 11.5)
        testLabel.textColor = .secondaryLabelColor
        testLabel.maximumNumberOfLines = 2
        body.place(testLabel, 22, 250, 516, 36)


        let imageKeyField = NSSecureTextField(string: "")
        imageKeyField.font = apiKeyField.font
        imageKeyField.controlSize = .small
        body.place(imageKeyField, 22, 251, 196, 24)
        // Changing a custom URL must not submit the previous endpoint's secrets.
        var endpointRevision = 0
        baseURLField.onEdit = { [weak apiKeyField, weak imageKeyField, weak testLabel] in
            endpointRevision += 1
            apiKeyField?.stringValue = ""
            imageKeyField?.stringValue = ""
            testLabel?.stringValue = L("地址变更后请重新填写密钥。", ja: "接続先の変更後はキーを再入力してください。", en: "Re-enter the key after changing the URL.")
        }
        func updateImageKeyField() {
            endpointRevision += 1
            let mode = imageModes[max(0, imageModePopup.indexOfSelectedItem)]
            testLabel.textColor = .secondaryLabelColor
            let provider = providers[max(0, providerPopup.indexOfSelectedItem)]
            let separate = mode != .disabled && mode != .followChat && mode.rawValue != provider.rawValue
            imageKeyField.stringValue = ""
            imageKeyField.isHidden = !separate
            imageKeyField.placeholderString = (status.hasImageAPIKey && mode == currentImageMode && provider == currentProvider)
                ? L("绘图密钥已保存", ja: "画像キー保存済み", en: "Image key saved")
                : L("绘图服务 API Key", ja: "画像用 API Key", en: "Image API key")
            testLabel.frame = NSRect(x: separate ? 226 : 22, y: 250, width: separate ? 312 : 516, height: 36)
            if separate {
                testLabel.stringValue = L("绘图服务独立使用密钥，不共享对话密钥。", ja: "画像には専用のキーを使用します。", en: "Use a separate key for this image provider.")
            } else {
                testLabel.stringValue = L("点刷新获取模型。启用或保存桥接时，密钥才会写入本机服务配置。", ja: "更新でモデルを取得。キーは有効化・保存時のみ本機に保存します。", en: "Refresh to fetch models. Keys are stored locally only on activation or save.")
            }
        }

        func applyProviderUIState(_ p: QwenBridgeProviderID, resetFields: Bool, focusURL: Bool) {
            let isCustom = (p == .custom)
            baseURLField.isEditable = isCustom
            baseURLField.isSelectable = true
            baseURLField.textColor = isCustom ? .labelColor : .secondaryLabelColor
            baseURLField.frame = NSRect(x: 78, y: 97, width: isCustom ? 460 : 362, height: 23)
            switchRelayBtn.isHidden = isCustom
            baseURLField.placeholderString = isCustom
                ? L("填写中转站或兼容接口地址（如 https://.../v1）", ja: "中継 / 互換 API URL（例: https://.../v1）", en: "Enter relay or compatible endpoint (e.g. https://.../v1)")
                : p.defaultBaseURL
            modelCombo.placeholderString = isCustom
                ? L("手动输入或点刷新", ja: "自動取得または手入力", en: "Enter model or refresh")
                : p.defaultModel
            if resetFields {
                if let fIdx = formats.firstIndex(of: p.defaultAPIFormat) { formatPopup.selectItem(at: fIdx) }
                baseURLField.stringValue = isCustom ? "" : p.defaultBaseURL
                apiKeyField.stringValue = ""
                setComboItems(modelCombo, items: p.presetChatModels)
                modelCombo.stringValue = isCustom ? "" : p.defaultModel
                if imageModes[max(0, imageModePopup.indexOfSelectedItem)] == .followChat {
                    setComboItems(imageModelCombo, items: p.presetImageModels)
                    imageModelCombo.stringValue = isCustom ? "" : p.defaultImageModel
                }
            }
            updateImageKeyField()
            if focusURL {
                baseURLField.window?.makeFirstResponder(baseURLField)
            }
        }

        applyProviderUIState(currentProvider, resetFields: false, focusURL: false)

        switchToRelayHandler = {
            if let customIdx = providers.firstIndex(of: .custom) {
                providerPopup.selectItem(at: customIdx)
            }
            applyProviderUIState(.custom, resetFields: true, focusURL: true)
        }

        providerPopup.onSelectionChange = { idx in
            guard idx >= 0 && idx < providers.count else { return }
            let p = providers[idx]
            applyProviderUIState(p, resetFields: true, focusURL: p == .custom)
        }

        func syncImageModeUI(_ mode: QwenBridgeImageMode, resetModel: Bool) {
            let enabled = (mode != .disabled)
            imageCB.state = enabled ? .on : .off
            imageModelCombo.isEnabled = enabled
            updateImageKeyField()
            guard resetModel else { return }
            switch mode {
            case .followChat:
                let p = providers[max(0, providerPopup.indexOfSelectedItem)]
                setComboItems(imageModelCombo, items: p.presetImageModels)
                imageModelCombo.stringValue = p.defaultImageModel
            case .openai:
                setComboItems(imageModelCombo, items: QwenBridgeProviderID.openai.presetImageModels)
                imageModelCombo.stringValue = QwenBridgeProviderID.openai.defaultImageModel
            case .gemini:
                setComboItems(imageModelCombo, items: QwenBridgeProviderID.gemini.presetImageModels)
                imageModelCombo.stringValue = QwenBridgeProviderID.gemini.defaultImageModel
            case .grok:
                setComboItems(imageModelCombo, items: QwenBridgeProviderID.grok.presetImageModels)
                imageModelCombo.stringValue = QwenBridgeProviderID.grok.defaultImageModel
            case .custom, .disabled:
                setComboItems(imageModelCombo, items: [])
                imageModelCombo.stringValue = ""
            }
        }

        imageModePopup.onSelectionChange = { idx in
            guard idx >= 0 && idx < imageModes.count else { return }
            syncImageModeUI(imageModes[idx], resetModel: true)
        }

        imageCB.onToggle = { isOn in
            if !isOn {
                if let disabledIdx = imageModes.firstIndex(of: .disabled) {
                    imageModePopup.selectItem(at: disabledIdx)
                }
                syncImageModeUI(.disabled, resetModel: true)
            } else {
                let curMode = imageModes[max(0, imageModePopup.indexOfSelectedItem)]
                let target: QwenBridgeImageMode = (curMode == .disabled) ? .followChat : curMode
                if let idx = imageModes.firstIndex(of: target) {
                    imageModePopup.selectItem(at: idx)
                }
                syncImageModeUI(target, resetModel: true)
            }
        }

        fetchModelsHandler = { [weak body, weak fetchModelsBtn] in
            guard let fetchModelsBtn else { return }
            let p = providers[max(0, providerPopup.indexOfSelectedItem)]
            let f = formats[max(0, formatPopup.indexOfSelectedItem)]
            let im = imageModes[max(0, imageModePopup.indexOfSelectedItem)]
            let rawURL = (p == .custom)
                ? baseURLField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                : p.defaultBaseURL
            let rawKey = apiKeyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if rawURL.isEmpty {
                testLabel.textColor = .systemRed
                testLabel.stringValue = L("请先填写接口地址，再拉取可用模型。", ja: "先に API URL を入力してからモデルを取得してください。", en: "Enter an API URL before fetching available models.")
                return
            }
            if rawKey.isEmpty {
                testLabel.textColor = .systemOrange
                testLabel.stringValue = L("获取模型前请先填写 API Key。", ja: "取得前に API Key を入力してください。", en: "Enter the API key to fetch models.")
                return
            }
            var probeCfg = QwenBridgeConfig.defaultConfig
            probeCfg.provider = p
            probeCfg.apiFormat = f
            probeCfg.baseURL = rawURL
            probeCfg.apiKey = rawKey
            let normURL = probeCfg.normalizedBaseURL()
            guard QwenBridgeConfig.isAllowedEndpoint(normURL) else {
                testLabel.textColor = .systemRed
                testLabel.stringValue = L("请使用 HTTPS 接口。本机回环地址可用 HTTP。", ja: "HTTPS URL を入力してください。HTTP はループバックのみ使用可能です。", en: "Use HTTPS. HTTP is only available on loopback.")
                return
            }

            let requestedRevision = endpointRevision
            fetchModelsBtn.isEnabled = false
            testLabel.textColor = .secondaryLabelColor
            testLabel.stringValue = L("正在获取接口可用模型…", ja: "利用可能なモデル一覧を自動取得中…", en: "Fetching available models from endpoint…")

            DispatchQueue.global(qos: .userInitiated).async {
                let res = BuiltInQwenBridgeRunner.fetchAvailableModels(config: probeCfg)
                DispatchQueue.main.async {
                    guard body != nil else { return }
                    fetchModelsBtn.isEnabled = true
                    guard requestedRevision == endpointRevision else { return }
                    if res.ok {
                        if !res.chatModels.isEmpty {
                            setComboItems(modelCombo, items: res.chatModels)
                            let cur = modelCombo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            if cur.isEmpty || !res.chatModels.contains(cur) || (p == .custom && !res.chatModels.contains(cur)) {
                                modelCombo.stringValue = res.chatModels[0]
                            }
                        }
                        if !res.imageModels.isEmpty && (im == .followChat || im == .custom) {
                            setComboItems(imageModelCombo, items: res.imageModels)
                            let curImg = imageModelCombo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            if curImg.isEmpty || !res.imageModels.contains(curImg) {
                                imageModelCombo.stringValue = res.imageModels[0]
                            }
                        }
                        testLabel.textColor = .systemGreen
                        testLabel.stringValue = L(
                            "✓ \(res.summary)，已填入下拉框可直接选择。",
                            ja: "✓ \(res.chatModels.count) 件のモデルを検出（ドロップダウンから選択可）。",
                            en: "✓ Found \(res.chatModels.count) model(s) — ready to pick from the dropdown."
                        )
                    } else {
                        testLabel.textColor = .systemOrange
                        testLabel.stringValue = "✗ " + res.summary
                    }
                }
            }
        }


        func collectConfig() -> QwenBridgeConfig? {
            let p = providers[max(0, providerPopup.indexOfSelectedItem)]
            let f = formats[max(0, formatPopup.indexOfSelectedItem)]
            let im = imageModes[max(0, imageModePopup.indexOfSelectedItem)]
            let rawURL = (p == .custom)
                ? baseURLField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                : p.defaultBaseURL
            let rawModel = modelCombo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawKey = apiKeyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let sameEndpoint = p == rawSavedProvider && rawURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == status.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let keepKey = rawKey.isEmpty && status.hasAPIKey && sameEndpoint

            if !QwenBridgeConfig.isAllowedEndpoint(rawURL) {
                testLabel.textColor = .systemRed
                testLabel.stringValue = L("请使用 HTTPS 接口。本机回环地址可用 HTTP。", ja: "HTTPS URL を入力してください。HTTP はループバックのみ使用可能です。", en: "Use HTTPS. HTTP is only available on loopback.")
                return nil
            }
            if rawModel.isEmpty && p.defaultModel.isEmpty {
                testLabel.textColor = .systemRed
                testLabel.stringValue = L("请先选择或填写对话模型名称（可点右侧刷新自动检测）。", ja: "モデル名を選択または入力してください。", en: "Select or enter a chat model name (or click Refresh to auto-detect).")
                return nil
            }
            if rawKey.isEmpty && !keepKey && p != .custom {
                testLabel.textColor = .systemRed
                testLabel.stringValue = L("请先填写该服务商的 API Key（网页版 ChatGPT Plus 登录无法直接当 API Key）。", ja: "このプロバイダの API Key を入力してください。", en: "Enter an API Key for this provider (web ChatGPT Plus login cannot be used as an API Key).")
                return nil
            }
            let imageKey = imageKeyField.isHidden ? "" : imageKeyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let keepImageKey = !imageKeyField.isHidden && status.hasImageAPIKey && sameEndpoint && im == currentImageMode && status.imageBaseURL.isEmpty
            if !imageKeyField.isHidden && imageKey.isEmpty && !keepImageKey {
                testLabel.textColor = .systemRed
                testLabel.stringValue = L("请填写绘图服务的独立密钥。", ja: "画像用 API キーを入力してください。", en: "Enter the separate image API key.")
                return nil
            }
            return QwenBridgeConfig(
                provider: p,
                apiFormat: f,
                baseURL: rawURL,
                model: rawModel.isEmpty ? p.defaultModel : rawModel,
                apiKey: rawKey,
                keepExistingAPIKey: keepKey,
                imageMode: im,
                imageBaseURL: "",
                imageModel: imageModelCombo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
                imageAPIKey: imageKey,
                keepExistingImageAPIKey: keepImageKey,
                enableChat: chatCB.state == .on,
                enableCompose: composeCB.state == .on,
                enableVision: visionCB.state == .on,
                enableImage: imageCB.state == .on && im != .disabled,
                enableWebSearch: webCB.state == .on,
                enableAccountLabel: acctCB.state == .on,
                timeoutSeconds: max(15, status.timeoutSeconds > 0 ? status.timeoutSeconds : 60),
                systemPrompt: status.systemPrompt
            )
        }

        let runTest: (NSButton) -> Void = { [weak body] sender in
            guard let cfg = collectConfig() else { return }
            let origTitle = sender.title
            let requestedRevision = endpointRevision
            if cfg.keepExistingAPIKey && cfg.apiKey.isEmpty {
                guard status.isHealthy else {
                    testLabel.textColor = .systemOrange
                    testLabel.stringValue = L("请输入 API Key 后再测试。", ja: "テスト前に API Key を入力してください。", en: "Enter an API key before testing.")
                    return
                }
                sender.isEnabled = false
                sender.title = L("测试中…", ja: "テスト中…", en: "Testing…")
                testLabel.textColor = .secondaryLabelColor
                testLabel.stringValue = L("正在通过本机 443 桥接实测全链路（CA 信任 + 已存 Key + \(cfg.effectiveModel)）…", ja: "ローカル 443 ブリッジ経由で全経路テスト中（\(cfg.effectiveModel)）…", en: "Testing full local 443 bridge (CA trust + saved key + \(cfg.effectiveModel))…")
                DispatchQueue.global(qos: .userInitiated).async {
                    let res = BuiltInQwenBridgeRunner.testLocalBridgeEndToEnd(modelLabel: cfg.effectiveModel)
                    DispatchQueue.main.async {
                        guard body != nil else { return }
                        sender.isEnabled = true
                        sender.title = origTitle
                        guard requestedRevision == endpointRevision else { return }
                        testLabel.textColor = res.ok ? .systemGreen : .systemRed
                        testLabel.stringValue = (res.ok ? "✓ " : "✗ ") + res.summary
                    }
                }
                return
            }
            sender.isEnabled = false
            sender.title = L("测试中…", ja: "テスト中…", en: "Testing…")
            testLabel.textColor = .secondaryLabelColor
            testLabel.stringValue = L("正在直连测试 \(cfg.provider.shortLabel) · \(cfg.effectiveModel)…", ja: "\(cfg.provider.shortLabel) · \(cfg.effectiveModel) へ接続テスト中…", en: "Testing direct connection to \(cfg.provider.shortLabel) · \(cfg.effectiveModel)…")
            DispatchQueue.global(qos: .userInitiated).async {
                let res = BuiltInQwenBridgeRunner.testConnection(config: cfg)
                DispatchQueue.main.async {
                    guard body != nil else { return }
                    sender.isEnabled = true
                    sender.title = origTitle
                    guard requestedRevision == endpointRevision else { return }
                    testLabel.textColor = res.ok ? .systemGreen : .systemRed
                    testLabel.stringValue = (res.ok ? "✓ " : "✗ ") + res.summary
                }
            }
        }

        if status.installed {
            body.place(
                LaunchActionButton(L("测试连通", ja: "接続テスト", en: "Test API"), symbol: "antenna.radiowaves.left.and.right") { sender in runTest(sender) },
                22, 300, 122, 36
            )
            let primarySaveTitle: String = {
                if needsHelperUpgrade { return L("升级并热更新", ja: "更新して反映", en: "Upgrade & Reload") }
                return status.running ? L("保存并热更新", ja: "保存して反映", en: "Save & Reload") : L("重新启用桥接", ja: "ブリッジを再起動", en: "Restart Bridge")
            }()
            body.place(
                LaunchActionButton(
                    primarySaveTitle,
                    symbol: "checkmark.shield.fill",
                    primary: true
                ) { [weak self] _ in
                    guard let cfg = collectConfig() else { return }
                    self?.confirmBridge(config: cfg, isUpdate: status.running)
                },
                154, 300, 198, 36
            )
            body.place(
                LaunchActionButton(L("停用并彻底清理", ja: "停止・完全削除", en: "Stop & Remove"), symbol: "trash", symbolTint: .systemRed) { [weak self] _ in
                    self?.executeQwenBridgeUninstall()
                },
                362, 300, 176, 36
            )
        } else {
            body.place(
                LaunchActionButton(L("测试连通（免密码）", ja: "接続テスト", en: "Test Connection"), symbol: "antenna.radiowaves.left.and.right") { sender in runTest(sender) },
                22, 300, 166, 36
            )
            body.place(
                LaunchActionButton(L("启用免 SIP 千问桥接", ja: "SIP 不要 Qwen ブリッジを有効化", en: "Enable No-SIP Qwen Bridge"), symbol: "bolt.shield.fill", primary: true) { [weak self] _ in
                    guard let cfg = collectConfig() else { return }
                    self?.confirmBridge(config: cfg, isUpdate: false)
                },
                198, 300, 340, 36
            )
        }
    }

    private func confirmBridge(config: QwenBridgeConfig, isUpdate: Bool) {
        var preview = config
        if preview.keepExistingImageAPIKey { preview.imageAPIKey = "stored" }
        let endpoints = [config.normalizedBaseURL(), preview.resolvedImageTarget()?.baseURL].compactMap { $0 }
        let hosts = Set(endpoints.compactMap { URL(string: $0)?.host }).sorted().joined(separator: ", ")
        guard endpoints.allSatisfy(QwenBridgeConfig.isAllowedEndpoint), !hosts.isEmpty else { return }
        showNotice(
            title: L("确认桥接与数据去向", ja: "ブリッジと送信先を確認", en: "Confirm bridge access"),
            details: L(
                "桥接使用本地证书、hosts 和开机服务，在本机保存密钥。启用的 Siri 请求和媒体会转发给 \(hosts)。请确认你信任这些服务。",
                ja: "ブリッジはローカル証明書、hosts、起動サービスを使用し、キーをこの Mac に保存します。対象の Siri リクエストとメディアの送信先は \(hosts) です。",
                en: "The bridge uses a local certificate, hosts entries and a startup service. Keys are stored on this Mac. Selected Siri requests and media go to \(hosts)."
            ),
            glyph: "lock.shield", tint: .systemOrange,
            primaryTitle: L("继续授权", ja: "認証に進む", en: "Authorize"),
            primaryAction: { [weak self] in self?.executeQwenBridgeInstallOrUpdate(config: config, isUpdate: isUpdate) },
            secondaryTitle: L("取消", ja: "キャンセル", en: "Cancel"),
            secondaryAction: { [weak self] in self?.dismissOverlay() }
        )
    }

    private func executeQwenBridgeInstallOrUpdate(config: QwenBridgeConfig, isUpdate: Bool) {
        busyOperation = true
        showBusyModal(
            title: isUpdate
                ? L("正在热更新千问桥接配置…", ja: "Qwen ブリッジ設定を更新中…", en: "Reloading Qwen Bridge Config…")
                : L("正在启用免关 SIP 千问桥接…", ja: "SIP 不要 Qwen ブリッジを導入中…", en: "Enabling No-SIP Qwen Bridge…"),
            detail: isUpdate
                ? L("请在弹窗中确认管理员授权以更新配置并热重载本地服务。", ja: "ダイアログで管理者認証を許可し、設定を更新・反映してください。", en: "Authorize as administrator to update config and hot-reload the local service.")
                : L("首次启用将依次弹出 2 次系统认证（① 管理员密码安装服务、② 指纹/密码信任仅限千问 3 域名的本地 CA）。", ja: "初回は 2 回の認証（① 管理者認証で導入、② Qwen 3 ドメイン限定 CA の信頼許可）が順に開きます。", en: "First-time setup prompts twice: ① Admin password to install the service, ② Touch ID/password to trust the 3-domain local CA.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = isUpdate
                ? BuiltInQwenBridgeRunner.updateConfig(config: config)
                : BuiltInQwenBridgeRunner.install(config: config)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                self.presentQwenBridgeOutcome(outcome, isUpdate: isUpdate)
            }
        }
    }

    func presentQwenBridgeOutcome(
        _ outcome: BuiltInQwenBridgeOutcome,
        isUpdate: Bool,
        qwenExtensionState: SystemQwenExtensionState = LocalSystemInspector.readSystemQwenExtensionState()
    ) {
        let openSiriSettings: () -> Void = { [weak self] in
            self?.recheckQwenBridgeOnReturn = true
            self?.openExternalURL("x-apple.systempreferences:com.apple.Siri-Settings.extension")
        }
        switch outcome {
        case .cancelled:
            dismissOverlay()
        case .installed(let detail), .updated(let detail):
            switch qwenExtensionState {
            case .disabled:
                showNotice(
                    title: L("桥接已启动，还差最后 1 步！", ja: "ブリッジ稼働中・あと 1 歩！", en: "Bridge Active — 1 Step Left!"),
                    details: L(
                        "本地服务已就绪，但系统设置尚未开启「千问」。\n前往「Apple 智能与 Siri → 扩展 → 千问」开启并登录（支持免手机号一键本地授权，也支持官方手机号登录）。",
                        ja: "ローカルブリッジは稼働中ですが、システム設定の「Qwen」がまだオフです。\n「Apple Intelligence と Siri → 機能拡張 → Qwen」で有効化してサインイン（電話番号不要のローカル認証／公式ログイン両対応）。",
                        en: "The local bridge is running, but \"Qwen\" is still off in System Settings.\nOpen Apple Intelligence & Siri → Extensions → Qwen, enable it, and sign in (supports no-phone local auth or official Qwen login)."
                    ),
                    glyph: "hand.point.right.fill",
                    tint: .systemOrange,
                    primaryTitle: L("打开 Siri 设置开千问", ja: "Siri 設定を開く", en: "Open Siri Settings"),
                    primaryAction: openSiriSettings,
                    secondaryTitle: L("我已开启，刷新", ja: "有効化済み・再診断", en: "Enabled, Recheck"),
                    secondaryAction: { [weak self] in self?.refreshAll() }
                )
            case .unknown:
                showNotice(
                    title: isUpdate ? L("配置已热更新！", ja: "設定を更新しました！", en: "Config Hot-Reloaded!") : L("免关 SIP 千问桥接已就绪！", ja: "SIP 不要 Qwen ブリッジが稼働中！", en: "No-SIP Qwen Bridge Ready!"),
                    details: detail,
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: L("打开 Siri 设置", ja: "Siri 設定を開く", en: "Open Siri Settings"),
                    primaryAction: openSiriSettings,
                    secondaryTitle: L("刷新状态", ja: "状態を再診断", en: "Refresh Status"),
                    secondaryAction: { [weak self] in self?.refreshAll() }
                )
            case .enabled:
                showNotice(
                    title: isUpdate ? L("配置已热更新！", ja: "設定を更新しました！", en: "Config Hot-Reloaded!") : L("免关 SIP 千问桥接已就绪！", ja: "SIP 不要 Qwen ブリッジが稼働中！", en: "No-SIP Qwen Bridge Ready!"),
                    details: detail,
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: L("刷新状态", ja: "状態を再診断", en: "Refresh Status"),
                    primaryAction: { [weak self] in self?.refreshAll() },
                    secondaryTitle: L("打开 Siri 设置", ja: "Siri 設定を開く", en: "Open Siri Settings"),
                    secondaryAction: openSiriSettings
                )
            }
        case .uninstalled(let detail):
            showNotice(title: L("已清理", ja: "削除完了", en: "Removed"), details: detail, glyph: "checkmark.circle.fill", tint: .systemGreen)
        case .portConflict(let detail, let copyCommand):
            if let cmd = copyCommand {
                showNotice(
                    title: L("443 端口已被占用", ja: "443 ポートが使用中", en: "Port 443 Already in Use"),
                    details: detail,
                    glyph: "exclamationmark.triangle.fill",
                    tint: .systemOrange,
                    secondaryTitle: L("复制释放命令", ja: "解放コマンドをコピー", en: "Copy Release Cmd"),
                    secondaryButtonAction: { [weak self] sender in
                        if self?.copyToPasteboard(cmd) == true {
                            sender.title = L("已复制命令", ja: "コピー済み", en: "Command Copied")
                        }
                    }
                )
            } else {
                showNotice(
                    title: L("443 端口已被占用", ja: "443 ポートが使用中", en: "Port 443 Already in Use"),
                    details: detail,
                    glyph: "exclamationmark.triangle.fill",
                    tint: .systemOrange
                )
            }
        case .failed(let err):
            showNotice(
                title: L("千问桥接操作失败", ja: "Qwen ブリッジ操作に失敗", en: "Qwen Bridge Failed"),
                details: err,
                glyph: "exclamationmark.triangle.fill",
                tint: .systemRed,
                primaryTitle: L("刷新状态", ja: "状態を再診断", en: "Refresh Status"),
                primaryAction: { [weak self] in self?.refreshAll() }
            )
        }
    }

    private func executeQwenBridgeUninstall() {
        busyOperation = true
        showBusyModal(
            title: L("正在停用并彻底清理千问桥接…", ja: "Qwen ブリッジを停止・完全削除中…", en: "Removing Qwen Bridge…"),
            detail: L("将停止本地转发服务、撤销系统钥匙串中的本地限定 CA 并清理 /etc/hosts。", ja: "ローカル転送の停止、限定 CA の削除、/etc/hosts の復元を実行します。", en: "Stopping local bridge, revoking the 3-domain CA from System Keychain, and cleaning /etc/hosts.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = BuiltInQwenBridgeRunner.uninstall()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                switch outcome {
                case .cancelled:
                    self.dismissOverlay()
                case .uninstalled(let detail):
                    self.showNotice(
                        title: L("已彻底清理千问桥接", ja: "Qwen ブリッジを完全に削除しました", en: "Qwen Bridge Removed"),
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新状态", ja: "状態を再診断", en: "Refresh Status"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .installed(let detail), .updated(let detail):
                    self.showNotice(title: L("完成", ja: "完了", en: "Done"), details: detail, glyph: "checkmark.circle.fill", tint: .systemGreen)
                case .portConflict(let detail, _), .failed(let detail):
                    self.showNotice(title: L("清理失败", ja: "削除に失敗しました", en: "Removal Failed"), details: detail, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    private func runMapsCacheResetAsync() {
        busyOperation = true
        showBusyModal(
            title: L("正在重置地图缓存…", ja: "マップキャッシュをリセット中…", en: "Resetting Maps Cache…"),
            detail: L("将关闭苹果「地图」并清理 GeoServices 缓存，无需管理员密码。", ja: "Apple「マップ」を終了して GeoServices キャッシュを削除します（パスワード不要）。", en: "Quitting Apple Maps and clearing GeoServices cache — no password needed.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            BuiltInLocaleHelper.resetGeoServicesCaches()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                self.showNotice(
                    title: L("地图缓存已清理", ja: "マップキャッシュを削除しました", en: "Maps Cache Cleared"),
                    details: L("已重启地图后台并清理 GeoServices 缓存，重新打开苹果「地图」即可生效。", ja: "マップのバックグラウンドと GeoServices キャッシュをリセットしました。Apple「マップ」を開き直してください。", en: "Restarted Maps services and cleared GeoServices cache. Reopen Apple Maps to apply."),
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: L("刷新状态", ja: "状態を再確認", en: "Refresh Status"),
                    primaryAction: { [weak self] in self?.refreshAll() }
                )
            }
        }
    }

    private func showAppleCDNSpeedupModal() {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        let cdn = state.snapshot.probes.appleCDN
        let spd = state.snapshot.appleCDNSpeedup
        let modalW: CGFloat = 468
        let modalH: CGFloat = 294
        let body = presentPopover(width: modalW, height: modalH)

        let title = spd.hostsSpeedupActive
            ? L("Apple 模型下载加速（检测到旧版临时 hosts）", ja: "Apple モデル CDN 高速化（旧一時 hosts 検出）", en: "Apple Model CDN Speedup (Legacy hosts)")
            : (cdn.status.isSlowProxied
                ? L("Apple 模型下载卡 13%？配置直连提速", ja: "モデル取得が 13% で停止？直結ルールで高速化", en: "Model Download Stuck at 13%? Direct CDN")
                : L("Apple 模型下载 CDN 状态", ja: "Apple モデル配信 CDN 状態", en: "Apple Model CDN Status"))
        body.addText(title, 34, 16, modalW - 68, 24, size: 15.5, weight: .semibold)

        let dlNote = spd.activeUAFDownloadCount > 0 ? L(" · 正在下载 \(spd.activeUAFDownloadCount) 项模型", ja: " · \(spd.activeUAFDownloadCount) 件のモデル取得中", en: " · Downloading \(spd.activeUAFDownloadCount) model(s)") : ""
        let statusText = "updates.cdn-apple.com\(L("：", ja: "：", en: ": "))\(cdn.status.shortText)\(dlNote)"
        let statusTint: NSColor = cdn.status.isSlowProxied ? .systemOrange : (cdn.status.isFast ? .systemGreen : .secondaryLabelColor)
        let pill = GlassBadgePill(text: statusText, tint: statusTint, fontSize: 11)
        let pillW = min(modalW - 44, max(200, pill.fittingSize.width + 12))
        body.place(pill, ((modalW - pillW) / 2).rounded(), 48, pillW, 22)

        let explain = L(
            """
            基础 Siri 本身可用；Apple 智能卡在 13% 通常是数 GB 大模型静态域名 updates.cdn-apple.com 被旁路由或全局代理误送往海外慢节点所致。
            • 分流建议：在代理规则置顶 DOMAIN-SUFFIX,cdn-apple.com,DIRECT，并在 Mihomo fake-ip-filter 追加 +.cdn-apple.com（资格/Siri/PCC 仍走外区）。
            • 安全说明：为避免带电脑出门换网或卸载软件后影响 macOS 系统更新，本版本不再硬写 /etc/hosts；若曾启用过旧版临时 hosts 加速，可直接点下方一键还原。
            """,
            ja: """
            Apple Intelligence のモデル取得が 13% で止まる主な原因は、数 GB の配信ドメイン updates.cdn-apple.com が低速な海外プロキシを経由してしまうことです。
            • 設定例：プロキシルール最上部に DOMAIN-SUFFIX,cdn-apple.com,DIRECT を置き、Mihomo の fake-ip-filter に +.cdn-apple.com を追加します（資格/Siri/PCC は海外維持）。
            • 安全性：外出先や削除後の macOS 更新トラブルを防ぐため /etc/hosts への新規書き込みは行いません。旧一時 hosts がある場合は下からワンクリック復元できます。
            """,
            en: """
            Basic Siri works, but Apple Intelligence stalling at 13% usually means updates.cdn-apple.com is routed through a slow overseas proxy.
            • Recommended (permanent, travel-safe): Put DOMAIN-SUFFIX,cdn-apple.com,DIRECT at top of proxy rules and add +.cdn-apple.com to Mihomo fake-ip-filter (keep Siri/PCC overseas).
            • Safety: To avoid breaking macOS updates on other networks, /etc/hosts is no longer modified. Click below to remove any legacy hosts speedup.
            """
        )
        body.addText(explain, 22, 80, modalW - 44, 114, size: 11.5, secondary: true, alignment: .left)

        let btnW: CGFloat = 206
        if spd.hostsSpeedupActive {
            body.place(
                LaunchActionButton(L("一键还原临时 CDN 加速", ja: "一時 CDN 高速化を復元", en: "Restore CDN Speedup"), symbol: "arrow.uturn.backward.circle", primary: true) { [weak self] _ in
                    self?.executeAppleCDNSpeedupRestore()
                },
                22, 204, btnW, 34
            )
            body.place(
                LaunchActionButton(L("复制直连规则（长期治本）", ja: "直結ルールをコピー（推奨）", en: "Copy Direct Rule"), symbol: "doc.on.doc") { [weak self] sender in
                    guard let self else { return }
                    if self.copyToPasteboard(state.appleCDNDirectRuleSnippet) {
                        sender.title = L("已复制直连规则", ja: "ルールをコピー済み", en: "Direct Rule Copied")
                    }
                },
                240, 204, btnW, 34
            )
        } else {
            body.place(
                LaunchActionButton(L("复制直连规则（长期治本）", ja: "直結ルールをコピー（推奨）", en: "Copy Direct Rule"), symbol: "doc.on.doc", primary: true) { [weak self] sender in
                    guard let self else { return }
                    if self.copyToPasteboard(state.appleCDNDirectRuleSnippet) {
                        sender.title = L("已复制直连规则", ja: "ルールをコピー済み", en: "Direct Rule Copied")
                    }
                },
                22, 204, btnW, 34
            )
            body.place(
                LaunchActionButton(L("预览代理配置建议", ja: "プロキシ設定のヒント", en: "Review proxy settings"), symbol: "sparkles") { [weak self] _ in
                    let clientNote = state.snapshot.detectedProxyAppName.map {
                        L("（当前检测到的代理工具：\($0)）", ja: "（検出済みプロキシ：\($0)）", en: " (Detected proxy client: \($0))")
                    } ?? ""
                    let prompt = L(
                        "只检查下方 Apple CDN 直连规则\(clientNote)。先展示差异，经我确认并备份后再修改，保留其他分流和进程规则。",
                        ja: "下記の Apple CDN 直結ルールのみ確認してください\(clientNote)。差分を示し、承認とバックアップ後に変更し、他の振り分けとプロセスルールは維持してください。",
                        en: "Check only the Apple CDN direct rule below\(clientNote). Show the diff, get my approval and back up before editing, and preserve all other routing and process rules."
                    ) + "\n\n" + state.appleCDNDirectRuleSnippet
                    self?.showDocument(title: L("模型下载直连建议", ja: "モデル配信の直結設定", en: "Model download rule"), text: prompt)
                },
                240, 204, btnW, 34
            )
        }
        body.place(
            LaunchActionButton(L("改完规则后，重新测速检测", ja: "ルール変更後に再計測する", en: "Re-test Speed After Updating Rules"), symbol: "arrow.clockwise") { [weak self] _ in
                self?.showNetworkCheck()
            },
            22, 246, modalW - 44, 32
        )
    }

    private func executeAppleCDNSpeedupRestore() {
        busyOperation = true
        showBusyModal(
            title: L("正在还原 Apple CDN 临时加速…", ja: "Apple CDN 一時高速化を復元中…", en: "Restoring Apple CDN Settings…"),
            detail: L("请授权管理员密码，将清理 /etc/hosts 标记与临时路由。", ja: "管理者パスワードで承認してください。/etc/hosts の一時エントリとルートを削除します。", en: "Authorize as administrator to remove /etc/hosts entries and temporary routes.")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = BuiltInAppleCDNSpeedupRunner.restore()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                switch outcome {
                case .cancelled:
                    self.dismissOverlay()
                case .restored(let detail):
                    self.showNotice(
                        title: L("已还原 Apple CDN 设置", ja: "Apple CDN 設定を復元しました", en: "Apple CDN Restored"),
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新状态", ja: "状態を再確認", en: "Refresh Status"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .failed(let err):
                    self.showNotice(title: L("还原失败", ja: "復元に失敗しました", en: "Restore Failed"), details: err, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    // MARK: - AI Handoff

    private func handoffToAI(_ scenario: ScenarioID?) {
        guard !busyOperation, !checking, let state else { return }
        let text = state.buildAIHandoff(for: scenario) ?? state.sanitizedReport
        showDocument(title: L("排障文本预览", ja: "診断テキストのプレビュー", en: "Troubleshooting preview"), text: text)
    }

    private func handoffProxyToAI(for scenario: ScenarioID) {
        guard let state else { return }
        let text = CompanionPromptGenerator.aiProxyAutoConfigPrompt(
            snapshot: state.snapshot, focusScenario: scenario, appVersion: appVersionString)
        showDocument(title: L("代理配置建议", ja: "プロキシ設定のヒント", en: "Proxy settings"), text: text)
    }

    private func copyTroubleshootingFallback(for scenario: ScenarioID) {
        guard let state else { return }
        let text = CompanionPromptGenerator.aiTroubleshootingPrompt(
            snapshot: state.snapshot, focusScenario: scenario, appVersion: appVersionString)
        showDocument(title: L("排障文本预览", ja: "診断テキストのプレビュー", en: "Troubleshooting preview"), text: text)
    }
    // MARK: - Actions & Utilities

    @discardableResult
    private func copyToPasteboard(_ text: String) -> Bool {
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            showDocument(title: L("未能自动复制，请手动全选复制", ja: "自動コピーに失敗しました（手動コピーしてください）", en: "Couldn't Auto-Copy — Select All & Copy"), text: text)
            return false
        }
        return true
    }

    func showProxyRules() {
        guard let state else { return }
        let body = presentPopover(width: 568, height: 344)
        body.addText(L("代理规则", ja: "プロキシルール", en: "Proxy Rules"), 18, 14, 196, 24, size: 15.5, weight: .semibold, alignment: .left)
        let summary = body.addText("", 220, 17, 294, 20, size: 12, secondary: true, alignment: .right)

        let pending = state.pendingProxyScenarios
        let features = ScenarioID.launchpadTiles.filter(\.needsProxyRules)
        var scopes: [[ScenarioID]] = []
        let scope = body.place(ClosurePopUpButton(frame: .zero, pullsDown: false), 16, 45, 262, 26)
        scope.setAccessibilityLabel(L("功能", ja: "機能", en: "Feature"))
        if !pending.isEmpty {
            scopes.append(pending)
            scope.addItem(withTitle: L("当前代理待办", ja: "未完了のプロキシ設定", en: "Pending Proxy Steps"))
        }
        scopes.append(contentsOf: features.map { [$0] })
        scope.addItems(withTitles: features.map(\.tileCaption))
        scopes.append(features)
        scope.addItem(withTitle: L("全部规则", ja: "すべてのルール", en: "All Rules"))
        let defaultScopeIndex: Int = {
            if !pending.isEmpty { return 0 }
            if !state.snapshot.isAppleSilicon,
               let firstIntelIdx = features.firstIndex(where: { $0 != .appleIntelligence && $0 != .chatgptExtension }) {
                return firstIntelIdx
            }
            return 0
        }()
        scope.selectItem(at: defaultScopeIndex)

        let clients = ProxyClientKind.allCases
        let format = body.place(ClosurePopUpButton(frame: .zero, pullsDown: false), 288, 45, 264, 26)
        format.setAccessibilityLabel(L("客户端格式", ja: "クライアント形式", en: "Client Format"))
        format.addItems(withTitles: clients.map(\.shortName))
        format.selectItem(at: clients.firstIndex(of: state.snapshot.detectedProxyClient ?? .clashYAML) ?? 0)

        let scroll = body.place(NSScrollView(), 16, 81, 536, 203)
        let code = makeDocumentTextView(in: scroll)
        let hint = body.addText(
            L("请把 PROXY 换成你的海外策略组名，保留 DIRECT。", ja: "PROXY は実際の海外グループ名に変更し、DIRECT は維持。", en: "Replace PROXY with your group name; keep DIRECT."),
            18, 305, 368, 20, size: 12, secondary: true, alignment: .left
        )
        let copyTitle = L("仅复制规则", ja: "ルールのみコピー", en: "Copy Rules Only")
        let copy = body.place(LaunchActionButton(copyTitle, symbol: "doc.on.doc", primary: true) { [weak self] sender in
            guard !code.string.isEmpty, self?.copyToPasteboard(code.string) == true else { return }
            sender.title = L("已复制", ja: "コピー済み", en: "Copied")
        }, 396, 296, 156, 34)

        let update: (Int) -> Void = { [weak scope, weak format] _ in
            guard let scope, let format else { return }
            let clientIdx = format.indexOfSelectedItem
            let scopeIdx = scope.indexOfSelectedItem
            guard clients.indices.contains(clientIdx), scopes.indices.contains(scopeIdx) else { return }
            let client = clients[clientIdx]
            let selected = scopes[scopeIdx]
            let preview = ProxyRuleGenerator.preview(client: client, scenarios: selected)
            let isEmpty = preview.text.isEmpty
            code.string = preview.text
            code.scrollRangeToVisible(NSRange(location: 0, length: 0))
            scroll.isHidden = isEmpty
            hint.isHidden = isEmpty
            format.toolTip = client.whereToUseHint
            scope.toolTip = selected.map(\.tileCaption).joined(separator: " · ")
            if isEmpty {
                summary.stringValue = ""
            } else if preview.processCount > 0 {
                summary.stringValue = L(
                    "\(preview.domainCount) 条规则 · \(preview.processCount) 条进程",
                    ja: "ルール \(preview.domainCount) 件 · プロセス \(preview.processCount) 件",
                    en: "\(preview.domainCount) rules · \(preview.processCount) processes"
                )
            } else {
                summary.stringValue = L(
                    "\(preview.domainCount) 条规则",
                    ja: "ルール \(preview.domainCount) 件",
                    en: "\(preview.domainCount) rules"
                )
            }
            copy.isEnabled = !isEmpty
            copy.title = copyTitle
        }
        scope.onSelectionChange = update
        format.onSelectionChange = update
        update(0)
    }

    private func makeDocumentTextView(in scroll: NSScrollView) -> NSTextView {
        scroll.hasVerticalScroller = true
        let tv = NSTextView(frame: NSRect(origin: .zero, size: scroll.contentSize))
        tv.isEditable = false
        tv.isSelectable = true
        tv.isRichText = false
        tv.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        tv.textContainerInset = NSSize(width: 8, height: 8)
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        scroll.documentView = tv
        return tv
    }

    private func showDocument(title: String, text: String) {
        let body = presentPopover(width: 520, height: 306)
        body.addText(title, 36, 14, 448, 24, size: 15.5, weight: .semibold)
        let scroll = body.place(NSScrollView(), 16, 48, 488, 198)
        makeDocumentTextView(in: scroll).string = text
        body.place(LaunchActionButton(L("一键复制", ja: "コピー", en: "Copy All"), symbol: "doc.on.doc", primary: true) { [weak self] sender in
            if self?.copyToPasteboard(text) == true { sender.title = L("已复制", ja: "コピー済み", en: "Copied") }
        }, 197, 258, 126, 34)
    }

    private func showIPReputation(resume scenario: ScenarioID? = nil) {
        guard !checking, !busyOperation else { return }
        let body = presentPopover(width: 468, height: 282)
        body.addText(L("IP 纯净度", ja: "IP リスク", en: "IP reputation"), 54, 17, 360, 24, size: 17, weight: .semibold)
        body.addText(L("仅在点击查询时连接 my.ippure.com。IPPure 会看到本次出口 IP。结果仅在此显示，不写入报告。",
                       ja: "照会時のみ my.ippure.com に接続し、接続元の IP が伝わります。結果はこの画面にのみ表示します。",
                       en: "Only a manual check contacts my.ippure.com. IPPure sees your exit IP. Results stay here and are excluded from reports."),
                     24, 48, 420, 51, size: 12, secondary: true)
        let columns = [
            L("风险分", ja: "リスク値", en: "Risk score"),
            L("出口地区", ja: "接続地域", en: "Exit region"),
            L("网络类型", ja: "回線種別", en: "Network type")
        ]
        let values = columns.enumerated().map { index, label -> NSTextField in
            let x = CGFloat(24 + index * 140)
            body.addText(label, x, 110, 140, 19, size: 11.5, secondary: true)
            return body.addText("—", x, 133, 140, 26, size: 15, weight: .semibold)
        }
        let guidance = L("分数越低，IPPure 评估的风险越小。不同服务的判断可能不同。",
                         ja: "低いほど IPPure のリスク評価が低くなります。判定はサービスごとに異なります。",
                         en: "Lower means less risk according to IPPure. Other services may rate this IP differently.")
        let hint = body.addText(guidance, 22, 166, 424, 38, size: 11.5, secondary: true)
        body.place(LaunchActionButton(L("返回", ja: "戻る", en: "Back"), symbol: "chevron.left") { [weak self] _ in
            self?.showNetworkCheck(resume: scenario)
        }, 24, 222, 158, 36)
        let label = L("查询一次", ja: "今回のみ照会", en: "Check once")
        body.place(LaunchActionButton(label, symbol: "network", primary: true) { [weak self, weak body] sender in
            guard let self, let body, self.overlay?.body === body, self.ipQuery == nil else { return }
            let button = sender as? LaunchActionButton
            button?.isEnabled = false
            button?.setLoading(true)
            values.forEach { $0.stringValue = "—" }
            hint.stringValue = L("正在查询 IPPure…", ja: "IPPure に照会中…", en: "Checking with IPPure…")
            self.ipQuery = IPReputationQuery.start { [weak self, weak body, weak button] result in
                guard let self, let body, self.overlay?.body === body else { return }
                self.ipQuery = nil
                button?.setLoading(false)
                button?.isEnabled = true
                guard let result else {
                    hint.stringValue = L("暂时无法取得评分，请稍后重试。", ja: "スコアを取得できません。後でもう一度お試しください。", en: "No score available. Please try again later.")
                    return
                }
                values[0].stringValue = String(result.fraudScore) + " / 100"
                values[1].stringValue = result.countryCode ?? "—"
                values[2].stringValue = result.isResidential.map { $0
                    ? L("住宅", ja: "住宅回線", en: "Residential")
                    : L("非住宅", ja: "非住宅回線", en: "Non-residential") } ?? "—"
                hint.stringValue = guidance
            }
        }, 194, 222, 250, 36)
    }

    private func showNetworkCheck(resume scenario: ScenarioID? = nil) {
        guard !checking, !busyOperation, let state else { return }
        let probes = state.snapshot.probes
        let includeChatGPT = scenario == .chatgptExtension
        let body = presentPopover(width: 504, height: 308)
        body.addText(L("网络检测", ja: "回線診断", en: "Network"), 48, 16, 408, 26, size: 17, weight: .semibold)
        body.addText(L("仅本次连接 Apple 服务及其 Cloudflare、Fastly 中继。服务端可见出口 IP。沿用系统代理设置，不上传体检报告。",
                       ja: "今回のみ Apple と中継先の Cloudflare、Fastly に接続します。接続先に出口 IP が伝わります。システムのプロキシ設定を使用し、診断レポートは送信しません。", en: "This check connects to Apple and its Cloudflare and Fastly relays. They can see your exit IP. The system proxy settings apply. Your report stays on this Mac."),
                     24, 49, 456, 48, size: 12, secondary: true)
        let unknown = L("未检测", ja: "未診断", en: "Not tested")
        let region = probes.pepGcc ?? (probes.wasTested ? L("未知", ja: "不明", en: "Unknown") : unknown)
        let items = [
            (L("Apple 出口", ja: "Apple 出口", en: "Apple Exit"), region),
            (L("地图", ja: "マップ", en: "Maps"), probes.mapsTile.shortText),
            ("Siri", probes.siri.shortText), ("PCC", probes.pccRelay.shortText),
            (L("私密代理", ja: "リレー", en: "Relay"), probes.privateRelay.shortText),
            ("ChatGPT", probes.chatgpt.shortText)
        ]
        for (i, item) in items.enumerated() {
            let x = CGFloat(24 + 234 * (i % 2)), y = CGFloat(102 + 28 * (i / 2))
            body.addText(item.0, x, y, 82, 20, size: 12, weight: .medium, alignment: .left)
            let value = body.addText(item.1, x + 84, y, 132, 20, size: 12, secondary: true, alignment: .right)
            value.maximumNumberOfLines = 1
            value.lineBreakMode = .byTruncatingTail
            value.toolTip = item.1
        }
        let option = NSButton(checkboxWithTitle: L("同时检测 ChatGPT（连接 chatgpt.com）", ja: "ChatGPT も診断する（chatgpt.com に接続）", en: "Include ChatGPT (connect to chatgpt.com)"), target: nil, action: nil)
        option.state = includeChatGPT ? .on : .off
        option.isEnabled = !includeChatGPT
        body.place(option, 24, 195, 312, 26)
        body.place(LaunchActionButton(L("IP 纯净度", ja: "IP リスク", en: "IP reputation"), symbol: "shield") { [weak self] _ in
            self?.showIPReputation(resume: scenario)
        }, 340, 192, 140, 32)
        body.place(LaunchActionButton(L("查看详情", ja: "詳細を見る", en: "Details"), symbol: "doc.text") { [weak self] _ in
            self?.showDocument(title: L("体检详情", ja: "診断の詳細", en: "Diagnostic report"), text: state.sanitizedReport)
        }, 24, 246, 144, 36)
        body.place(LaunchActionButton(L("模型下载", ja: "モデル配信", en: "Downloads"), symbol: "arrow.down.circle") { [weak self] _ in
            self?.showAppleCDNSpeedupModal()
        }, 180, 246, 144, 36)
        body.place(LaunchActionButton(L("开始检测", ja: "診断を開始", en: "Start check"), symbol: "network", primary: true) { [weak self] _ in
            self?.refreshAll(resume: scenario, mode: option.state == .on ? .appleAndChatGPT : .apple)
        }, 336, 246, 144, 36)
    }

    private func showLocations() {
        guard !checking, !busyOperation, let state else { return }
        let body = presentPopover(width: 464, height: state.snapshot.macGPS == nil ? 226 : 278)
        body.addText(L("选择定位", ja: "位置を選択", en: "Select location"), 48, 18, 368, 25, size: 17, weight: .semibold)
        body.addText(L("同步修改定位和国家码，保留系统语言和地区格式。", ja: "位置と国コードを変更します。言語と地域の書式はそのままです。", en: "Set location and country code without changing language or region format."),
                     20, 52, 424, 36, size: 12, secondary: true)
        let choices: [BuiltInLocationPreset] = [.applePark, .sanFrancisco, .tokyo, .london]
        for (index, preset) in choices.enumerated() {
            body.place(LaunchActionButton(preset.displayName, symbol: "mappin") { [weak self] _ in
                self?.confirmAndApplyBuiltInLocation(preset: preset, switchRegionToUS: false)
            }, CGFloat(22 + 216 * (index % 2)), CGFloat(96 + 54 * (index / 2)), 204, 42)
        }
        if let gps = state.snapshot.macGPS {
            body.place(LaunchActionButton(L("在 MacGPS 中选点", ja: "MacGPS で選択", en: "Select in MacGPS"), symbol: "map") { [weak self] _ in
                self?.dismissOverlay()
                self?.openApplication(URL(fileURLWithPath: gps.path))
            }, 22, 206, 420, 36)
        }
    }
    private func showAbout() {
        guard !busyOperation else { NSSound.beep(); return }
        showNotice(
            title: L("Mac外区伴侣 纯净版 v\(appVersionString)", ja: "MacOverseas Clean v\(appVersionString)", en: "MacOverseas Clean v\(appVersionString)"),
            details: L(
                "原生 macOS 跨区 Apple 生态体检与解锁启动台。内置跨区定位/国家码引擎（与 MacGPS 互通）及开源区码解锁组件 enableMacosAI（Author: SkyBlue997, Apache-2.0）。",
                ja: "Mac 向けのネイティブ Apple クロスリージョン診断＆海外機能アンロックランチャー。内蔵ロケーション／国コード制御エンジン（MacGPS 互換）および OSS の enableMacosAI（Author: SkyBlue997, Apache-2.0）を搭載。",
                en: "MacOverseas Clean · GPL-3.0. Includes MacGPS-compatible location tools and RegionSpoof by SkyBlue997 (Apache-2.0)."
            ),
            glyph: "globe.asia.australia.fill",
            tint: .controlAccentColor,
            primaryTitle: L("关闭", ja: "閉じる", en: "Close")
        )
    }

    private func performDestination(_ dest: LaunchNextAction.Destination, for scenario: ScenarioID) {
        switch dest {
        case .builtInLocation(let preset, let sw):
            confirmAndApplyBuiltInLocation(preset: preset, switchRegionToUS: sw)
        case .builtInSwitchRegionToUS:
            let res = BuiltInLocaleHelper.switchRegion(to: "US", defaults: defaults)
            if res.verified {
                showNotice(
                    title: L("系统地区已切为美国（保留原语言）", ja: "システム地域を US へ切替済み（言語維持）", en: "System Region Switched to US"),
                    details: L(
                        "已免密码将 AppleLocale 从 \(res.previous) 切换为 \(res.updated)（已自动备份，可在「安全回退」免密码随时还原）。",
                        ja: "パスワード不要で AppleLocale を \(res.previous) から \(res.updated) へ変更しました（自動バックアップ済み・「安全な復元」からパスワード不要でいつでも復元可）。",
                        en: "Changed AppleLocale from \(res.previous) to \(res.updated) without a password (backed up automatically; restorable anytime in Safe Restore)."
                    ),
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: L("刷新检测", ja: "再診断", en: "Recheck"),
                    primaryAction: { [weak self] in self?.refreshAll() }
                )
            } else {
                showNotice(
                    title: L("系统地区切换未生效", ja: "システム地域の切替を確認できませんでした", en: "Region Switch Not Verified"),
                    details: L(
                        "写入后复读 AppleLocale 仍为 \(res.updated)，请在「系统设置 → 通用 → 语言与地区」手动将地区改为「美国」。",
                        ja: "変更後の AppleLocale が \(res.updated) のままです。「システム設定 → 一般 → 言語と地域」から手動で地域を「アメリカ合衆国」へ変更してください。",
                        en: "AppleLocale still reads \(res.updated). Open System Settings → General → Language & Region to set Region to United States manually."
                    ),
                    glyph: "exclamationmark.triangle.fill",
                    tint: .systemOrange,
                    primaryTitle: L("打开语言与地区设置", ja: "言語と地域の設定を開く", en: "Open Settings"),
                    primaryAction: { [weak self] in
                        self?.recheckOnReturn = scenario
                        self?.openExternalURL("x-apple.systempreferences:com.apple.Localization-Settings.extension")
                    }
                )
            }
        case .builtInResetMapsCache:
            runMapsCacheResetAsync()
        case .builtInRegionSpoofInstall:
            confirmAndRunRegionSpoof(.install, for: scenario)
        case .builtInRegionSpoofRefresh:
            confirmAndRunRegionSpoof(.refresh, for: scenario)
        case .builtInRegionSpoofUnlockAndRefresh:
            confirmAndRunRegionSpoof(.unlockAndRefresh, for: scenario)
        case .builtInRecoveryGuide:
            showRecoveryModeGuideModal(for: scenario)
        case .copyBootArgsCleanup:
            let cmd = #"ba=$(nvram boot-args 2>/dev/null | sed 's/^boot-args[[:space:]]*//'); new=$(printf '%s\n' "$ba" | /usr/bin/awk '{out=""; for(i=1;i<=NF;i++){t=tolower($i); if(t=="amfi_get_out_of_my_way" || index(t,"amfi_get_out_of_my_way=")==1 || t=="amfi=0x80") continue; out=(out==""?$i:out" "$i)} print out}'); if [ -z "$new" ]; then sudo nvram -d boot-args; else sudo nvram boot-args="$new"; fi"#
            _ = copyToPasteboard(cmd)
            showNotice(
                title: L("已复制精准清理命令", ja: "クリーンアップコマンドをコピー済み", en: "Cleanup Command Copied"),
                details: L(
                    "已复制仅移除 AMFI 绕过参数（自动保留其他 boot-args）的终端命令。在终端粘贴执行并重启 Mac 后点刷新即可。",
                    ja: "他の boot-args を保持したまま AMFI 回避引数のみを削除するコマンドをコピーしました。ターミナルで実行し、Mac を再起動してから再診断してください。",
                    en: "Copied a targeted command that removes only AMFI bypass flags while keeping your other boot-args. Run it in Terminal, restart your Mac, and recheck."
                ),
                glyph: "terminal.fill",
                tint: .controlAccentColor,
                primaryTitle: L("知道了", ja: "了解", en: "Got It")
            )
        case .settings(let url):
            recheckOnReturn = scenario
            openExternalURL(url)
        case .networkApp:
            recheckOnReturn = scenario
            if let path = state?.snapshot.detectedProxyAppPath {
                openApplication(URL(fileURLWithPath: path))
            } else if let name = state?.snapshot.detectedProxyAppName {
                openApplication(URL(fileURLWithPath: "/Applications/\(name).app"))
            } else {
                openExternalURL("x-apple.systempreferences:com.apple.Network-Settings.extension")
            }
        }
    }

    private func launchAvailableTarget(_ target: ScenarioLaunchTarget) {
        dismissOverlay()
        #if LAUNCHPAD_TEST
        lastLaunchedTarget = target
        return
        #else
        switch target.action {
        case .application(let path, let bundleID):
            if FileManager.default.fileExists(atPath: path) {
                openApplication(URL(fileURLWithPath: path))
            } else if let bundleID, let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                openApplication(appURL)
            } else {
                openApplication(URL(fileURLWithPath: path))
            }
        case .url(let urlString):
            openExternalURL(urlString)
        }
        #endif
    }

    private func openApplication(_ url: URL) {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, err in
            if err != nil {
                DispatchQueue.main.async {
                    self?.recheckOnReturn = nil
                    self?.showNotice(
                        title: L("未能打开应用", ja: "アプリを開けませんでした", en: "Couldn't Open App"),
                        details: L("请确认应用已安装后重试。", ja: "アプリがインストールされているか確認して再試行してください。", en: "Make sure the app is installed and try again."),
                        glyph: "exclamationmark.circle",
                        tint: .systemOrange
                    )
                }
            }
        }
    }

    private func openExternalURL(_ string: String) {
        guard let url = URL(string: string), url.scheme == "x-apple.systempreferences", NSWorkspace.shared.open(url) else {
            recheckOnReturn = nil
            showNotice(
                title: L("未能打开链接", ja: "リンクを開けませんでした", en: "Couldn't Open Link"),
                details: L("请稍后重试。", ja: "しばらくしてから再試行してください。", en: "Please try again later."),
                glyph: "exclamationmark.circle",
                tint: .systemOrange
            )
            return
        }
    }

    private static func kickstartUserServices(_ labels: [String]) -> Int {
        var count = 0
        for svc in labels {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            proc.arguments = ["kickstart", "-k", svc]
            proc.standardOutput = Pipe()
            proc.standardError = Pipe()
            if (try? proc.run()) != nil {
                proc.waitUntilExit()
                if proc.terminationStatus == 0 { count += 1 }
            }
        }
        return count
    }

    private func refreshPCCDaemons() {
        let cooldown: TimeInterval = 300
        let lastTS = defaults.double(forKey: lastPCCRefreshKey)
        let elapsed = Date().timeIntervalSince1970 - lastTS
        if lastTS > 0 && elapsed >= 0 && elapsed < cooldown {
            let remain = Int(ceil(cooldown - elapsed))
            showNotice(
                title: L("请稍等冷却", ja: "クールダウン中です", en: "Cooldown Active"),
                details: L(
                    "为防止触发 Apple 32001 限流，请在 \(remain / 60) 分 \(remain % 60) 秒后再刷新 PCC 服务。",
                    ja: "Apple の 32001 レート制限を防ぐため、あと \(remain / 60) 分 \(remain % 60) 秒待ってから PCC を更新してください。",
                    en: "To avoid Apple 32001 rate limiting, wait \(remain / 60)m \(remain % 60)s before refreshing PCC services again."
                ),
                glyph: "clock.badge.exclamationmark",
                tint: .systemOrange
            )
            return
        }
        defaults.set(Date().timeIntervalSince1970, forKey: lastPCCRefreshKey)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let uid = getuid()
            let svcs = [
                "gui/\(uid)/com.apple.privatecloudcomputed",
                "gui/\(uid)/com.apple.networkserviceproxy",
                "gui/\(uid)/com.apple.swtransparencyd",
                "gui/\(uid)/com.apple.generativeexperiencesd",
            ]
            let count = Self.kickstartUserServices(svcs)
            DispatchQueue.main.async {
                guard let self else { return }
                let msg = count > 0
                    ? L("已刷新 \(count) 项 Siri / PCC 服务（5 分钟内请勿重复点击）。", ja: "\(count) 件の Siri / PCC サービスを再起動しました（5 分以内の連続実行はお控えください）。", en: "Refreshed \(count) Siri / PCC service(s) (avoid repeating within 5 minutes).")
                    : L("本机暂未找到可刷新的 PCC 服务。", ja: "再起動可能な PCC サービスが見つかりませんでした。", en: "No refreshable PCC services were found on this Mac.")
                self.showNotice(title: L("PCC 服务刷新完成", ja: "PCC サービス更新完了", en: "PCC Refresh Complete"), details: msg, glyph: "checkmark.circle.fill", tint: .systemGreen)
            }
        }
    }
}

#if !LAUNCHPAD_TEST
@main enum MacOverseasMain {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
