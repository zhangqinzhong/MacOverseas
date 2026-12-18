#if LAUNCHPAD_TEST
import AppKit
import QuartzCore

// Intercept every URLSession probe in test builds. Never hit external services.
final class OfflineProbeProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var records: [String] = []
    static func take() -> [String] {
        lock.lock()
        defer { records.removeAll(); lock.unlock() }
        return records.sorted()
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        precondition(request.httpBody == nil && request.httpBodyStream == nil && url.query == nil)
        precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
        precondition(request.value(forHTTPHeaderField: "Cookie") == nil)
        Self.lock.lock()
        Self.records.append((request.httpMethod ?? "") + " " + url.absoluteString)
        Self.lock.unlock()
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if request.httpMethod == "GET" {
            let fixture = url.host == "chatgpt.com" ? "ip=203.0.113.41\nloc=US\n" : "US"
            client?.urlProtocol(self, didLoad: Data(fixture.utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}
@main enum OfficialLaunchpadTests {
    static func main() throws {
        let _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let suite = "MacOverseas.OfficialTest." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally(); prefs.removePersistentDomain(forName: suite) }

        // 0. Built-in RegionSpoof bundled file SHA-256 verification & output classifier (zero sudo)
        if CommandLine.arguments.count > 1 {
            let vendorDir = URL(fileURLWithPath: CommandLine.arguments[1])
            try BuiltInRegionSpoofRunner.verifyBundledFiles(in: vendorDir)
        }
        if case .needsPrivacyApproval = RegionSpoofParser.classify(command: .install, exitCode: 0, rawOutput: "kext 需要你先手动批准一次\ncom.local.RegionSpoof 被阻止") {} else {
            fatalError("expected needsPrivacyApproval")
        }
        if case .needsRecoveryMode = RegionSpoofParser.classify(command: .install, exitCode: 1, rawOutput: "当前 SIP 配置仍强制 kext 签名") {} else {
            fatalError("expected needsRecoveryMode")
        }
        if case .succeeded = RegionSpoofParser.classify(command: .install, exitCode: 0, rawOutput: "Apple 智能已开启! GREYMATTER=4") {} else {
            fatalError("expected succeeded")
        }
        if case .needsReboot = RegionSpoofParser.classify(command: .uninstall, exitCode: 0, rawOutput: "已移除 kext / LaunchDaemon") {} else {
            fatalError("expected needsReboot on uninstall")
        }
        let issue1Log = """
        ==> 刷新 Apple 智能守护进程(清掉旧区域缓存)...
        2026-12-17 23:39:01 FAILED: eligibility files are locked; unlock them first:
        /private/var/db/eligibilityd/eligibility.plist (uchg)
        /private/var/db/os_eligibility/eligibility.plist (uchg)
        ! 本次资格刷新未验证成功，请检查上面的原始错误。
        """
        if case .needsEligibilityUnlock(let summary, let lockedFiles, let hasSys, _) = RegionSpoofParser.classify(command: .refresh, exitCode: 1, rawOutput: issue1Log) {
            precondition(!hasSys, "uchg lock must not be marked system immutable")
            precondition(lockedFiles == ["/private/var/db/eligibilityd/eligibility.plist", "/private/var/db/os_eligibility/eligibility.plist"], "expected exact locked file list: \(lockedFiles)")
            precondition(summary.contains("uchg") && summary.contains("chflags nouchg"), "summary should guide user clearly")
        } else {
            fatalError("expected needsEligibilityUnlock for uchg-locked eligibility files")
        }
        AppLanguageManager.withLanguage(.ja) {
            if case .needsEligibilityUnlock(let jaSummary, _, let hasSys, _) = RegionSpoofParser.classify(command: .refresh, exitCode: 1, rawOutput: issue1Log) {
                precondition(!hasSys && jaSummary.contains("ロック解除"), "Japanese uchg summary should be localized")
            } else {
                fatalError("expected Japanese needsEligibilityUnlock")
            }
        }
        if case .needsEligibilityUnlock(_, let schgFiles, let hasSys, _) = RegionSpoofParser.classify(command: .refresh, exitCode: 1, rawOutput: "FAILED: eligibility files are locked; unlock them first:\n/private/var/db/eligibilityd/eligibility.plist (schg)") {
            precondition(hasSys && schgFiles == ["/private/var/db/eligibilityd/eligibility.plist"], "schg lock must set hasSystemImmutable=true")
        } else {
            fatalError("expected needsEligibilityUnlock for schg lock")
        }
        let uchgSnap = makeSnapshot(
            region: .spoofedByKext(code: "LL/A"),
            hasSpoofKext: true,
            eligibilityLockedFiles: [EligibilityLockedFile(path: "/private/var/db/eligibilityd/eligibility.plist", flags: "uchg")]
        )
        let uchgState = LaunchpadState(snapshot: uchgSnap, manualConfirmed: [])
        let uchgFirstStep = uchgState.remainingSteps(for: .appleIntelligence).first!
        precondition(uchgState.nextAction(for: uchgFirstStep).destination == .builtInRegionSpoofUnlockAndRefresh, "uchg lock must route ai.step1 to one-click unlock-refresh")
        let extRefreshLog = "! 当前 GREYMATTER 拦截项:\n  OS_ELIGIBILITY_INPUT_EXTERNAL_BOOT_DRIVE = 2\n! 资格已重新计算，但尚未通过"
        if case .failed(let msg, _) = RegionSpoofParser.classify(command: .refresh, exitCode: 2, rawOutput: extRefreshLog),
           msg.contains("外置硬盘启动") && msg.contains("EXTERNAL_BOOT_DRIVE") {} else {
            fatalError("expected clear zh-Hans external boot drive message from RegionSpoofParser")
        }
        AppLanguageManager.withLanguage(.ja) {
            if case .failed(let jaMsg, _) = RegionSpoofParser.classify(command: .refresh, exitCode: 2, rawOutput: extRefreshLog),
               jaMsg.contains("外付けディスク") && jaMsg.contains("EXTERNAL_BOOT_DRIVE") {} else {
                fatalError("expected clear Japanese external boot drive message from RegionSpoofParser")
            }
        }
        let extBootElig = EligibilitySnapshot(
            greymatter: EligibilityDomainInfo(
                domain: "OS_ELIGIBILITY_DOMAIN_GREYMATTER",
                answer: 2,
                status: ["OS_ELIGIBILITY_INPUT_EXTERNAL_BOOT_DRIVE": 2, "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": 3],
                eligibleSiriLanguage: nil,
                linwoodAvailability: nil
            ),
            americium: nil, foundationModels: nil, siriWithAppIntents: nil, personalQA: nil,
            countryLocationCodes: ["US"], countryLocationSetter: "countryd(1)",
            iCloudCountryCode: "US", appStoreCountryCode: "US", billingCountryCode: "US",
            deviceLocaleInput: "US", linwoodAvailabilityInput: nil
        )
        let extBootSnap = makeSnapshot(region: .spoofedByKext(code: "LL/A"), hasSpoofKext: true, eligibility: extBootElig)
        let extBootState = LaunchpadState(snapshot: extBootSnap, manualConfirmed: [])
        precondition(extBootState.status(for: .appleIntelligence) == .unsupported, "external boot drive must mark Apple Intelligence unsupported")
        precondition(extBootState.status(for: .chatgptExtension) == .unsupported, "external boot drive must mark ChatGPT extension unsupported")
        precondition(extBootState.unsupportedReason(for: .appleIntelligence).contains("外置硬盘启动"), "zh-Hans unsupportedReason explains EXTERNAL_BOOT_DRIVE")
        AppLanguageManager.withLanguage(.ja) {
            precondition(extBootState.unsupportedReason(for: .appleIntelligence).contains("外付けディスク"), "Japanese unsupportedReason explains EXTERNAL_BOOT_DRIVE")
        }
        precondition(extBootState.status(for: .appleNews) != .unsupported, "Apple News remains unlockable on external boot drive")
        precondition(RegionSpoofParser.classify(command: .install, exitCode: 1, rawOutput: "execution error: User canceled. (-128)") == .cancelled)
        precondition(BuiltInLocaleHelper.targetLocale(currentLocale: "zh-Hans_CN", targetRegion: "US") == "zh-Hans_US")
        precondition(BuiltInLocaleHelper.targetLocale(currentLocale: "zh_Hans_CN", targetRegion: "US") == "zh_Hans_US")
        precondition(BuiltInLocaleHelper.targetLocale(currentLocale: "zh_Hant_TW@calendar=gregorian", targetRegion: "US") == "zh_Hant_US@calendar=gregorian")
        precondition(BuiltInLocaleHelper.targetLocale(currentLocale: "ja_CN", targetRegion: "US") == "ja_US")
        precondition(BuiltInLocaleHelper.targetLocale(currentLocale: "ja_JP@calendar=japanese", targetRegion: "US") == "ja_US@calendar=japanese")

        // Verify helper partial-failure output parsing never silently reports success
        if case .partialWarning = BuiltInLocationRunner.parseApplyOutput("applied|country_error:已被其他工具锁定", preset: .applePark, localeNote: "") {} else {
            fatalError("expected partialWarning when country_error occurs during apply")
        }
        if case .partialWarning = BuiltInLocationRunner.parseApplyOutput("applied|country_skipped_missing", preset: .applePark, localeNote: "") {} else {
            fatalError("expected partialWarning when countryCodeCache.plist is missing")
        }
        if case .applied = BuiltInLocationRunner.parseApplyOutput("applied|country_applied:US", preset: .applePark, localeNote: "") {} else {
            fatalError("expected applied when both location and country succeed")
        }
        if case .partialWarning = BuiltInLocationRunner.parseRestoreOutput("restored|country_error:无法解锁", localeNote: "") {} else {
            fatalError("expected partialWarning when country restore fails")
        }
        if case .partialWarning = BuiltInLocationRunner.parseRestoreOutput("location_error:读取失败|country_restored", localeNote: "") {} else {
            fatalError("expected partialWarning when location restore fails")
        }
        if case .restored(let msg) = BuiltInLocationRunner.parseRestoreOutput("nothing", localeNote: ""), msg.contains("未检测到") {} else {
            fatalError("expected clear nothing-to-restore message")
        }

        // Verify BuiltInAppleCDNSpeedupRunner restore outcome parser (v1.1.0 only retains safe restore, zero hosts writer)
        if case .restored(let msg) = BuiltInAppleCDNSpeedupRunner.parseRestoreOutcome(exitCode: 0, rawOutput: "cdn_speedup_restored|2"),
           msg.contains("/etc/hosts") {} else {
            fatalError("expected restored outcome for CDN speedup")
        }
        if case .restored(let msg) = BuiltInAppleCDNSpeedupRunner.parseRestoreOutcome(exitCode: 0, rawOutput: "cdn_speedup_nothing"),
           msg.contains("干净") {} else {
            fatalError("expected clean nothing-to-restore outcome for CDN speedup")
        }
        precondition(BuiltInAppleCDNSpeedupRunner.parseRestoreOutcome(exitCode: 1, rawOutput: "User canceled. (-128)") == .cancelled)

        let app = AppDelegate(defaults: prefs, pasteboard: board) { probes in
            makeSnapshot(region: .nativeOverseas(code: "LL/A"), probes: probes)
        }
        app.prepareWindow()
        app.window.appearance = NSAppearance(named: .aqua)

        // 1. Overseas Mac with CN countryd -> built-in location destinations (no external MacGPS jump!)
        let overseas = DeviceRegionClass.nativeOverseas(code: "LL/A")
        let snap = makeSnapshot(region: overseas, countrydCombined: ["CN"])
        let state = LaunchpadState(snapshot: snap, manualConfirmed: ["gpt.step2"])
        precondition(state.status(for: .appleNews) == .remaining(1))
        precondition(state.status(for: .intlMaps) == .remaining(1))
        precondition(state.status(for: .chatgptExtension) == .needsAppleIntelligence)
        precondition(state.status(for: .devAndSafety) == .recovery && !state.pendingScenarios.contains(.devAndSafety))

        let newsAct = state.nextAction(for: state.remainingSteps(for: .appleNews).first!)
        precondition(newsAct.destination == .builtInLocation(preset: .applePark, switchRegionToUS: true))
        let mapsAct = state.nextAction(for: state.remainingSteps(for: .intlMaps).first!)
        precondition(mapsAct.destination == .builtInLocation(preset: .sanFrancisco, switchRegionToUS: false))

        let batchPrompt = state.buildAIHandoff(for: nil)!
        precondition(batchPrompt.contains("Apple News") && batchPrompt.contains("国际版地图") && batchPrompt.contains("全程不要关闭 SIP"))
        precondition(!batchPrompt.contains(snap.macGPS!.path))

        // 2. Mainland China (CH/A) Apple Silicon -> in-app Recovery Guide when SIP enabled, 1-click install when SIP allows kext!
        let chLockedSIP = makeSnapshot(region: .chinaMainland(code: "CH/A"), kextDisabled: false, countrydCombined: ["US"])
        let chLockedState = LaunchpadState(snapshot: chLockedSIP, manualConfirmed: [])
        let actLocked = chLockedState.nextAction(for: chLockedState.remainingSteps(for: .appleIntelligence).first!)
        precondition(actLocked.destination == .builtInRecoveryGuide)

        let chUnlockedSIP = makeSnapshot(region: .chinaMainland(code: "CH/A"), kextDisabled: true, countrydCombined: ["US"])
        let chUnlockedState = LaunchpadState(snapshot: chUnlockedSIP, manualConfirmed: [])
        let actUnlocked = chUnlockedState.nextAction(for: chUnlockedState.remainingSteps(for: .appleIntelligence).first!)
        precondition(actUnlocked.destination == .builtInRegionSpoofInstall)

        // Native overseas Mac with amfi_get_out_of_my_way must NOT install RegionSpoof.kext!
        let overseasAMFI = makeSnapshot(region: .nativeOverseas(code: "LL/A"), amfiBypass: true, countrydCombined: ["US"])
        let overseasAMFIState = LaunchpadState(snapshot: overseasAMFI, manualConfirmed: [])
        let actOverseasAMFI = overseasAMFIState.nextAction(for: overseasAMFIState.remainingSteps(for: .appleIntelligence).first!)
        precondition(actOverseasAMFI.destination == .copyBootArgsCleanup, "overseas Mac with AMFI bypass must clean boot-args instead of installing kext")

        // Already-overseas countryd with CN AppleLocale -> zero-sudo one-click region switch for both News and Spotlight!
        let usCountryCNLocale = makeSnapshot(region: overseas, locale: "zh-Hans_CN", regionCode: "CN", countrydCombined: ["US"])
        let localeOnlyState = LaunchpadState(snapshot: usCountryCNLocale, manualConfirmed: [])
        precondition(localeOnlyState.nextAction(for: localeOnlyState.remainingSteps(for: .appleNews).first!).destination == .builtInSwitchRegionToUS)
        precondition(localeOnlyState.nextAction(for: localeOnlyState.remainingSteps(for: .spotlightWeather).first!).destination == .builtInSwitchRegionToUS)

        // 3. Intel Mac -> unsupported only for AI, still supports Apple News / Maps
        let intelState = LaunchpadState(snapshot: makeSnapshot(isArm64: false), manualConfirmed: [])
        precondition(intelState.status(for: .appleIntelligence) == .unsupported && intelState.status(for: .appleNews) == .available)
        precondition(intelState.unsupportedReason(for: .appleIntelligence).contains("Intel"))

        // 3b. macOS version gates (< 15.1 blocks AI & ChatGPT; 15.1 allows AI but blocks ChatGPT < 15.2) + Beta badge
        let os14Snap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
            osVersionString: "Version 14.7.2 (Build 23H311)",
            regionClass: .chinaMainland(code: "CH/A"),
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: .clashYAML, detectedProxyAppName: "Clash Verge", detectedProxyAppPath: nil,
            primaryLanguage: "en-US", localeIdentifier: "zh-Hans_US", systemRegionCode: "US",
            countrydPresent: true, countrydLocked: true, countrydCombined: ["US"], countrydWiFi: ["US"], countrydGeoIP: ["US"],
            geoServicesCountryCode: "US", tileGroupStatus: .international,
            eligibility: .empty, probes: makeProbes()
        )
        let os14State = LaunchpadState(snapshot: os14Snap, manualConfirmed: [])
        precondition(os14State.status(for: .appleIntelligence) == .unsupported && os14State.status(for: .chatgptExtension) == .unsupported)
        precondition(os14State.unsupportedReason(for: .appleIntelligence).contains("15.1"))
        precondition(os14State.status(for: .appleNews) == .available)

        let os151Snap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
            osVersionString: "Version 15.1 (Build 24B83)",
            regionClass: .nativeOverseas(code: "LL/A"),
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: .clashYAML, detectedProxyAppName: "Clash Verge", detectedProxyAppPath: nil,
            primaryLanguage: "en-US", localeIdentifier: "zh-Hans_US", systemRegionCode: "US",
            countrydPresent: true, countrydLocked: true, countrydCombined: ["US"], countrydWiFi: ["US"], countrydGeoIP: ["US"],
            geoServicesCountryCode: "US", tileGroupStatus: .international,
            eligibility: snap.eligibility, probes: makeProbes()
        )
        let os151State = LaunchpadState(snapshot: os151Snap, manualConfirmed: [])
        precondition(os151State.status(for: .appleIntelligence) == .available && os151State.status(for: .chatgptExtension) == .unsupported)
        precondition(os151State.unsupportedReason(for: .chatgptExtension).contains("15.2"))

        let betaSnap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
            osVersionString: "Version 27.0 (Build 27A5260k)",
            regionClass: .nativeOverseas(code: "LL/A"),
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: .clashYAML, detectedProxyAppName: "Clash Verge", detectedProxyAppPath: nil,
            primaryLanguage: "en-US", localeIdentifier: "zh-Hans_US", systemRegionCode: "US",
            countrydPresent: true, countrydLocked: true, countrydCombined: ["US"], countrydWiFi: ["US"], countrydGeoIP: ["US"],
            geoServicesCountryCode: "US", tileGroupStatus: .international,
            eligibility: snap.eligibility, probes: makeProbes()
        )
        let betaState = LaunchpadState(snapshot: betaSnap, manualConfirmed: [])
        precondition(betaState.compactStatusChipText.contains("Beta"))
        precondition(betaState.availableNote(for: .appleIntelligence).contains("测试版"))

        // 4. Native UI tile grid, hit-testing, modal choice, recovery guide, AI copy & manual confirm flow
        let rootView = app.window.contentView!
        let tiles = (rootView as! LaunchpadBackdropView).grid.subviews.compactMap { $0 as? LaunchTileButton }
        precondition(tiles.count == 8)
        precondition(!GlassMotion.enabled && tiles.allSatisfy { $0.status == .checking })

        // The center must stay fixed even for non-default AppKit anchors and odd panel sizes.
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 455, height: 277)
        for anchor in [CGPoint.zero, CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.2, y: 1)] {
            layer.anchorPoint = anchor
            let x = (0.5 - anchor.x) * layer.bounds.width
            let y = (0.5 - anchor.y) * layer.bounds.height
            for scale: CGFloat in [0.88, 0.94, 0.965, 0.975, 1.06] {
                let transform = GlassMotion.centered(layer, scale: scale, offsetY: 7)
                precondition(abs(transform.m11 - scale) < 0.0001)
                precondition(abs(x * transform.m11 + transform.m41 - x) < 0.0001)
                precondition(abs(y * transform.m22 + transform.m42 - y - 7) < 0.0001)
                precondition(layer.anchorPoint == anchor)
            }
        }

        func findButton(_ title: String, inside parent: NSView) -> NSButton? {
            if let b = parent as? NSButton, b.title == title || b.accessibilityLabel() == title { return b }
            for sub in parent.subviews { if let hit = findButton(title, inside: sub) { return hit } }
            return nil
        }
        func click(_ title: String, line: UInt = #line) {
            let scope = app.overlay?.body ?? (rootView as! LaunchpadBackdropView).grid
            guard let b = findButton(title, inside: scope) else { fatalError("missing button: \(title)") }
            precondition(b.isEnabled && !b.isHidden)
            rootView.layoutSubtreeIfNeeded()
            let center = NSPoint(x: b.bounds.midX, y: b.bounds.midY)
            let pt = b.convert(center, to: rootView.superview)
            precondition(rootView.hitTest(pt) === b, "Hit target mismatch for \(title) at test line \(line), got \(String(describing: rootView.hitTest(pt)))")
            b.performClick(nil)
            rootView.layoutSubtreeIfNeeded()
        }

        let grid = (rootView as! LaunchpadBackdropView).grid
        let badge = grid.subviews.compactMap { $0 as? GlassBadgePill }.first!
        let score = findButton("网络检测", inside: grid) as! LaunchActionButton
        let batch = findButton("预览排障文本", inside: grid)!
        precondition(badge.isLoading && score.isLoading && !score.isEnabled && batch.isHidden)
        precondition(badge.frame.width == 110)

        // Verify CH/A recovery guide opens in-app cleanly
        app.apply(snapshot: chLockedSIP, confirmed: [])
        precondition(!badge.isLoading && !score.isLoading && score.isEnabled && !batch.isHidden)
        precondition((110...250).contains(badge.frame.width))
        for button in [batch, tiles[0]] {
            let frame = button.frame
            button.highlight(true)
            let center = NSPoint(x: button.bounds.midX, y: button.bounds.midY)
            precondition(button.isHighlighted && button.frame == frame)
            precondition(rootView.hitTest(button.convert(center, to: rootView.superview)) === button)
            button.highlight(false)
            precondition(!button.isHighlighted && button.frame == frame)
        }
        for (tile, id) in zip(tiles, ScenarioID.allCases) {
            precondition(tile.status == chLockedState.status(for: id))
        }
        tiles[0].performClick(nil)
        let previous = app.overlay!
        click("开始设置")
        precondition(previous !== app.overlay && previous.superview == nil)
        precondition(previous.hitTest(NSPoint(x: 100, y: 100)) == nil)
        click("查看 3 步恢复模式引导")
        click("复制恢复模式命令")
        precondition(board.string(forType: .string) == "csrutil enable --without kext")
        click("关闭")
        precondition(app.overlay == nil && tiles.allSatisfy { $0.isEnabled })
        let pt = tiles[0].convert(NSPoint(x: 66, y: 61), to: rootView.superview)
        precondition(rootView.hitTest(pt) === tiles[0])

        // Opening the preview must not alter the clipboard, launch another app or write a report.
        app.apply(snapshot: snap, confirmed: ["gpt.step2"])
        let oldCount = board.changeCount
        click("预览排障文本")
        precondition(board.changeCount == oldCount)
        click("一键复制")
        precondition(board.string(forType: .string) == batchPrompt)
        click("关闭")
        let readySnap = makeSnapshot(region: overseas)
        app.apply(snapshot: readySnap, confirmed: [])
        tiles[1].performClick(nil)
        click("确认设置")
        click("我已确认完成")
        precondition(app.state!.pendingScenarios.isEmpty)
        precondition(findButton("好的", inside: app.overlay!.body) != nil)
        click("好的")
        precondition(app.overlay == nil && batch.isHidden)
        // Verify slow-proxied Apple CDN surfaces notice in Apple Intelligence + Cleanliness modal + Recovery card when hosts active
        let slowCDNSnap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9",
            architecture: "Apple Silicon (arm64)",
            isAppleSilicon: true,
            osVersionString: "Version 27.2.1",
            regionClass: overseas,
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false,
            amfiBypassDetected: false,
            macGPS: nil,
            detectedProxyClient: .clashYAML,
            detectedProxyAppName: "Clash Verge",
            detectedProxyAppPath: "/Applications/Clash Verge.app",
            primaryLanguage: "en-US",
            localeIdentifier: "zh-Hans_US",
            systemRegionCode: "US",
            countrydPresent: true,
            countrydLocked: true,
            countrydCombined: ["US"],
            countrydWiFi: ["US"],
            countrydGeoIP: ["US"],
            geoServicesCountryCode: "US",
            tileGroupStatus: .international,
            eligibility: readySnap.eligibility,
            probes: makeProbes(appleCDN: AppleCDNProbeSnapshot(
                status: .slowProxied(edgeLabel: "美国洛杉矶边缘", handshakeMs: 1031, fakeIP: true),
                handshakeMs: 1031,
                totalMs: 1400,
                edgeHint: "美国洛杉矶边缘",
                fakeIPDetected: true
            )),
            appleCDNSpeedup: AppleCDNSpeedupState(activeUAFDownloadCount: 1, hostsSpeedupActive: true, hostsSpeedupMarkers: ["# temp-apple-cdn-speedup"])
        )
        app.apply(snapshot: slowCDNSnap, confirmed: ["gpt.step2"])
        precondition(app.state!.shouldShowAppleCDNNotice)
        tiles[7].performClick(nil) // Recovery card shows restore CDN button when hostsSpeedupActive
        precondition(findButton("一键还原 Apple CDN 临时加速", inside: app.overlay!.body) != nil)
        click("关闭")
        tiles[0].performClick(nil) // Apple Intelligence available modal offers CDN speedup management
        click("模型卡 13%？去提速")
        precondition(findButton("一键还原临时 CDN 加速", inside: app.overlay!.body) != nil)
        precondition(findButton("临时一键提速（旁路由应急）", inside: app.overlay!.body) == nil, "v1.1.0 must never offer 1-click /etc/hosts CDN writer")
        click("复制直连规则（长期治本）")
        precondition((board.string(forType: .string) ?? "").contains("DOMAIN-SUFFIX,cdn-apple.com,DIRECT"))
        click("关闭")

        // Without legacy hosts speedup active: offers Copy Direct Rule + AI Auto-Config, NO /etc/hosts writer
        let slowCDNNoHostsSnap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
            osVersionString: "Version 27.2.1", regionClass: overseas,
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: .clashYAML, detectedProxyAppName: "Clash Verge", detectedProxyAppPath: "/Applications/Clash Verge.app",
            primaryLanguage: "en-US", localeIdentifier: "zh-Hans_US", systemRegionCode: "US",
            countrydPresent: true, countrydLocked: true, countrydCombined: ["US"], countrydWiFi: ["US"], countrydGeoIP: ["US"],
            geoServicesCountryCode: "US", tileGroupStatus: .international, eligibility: readySnap.eligibility,
            probes: slowCDNSnap.probes,
            appleCDNSpeedup: AppleCDNSpeedupState(activeUAFDownloadCount: 1, hostsSpeedupActive: false, hostsSpeedupMarkers: [])
        )
        app.apply(snapshot: slowCDNNoHostsSnap, confirmed: ["gpt.step2"])
        tiles[0].performClick(nil)
        click("模型卡 13%？去提速")
        precondition(findButton("复制直连规则（长期治本）", inside: app.overlay!.body) != nil)
        precondition(findButton("预览代理配置建议", inside: app.overlay!.body) != nil)
        precondition(findButton("临时一键提速（旁路由应急）", inside: app.overlay!.body) == nil)
        click("关闭")
        app.apply(snapshot: readySnap, confirmed: ["gpt.step2"])
        precondition(!app.state!.shouldShowAppleCDNNotice, "no CDN clutter when fast and idle")

        func waitForCheck() {
            let limit = Date().addingTimeInterval(10)
            while badge.isLoading && Date() < limit {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            precondition(!badge.isLoading)
        }
        let appleRequests = [
            "GET https://gspe1-ssl.ls.apple.com/pep/gcc",
            "HEAD https://gs-loc.apple.com/",
            "HEAD https://gspe19-ssl.ls.apple.com/",
            "HEAD https://gspe21-ssl.ls.apple.com/",
            "HEAD https://guzzoni.apple.com/",
            "HEAD https://apple-relay.cloudflare.com/",
            "HEAD https://apple-relay.fastly-edge.com/",
            "HEAD https://mask-api.icloud.com/",
            "HEAD https://updates.cdn-apple.com/"
        ]
        precondition(app.overlay == nil)
        precondition(findButton("给作者鼓励", inside: grid) == nil)
        precondition(findButton("问题反馈", inside: grid) == nil)
        click("本机检查")
        waitForCheck()
        precondition(!app.state!.snapshot.probes.wasTested)
        precondition(app.state!.status(for: .appleNews) == .needsNetwork)
        precondition(app.state!.status(for: .appleIntelligence) == .needsNetwork)
        precondition(app.state!.status(for: .chatgptExtension) == .needsNetwork)
        precondition(app.state!.sanitizedReport.contains("Fake-IP=not tested | IPv6Leak=not tested"))
        precondition(app.state!.buildAIHandoff(for: .appleIntelligence)?.contains("尚未联网检测") == true)
        let localMaps = LaunchpadState(snapshot: makeSnapshot(region: overseas, countrydCombined: ["CN"], probes: .empty), manualConfirmed: [])
        precondition(localMaps.remainingSteps(for: .intlMaps).first?.id == "maps.step2")
        precondition(LaunchpadState(snapshot: makeSnapshot(region: overseas, eligibility: .empty), manualConfirmed: []).status(for: .appleIntelligence) == .unknownEligibility)
        click("网络检测")
        click("关闭")
        click("定位")
        precondition(findButton("美国 · 旧金山", inside: app.overlay!.body) != nil)
        click("关闭")
        precondition(OfflineProbeProtocol.take().isEmpty)
        click("网络检测")
        click("开始检测")
        waitForCheck()
        precondition(OfflineProbeProtocol.take() == appleRequests.sorted())
        precondition(app.state!.snapshot.probes.chatgpt == .pending)
        click("同时检测 ChatGPT（连接 chatgpt.com）")
        click("开始检测")
        waitForCheck()
        precondition(OfflineProbeProtocol.take() == (appleRequests + ["GET https://chatgpt.com/cdn-cgi/trace"]).sorted())
        precondition(app.state!.snapshot.probes.chatgpt.isOK)
        precondition(!app.state!.sanitizedReport.contains("203.0.113.41"))
        click("关闭")
        click("本机检查")
        waitForCheck()
        precondition(OfflineProbeProtocol.take().isEmpty && !app.state!.snapshot.probes.wasTested)
        func verifyHeader(_ titles: [String]) {
            let buttons = titles.map { findButton($0, inside: grid)! }
            precondition(zip(buttons, buttons.dropFirst()).allSatisfy { $0.frame.maxX < $1.frame.minX })
            for button in buttons {
                precondition(button.frame.maxX <= grid.bounds.width)
                precondition((button.title as NSString).size(withAttributes: [.font: button.font!]).width <= button.frame.width - 25)
            }
        }
        verifyHeader(["定位","本机检查","网络检测","中/日"])
        click("中/日")
        precondition(AppLanguageManager.current == .ja)
        verifyHeader(["位置","本体を確認","回線診断","中/日"])
        click("回線診断")
        precondition(findButton("診断を開始", inside: app.overlay!.body) != nil)
        click("閉じる")
        click("中/日")
        precondition(AppLanguageManager.current == .zhHans)
        precondition(OfflineProbeProtocol.take().isEmpty)
        print("PASS: integrity, recovery, eight scenarios, manual copy, local-only checks, 9/10 allowlisted requests and Chinese/Japanese UI")
    }
}
#endif
