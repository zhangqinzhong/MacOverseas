import AppKit
import Darwin
import Foundation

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

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let surface = LaunchpadBackdropView(frame: NSRect(x: 0, y: 0, width: 700, height: 396))
    private let readSnapshot: (NetworkProbeSnapshot) -> SystemEnvironmentSnapshot
    private let defaults: UserDefaults
    private let pasteboard: NSPasteboard
    private let manualDoneKey = "manualCompletedStepsV11"
    private let lastPCCRefreshKey = "lastPCCRefreshTimestamp"
    private let windowFrameName = "MacOverseasLaunchpadWindowV11"

    private var heading: NSTextField!
    private var statusBadge: GlassBadgePill!
    private var batchAIButton: LaunchActionButton!
    private var locationButton: LaunchActionButton!
    private var localButton: LaunchActionButton!
    private var networkButton: LaunchActionButton!
    private var languageButton: LaunchActionButton!
    private var moreButton: LaunchActionButton!
    private var tiles: [ScenarioID: LaunchTileButton] = [:]
    private(set) var overlay: GlassModalOverlay?
    private(set) var window: NSWindow!
    private(set) var state: LaunchpadState?

    private var checking = false
    private var busyOperation = false
    private var recheckOnReturn: ScenarioID?
    private var lastChecked = Date.distantPast
    private var refreshToken = 0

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
            for (index, id) in ScenarioID.allCases.enumerated() {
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

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if busyOperation { NSSound.beep(); return .terminateCancel }
        return .terminateNow
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard state != nil, !checking, !busyOperation else { return }
        if let scene = recheckOnReturn {
            recheckOnReturn = nil
            refreshAll(resume: scene)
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
        window.title = L("Mac外区伴侣 纯净版", ja: "MacOverseas Clean")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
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
        locationButton = grid.place(
            LaunchActionButton(L("定位", ja: "位置"), symbol: "location.fill", symbolTint: .systemBlue) { [weak self] _ in
                self?.showLocations()
            }, 218, 8, 94, 29
        )
        localButton = grid.place(
            LaunchActionButton(L("本机检查", ja: "本体を確認"), symbol: "arrow.clockwise", symbolTint: .controlAccentColor) { [weak self] _ in
                self?.refreshAll()
            }, 320, 8, 116, 29
        )
        networkButton = grid.place(
            LaunchActionButton(L("网络检测", ja: "回線診断"), symbol: "network", symbolTint: .controlAccentColor) { [weak self] _ in
                self?.showNetworkCheck()
            }, 444, 8, 124, 29
        )
        for button in [locationButton, localButton, networkButton] {
            button?.font = .systemFont(ofSize: 12, weight: .medium)
        }
        networkButton.isEnabled = false
        networkButton.setLoading(true)
        languageButton = grid.place(
            LaunchActionButton(
                "中/日",
                symbol: "globe",
                symbolTint: .systemIndigo
            ) { [weak self] _ in
                self?.toggleLanguageQuickly()
            },
            576, 8, 72, 29
        )
        languageButton.font = .systemFont(ofSize: 12, weight: .medium)
        languageButton.contextMenuBuilder = { [weak self] in
            self?.buildLanguageMenu() ?? NSMenu()
        }
        updateLanguageButtonMetadata()

        moreButton = grid.place(
            LaunchActionButton(L("更多", ja: "その他"), symbol: "ellipsis", iconOnly: true) { [weak self] sender in
                self?.showMoreMenu(sender)
            },
            654, 8, 32, 29
        )
        heading = grid.addText(L("Mac 外区伴侣 · 纯净版", ja: "MacOverseas Clean"), 28, 46, 440, 34, size: 23, weight: .bold, alignment: .left)
        statusBadge = GlassBadgePill(text: L("正在体检…", ja: "診断中…"), tint: .secondaryLabelColor, fontSize: 10.5)
        grid.place(statusBadge, 28, 80, 110, 20)
        statusBadge.setLoading(true)

        batchAIButton = grid.place(
            LaunchActionButton(L("预览排障文本", ja: "診断テキスト"), symbol: "doc.text", primary: true) { [weak self] _ in
                self?.handoffToAI(nil)
            },
            518, 48, 154, 36
        )
        batchAIButton.toolTip = L("预览待办和诊断信息，手动选择是否复制 (⇧⌘P)", ja: "手順と診断情報のプレビュー (⇧⌘P)")
        batchAIButton.isEnabled = false
        batchAIButton.setVisible(false)

        for (i, scenario) in ScenarioID.allCases.enumerated() {
            let tile = LaunchTileButton(scenario, index: i) { [weak self] in self?.openTile(scenario) }
            tile.toolTip = scenario.tileCaption
            grid.place(tile, 28 + CGFloat(i % 4) * 164, 114 + CGFloat(i / 4) * 134, 152, 122)
            tiles[scenario] = tile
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
            L("切换语言：中/日（当前简体中文）", ja: "言語切替：中/日（現在日本語）")
        )
        languageButton?.toolTip = L(
            "一键切换为日本語（当前：简体中文；右键或在「…」菜单可设为跟随系统）",
            ja: "ワンクリックで简体中文に切替（現在：日本語・右クリックまたは「…」でシステム言語連動）"
        )
    }

    private func toggleLanguageQuickly() {
        let next: AppLanguagePreference = AppLanguageManager.current == .ja ? .zhHans : .ja
        setLanguagePreference(next)
    }

    private func buildLanguageMenu() -> NSMenu {
        let currentPref = AppLanguageManager.loadPreference(from: defaults)
        let currentLang = AppLanguageManager.current
        let menu = NSMenu(title: L("界面语言 / 言語", ja: "表示言語 / 语言"))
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
        AppLanguageManager.apply(preference: preference, defaults: defaults)
        if overlay != nil && !busyOperation {
            dismissOverlay()
        }
        window?.title = L("Mac外区伴侣 纯净版", ja: "MacOverseas Clean")
        locationButton?.updateAppearance(title: L("定位", ja: "位置"))
        localButton?.updateAppearance(title: L("本机检查", ja: "本体を確認"))
        networkButton?.updateAppearance(title: L("网络检测", ja: "回線診断"))
        updateLanguageButtonMetadata()
        moreButton?.setAccessibilityLabel(L("更多", ja: "その他"))
        moreButton?.toolTip = L("更多", ja: "その他")
        batchAIButton?.updateAppearance(title: L("预览排障文本", ja: "診断テキスト"))
        batchAIButton?.toolTip = L("预览待办和诊断信息，手动选择是否复制 (⇧⌘P)", ja: "手順と診断情報のプレビュー (⇧⌘P)")
        for tile in tiles.values { tile.refreshLocalization() }
        setupMainMenu()

        if let currentState = state, !checking {
            apply(snapshot: currentState.snapshot, confirmed: currentState.manualConfirmed)
        } else {
            heading?.stringValue = L("Mac 外区伴侣 · 纯净版", ja: "MacOverseas Clean")
            networkButton?.updateAppearance(title: L("网络检测", ja: "回線診断"))
            statusBadge?.update(text: L("正在体检…", ja: "診断中…"), tint: .secondaryLabelColor, width: 110...250)
        }
    }

    private func setupMainMenu() {
        let bar = NSMenu()
        func submenu(_ name: String) -> NSMenu {
            let m = NSMenu(title: name)
            bar.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = m
            return m
        }
        let appName = L("Mac外区伴侣", ja: "MacOverseas")
        let app = submenu(appName)
        app.addItem(MenuClosureItem(L("关于 Mac外区伴侣", ja: "MacOverseas について")) { [weak self] in self?.showAbout() })
        app.addItem(.separator())
        app.addItem(withTitle: L("隐藏 Mac外区伴侣", ja: "MacOverseas を隠す"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: L("退出 Mac外区伴侣", ja: "MacOverseas を終了"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = submenu(L("编辑", ja: "編集"))
        edit.addItem(withTitle: L("剪切", ja: "カット"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("复制", ja: "コピー"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("粘贴", ja: "ペースト"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("全选", ja: "すべてを選択"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let launch = submenu(L("功能", ja: "機能"))
        for (i, sc) in ScenarioID.allCases.enumerated() {
            launch.addItem(MenuClosureItem(sc.tileCaption, key: String(i + 1)) { [weak self] in self?.openTile(sc) })
        }

        let tools = submenu(L("操作", ja: "操作"))
        tools.addItem(MenuClosureItem(L("本机检查", ja: "本体を確認"), key: "r") { [weak self] in self?.refreshAll() })
        tools.addItem(MenuClosureItem(L("网络检测…", ja: "回線診断…"), key: "k") { [weak self] in self?.showNetworkCheck() })
        let aiAll = MenuClosureItem(L("预览排障文本", ja: "診断テキスト"), key: "p") { [weak self] in self?.handoffToAI(nil) }
        aiAll.keyEquivalentModifierMask = [.command, .shift]
        tools.addItem(aiAll)
        tools.addItem(MenuClosureItem(L("定位…", ja: "位置…"), key: "l") { [weak self] in self?.showLocations() })
        tools.addItem(.separator())
        let langTitle = L("界面语言 / 言語", ja: "表示言語 / 语言")
        tools.addItem(withTitle: langTitle, action: nil, keyEquivalent: "").submenu = buildLanguageMenu()

        let windows = submenu(L("窗口", ja: "ウインドウ"))
        windows.addItem(withTitle: L("最小化", ja: "しまう"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: L("关闭", ja: "閉じる"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
    }

    private func showMoreMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let reload = MenuClosureItem(checking ? L("正在体检…", ja: "診断中…") : L("重新检测", ja: "再診断"), key: "r") { [weak self] in self?.refreshAll() }
        reload.isEnabled = !checking && !busyOperation
        menu.addItem(reload)

        let langTitle = L("界面语言 / 言語", ja: "表示言語 / 语言")
        menu.addItem(withTitle: langTitle, action: nil, keyEquivalent: "").submenu = buildLanguageMenu()

        if let state, !checking {
            menu.addItem(.separator())
            menu.addItem(MenuClosureItem(L("网络检测…", ja: "回線診断…"), key: "k") { [weak self] in self?.showNetworkCheck() })
            menu.addItem(MenuClosureItem(L("模型下载与 CDN", ja: "モデル配信と CDN")) { [weak self] in self?.showAppleCDNSpeedupModal() })
            menu.addItem(MenuClosureItem(L("查看脱敏体检详情", ja: "匿名化診断レポートを表示")) { [weak self] in
                self?.showDocument(title: L("脱敏体检详情（不含坐标与 IP）", ja: "匿名化診断レポート（座標・実IPなし）"), text: state.sanitizedReport)
            })
            let proxyScopes = state.relatedProxyScenarios(for: state.pendingScenarios)
            let ruleScenarios = proxyScopes.isEmpty ? ScenarioID.allCases : proxyScopes
            let rulesSub = NSMenu(title: L("进阶：手动代理规则", ja: "上級：手動プロキシルール"))
            for client in ProxyClientKind.allCases {
                rulesSub.addItem(MenuClosureItem(client.shortName) { [weak self] in
                    let body = L("使用说明：", ja: "使い方：") + "\(client.whereToUseHint)\n\n" + ProxyRuleGenerator.generate(client: client, scenarios: ruleScenarios)
                    self?.showDocument(title: L("手动代理规则 · \(client.shortName)", ja: "手動プロキシルール · \(client.shortName)"), text: body)
                })
            }
            menu.addItem(withTitle: L("进阶：手动代理规则", ja: "上級：手動プロキシルール"), action: nil, keyEquivalent: "").submenu = rulesSub

            if !state.manualConfirmed.isEmpty {
                menu.addItem(MenuClosureItem(L("重置手动确认项", ja: "手動確認済み項目をリセット")) { [weak self] in
                    guard let self else { return }
                    self.defaults.set([String](), forKey: self.manualDoneKey)
                    self.apply(snapshot: state.snapshot, confirmed: [])
                })
            }
        }
        menu.addItem(.separator())
        menu.addItem(MenuClosureItem(L("关于与开源致谢", ja: "このアプリと謝辞")) { [weak self] in self?.showAbout() })
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
    }

    private enum CheckMode { case local, apple, appleAndChatGPT }

    func refreshAll(resume scenario: ScenarioID? = nil) {
        refreshAll(resume: scenario, mode: .local)
    }

    private func refreshAll(resume scenario: ScenarioID?, mode: CheckMode) {
        guard !checking, !busyOperation else { return }
        recheckOnReturn = nil
        refreshToken += 1
        let token = refreshToken
        dismissOverlay()
        checking = true
        batchAIButton.isEnabled = false
        batchAIButton.setVisible(false)
        networkButton.isEnabled = false
        networkButton.setLoading(true)
        localButton.isEnabled = false
        let activity = mode == .local ? L("本机检查中…", ja: "本体を確認中…") : L("联网检测中…", ja: "回線診断中…")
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

        for (index, sc) in ScenarioID.allCases.enumerated() {
            tiles[sc]?.setStatus(nextState.status(for: sc), delay: Double(index) * 0.026)
        }

        localButton.isEnabled = overlay == nil
        networkButton.setLoading(false)
        networkButton.isEnabled = overlay == nil
        networkButton.updateAppearance(title: L("网络检测", ja: "回線診断"), symbol: "network", symbolTint: .controlAccentColor)
        let badgeTint: NSColor = !snapshot.probes.wasTested ? .secondaryLabelColor
            : (snapshot.probes.pepGcc == "CN" || snapshot.probes.pepGcc == nil ? .systemOrange : .controlAccentColor)
        statusBadge.setLoading(false)
        statusBadge.update(text: nextState.compactStatusChipText, tint: badgeTint, width: 110...250)

        let hasPending = !nextState.pendingScenarios.isEmpty
        batchAIButton.isEnabled = overlay == nil && hasPending
        batchAIButton.setVisible(hasPending)
        let title = L("Mac 外区伴侣 · 纯净版", ja: "MacOverseas Clean")
        if heading.stringValue != title {
            GlassMotion.crossfade(heading)
            heading.stringValue = title
        }
    }

    // MARK: - Modal Overlay Presentation

    private func dismissOverlay() {
        guard !busyOperation else { return }
        let departing = overlay
        overlay = nil
        departing?.dismissAnimated()
        if departing != nil { surface.setDimmed(false) }
        surface.grid.setAccessibilityHidden(false)
        for tile in tiles.values { tile.isEnabled = true }
        locationButton.isEnabled = true
        localButton.isEnabled = !checking
        networkButton.isEnabled = !checking
        languageButton.isEnabled = true
        moreButton.isEnabled = true
        batchAIButton.isEnabled = !checking && state?.pendingScenarios.isEmpty == false
        window.makeFirstResponder(nil)
    }

    private func presentPopover(width: CGFloat, height: CGFloat, allowDismiss: Bool = true) -> FlippedView {
        if let previous = overlay {
            window.makeFirstResponder(nil)
            previous.dismissAnimated()
        } else {
            surface.setDimmed(true)
        }
        for tile in tiles.values { tile.isEnabled = false }
        batchAIButton.isEnabled = false
        locationButton.isEnabled = false
        localButton.isEnabled = false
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
        secondaryAction: (() -> Void)? = nil
    ) {
        let resolvedPrimaryTitle = primaryTitle ?? L("好的", ja: "OK")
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
        if let secondaryTitle, let secondaryAction {
            body.place(LaunchActionButton(secondaryTitle) { _ in secondaryAction() }, 28, buttonY, 170, 34)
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

    private func openTile(_ scenario: ScenarioID) {
        guard !checking, !busyOperation, let state else { NSSound.beep(); return }
        switch state.status(for: scenario) {
        case .checking:
            return
        case .needsNetwork:
            showNetworkCheck(resume: scenario)
        case .needsAppleIntelligence:
            showNotice(title: L("先检查 Apple 智能", ja: "Apple Intelligence の確認"),
                       details: L("ChatGPT 扩展依赖 Apple 智能。请先确认系统资格和相关设置。", ja: "ChatGPT 拡張には Apple Intelligence が必要です。利用資格と設定をご確認ください。"),
                       glyph: "apple.intelligence", primaryTitle: L("查看 Apple 智能", ja: "設定を確認"),
                       primaryAction: { [weak self] in self?.openTile(.appleIntelligence) })
        case .unknownEligibility:
            showNotice(title: L("未能读取系统资格", ja: "利用資格を取得できません"),
                       details: L("请到系统设置中确认 Apple 智能是否可用。", ja: "システム設定で Apple Intelligence の状態をご確認ください。"),
                       glyph: "questionmark.circle", primaryTitle: L("打开系统设置", ja: "システム設定を開く"),
                       primaryAction: { [weak self] in self?.openExternalURL("x-apple.systempreferences:com.apple.Siri-Settings.extension") })
        case .available:
            if scenario == .appleIntelligence && state.shouldShowAppleCDNNotice {
                let cdn = state.snapshot.probes.appleCDN
                let spd = state.snapshot.appleCDNSpeedup
                let extraNote: String
                let secondaryLabel: String
                if cdn.status.isSlowProxied {
                    extraNote = L(
                        "\n\n注意：检测到 Apple 模型 CDN 疑似误走慢速代理（\(cdn.status.shortText)），下载大模型易卡 13%（普通 Siri 仍可用）。",
                        ja: "\n\n注意：Apple モデル CDN が低速プロキシ経由（\(cdn.status.shortText)）になっているため、モデル取得が 13% で止まりやすくなっています。"
                    )
                    secondaryLabel = L("模型卡 13%？去提速", ja: "13%停止対策を見る")
                } else if spd.hostsSpeedupActive {
                    extraNote = L(
                        "\n\n提示：本机 Apple CDN 临时加速生效中（\(cdn.status.shortText)）；下载完或带出门前记得一键还原。",
                        ja: "\n\nヒント：一時 Apple CDN 高速化が有効です（\(cdn.status.shortText)）。完了後や外出前に復元してください。"
                    )
                    secondaryLabel = L("管理临时 CDN 加速", ja: "一時高速化を管理")
                } else {
                    extraNote = L(
                        "\n\n检测到系统正在后台下载 \(spd.activeUAFDownloadCount) 项 Apple 智能模型（CDN：\(cdn.status.shortText)）。",
                        ja: "\n\nバックグラウンドで \(spd.activeUAFDownloadCount) 件の Apple Intelligence モデルを取得中です（CDN：\(cdn.status.shortText)）。"
                    )
                    secondaryLabel = L("查看模型下载加速", ja: "CDN 高速化を見る")
                }
                showNotice(
                    title: L("\(scenario.tileCaption) · 检查通过", ja: "\(scenario.tileCaption) · 確認済み"),
                    details: state.availableNote(for: scenario) + extraNote,
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    secondaryTitle: secondaryLabel,
                    secondaryAction: { [weak self] in self?.showAppleCDNSpeedupModal() }
                )
                return
            }
            showNotice(
                title: L("\(scenario.tileCaption) · 检查通过", ja: "\(scenario.tileCaption) · 確認済み"),
                details: state.availableNote(for: scenario),
                glyph: "checkmark.circle.fill",
                tint: .systemGreen,
                secondaryTitle: L("预览排障文本", ja: "診断テキスト"),
                secondaryAction: { [weak self] in self?.copyTroubleshootingFallback(for: scenario) }
            )
        case .unsupported:
            showNotice(
                title: L("\(scenario.tileCaption) · 暂不支持", ja: "\(scenario.tileCaption) · 非対応"),
                details: state.unsupportedReason(for: scenario),
                glyph: "desktopcomputer",
                tint: .secondaryLabelColor
            )
        case .recovery:
            showRecoveryCard(state.snapshot)
        case .remaining, .confirm:
            let todo = state.remainingSteps(for: scenario)
            guard let first = todo.first else { return }
            let action = state.nextAction(for: first)
            let done = state.completedCount(for: scenario)
            let total = state.totalSteps(for: scenario)
            let progressText = done > 0
                ? L("（已完成 \(done)/\(total) 步）", ja: "（\(done)/\(total) 完了）")
                : L("（共 \(total) 步）", ja: "（全 \(total) ステップ）")

            let showCDNFooter = (scenario == .appleIntelligence && state.shouldShowAppleCDNNotice)
            let body = presentPopover(width: 468, height: showCDNFooter ? 264 : 228)
            body.place(NSImageView(image: scenario.launchIcon), 18, 16, 54, 54).imageScaling = .scaleProportionallyUpOrDown
            body.addText(L("\(scenario.tileCaption) · 差 \(todo.count) 步", ja: "\(scenario.tileCaption) · 残り \(todo.count) 件"), 82, 16, 336, 24, size: 17, weight: .semibold, alignment: .left)
            body.addText(action.summary + " " + progressText, 82, 42, 364, 48, size: 12.5, secondary: true, alignment: .left)

            let aiTile = makeChoiceTile(L("预览排障文本", ja: "診断テキスト"), symbol: "doc.text", primary: false) { [weak self] _ in
                self?.handoffToAI(scenario)
            }
            let ownLabel = first.isManualCheckable ? L("确认设置", ja: "設定を確認") : L("开始设置", ja: "設定を始める")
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
                    footerLabel = L("模型 CDN 误走慢速代理（易卡 13%）· 点此提速", ja: "モデル CDN が低速プロキシ経由（13%停止注意）· 高速化を見る")
                    footerTint = .systemOrange
                } else if spd.hostsSpeedupActive {
                    footerLabel = L("Apple CDN 临时加速生效中 · 点此查看或还原", ja: "Apple CDN 一時高速化が有効 · 管理・復元を開く")
                    footerTint = .systemBlue
                } else {
                    footerLabel = L("检测到正在下载 \(spd.activeUAFDownloadCount) 项模型 · 查看 CDN 加速", ja: "\(spd.activeUAFDownloadCount) 件のモデルを取得中 · CDN 高速化を見る")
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
        case .remaining, .confirm: break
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
        body.addText(L("\(scenario.tileCaption) · 第 \(step.number)/\(total) 步", ja: "\(scenario.tileCaption) · ステップ \(step.number)/\(total)"), 38, 18, 358, 26, size: 17, weight: .semibold)
        let subHint = done > 0
            ? L("已完成 \(done) 步已自动跳过", ja: "完了済み \(done) ステップは自動スキップ")
            : L("全程无需跳转外部项目", ja: "外部ツール不要でアプリ内完結")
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
                step.isManualCheckable ? L("我已确认完成", ja: "完了を確認しました") : L("我改好了，重新检测", ja: "設定完了・再診断"),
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
                    LaunchActionButton(L("预览代理配置建议", ja: "プロキシ設定のヒント"), symbol: "sparkles") { [weak self] _ in
                        self?.handoffProxyToAI(for: scenario)
                    },
                    26, 212, 188, 32
                )
                body.place(
                    LaunchActionButton(L("刷新 PCC 服务", ja: "PCC サービスを更新"), symbol: "network") { [weak self] _ in
                        self?.refreshPCCDaemons()
                    },
                    220, 212, 188, 32
                )
            } else if action.canCopyProxyAI {
                body.place(
                    LaunchActionButton(L("预览代理配置建议", ja: "プロキシ設定のヒント"), symbol: "sparkles") { [weak self] _ in
                        self?.handoffProxyToAI(for: scenario)
                    },
                    79, 212, 276, 32
                )
            } else if action.canRefreshPCC {
                body.place(
                    LaunchActionButton(L("刷新 Siri / PCC 服务", ja: "Siri / PCC サービスを更新"), symbol: "network") { [weak self] _ in
                        self?.refreshPCCDaemons()
                    },
                    79, 212, 276, 32
                )
            }
        }
    }

    // MARK: - Built-In CH/A Recovery Guide & One-Click RegionSpoof Flow

    private func showRecoveryModeGuideModal(for scenario: ScenarioID) {
        let body = presentPopover(width: 486, height: 304)
        body.addText(L("国行解锁前 · 恢复模式 3 步（仅需做 1 次）", ja: "中国本土版解除前 · リカバリモード 3 ステップ（初回のみ）"), 34, 16, 418, 24, size: 15.5, weight: .semibold)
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
            """
        )
        body.addText(steps, 22, 46, 442, 142, size: 12, alignment: .left)
        body.addText(
            L(
                "提示：放行第三方扩展后本机将无法运行 iPhone/iPad 版 App，随时可在「安全回退」一键卸载还原。",
                ja: "注意：カーネル拡張を許可すると Mac 上で iPhone/iPad アプリは起動できなくなります。「安全な復元」からいつでもアンインストール可能です。"
            ),
            22, 190, 442, 32, size: 11.5, secondary: true, alignment: .left
        )

        body.place(
            LaunchActionButton(L("复制恢复模式命令", ja: "リカバリ用コマンドをコピー"), symbol: "doc.on.doc", primary: true) { [weak self] sender in
                if self?.copyToPasteboard("csrutil enable --without kext") == true {
                    sender.title = L("已复制命令", ja: "コピー済み")
                }
            },
            24, 232, 212, 34
        )
        body.place(
            LaunchActionButton(L("我已重启，重新检测", ja: "再起動済み・再診断"), symbol: "arrow.clockwise") { [weak self] _ in
                self?.refreshAll(resume: scenario)
            },
            250, 232, 212, 34
        )
        body.place(
            LaunchActionButton(L("已放行 SIP？直接尝试一键安装", ja: "SIP 許可済み？そのまま導入を試す"), symbol: "bolt.shield") { [weak self] _ in
                self?.confirmAndRunRegionSpoof(.install, for: scenario)
            },
            108, 270, 270, 24
        )
    }

    private func confirmAndRunRegionSpoof(_ command: RegionSpoofCommand, for scenario: ScenarioID?) {
        let title: String
        let desc: String
        let btnTitle: String
        switch command {
        case .install:
            title = L("一键安装国行区码解锁", ja: "地域コード解除をワンクリック導入")
            desc = L(
                "RegionSpoof.kext 将以内核权限运行，把设备区码改为 LL/A，并配置开机加载。降低启动安全性后，部分 iOS App 可能无法运行。\n\n卸载后仍需在恢复模式手动还原安全设置。",
                ja: "RegionSpoof.kext は起動時にカーネル権限で動作し、地域を LL/A に変更します。セキュリティを下げると一部の iOS アプリが動作しない場合があります。\n\n削除後も復旧環境でのセキュリティ設定の復元が必要です。"
            )
            btnTitle = L("确认并输入密码安装", ja: "管理者承認して導入")
        case .refresh:
            title = L("一键刷新 Apple 智能资格", ja: "Apple Intelligence 資格を更新")
            desc = L(
                "将在不改动 SIP 的前提下，重新计算本机 Apple 智能资格缓存。",
                ja: "SIP を変更せず、この Mac の Apple Intelligence 資格キャッシュを再計算します。"
            )
            btnTitle = L("确认刷新", ja: "更新を実行")
        case .unlockAndRefresh:
            title = L("一键解锁旧锁并刷新资格", ja: "ロック解除して資格を更新")
            let locked = state?.snapshot.eligibilityLockedFiles.map(\.shortDisplay).joined(separator: "\n") ?? "/private/var/db/eligibilityd/eligibility.plist (uchg)"
            desc = L(
                "将仅对下列旧方案遗留锁定的官方 eligibility 资格文件执行 chflags nouchg 解锁，然后重新刷新 Apple 智能资格缓存：\n\n\(locked)",
                ja: "旧方式でロックされた以下の公式 eligibility ファイルのみ chflags nouchg で解除し、Apple Intelligence 資格キャッシュを再計算します：\n\n\(locked)"
            )
            btnTitle = L("确认解锁并刷新", ja: "解除して更新")
        case .uninstall:
            title = L("一键卸载国行区码解锁", ja: "地域コード解除をアンインストール")
            desc = L(
                "将移除 RegionSpoof.kext 与开机自启守护进程；重启 Mac 后恢复原厂状态（如需重开完整 SIP 可在恢复模式执行 csrutil enable）。",
                ja: "RegionSpoof.kext と起動デーモンを削除します。Mac を再起動すると元の状態に戻ります（完全な SIP へ戻す場合はリカバリモードで csrutil enable）。"
            )
            btnTitle = L("确认卸载", ja: "アンインストール")
        default:
            title = L("执行操作", ja: "操作を実行")
            desc = L("需要管理员授权执行。", ja: "管理者権限の承認が必要です。")
            btnTitle = L("继续", ja: "続ける")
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
            secondaryTitle: L("取消", ja: "キャンセル"),
            secondaryAction: { [weak self] in
                self?.dismissOverlay()
            }
        )
    }

    private func executeRegionSpoof(_ command: RegionSpoofCommand, for scenario: ScenarioID?) {
        busyOperation = true
        showBusyModal(
            title: command == .uninstall ? L("正在卸载区码解锁…", ja: "地域コード解除を削除中…") : L("正在运行内置解锁组件…", ja: "内蔵コンポーネントを実行中…"),
            detail: L("请在弹出的系统密码窗口完成授权，完成后自动显示结果。", ja: "システムのパスワードダイアログで承認してください。完了後に結果を表示します。")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = BuiltInRegionSpoofRunner.run(command)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                switch outcome {
                case .cancelled:
                    self.dismissOverlay()
                case .succeeded(let summary, let log):
                    self.showNotice(
                        title: L("已完成！", ja: "完了しました！"),
                        details: summary,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新启动台", ja: "ホームを再診断"),
                        primaryAction: { [weak self] in self?.refreshAll() },
                        secondaryTitle: L("查看日志", ja: "ログを表示"),
                        secondaryAction: { [weak self] in self?.showDocument(title: L("执行日志", ja: "実行ログ"), text: log) }
                    )
                case .needsPrivacyApproval(let summary, let log):
                    self.showNotice(
                        title: L("请去系统设置点一次「允许」", ja: "システム設定で「許可」をクリック"),
                        details: summary,
                        glyph: "hand.raised.fill",
                        tint: .systemOrange,
                        primaryTitle: L("打开隐私与安全性", ja: "プライバシー設定を開く"),
                        primaryAction: { [weak self] in
                            self?.recheckOnReturn = scenario
                            self?.openExternalURL("x-apple.systempreferences:com.apple.preference.security?General")
                        },
                        secondaryTitle: L("查看日志", ja: "ログを表示"),
                        secondaryAction: { [weak self] in self?.showDocument(title: L("执行日志", ja: "実行ログ"), text: log) }
                    )
                case .needsRecoveryMode(_, _):
                    self.showRecoveryModeGuideModal(for: scenario ?? .appleIntelligence)
                case .needsReboot(let summary, let log):
                    self.showNotice(
                        title: L("已就绪，请重启 Mac", ja: "準備完了・Mac を再起動"),
                        details: summary,
                        glyph: "restart.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("知道了", ja: "了解"),
                        primaryAction: { [weak self] in self?.refreshAll() },
                        secondaryTitle: L("查看日志", ja: "ログを表示"),
                        secondaryAction: { [weak self] in self?.showDocument(title: L("执行日志", ja: "実行ログ"), text: log) }
                    )
                case .needsEligibilityUnlock(let summary, let lockedFiles, let hasSystemImmutable, let log):
                    let unlockCmd = EligibilityUnlockCommandBuilder.shellCommand(
                        for: lockedFiles,
                        includeSystemFlag: hasSystemImmutable
                    )
                    if !hasSystemImmutable && command != .unlockAndRefresh {
                        self.showNotice(
                            title: L("检测到旧方案资格文件锁（uchg）", ja: "旧方式の資格ファイルロック（uchg）を検出"),
                            details: summary,
                            glyph: "lock.open.fill",
                            tint: .systemOrange,
                            primaryTitle: L("一键解锁并刷新资格", ja: "ロック解除して更新"),
                            primaryAction: { [weak self] in
                                self?.executeRegionSpoof(.unlockAndRefresh, for: scenario)
                            },
                            secondaryTitle: L("复制解锁命令", ja: "解除コマンドをコピー"),
                            secondaryAction: { [weak self] in
                                _ = self?.copyToPasteboard(unlockCmd)
                                self?.showNotice(
                                    title: L("已复制解锁命令", ja: "解除コマンドをコピーしました"),
                                    details: L(
                                        "已在剪贴板放入：\n\(unlockCmd)\n\n可在终端执行后回到软件再点刷新。",
                                        ja: "クリップボードにコピーしました：\n\(unlockCmd)\n\nターミナルで実行してから再診断してください。"
                                    ),
                                    glyph: "terminal.fill",
                                    tint: .controlAccentColor,
                                    primaryTitle: L("知道了", ja: "了解"),
                                    secondaryTitle: L("查看日志", ja: "ログを表示"),
                                    secondaryAction: { [weak self] in self?.showDocument(title: L("错误日志", ja: "エラーログ"), text: log) }
                                )
                            }
                        )
                    } else {
                        self.showNotice(
                            title: hasSystemImmutable
                                ? L("资格文件带有系统锁（schg）", ja: "資格ファイルにシステムロック（schg）あり")
                                : L("资格文件仍处于锁定状态", ja: "資格ファイルがロックされたままです"),
                            details: summary,
                            glyph: "lock.shield.fill",
                            tint: .systemRed,
                            primaryTitle: L("复制解锁命令", ja: "解除コマンドをコピー"),
                            primaryAction: { [weak self] in
                                _ = self?.copyToPasteboard(unlockCmd)
                                self?.showNotice(
                                    title: L("已复制解锁命令", ja: "解除コマンドをコピーしました"),
                                    details: L(
                                        "已在剪贴板放入：\n\(unlockCmd)\n\n解除锁定后回到软件重新检测即可。",
                                        ja: "クリップボードにコピーしました：\n\(unlockCmd)\n\nロック解除後にアプリで再診断してください。"
                                    ),
                                    glyph: "terminal.fill",
                                    tint: .controlAccentColor,
                                    primaryTitle: L("知道了", ja: "了解")
                                )
                            },
                            secondaryTitle: L("查看日志", ja: "ログを表示"),
                            secondaryAction: { [weak self] in self?.showDocument(title: L("错误日志", ja: "エラーログ"), text: log) }
                        )
                    }
                case .failed(let message, let log):
                    self.showNotice(
                        title: L("未能完成", ja: "完了できませんでした"),
                        details: message,
                        glyph: "exclamationmark.triangle.fill",
                        tint: .systemRed,
                        primaryTitle: L("查看完整日志", ja: "詳細ログを表示"),
                        primaryAction: { [weak self] in self?.showDocument(title: L("错误日志", ja: "エラーログ"), text: log) },
                        secondaryTitle: L("关闭", ja: "閉じる"),
                        secondaryAction: { [weak self] in self?.dismissOverlay() }
                    )
                }
            }
        }
    }

    // MARK: - Built-In One-Click Location & Recovery Flows

    private func confirmAndApplyBuiltInLocation(preset: BuiltInLocationPreset, switchRegionToUS: Bool) {
        let extra = switchRegionToUS ? L("，并将系统地区切为 US（保留中文界面）", ja: "・システム地域を US へ切替（表示言語は維持）") : ""
        showNotice(
            title: L("软件内一键切海外定位", ja: "海外ロケーションをワンクリック適用"),
            details: L(
                "将直接应用「\(preset.displayName)」定位、锁定国家码 \(preset.countryCode)\(extra) 并清理地图缓存（自动备份原配置，与 MacGPS 备份互通，随时可一键还原）。",
                ja: "「\(preset.displayName)」を適用して国コード \(preset.countryCode) をロックし\(extra)、マップキャッシュを削除します（元の設定は自動バックアップされ、MacGPS と共通でいつでも復元可能です）。"
            ),
            glyph: "location.fill",
            tint: .controlAccentColor,
            primaryTitle: L("确认并输入密码", ja: "管理者承認して適用"),
            primaryAction: { [weak self] in
                self?.executeBuiltInLocationApply(preset: preset, switchRegionToUS: switchRegionToUS)
            },
            secondaryTitle: L("取消", ja: "キャンセル"),
            secondaryAction: { [weak self] in self?.dismissOverlay() }
        )
    }

    private func executeBuiltInLocationApply(preset: BuiltInLocationPreset, switchRegionToUS: Bool) {
        busyOperation = true
        showBusyModal(
            title: L("正在应用海外定位…", ja: "海外位置情報を適用中…"),
            detail: L("请在系统密码窗口授权，完成后会自动清理地图缓存。", ja: "システムパスワードで承認してください。完了後にマップキャッシュを自動削除します。")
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
                        title: L("定位已应用 · 请重启 Mac", ja: "適用完了・Mac を再起動"),
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新检测", ja: "再診断"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .restored(let detail):
                    self.showNotice(title: L("已恢复", ja: "復元完了"), details: detail, glyph: "checkmark.circle.fill", tint: .systemGreen)
                case .partialWarning(let title, let detail):
                    self.showNotice(
                        title: title,
                        details: detail,
                        glyph: "exclamationmark.triangle.fill",
                        tint: .systemOrange,
                        primaryTitle: L("刷新检测", ja: "再診断"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .failed(let err):
                    self.showNotice(title: L("定位操作失败", ja: "位置設定に失敗しました"), details: err, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    private func executeBuiltInLocationRestore() {
        busyOperation = true
        showBusyModal(
            title: L("正在恢复原始定位与国家码…", ja: "元の位置情報と国コードを復元中…"),
            detail: L("请在系统密码窗口授权，将自动还原原始备份。", ja: "システムパスワードで承認してください。オリジナルバックアップから復元します。")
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
                        title: L("已一键恢复 · 建议重启 Mac", ja: "復元完了・再起動を推奨"),
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新状态", ja: "状態を再確認"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .partialWarning(let title, let detail):
                    self.showNotice(
                        title: title,
                        details: detail,
                        glyph: "exclamationmark.triangle.fill",
                        tint: .systemOrange,
                        primaryTitle: L("刷新状态", ja: "状態を再確認"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .failed(let err):
                    self.showNotice(title: L("恢复失败", ja: "復元に失敗しました"), details: err, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    private func showRecoveryCard(_ snap: SystemEnvironmentSnapshot) {
        let hasKext = snap.hasRegionSpoofKext
        let hasCDNSpeedup = snap.appleCDNSpeedup.hostsSpeedupActive
        let extraCount = (hasKext ? 1 : 0) + (hasCDNSpeedup ? 1 : 0)
        var notes: [String] = []
        if snap.countrydLocked {
            notes.append(L("国家码已锁定（升级 macOS 前建议先一键恢复）", ja: "国コードがロック中です（macOS 更新前に復元をおすすめします）"))
        }
        if hasKext {
            notes.append(L("已安装国行区码扩展（每次系统大版本/Beta 升级后可能需重刷资格；完全还原请先卸载并在恢复模式切回完整安全性）", ja: "地域コード拡張が導入済みです（大型 OS／Beta 更新後に資格再更新が必要な場合があります。完全復元はアンインストール後にリカバリで完全セキュリティへ戻してください）"))
        }
        if hasCDNSpeedup {
            notes.append(L("检测到 /etc/hosts 存在旧版 Apple CDN 临时加速（升级系统或带出门前务必先一键还原）", ja: "/etc/hosts に旧 Apple CDN 一時高速化が残っています（OS 更新や外出前に復元してください）"))
        }
        if snap.isBetaOS {
            notes.append(L("当前为测试版系统（Beta 更新频繁，升级前建议先一键恢复定位）", ja: "Beta 版 macOS です（更新前に位置を復元することをおすすめします）"))
        }
        if notes.isEmpty {
            notes.append(L("当前未检测到国家码锁定、区码扩展或 hosts 临时加速，可安心升级 macOS", ja: "国コードロック・地域コード拡張・hosts 一時設定は検出されませんでした。安心して macOS を更新できます"))
        }
        let noteText = notes.joined(separator: L("；", ja: "。")) + "。"
        let noteH: CGFloat = noteText.count > 68 ? 64 : 46
        let modalH: CGFloat = 182 + noteH + CGFloat(extraCount) * 42
        let body = presentPopover(width: 432, height: modalH)
        body.addText(L("安全回退与系统升级准备", ja: "安全な復元・macOS 更新準備"), 34, 18, 364, 26, size: 17, weight: .semibold)
        body.addText(noteText, 22, 50, 388, noteH, size: 12, secondary: true)

        var y: CGFloat = 58 + noteH
        body.place(
            LaunchActionButton(L("一键恢复定位与国家码", ja: "位置・国コードをワンクリック復元"), symbol: "arrow.counterclockwise", primary: true) { [weak self] _ in
                self?.executeBuiltInLocationRestore()
            },
            81, y, 270, 36
        )
        y += 44
        body.place(
            LaunchActionButton(L("仅重置地图缓存（会重启地图）", ja: "マップキャッシュのみリセット"), symbol: "trash") { [weak self] _ in
                self?.runMapsCacheResetAsync()
            },
            81, y, 270, 34
        )
        if hasCDNSpeedup {
            y += 42
            body.place(
                LaunchActionButton(L("一键还原 Apple CDN 临时加速", ja: "Apple CDN 一時高速化を復元"), symbol: "bolt.horizontal.circle") { [weak self] _ in
                    self?.executeAppleCDNSpeedupRestore()
                },
                81, y, 270, 34
            )
        }
        if hasKext {
            y += 42
            body.place(
                LaunchActionButton(L("一键卸载国行区码解锁（RegionSpoof）", ja: "RegionSpoof をアンインストール"), symbol: "bolt.slash") { [weak self] _ in
                    self?.confirmAndRunRegionSpoof(.uninstall, for: nil)
                },
                81, y, 270, 34
            )
        }
    }

    private func runMapsCacheResetAsync() {
        busyOperation = true
        showBusyModal(
            title: L("正在重置地图缓存…", ja: "マップキャッシュをリセット中…"),
            detail: L("将关闭苹果「地图」并清理 GeoServices 缓存，无需管理员密码。", ja: "Apple「マップ」を終了して GeoServices キャッシュを削除します（パスワード不要）。")
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            BuiltInLocaleHelper.resetGeoServicesCaches()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyOperation = false
                self.showNotice(
                    title: L("地图缓存已清理", ja: "マップキャッシュを削除しました"),
                    details: L("已重启地图后台并清理 GeoServices 缓存，重新打开苹果「地图」即可生效。", ja: "マップのバックグラウンドと GeoServices キャッシュをリセットしました。Apple「マップ」を開き直してください。"),
                    glyph: "checkmark.circle.fill",
                    tint: .systemGreen,
                    primaryTitle: L("刷新状态", ja: "状態を再確認"),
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
            ? L("Apple 模型下载加速（检测到旧版临时 hosts）", ja: "Apple モデル CDN 高速化（旧一時 hosts 検出）")
            : (cdn.status.isSlowProxied
                ? L("Apple 模型下载卡 13%？配置直连提速", ja: "モデル取得が 13% で停止？直結ルールで高速化")
                : L("Apple 模型下载 CDN 状态", ja: "Apple モデル配信 CDN 状態"))
        body.addText(title, 34, 16, modalW - 68, 24, size: 15.5, weight: .semibold)

        let dlNote = spd.activeUAFDownloadCount > 0 ? L(" · 正在下载 \(spd.activeUAFDownloadCount) 项模型", ja: " · \(spd.activeUAFDownloadCount) 件のモデル取得中") : ""
        let statusText = "updates.cdn-apple.com：\(cdn.status.shortText)\(dlNote)"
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
            """
        )
        body.addText(explain, 22, 80, modalW - 44, 114, size: 11.5, secondary: true, alignment: .left)

        let btnW: CGFloat = 206
        if spd.hostsSpeedupActive {
            body.place(
                LaunchActionButton(L("一键还原临时 CDN 加速", ja: "一時 CDN 高速化を復元"), symbol: "arrow.uturn.backward.circle", primary: true) { [weak self] _ in
                    self?.executeAppleCDNSpeedupRestore()
                },
                22, 204, btnW, 34
            )
            body.place(
                LaunchActionButton(L("复制直连规则（长期治本）", ja: "直結ルールをコピー（推奨）"), symbol: "doc.on.doc") { [weak self] sender in
                    guard let self else { return }
                    if self.copyToPasteboard(state.appleCDNDirectRuleSnippet) {
                        sender.title = L("已复制直连规则", ja: "ルールをコピー済み")
                    }
                },
                240, 204, btnW, 34
            )
        } else {
            body.place(
                LaunchActionButton(L("复制直连规则（长期治本）", ja: "直結ルールをコピー（推奨）"), symbol: "doc.on.doc", primary: true) { [weak self] sender in
                    guard let self else { return }
                    if self.copyToPasteboard(state.appleCDNDirectRuleSnippet) {
                        sender.title = L("已复制直连规则", ja: "ルールをコピー済み")
                    }
                },
                22, 204, btnW, 34
            )
            body.place(
                LaunchActionButton(L("预览代理配置建议", ja: "プロキシ設定のヒント"), symbol: "sparkles") { [weak self] _ in
                    self?.handoffProxyToAI(for: .appleIntelligence)
                },
                240, 204, btnW, 34
            )
        }
        body.place(
            LaunchActionButton(L("改完规则后，重新测速检测", ja: "ルール変更後に再計測する"), symbol: "arrow.clockwise") { [weak self] _ in
                self?.showNetworkCheck()
            },
            22, 246, modalW - 44, 32
        )
    }

    private func executeAppleCDNSpeedupRestore() {
        busyOperation = true
        showBusyModal(
            title: L("正在还原 Apple CDN 临时加速…", ja: "Apple CDN 一時高速化を復元中…"),
            detail: L("请授权管理员密码，将清理 /etc/hosts 标记与临时路由。", ja: "管理者パスワードで承認してください。/etc/hosts の一時エントリとルートを削除します。")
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
                        title: L("已还原 Apple CDN 设置", ja: "Apple CDN 設定を復元しました"),
                        details: detail,
                        glyph: "checkmark.circle.fill",
                        tint: .systemGreen,
                        primaryTitle: L("刷新状态", ja: "状態を再確認"),
                        primaryAction: { [weak self] in self?.refreshAll() }
                    )
                case .failed(let err):
                    self.showNotice(title: L("还原失败", ja: "復元に失敗しました"), details: err, glyph: "exclamationmark.triangle.fill", tint: .systemRed)
                }
            }
        }
    }

    // Preview locally. Only the copy button interacts with the pasteboard.
    private func handoffToAI(_ scenario: ScenarioID?) {
        guard !busyOperation, !checking, let state else { return }
        let text = state.buildAIHandoff(for: scenario) ?? state.sanitizedReport
        showDocument(title: L("排障文本预览", ja: "診断テキストのプレビュー"), text: text)
    }

    private func handoffProxyToAI(for scenario: ScenarioID) {
        guard let state else { return }
        let text = CompanionPromptGenerator.aiProxyAutoConfigPrompt(
            snapshot: state.snapshot, focusScenario: scenario, appVersion: appVersionString)
        showDocument(title: L("代理配置建议", ja: "プロキシ設定のヒント"), text: text)
    }

    private func copyTroubleshootingFallback(for scenario: ScenarioID) {
        guard let state else { return }
        let text = CompanionPromptGenerator.aiTroubleshootingPrompt(
            snapshot: state.snapshot, focusScenario: scenario, appVersion: appVersionString)
        showDocument(title: L("排障文本预览", ja: "診断テキストのプレビュー"), text: text)
    }
    // MARK: - Actions & Utilities

    @discardableResult
    private func copyToPasteboard(_ text: String) -> Bool {
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            showDocument(title: L("未能自动复制，请手动全选复制", ja: "自動コピーに失敗しました（手動コピーしてください）"), text: text)
            return false
        }
        return true
    }

    private func showDocument(title: String, text: String) {
        let body = presentPopover(width: 520, height: 306)
        body.addText(title, 48, 14, 424, 24, size: 15.5, weight: .semibold)
        let scroll = body.place(NSScrollView(), 16, 48, 488, 198)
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
        tv.string = text
        scroll.documentView = tv
        body.place(LaunchActionButton(L("一键复制", ja: "コピー"), symbol: "doc.on.doc", primary: true) { [weak self] sender in
            if self?.copyToPasteboard(text) == true { sender.title = L("已复制", ja: "コピー済み") }
        }, 197, 258, 126, 34)
    }

    private func showNetworkCheck(resume scenario: ScenarioID? = nil) {
        guard !checking, !busyOperation, let state else { return }
        let probes = state.snapshot.probes
        let includeChatGPT = scenario == .chatgptExtension
        let body = presentPopover(width: 504, height: 308)
        body.addText(L("网络检测", ja: "回線診断"), 48, 16, 408, 26, size: 17, weight: .semibold)
        body.addText(L("仅本次连接 Apple 服务及其 Cloudflare、Fastly 中继。服务端可见出口 IP。沿用系统代理设置，不上传体检报告。",
                       ja: "今回のみ Apple と中継先の Cloudflare、Fastly に接続します。接続先に出口 IP が伝わります。システムのプロキシ設定を使用し、診断レポートは送信しません。"),
                     24, 49, 456, 48, size: 12, secondary: true)
        let unknown = L("未检测", ja: "未診断")
        let region = probes.pepGcc ?? (probes.wasTested ? L("未知", ja: "不明") : unknown)
        let items = [
            (L("Apple 出口", ja: "Apple 出口"), region),
            (L("地图", ja: "マップ"), probes.mapsTile.shortText),
            ("Siri", probes.siri.shortText), ("PCC", probes.pccRelay.shortText),
            (L("私密代理", ja: "リレー"), probes.privateRelay.shortText),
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
        let option = NSButton(checkboxWithTitle: L("同时检测 ChatGPT（连接 chatgpt.com）", ja: "ChatGPT も診断する（chatgpt.com に接続）"), target: nil, action: nil)
        option.state = includeChatGPT ? .on : .off
        option.isEnabled = !includeChatGPT
        body.place(option, 24, 195, 456, 26)
        body.place(LaunchActionButton(L("查看详情", ja: "詳細を見る"), symbol: "doc.text") { [weak self] _ in
            self?.showDocument(title: L("体检详情", ja: "診断の詳細"), text: state.sanitizedReport)
        }, 24, 246, 144, 36)
        body.place(LaunchActionButton(L("模型下载", ja: "モデル配信"), symbol: "arrow.down.circle") { [weak self] _ in
            self?.showAppleCDNSpeedupModal()
        }, 180, 246, 144, 36)
        body.place(LaunchActionButton(L("开始检测", ja: "診断を開始"), symbol: "network", primary: true) { [weak self] _ in
            self?.refreshAll(resume: scenario, mode: option.state == .on ? .appleAndChatGPT : .apple)
        }, 336, 246, 144, 36)
    }

    private func showLocations() {
        guard !checking, !busyOperation, let state else { return }
        let body = presentPopover(width: 464, height: state.snapshot.macGPS == nil ? 226 : 278)
        body.addText(L("选择定位", ja: "位置を選択"), 48, 18, 368, 25, size: 17, weight: .semibold)
        body.addText(L("同步修改定位和国家码，保留系统语言和地区格式。", ja: "位置と国コードを変更します。言語と地域の書式はそのままです。"),
                     20, 52, 424, 36, size: 12, secondary: true)
        let choices: [BuiltInLocationPreset] = [.applePark, .sanFrancisco, .tokyo, .london]
        for (index, preset) in choices.enumerated() {
            body.place(LaunchActionButton(preset.displayName, symbol: "mappin") { [weak self] _ in
                self?.confirmAndApplyBuiltInLocation(preset: preset, switchRegionToUS: false)
            }, CGFloat(22 + 216 * (index % 2)), CGFloat(96 + 54 * (index / 2)), 204, 42)
        }
        if let gps = state.snapshot.macGPS {
            body.place(LaunchActionButton(L("在 MacGPS 中选点", ja: "MacGPS で選択"), symbol: "map") { [weak self] _ in
                self?.dismissOverlay()
                self?.openApplication(URL(fileURLWithPath: gps.path))
            }, 22, 206, 420, 36)
        }
    }
    private func showAbout() {
        showNotice(
            title: L("Mac外区伴侣 纯净版 v\(appVersionString)", ja: "MacOverseas Clean v\(appVersionString)"),
            details: L(
                "原生 macOS 跨区 Apple 生态体检与解锁启动台。内置跨区定位/国家码引擎（与 MacGPS 互通）及开源区码解锁组件 enableMacosAI（Author: SkyBlue997, Apache-2.0）。",
                ja: "Mac 向けのネイティブ Apple クロスリージョン診断＆海外機能アンロックランチャー。内蔵ロケーション／国コード制御エンジン（MacGPS 互換）および OSS の enableMacosAI（Author: SkyBlue997, Apache-2.0）を搭載。"
            ),
            glyph: "globe.asia.australia.fill",
            tint: .controlAccentColor,
            primaryTitle: L("关闭", ja: "閉じる")
        )
    }

    private func performDestination(_ dest: LaunchNextAction.Destination, for scenario: ScenarioID) {
        switch dest {
        case .builtInLocation(let preset, let sw):
            confirmAndApplyBuiltInLocation(preset: preset, switchRegionToUS: sw)
        case .builtInSwitchRegionToUS:
            let res = BuiltInLocaleHelper.switchRegion(to: "US", defaults: defaults)
            showNotice(
                title: L("系统地区已切为美国（保留中文）", ja: "システム地域を US へ切替済み"),
                details: L(
                    "已免密码将 AppleLocale 从 \(res.previous) 切换为 \(res.updated)（已自动备份，可在「安全回退」随时还原）。",
                    ja: "パスワード不要で AppleLocale を \(res.previous) から \(res.updated) へ変更しました（自動バックアップ済み・「安全な復元」からいつでも復元可）。"
                ),
                glyph: "checkmark.circle.fill",
                tint: .systemGreen,
                primaryTitle: L("刷新检测", ja: "再診断"),
                primaryAction: { [weak self] in self?.refreshAll() }
            )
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
                title: L("已复制精准清理命令", ja: "クリーンアップコマンドをコピー済み"),
                details: L(
                    "已复制仅移除 AMFI 绕过参数（自动保留其他 boot-args）的终端命令。在终端粘贴执行并重启 Mac 后点刷新即可。",
                    ja: "他の boot-args を保持したまま AMFI 回避引数のみを削除するコマンドをコピーしました。ターミナルで実行し、Mac を再起動してから再診断してください。"
                ),
                glyph: "terminal.fill",
                tint: .controlAccentColor,
                primaryTitle: L("知道了", ja: "了解")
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

    private func openApplication(_ url: URL) {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, err in
            if err != nil {
                DispatchQueue.main.async {
                    self?.recheckOnReturn = nil
                    self?.showNotice(
                        title: L("未能打开应用", ja: "アプリを開けませんでした"),
                        details: L("请确认应用已安装后重试。", ja: "アプリがインストールされているか確認して再試行してください。"),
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
                title: L("未能打开链接", ja: "リンクを開けませんでした"),
                details: L("请稍后重试。", ja: "しばらくしてから再試行してください。"),
                glyph: "exclamationmark.circle",
                tint: .systemOrange
            )
            return
        }
    }

    private func refreshPCCDaemons() {
        let cooldown: TimeInterval = 300
        let lastTS = defaults.double(forKey: lastPCCRefreshKey)
        let elapsed = Date().timeIntervalSince1970 - lastTS
        if lastTS > 0 && elapsed >= 0 && elapsed < cooldown {
            let remain = Int(ceil(cooldown - elapsed))
            showNotice(
                title: L("请稍等冷却", ja: "クールダウン中です"),
                details: L(
                    "为防止触发 Apple 32001 限流，请在 \(remain / 60) 分 \(remain % 60) 秒后再刷新 PCC 服务。",
                    ja: "Apple の 32001 レート制限を防ぐため、あと \(remain / 60) 分 \(remain % 60) 秒待ってから PCC を更新してください。"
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
            ]
            var count = 0
            for svc in svcs {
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
            DispatchQueue.main.async {
                guard let self else { return }
                let msg = count > 0
                    ? L("已刷新 \(count) 项 Siri / PCC 服务（5 分钟内请勿重复点击）。", ja: "\(count) 件の Siri / PCC サービスを再起動しました（5 分以内の連続実行はお控えください）。")
                    : L("本机暂未找到可刷新的 PCC 服务。", ja: "再起動可能な PCC サービスが見つかりませんでした。")
                self.showNotice(title: L("PCC 服务刷新完成", ja: "PCC サービス更新完了"), details: msg, glyph: "checkmark.circle.fill", tint: .systemGreen)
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
