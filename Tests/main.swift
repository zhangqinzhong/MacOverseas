import Foundation
import JavaScriptCore

var passed = 0
func expect(_ cond: Bool, _ msg: String) {
    if !cond {
        fputs("FAIL: \(msg)\n", stderr)
        exit(1)
    }
}

func test(_ name: String, _ body: () -> Void) {
    body()
    passed += 1
    print("PASS: \(name)")
}

func makeProbes(
    pepGcc: String? = "US",
    mapsTile: ProbeOutcome = .ok(detail: "连通"),
    siri: ProbeOutcome = .ok(detail: "连通"),
    pccRelay: ProbeOutcome = .ok(detail: "连通"),
    chatgpt: ProbeOutcome = .ok(detail: "出口 US"),
    privateRelay: ProbeOutcome = .ok(detail: "连通"),
    fakeIPDetected: Bool = false,
    ipv6BypassRisk: Bool = false,
    customTrustedCACount: Int = 0,
    appleMITMDetected: Bool = false,
    appleTLSIssuer: String? = nil,
    proxyMode: ProxyModeKind = .tunActive,
    appleCDN: AppleCDNProbeSnapshot = AppleCDNProbeSnapshot(
        status: .fastDirect(edgeLabel: "金山云国内 CDN", handshakeMs: 48),
        handshakeMs: 48,
        totalMs: 120,
        edgeHint: "金山云国内 CDN",
        fakeIPDetected: false
    )
) -> NetworkProbeSnapshot {
    NetworkProbeSnapshot(
        pepGcc: pepGcc,
        mapsTile: mapsTile,
        siri: siri,
        pccRelay: pccRelay,
        chatgpt: chatgpt,
        privateRelay: privateRelay,
        fakeIPDetected: fakeIPDetected,
        ipv6BypassRisk: ipv6BypassRisk,
        customTrustedCACount: customTrustedCACount,
        appleMITMDetected: appleMITMDetected,
        appleTLSIssuer: appleTLSIssuer,
        proxyMode: proxyMode,
        appleCDN: appleCDN
    )
}

func makeSnapshot(
    region: DeviceRegionClass = .chinaMainland(code: "CH/A"),
    isArm64: Bool = true,
    kextDisabled: Bool = false,
    hasSpoofKext: Bool = false,
    amfiBypass: Bool = false,
    macGPS: MacGPSInstallInfo? = MacGPSInstallInfo(path: "/Applications/Mac位置修改.app", version: "1.4.0-beta.8", supportsDeepLink: true, syncCountryEnabled: true, lastOperationAction: "applied"),
    primaryLanguage: String = "en-US",
    locale: String = "zh-Hans_US",
    regionCode: String = "US",
    countrydCombined: [String] = ["US"],
    countrydLocked: Bool = true,
    tileStatus: ActiveTileGroupStatus = .international,
    eligibility: EligibilitySnapshot = EligibilitySnapshot(
        greymatter: EligibilityDomainInfo(domain: "OS_ELIGIBILITY_DOMAIN_GREYMATTER", answer: 4, status: ["OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE": 3, "OS_ELIGIBILITY_INPUT_SIRI_LANGUAGE": 3, "OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION": 3, "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": 3], eligibleSiriLanguage: "en-US", linwoodAvailability: nil),
        americium: EligibilityDomainInfo(domain: "OS_ELIGIBILITY_DOMAIN_AMERICIUM", answer: 4, status: ["OS_ELIGIBILITY_INPUT_HAS_LINWOOD": 3], eligibleSiriLanguage: nil, linwoodAvailability: 1),
        foundationModels: nil,
        siriWithAppIntents: nil,
        personalQA: nil,
        countryLocationCodes: ["US"],
        countryLocationSetter: "countryd(100)",
        iCloudCountryCode: "US",
        appStoreCountryCode: "US",
        billingCountryCode: "US",
        deviceLocaleInput: "US",
        linwoodAvailabilityInput: 1
    ),
    eligibilityLockedFiles: [EligibilityLockedFile] = [],
    probes: NetworkProbeSnapshot = makeProbes()
) -> SystemEnvironmentSnapshot {
    SystemEnvironmentSnapshot(
        hardwareModel: "Mac15,9",
        architecture: isArm64 ? "Apple Silicon (arm64)" : "Intel (x86_64)",
        isAppleSilicon: isArm64,
        osVersionString: "Version 27.2.1",
        regionClass: region,
        sip: SIPStatusInfo(rawSummary: kextDisabled ? "Custom" : "Enabled", isEnabled: !kextDisabled, isCustom: kextDisabled, kextSigningDisabled: kextDisabled),
        hasRegionSpoofKext: hasSpoofKext,
        amfiBypassDetected: amfiBypass,
        macGPS: macGPS,
        detectedProxyClient: .clashYAML,
        detectedProxyAppName: "Clash Verge",
        detectedProxyAppPath: "/Applications/Clash Verge.app",
        primaryLanguage: primaryLanguage,
        localeIdentifier: locale,
        systemRegionCode: regionCode,
        countrydPresent: true,
        countrydLocked: countrydLocked,
        countrydCombined: countrydCombined,
        countrydWiFi: countrydCombined,
        countrydGeoIP: countrydCombined,
        geoServicesCountryCode: countrydCombined.first,
        tileGroupStatus: tileStatus,
        eligibility: eligibility,
        eligibilityLockedFiles: eligibilityLockedFiles,
        probes: probes
    )
}

test("3-state Region-info classifier separates CH/A mainland, spoofedByKext, nativeOverseas, and unknown") {
    expect(CompanionParsers.classifyRegionInfo("CH/A\0\0", hasRegionSpoofKext: false) == .chinaMainland(code: "CH/A"), "CH/A without kext is chinaMainland")
    expect(CompanionParsers.classifyRegionInfo("LL/A", hasRegionSpoofKext: true) == .spoofedByKext(code: "LL/A"), "LL/A with RegionSpoof.kext is spoofedByKext")
    expect(CompanionParsers.classifyRegionInfo("LL/A", hasRegionSpoofKext: false) == .nativeOverseas(code: "LL/A"), "LL/A without kext is nativeOverseas")
    expect(CompanionParsers.classifyRegionInfo("ZP/A", hasRegionSpoofKext: false) == .nativeOverseas(code: "ZP/A"), "ZP/A is nativeOverseas")
    expect(CompanionParsers.classifyRegionInfo("", hasRegionSpoofKext: false) == .unknown, "empty -> unknown")
    expect(CompanionParsers.classifyRegionInfo(nil, hasRegionSpoofKext: false) == .unknown, "nil -> unknown")
}

test("ActiveTileGroup host-first classifier avoids autonavi revgeo false positives on international pbd") {
    let mixedIntl = Data("...https://gspe19-ssl.ls.apple.com/tiles...revgeo_autonavi_attr...".utf8)
    expect(CompanionParsers.inspectActiveTileGroup(data: mixedIntl) == .international, "gspe19-ssl wins over residual autonavi attribution")

    let explicitCN = Data("...https://gspe19-cn-ssl.ls.apple.com/tiles...https://gspe19-ssl.ls.apple.com/...".utf8)
    expect(CompanionParsers.inspectActiveTileGroup(data: explicitCN) == .chinaAutoNavi, "explicit -cn-ssl wins as chinaAutoNavi")

    let fallbackCN = Data("...autonavi_only_payload...".utf8)
    expect(CompanionParsers.inspectActiveTileGroup(data: fallbackCN) == .chinaAutoNavi, "autonavi fallback works when no intl host exists")
}

test("ChatGPT cdn-cgi/trace parser distinguishes supported locations, blocked HK/CN, and 403") {
    expect(CompanionParsers.classifyChatGPTTrace(statusCode: 200, body: "fl=1\nloc=US\ntls=TLSv1.3\n") == .ok(detail: "出口 US"), "US allowed")
    expect(CompanionParsers.classifyChatGPTTrace(statusCode: 200, body: "loc=JP\n") == .ok(detail: "出口 JP"), "JP allowed")
    expect(CompanionParsers.classifyChatGPTTrace(statusCode: 200, body: "loc=HK\n") == .blocked(detail: "出口 HK（OpenAI 不支持）"), "HK blocked")
    expect(CompanionParsers.classifyChatGPTTrace(statusCode: 403, body: "") == .blocked(detail: "HTTP 403（地区/风控受限）"), "403 blocked")
}

test("Maps tile probe classifier accepts Fastly/Varnish root 403 and Apple 404 while flagging generic 403") {
    expect(CompanionParsers.classifyMapsTileResponse(statusCode: 403, headers: ["Server": "Varnish", "x-cdn": "fsly"]) == .ok(detail: "连通"), "Fastly Varnish root 403 on gspe19-ssl is reachable")
    expect(CompanionParsers.classifyMapsTileResponse(statusCode: 404, headers: ["Server": "Apple"]) == .ok(detail: "连通"), "Apple gspe21-ssl 404 is reachable")
    expect(CompanionParsers.classifyMapsTileResponse(statusCode: 403, headers: ["Server": "nginx"]) == .blocked(detail: "HTTP 403"), "Generic proxy/WAF 403 remains blocked")
}

test("Apple TLS MITM inspector drops leaf CN so forged *.apple.com MITM certs are actually caught") {
    let genuine = CompanionParsers.inspectAppleTLSChain(
        summaries: ["or11sa-p01.siri.apple.com", "Apple Public EV Server ECC CA 1 - G1", "DigiCert Global Root G3"],
        trusted: true
    )
    expect(!genuine.detected, "genuine Apple + DigiCert chain is clean")

    let surgeMITM = CompanionParsers.inspectAppleTLSChain(
        summaries: ["guzzoni.apple.com", "Surge Generated CA"],
        trusted: true
    )
    expect(surgeMITM.detected && surgeMITM.issuer == "Surge Generated CA", "Surge MITM on guzzoni.apple.com must be detected despite leaf containing 'apple'")

    let charlesMITM = CompanionParsers.inspectAppleTLSChain(
        summaries: ["gspe1-ssl.ls.apple.com", "Charles Proxy CA"],
        trusted: true
    )
    expect(charlesMITM.detected, "Charles MITM on apple.com must be detected")

    let selfSignedTrusted = CompanionParsers.inspectAppleTLSChain(summaries: ["guzzoni.apple.com"], trusted: true)
    expect(selfSignedTrusted.detected, "trusted self-signed leaf on apple.com is MITM")
    let selfSignedUntrusted = CompanionParsers.inspectAppleTLSChain(summaries: ["guzzoni.apple.com"], trusted: false)
    expect(!selfSignedUntrusted.detected, "untrusted self-signed leaf is not verified MITM")
}

test("TUN IPv4 classifier and system-proxy-only status without bypass requests") {
    expect(CompanionParsers.isLikelyProxyTUNIPv4("198.18.0.1"), "Clash/Surge 198.18 TUN detected")
    expect(CompanionParsers.isLikelyProxyTUNIPv4("172.19.0.1"), "sing-box/FlClash 172.19 TUN detected")
    expect(CompanionParsers.isLikelyProxyTUNIPv4("172.18.0.1"), "172.18 TUN detected")
    expect(!CompanionParsers.isLikelyProxyTUNIPv4("100.64.0.1"), "Tailscale CGNAT is not proxy TUN")
    expect(!CompanionParsers.isLikelyProxyTUNIPv4("192.168.31.2"), "LAN IP is not proxy TUN")

    let sysOnly = makeProbes(pepGcc: "US", proxyMode: .systemProxyOnly)
    expect(!sysOnly.isDaemonTrafficRouted, "Proxy-only cannot establish system daemon routing")
    expect(makeProbes(pepGcc: "US", proxyMode: .directOrRouter).isDaemonTrafficRouted, "overseas router")
}

test("Apple Intelligence Step 2 catches Device vs Siri language mismatch even when system language is English") {
    let mismatchElig = EligibilitySnapshot(
        greymatter: EligibilityDomainInfo(
            domain: "OS_ELIGIBILITY_DOMAIN_GREYMATTER",
            answer: 2,
            status: [
                "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": 3,
                "OS_ELIGIBILITY_INPUT_COUNTRY_BILLING": 3,
                "OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE": 3,
                "OS_ELIGIBILITY_INPUT_SIRI_LANGUAGE": 3,
                "OS_ELIGIBILITY_INPUT_DEVICE_AND_SIRI_LANGUAGE_MATCH": 2,
            ],
            eligibleSiriLanguage: nil,
            linwoodAvailability: nil
        ),
        americium: nil, foundationModels: nil, siriWithAppIntents: nil, personalQA: nil,
        countryLocationCodes: ["US"], countryLocationSetter: "countryd(100)",
        iCloudCountryCode: "US", appStoreCountryCode: "US", billingCountryCode: "US",
        deviceLocaleInput: "US", linwoodAvailabilityInput: nil
    )
    expect(!mismatchElig.greymatterAcceptsCurrentLanguage && mismatchElig.isGreymatterLanguageMismatch, "language mismatch detected")
    let snap = makeSnapshot(region: .nativeOverseas(code: "LL/A"), primaryLanguage: "en-US", eligibility: mismatchElig)
    let ev = ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: snap, probesLoading: false)
    expect(ev.steps[1].completed == false && (ev.steps[1].blockerReason?.contains("不一致") == true), "Step 2 fails on Device/Siri language mismatch")
}

test("Eligibility parser reads GREYMATTER vs AMERICIUM, Linwood gate, and Chinese acceptance accurately") {
    let plistObj: [String: Any] = [
        "OS_ELIGIBILITY_DOMAIN_GREYMATTER": [
            "os_eligibility_answer_t": 2,
            "context": ["OS_ELIGIBILITY_CONTEXT_ELIGIBLE_SIRI_LANGUAGE": "zh-CN"],
            "status": [
                "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": 2,
                "OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION": 2,
                "OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE": 3,
                "OS_ELIGIBILITY_INPUT_SIRI_LANGUAGE": 3,
            ],
        ],
        "OS_ELIGIBILITY_DOMAIN_AMERICIUM": [
            "os_eligibility_answer_t": 2,
            "context": ["OS_ELIGIBILITY_CONTEXT_LINWOOD_AVAILABILITY": 0],
            "status": [
                "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": 2,
                "OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE": 2,
                "OS_ELIGIBILITY_INPUT_HAS_LINWOOD": 2,
            ],
        ],
    ]
    let data = try! PropertyListSerialization.data(fromPropertyList: plistObj, format: .binary, options: 0)
    let el = CompanionParsers.parseEligibility(eligibilityData: data, inputsData: nil)
    expect(el.greymatterAcceptsCurrentLanguage, "GREYMATTER accepts Chinese when status==3")
    expect(el.americiumLanguageBlocked, "AMERICIUM flags Chinese as blocked")
    expect(el.americiumLinwoodBlocked, "AMERICIUM surfaces HAS_LINWOOD=2 / linwoodAvailability=0")
    expect(el.isDeviceRegionBlockedByEligibility, "detects DEVICE_REGION_CODE blocker")
    expect(el.isCountryLocationBlockedByEligibility, "detects COUNTRY_LOCATION blocker")
}

test("Step-centric evaluator aligns readiness with remaining steps, suppresses Fake-IP noise, and handles MITM") {
    // Healthy spoofed Mac with Fake-IP TUN enabled -> STILL READY (no false Fake-IP error!)
    let healthySpoofed = makeSnapshot(
        region: .spoofedByKext(code: "LL/A"),
        hasSpoofKext: true,
        probes: makeProbes(fakeIPDetected: true, proxyMode: .tunActive)
    )
    let evReady = ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: healthySpoofed, probesLoading: false)
    expect(evReady.readiness == .ready, "spoofed Mac with healthy Fake-IP TUN is ready")
    expect(evReady.nextIncompleteStep(manualDoneIDs: []) == nil, "no incomplete next step when ready")
    expect(evReady.steps[0].doneSummary.contains("已伪装"), "step 1 doneSummary reflects spoofed kext state")

    // Step 3 fails when countryd is CN -> nextIncompleteStep points directly to Step 3 with openMacGPS primaryAction!
    let step3Broken = makeSnapshot(
        region: .nativeOverseas(code: "LL/A"),
        countrydCombined: ["CN"],
        countrydLocked: false
    )
    let evStep3 = ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: step3Broken, probesLoading: false)
    expect(evStep3.readiness == .needsSteps(remaining: 1), "exactly 1 step remaining")
    let next = evStep3.nextIncompleteStep(manualDoneIDs: [])
    expect(next?.number == 3, "nextIncompleteStep points directly to step 3")
    if case .openMacGPS(let preset, _) = next?.primaryAction {
        expect(preset == "apple-park", "step 3 primary action pre-fills Apple Park in MacGPS")
    } else {
        expect(false, "step 3 must provide direct openMacGPS primary action")
    }

    // Dual-verified Apple MITM breaks step 4
    let mitmSnap = makeSnapshot(
        region: .nativeOverseas(code: "LL/A"),
        probes: makeProbes(customTrustedCACount: 1, appleMITMDetected: true, appleTLSIssuer: "Surge Proxy CA")
    )
    let evMitm = ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: mitmSnap, probesLoading: false)
    expect(evMitm.steps[3].completed == false && (evMitm.steps[3].blockerReason?.contains("MITM") == true), "verified MITM blocks step 4")
}

test("Locked overseas countryd with China Wi-Fi 802.11d eligibility noise does not loop Apple Intelligence step 3") {
    // Real macOS in China after reboot: countryd disk cache is US + uchg locked, GREYMATTER=4 (eligible),
    // but countryd scanned China Wi-Fi APs in memory and pushed CN to eligibility_inputs (COUNTRY_LOCATION=2).
    let wifiNoiseElig = EligibilitySnapshot(
        greymatter: EligibilityDomainInfo(
            domain: "OS_ELIGIBILITY_DOMAIN_GREYMATTER",
            answer: 4,
            status: [
                "OS_ELIGIBILITY_INPUT_COUNTRY_BILLING": 3,
                "OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION": 2,
                "OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE": 3,
                "OS_ELIGIBILITY_INPUT_SIRI_LANGUAGE": 3,
                "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": 3,
            ],
            eligibleSiriLanguage: "zh-CN",
            linwoodAvailability: nil
        ),
        americium: EligibilityDomainInfo(
            domain: "OS_ELIGIBILITY_DOMAIN_AMERICIUM",
            answer: 2,
            status: [
                "OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION": 2,
                "OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE": 2,
                "OS_ELIGIBILITY_INPUT_HAS_LINWOOD": 2,
            ],
            eligibleSiriLanguage: nil,
            linwoodAvailability: 0
        ),
        foundationModels: nil,
        siriWithAppIntents: nil,
        personalQA: nil,
        countryLocationCodes: ["CN"],
        countryLocationSetter: "countryd(524)",
        iCloudCountryCode: "US",
        appStoreCountryCode: "US",
        billingCountryCode: "US",
        deviceLocaleInput: "US",
        linwoodAvailabilityInput: 0
    )
    expect(!wifiNoiseElig.isGreymatterCountryLocationBlocking, "GREYMATTER=4 is not blocked by COUNTRY_LOCATION=2")

    let realUserSnap = makeSnapshot(
        region: .spoofedByKext(code: "LL/A"),
        hasSpoofKext: true,
        primaryLanguage: "zh-Hans-US",
        locale: "zh-Hans_US",
        regionCode: "US",
        countrydCombined: ["US"],
        countrydLocked: true,
        eligibility: wifiNoiseElig
    )
    let evUser = ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: realUserSnap, probesLoading: false)
    expect(evUser.readiness == .ready, "locked US countryd + GREYMATTER=4 must be ready despite Wi-Fi CN eligibility noise")
    expect(evUser.steps[2].completed == true, "ai.step3 passes without looping")

    // CH/A Mac before kext unlock whose countryd is already US+locked: step 3 still passes (only step 1 remains)
    let chPreUnlockElig = EligibilitySnapshot(
        greymatter: EligibilityDomainInfo(
            domain: "OS_ELIGIBILITY_DOMAIN_GREYMATTER",
            answer: 2,
            status: [
                "OS_ELIGIBILITY_INPUT_COUNTRY_BILLING": 3,
                "OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION": 2,
                "OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE": 3,
                "OS_ELIGIBILITY_INPUT_SIRI_LANGUAGE": 3,
                "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": 2,
            ],
            eligibleSiriLanguage: "zh-CN",
            linwoodAvailability: nil
        ),
        americium: nil, foundationModels: nil, siriWithAppIntents: nil, personalQA: nil,
        countryLocationCodes: ["CN"], countryLocationSetter: "countryd(524)",
        iCloudCountryCode: "US", appStoreCountryCode: "US", billingCountryCode: "US",
        deviceLocaleInput: "US", linwoodAvailabilityInput: nil
    )
    let chLockedUSSnap = makeSnapshot(
        region: .chinaMainland(code: "CH/A"),
        countrydCombined: ["US"],
        countrydLocked: true,
        eligibility: chPreUnlockElig
    )
    let evCH = ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: chLockedUSSnap, probesLoading: false)
    expect(evCH.steps[0].completed == false && evCH.steps[2].completed == true, "already-locked US countryd does not falsely fail step 3 on CH/A")

    // Unlocked countryd with blocking GREYMATTER=2 still fails step 3 and prompts locking
    let unlockedSnap = makeSnapshot(
        region: .nativeOverseas(code: "LL/A"),
        countrydCombined: ["US"],
        countrydLocked: false,
        eligibility: chPreUnlockElig
    )
    let evUnlocked = ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: unlockedSnap, probesLoading: false)
    expect(evUnlocked.steps[2].completed == false, "unlocked countryd with GREYMATTER=2 still prompts step 3 lock")
}

test("Apple News decoupled from ActiveTileGroup, Private Relay uses real iCloudCountryCode, Media Suite removes Fitness+") {
    // Apple News ready even if ActiveTileGroup is missing (decoupled!)
    let newsSnap = makeSnapshot(region: .chinaMainland(code: "CH/A"), locale: "zh-Hans_US", regionCode: "US", countrydCombined: ["US"], tileStatus: .missing)
    let newsEv = ScenarioEvaluator.evaluate(.appleNews, snapshot: newsSnap, probesLoading: false)
    expect(newsEv.readiness == .ready, "Apple News does not falsely fail on missing ActiveTileGroup")

    // Private Relay uses iCloudCountryCode (NOT AppleLocale!)
    let cnLocaleUSCloud = makeSnapshot(
        locale: "zh_CN",
        regionCode: "CN",
        eligibility: EligibilitySnapshot(
            greymatter: nil, americium: nil, foundationModels: nil, siriWithAppIntents: nil, personalQA: nil,
            countryLocationCodes: [], countryLocationSetter: nil,
            iCloudCountryCode: "US", appStoreCountryCode: "US", billingCountryCode: "US",
            deviceLocaleInput: "CN", linwoodAvailabilityInput: nil
        )
    )
    expect(ScenarioEvaluator.evaluate(.privateRelay, snapshot: cnLocaleUSCloud, probesLoading: false).readiness == .ready, "Private Relay passes on zh_CN AppleLocale when iCloud is US")

    // Media suite removes macOS non-existent Fitness+ and includes 90-day association warning
    let mediaEv = ScenarioEvaluator.evaluate(.mediaSuite, snapshot: cnLocaleUSCloud, probesLoading: false)
    expect(!mediaEv.scenario.title.contains("健身"), "Media Suite title drops non-existent macOS Fitness+")
    expect(mediaEv.pitfalls.contains { $0.contains("90 天") }, "Media Suite surfaces 90-day device association warning")
}

test("ProxyRuleGenerator uses valid Mihomo +. fake-ip-filter and matches docs/engine.js byte-for-byte via JavaScriptCore") {
    let rootDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath
    let rulesJSPath = (rootDir as NSString).appendingPathComponent("docs/rules.generated.js")
    let engineJSPath = (rootDir as NSString).appendingPathComponent("docs/engine.js")
    let rulesJS = try! String(contentsOfFile: rulesJSPath, encoding: .utf8)
    let engineJS = try! String(contentsOfFile: engineJSPath, encoding: .utf8)

    let ctx = JSContext()!
    var jsError: String?
    ctx.exceptionHandler = { _, exc in jsError = exc?.toString() }
    ctx.evaluateScript(rulesJS)
    ctx.evaluateScript(engineJS)
    expect(jsError == nil, "JS engine loaded cleanly: \(jsError ?? "")")

    let combos: [[ScenarioID]] = [
        [.appleIntelligence],
        [.chatgptExtension, .appleIntelligence],
        [.appleNews, .intlMaps],
        [.privateRelay],
        [.mediaSuite],
        ScenarioID.allCases,
    ]
    for client in ProxyClientKind.allCases {
        for combo in combos {
            let swiftOut = ProxyRuleGenerator.generate(client: client, scenarios: combo, proxyGroup: "US-Proxy")
            expect(!swiftOut.contains("*.apple-relay.*"), "no invalid *.apple-relay.* wildcard")
            expect(!swiftOut.contains("fitness.apple.com"), "no non-existent macOS fitness.apple.com")
            let scRaw = combo.map(\.rawValue)
            let fn = ctx.objectForKeyedSubscript("MacOverseasEngine")!.objectForKeyedSubscript("generateProxyRules")!
            let jsOut = fn.call(withArguments: [client.rawValue, scRaw, "US-Proxy"])!.toString()!
            expect(swiftOut == jsOut, "Swift <-> JS rule output mismatch for client=\(client.rawValue), scenarios=\(scRaw)")
        }
    }

    // Verify JS analyzeSanitizedReport catches multi-value combined=US,CN and TIMEOUT probes without bleeding into wifi=CN
    let analyzeFn = ctx.objectForKeyedSubscript("MacOverseasEngine")!.objectForKeyedSubscript("analyzeSanitizedReport")!
    let mixedCNReport = """
    - countryd: present=true, locked=false, combined=US,CN, wifi=US, geoIP=US
    - Probes: IntlMaps=TIMEOUT | Siri=OK(连通) | PCC=TIMEOUT | ChatGPT=TIMEOUT | PrivateRelay=FAIL(连接失败)
    """
    let res1 = analyzeFn.call(withArguments: [mixedCNReport])!.toDictionary()!
    let issues1 = (res1["issues"] as? [[String: Any]] ?? []).compactMap { $0["title"] as? String }
    expect(issues1.contains { $0.contains("CN") }, "JS analyzer catches combined=US,CN")
    expect(issues1.contains { $0.contains("PCC") }, "JS analyzer catches PCC=TIMEOUT")
    expect(issues1.contains { $0.contains("ChatGPT") }, "JS analyzer catches ChatGPT=TIMEOUT")
    expect(issues1.contains { $0.contains("地图") }, "JS analyzer catches IntlMaps=TIMEOUT")
    expect(issues1.contains { $0.contains("私密代理") }, "JS analyzer catches PrivateRelay=FAIL")

    let cleanCombinedReport = "- countryd: present=true, locked=true, combined=US, wifi=CN, geoIP=US\n- Proxy Cleanliness: 25/100 (偏低 / 高风险)\n- Apple Model CDN (updates.cdn-apple.com): slow_proxied(美国洛杉矶边缘,1031ms,fakeIP=true)"
    let res2 = analyzeFn.call(withArguments: [cleanCombinedReport])!.toDictionary()!
    let issues2 = (res2["issues"] as? [[String: Any]] ?? []).compactMap { $0["title"] as? String }
    let ok2 = res2["ok"] as? [String] ?? []
    expect(!issues2.contains { $0.contains("CN") } && ok2.contains { $0.contains("countryd") }, "JS analyzer does not bleed wifi=CN into combined=US")
    expect(issues2.contains { $0.contains("网络纯净度") }, "JS analyzer flags low Proxy Cleanliness score")
    expect(issues2.contains { $0.contains("cdn-apple.com") }, "JS analyzer flags slow proxied Apple Model CDN")

    // Verify JS analyzeSanitizedReport catches "Apple pep/gcc: unavailable" (never matches "UN" as ok!)
    let unavailReport = "- Apple pep/gcc: unavailable\n- countryd: present=true, locked=true, combined=US, wifi=US, geoIP=US"
    let resUnavail = analyzeFn.call(withArguments: [unavailReport])!.toDictionary()!
    let issuesUnavail = (resUnavail["issues"] as? [[String: Any]] ?? []).compactMap { $0["title"] as? String }
    let okUnavail = resUnavail["ok"] as? [String] ?? []
    expect(issuesUnavail.contains { $0.contains("pep/gcc") }, "JS analyzer flags Apple pep/gcc: unavailable as issue")
    expect(!okUnavail.contains { $0.contains("UN") }, "JS analyzer never mistakes 'unavailable' prefix 'UN' for country code")

    // Verify sanitizeGroup strips YAML-breaking chars (#, ', ") identically in Swift & JS
    let dirtyGroup = "US #inject 'quote\" ,name"
    let swiftDirty = ProxyRuleGenerator.generate(client: .clashYAML, scenarios: [.appleNews], proxyGroup: dirtyGroup)
    let fnClash = ctx.objectForKeyedSubscript("MacOverseasEngine")!.objectForKeyedSubscript("generateProxyRules")!
    let jsDirty = fnClash.call(withArguments: [ProxyClientKind.clashYAML.rawValue, ["apple_news"], dirtyGroup])!.toString()!
    expect(swiftDirty == jsDirty, "Swift <-> JS sanitizeGroup matches on special YAML characters")
    expect(swiftDirty.contains("'DOMAIN-SUFFIX,news-edge.apple.com,US inject quote name'"), "Clash YAML rules are single-quoted and sanitized")

    // Verify DIRECT cdn-apple.com rule & +.cdn-apple.com fake-ip-filter are present in AI rules (NOT routed to US-Proxy!)
    let aiClash = ProxyRuleGenerator.generate(client: .clashYAML, scenarios: [.appleIntelligence], proxyGroup: "US-Proxy")
    expect(aiClash.contains("DOMAIN-SUFFIX,cdn-apple.com,DIRECT") && !aiClash.contains("DOMAIN-SUFFIX,cdn-apple.com,US-Proxy"), "cdn-apple.com stays DIRECT in Clash YAML")
    expect(aiClash.contains("'+.cdn-apple.com'"), "Mihomo fake-ip-filter includes +.cdn-apple.com")
    let aiSurge = ProxyRuleGenerator.generate(client: .surgeSGModule, scenarios: [.appleIntelligence], proxyGroup: "US-Proxy")
    expect(aiSurge.contains("DOMAIN-SUFFIX,cdn-apple.com,DIRECT"), "cdn-apple.com stays DIRECT in Surge module")
}

test("Apple Model CDN probe classifier & hosts helper handle KS-CLOUD/Kunlun domestic vs slow US-LAX proxy and zero-false-positive overseas") {
    // 1. Domestic KS-CLOUD with slow bare-'/' origin MISS totalMs=1099 but fast handshakeMs=103 -> fastDirect!
    let ksCloud = CompanionParsers.classifyAppleCDNProbe(
        statusCode: 403,
        headers: ["X-Cache": "MISS KS-CLOUD", "X-KSC-Request-ID": "abc", "Via": "1.1 cloudfront.net"],
        handshakeMs: 103,
        totalMs: 1099,
        fakeIP: false
    )
    expect(ksCloud.status.isFast && (ksCloud.edgeHint?.contains("金山云") == true), "KS-CLOUD domestic CDN is fastDirect even on bare '/' origin MISS")

    // 2. Domestic Ali Kunlun CDN -> fastDirect
    let kunlun = CompanionParsers.classifyAppleCDNProbe(
        statusCode: 403,
        headers: ["Via": "kunlun.w.alikunlun.com", "EagleId": "12345"],
        handshakeMs: 45,
        totalMs: 90,
        fakeIP: false
    )
    expect(kunlun.status.isFast && (kunlun.edgeHint?.contains("昆仑") == true), "Ali Kunlun CDN is fastDirect")

    // 3. Slow proxied US-LAX edge via Fake-IP -> slowProxied
    let slowUS = CompanionParsers.classifyAppleCDNProbe(
        statusCode: 403,
        headers: ["Via": "https/1.1 uslax1-edge-fx-012.ts.apple.com (acdn/29.17865)"],
        handshakeMs: 1031,
        totalMs: 1450,
        fakeIP: true
    )
    expect(slowUS.status.isSlowProxied && slowUS.fakeIPDetected, "slow US-LAX edge via Fake-IP is classified as slowProxied")

    // 4. User physically in US with fast 38ms US-LAX edge -> fastDirect (ZERO false positive!)
    let fastUS = CompanionParsers.classifyAppleCDNProbe(
        statusCode: 403,
        headers: ["Via": "https/1.1 uslax1-edge-fx-012.ts.apple.com (acdn/29.17865)"],
        handshakeMs: 38,
        totalMs: 80,
        fakeIP: false
    )
    expect(fastUS.status.isFast, "fast <350ms overseas user is never falsely flagged")

    // 5. Hosts helper recognizes both legacy # temp-apple-cdn-speedup and # macoverseas-apple-cdn-speedup and strips cleanly
    let sampleHosts = """
    127.0.0.1 localhost
    39.136.248.207 updates.cdn-apple.com # temp-apple-cdn-speedup
    39.136.248.207 updates-http.cdn-apple.com # macoverseas-apple-cdn-speedup
    ::1 localhost
    """
    let inspected = AppleCDNSpeedupHostsHelper.inspectHostsContent(sampleHosts)
    expect(inspected.active && inspected.markers.count == 2 && inspected.ips == ["39.136.248.207"], "hosts helper detects both markers and deduplicates IP")
    let stripped = AppleCDNSpeedupHostsHelper.stripMarkedLines(from: sampleHosts)
    expect(stripped.contains("127.0.0.1 localhost") && stripped.contains("::1 localhost") && !stripped.contains("cdn-apple.com"), "hosts helper strips only marked speedup lines")
}

test("Offline status and minimal trace parser never infer a region from ordinary web pages") {
    expect(!NetworkProbeSnapshot.empty.wasTested, "no network result on startup")
    expect(makeProbes(siri: .timeout).wasTested, "timeouts are distinct from not running")
    expect(CompanionParsers.parseCloudflareTraceLocation("ip=203.0.113.5\nloc=JP\n") == "JP", "only parse region")
    for (code, body) in [(200,"<html>login</html>"),(301,"loc=US"),(500,"loc=US"),(200,"loc=US&ip=203.0.113.5")] {
        expect(!CompanionParsers.classifyChatGPTTrace(statusCode:code,body:body).isOK,"unverified trace")
    }
    expect(!makeProbes(pepGcc:nil,proxyMode:.directOrRouter).isDaemonTrafficRouted,"no evidence for routing")
}
test("Pre-release P0/P1 regressions: OS version/Beta parsers, AMFI=0/0x80, duplicate headers, slow direct CDN, GREYMATTER==2 gate") {
    // 1. OS version & Beta detection
    let v14 = CompanionParsers.parseOSVersion(from: "Version 14.7.2 (Build 23H311)")
    expect(v14.major == 14 && v14.minor == 7 && v14.build == "23H311", "parses macOS 14.7.2")
    expect(!CompanionParsers.isBetaOS(buildVersion: "23H311", versionString: "Version 14.7.2 (Build 23H311)", seedEnrolled: false), "stable macOS 14 is not Beta")
    expect(CompanionParsers.isBetaOS(buildVersion: "27A5260k", versionString: "Version 27.0 (Build 27A5260k)", seedEnrolled: false), "Apple seed build pattern 27A5260k detected as Beta")
    expect(!CompanionParsers.isBetaOS(buildVersion: "26B131", versionString: "Version 26.2 (Build 26B131)", seedEnrolled: false), "stable build 26B131 is not Beta")

    // 2. AMFI bypass parser ignores =0 and catches =1 / 0x1 / bare / amfi=0x80
    expect(!CompanionParsers.hasAMFIBypassBootArg("boot-args\tamfi_get_out_of_my_way=0"), "=0 is not an active AMFI bypass")
    expect(CompanionParsers.hasAMFIBypassBootArg("boot-args\tamfi_get_out_of_my_way=1"), "=1 is caught")
    expect(CompanionParsers.hasAMFIBypassBootArg("boot-args\tamfi_get_out_of_my_way=0x1"), "=0x1 is caught")
    expect(CompanionParsers.hasAMFIBypassBootArg("boot-args\tkeepsys=1 amfi=0x80"), "amfi=0x80 is caught")
    expect(CompanionParsers.hasAMFIBypassBootArg("boot-args\tamfi_get_out_of_my_way"), "bare flag is caught")

    // 3. Duplicate case-insensitive headers never crash, and slow direct CDN without overseas/Fake-IP does NOT false-positive
    let dupMaps = CompanionParsers.classifyMapsTileResponse(statusCode: 403, headers: ["Server": "Varnish", "server": "Varnish", "X-CDN": "fsly", "x-cdn": "fsly"])
    expect(dupMaps == .ok(detail: "连通"), "duplicate case-insensitive headers in Maps probe do not crash")
    let dupCDN = CompanionParsers.classifyAppleCDNProbe(statusCode: 403, headers: ["Via": "1.1 cache", "via": "1.1 cache"], handshakeMs: 520, totalMs: 700, fakeIP: false)
    expect(!dupCDN.status.isSlowProxied, "slow direct line without overseas edge or Fake-IP is NOT falsely flagged as slowProxied")

    // 4. GREYMATTER == 2 prevents false full-green even when hardware/locale/countryd/network look fine
    let gmBlockedElig = EligibilitySnapshot(
        greymatter: EligibilityDomainInfo(domain: "OS_ELIGIBILITY_DOMAIN_GREYMATTER", answer: 2, status: [:], eligibleSiriLanguage: nil, linwoodAvailability: nil),
        americium: nil, foundationModels: nil, siriWithAppIntents: nil, personalQA: nil,
        countryLocationCodes: ["US"], countryLocationSetter: "countryd(100)",
        iCloudCountryCode: "US", appStoreCountryCode: "US", billingCountryCode: "US",
        deviceLocaleInput: "US", linwoodAvailabilityInput: nil
    )
    let gmBlockedSnap = makeSnapshot(region: .nativeOverseas(code: "LL/A"), eligibility: gmBlockedElig)
    let gmBlockedEval = ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: gmBlockedSnap, probesLoading: false)
    expect(gmBlockedEval.readiness != .ready && gmBlockedEval.steps[0].completed == false, "GREYMATTER=2 must not report false ready")

    // 5. macOS 15.1 requires English for Apple Intelligence (Chinese supported from 15.4+)
    let os151Snap = SystemEnvironmentSnapshot(
        hardwareModel: "Mac15,9", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
        osVersionString: "Version 15.1 (Build 24B83)",
        regionClass: .nativeOverseas(code: "LL/A"),
        sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
        hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
        detectedProxyClient: .clashYAML, detectedProxyAppName: "Clash Verge", detectedProxyAppPath: nil,
        primaryLanguage: "zh-Hans-CN", localeIdentifier: "zh-Hans_US", systemRegionCode: "US",
        countrydPresent: true, countrydLocked: true, countrydCombined: ["US"], countrydWiFi: ["US"], countrydGeoIP: ["US"],
        geoServicesCountryCode: "US", tileGroupStatus: .international,
        eligibility: .empty, probes: makeProbes()
    )
    let os151Eval = ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: os151Snap, probesLoading: false)
    expect(os151Eval.steps[1].completed == false && (os151Eval.steps[1].blockerReason?.contains("15.4") == true), "macOS 15.1 flags Chinese as needing English or 15.4+")
}

test("Sanitized diagnostic report & AI prompt include eligibilityd, account regions, and safety boundaries") {
    let snap = makeSnapshot(region: .chinaMainland(code: "CH/A"), amfiBypass: true)
    let report = CompanionPromptGenerator.diagnosticReport(snapshot: snap, appVersion: "1.1.0")
    expect(report.contains("MacOverseas 1.1.0") && report.contains("AppStore=US") && report.contains("iCloud=US") && report.contains("AMFI_Bypass=true"), "report includes eligibilityd & AMFI state")

    let prompt = CompanionPromptGenerator.aiTroubleshootingPrompt(snapshot: snap, focusScenario: .appleIntelligence, appVersion: "1.1.0")
    expect(prompt.contains("+.apple-relay.cloudflare.com") && prompt.contains("HAS_LINWOOD") && prompt.contains("32001"), "AI prompt includes v1.1.0 checks")

    let proxyPrompt = CompanionPromptGenerator.aiProxyAutoConfigPrompt(snapshot: snap, focusScenario: .appleIntelligence, appVersion: "1.1.0")
    expect(proxyPrompt.contains("不懂怎么手动改") && proxyPrompt.contains("先备份原配置文件") && proxyPrompt.contains("guzzoni.apple.com"), "beginner AI proxy auto-config prompt includes safety backup & required domains")

    let doItAll = CompanionPromptGenerator.aiDoItAllPrompt(snapshot: snap, focusScenario: .appleIntelligence, manualDoneIDs: [], appVersion: "1.1.0")
    expect(doItAll.contains("已完成（请直接跳过") && doItAll.contains("剩下还没完成的步骤") && doItAll.contains("macgps://select?preset=apple-park&intent=prefill"), "do-it-all AI workflow prompt includes completed skips, remaining steps, and safe MacGPS prefill")
}

test("Japanese localization resolution, Apple Intelligence ja-JP detection, and Japanese reports/prompts") {
    // 1. Language resolution from system preference & manual override
    expect(AppLanguageManager.resolve(preference: .system, preferredLanguages: ["ja-JP", "en-US"]) == .ja, "system ja-JP resolves to .ja")
    expect(AppLanguageManager.resolve(preference: .system, preferredLanguages: ["ja", "zh-Hans-CN"]) == .ja, "system ja resolves to .ja")
    expect(AppLanguageManager.resolve(preference: .system, preferredLanguages: ["zh-Hans-CN", "ja-JP"]) == .zhHans, "system zh-Hans-CN resolves to .zhHans")
    expect(AppLanguageManager.resolve(preference: .system, preferredLanguages: ["en-US"]) == .zhHans, "fallback non-ja resolves to .zhHans")
    expect(AppLanguageManager.resolve(preference: .ja, preferredLanguages: ["zh-Hans-CN"]) == .ja, "manual .ja overrides zh system")
    expect(AppLanguageManager.resolve(preference: .zhHans, preferredLanguages: ["ja-JP"]) == .zhHans, "manual .zhHans overrides ja system")

    // 2. Apple Intelligence with Japanese system/Siri language (macOS 15.4+ eligible vs macOS 15.1 blocked)
    let jaElig = EligibilitySnapshot(
        greymatter: EligibilityDomainInfo(
            domain: "OS_ELIGIBILITY_DOMAIN_GREYMATTER",
            answer: 4,
            status: [
                "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": 3,
                "OS_ELIGIBILITY_INPUT_COUNTRY_BILLING": 3,
                "OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION": 3,
                "OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE": 3,
                "OS_ELIGIBILITY_INPUT_SIRI_LANGUAGE": 3,
            ],
            eligibleSiriLanguage: "ja-JP",
            linwoodAvailability: nil
        ),
        americium: EligibilityDomainInfo(
            domain: "OS_ELIGIBILITY_DOMAIN_AMERICIUM",
            answer: 2,
            status: ["OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE": 2],
            eligibleSiriLanguage: nil,
            linwoodAvailability: 1
        ),
        foundationModels: nil, siriWithAppIntents: nil, personalQA: nil,
        countryLocationCodes: ["JP"], countryLocationSetter: "countryd(100)",
        iCloudCountryCode: "JP", appStoreCountryCode: "JP", billingCountryCode: "JP",
        deviceLocaleInput: "JP", linwoodAvailabilityInput: 1
    )
    let ja154Snap = makeSnapshot(
        region: .nativeOverseas(code: "J/A"),
        primaryLanguage: "ja-JP",
        locale: "ja_US",
        regionCode: "US",
        countrydCombined: ["JP"],
        eligibility: jaElig
    )
    // In Chinese UI: accurately reports Japanese (never mislabels ja-JP as Chinese!)
    let jaEvZH = AppLanguageManager.withLanguage(.zhHans) {
        ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: ja154Snap, probesLoading: false)
    }
    expect(jaEvZH.readiness == .ready, "ja-JP on macOS 15.4+ with GREYMATTER=4 is ready")
    expect(jaEvZH.steps[1].doneSummary.contains("日语") && !jaEvZH.steps[1].doneSummary.contains("中文"), "Chinese UI labels ja-JP as 日语, not 中文")
    expect(jaEvZH.steps[1].statusChecks.contains { $0.value.contains("日语") && !$0.value.contains("中文") }, "Step 2 check accurately identifies 日语")

    // In Japanese UI: natural Japanese diagnosis & prompts while preserving structured telemetry & IP masking
    AppLanguageManager.withLanguage(.ja) {
        let jaEv = ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: ja154Snap, probesLoading: false)
        expect(jaEv.readiness == .ready && jaEv.steps[1].doneSummary.contains("日本語"), "Japanese UI reports 日本語対応済み")

        let ja151Snap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
            osVersionString: "Version 15.1 (Build 24B83)",
            regionClass: .nativeOverseas(code: "J/A"),
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: .clashYAML, detectedProxyAppName: "Clash Verge", detectedProxyAppPath: nil,
            primaryLanguage: "ja-JP", localeIdentifier: "ja_JP", systemRegionCode: "JP",
            countrydPresent: true, countrydLocked: true, countrydCombined: ["JP"], countrydWiFi: ["JP"], countrydGeoIP: ["JP"],
            geoServicesCountryCode: "JP", tileGroupStatus: .international,
            eligibility: .empty, probes: makeProbes()
        )
        let ja151Ev = ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: ja151Snap, probesLoading: false)
        expect(ja151Ev.steps[1].completed == false && (ja151Ev.steps[1].blockerReason?.contains("日本語") == true) && (ja151Ev.steps[1].blockerReason?.contains("15.4") == true), "macOS 15.1 flags ja-JP as requiring English or 15.4+")

        let reportJA = CompanionPromptGenerator.diagnosticReport(snapshot: ja154Snap, appVersion: "1.1.0")
        expect(reportJA.contains("MacOverseas") && reportJA.contains("匿名化診断レポート") && reportJA.contains("AppStore=JP"), "Japanese diagnostic report keeps structured keys")

        let doItAllJA = CompanionPromptGenerator.aiDoItAllPrompt(snapshot: makeSnapshot(region: .chinaMainland(code: "CH/A")), focusScenario: .appleIntelligence, manualDoneIDs: [], appVersion: "1.1.0")
        expect(doItAllJA.contains("完了済み") && doItAllJA.contains("残りの未完了ステップ") && doItAllJA.contains("/var/db/mac-location-preferences-probe/"), "Japanese AI prompt includes safety guardrails")
    }
}

test("Eligibility uchg lock detection, command allowlisting, and bilingual step-1 blocker work cleanly (zero sudo)") {
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("macoverseas-uchg-test-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    let lockedFile = tmpDir.appendingPathComponent("eligibility.plist")
    let normalFile = tmpDir.appendingPathComponent("normal.plist")
    let symlinkFile = tmpDir.appendingPathComponent("symlink.plist")
    try! Data("test".utf8).write(to: lockedFile)
    try! Data("test".utf8).write(to: normalFile)
    try! FileManager.default.createSymbolicLink(at: symlinkFile, withDestinationURL: lockedFile)

    let lockProc = Process()
    lockProc.executableURL = URL(fileURLWithPath: "/usr/bin/chflags")
    lockProc.arguments = ["uchg", lockedFile.path]
    try! lockProc.run()
    lockProc.waitUntilExit()
    defer {
        let unlockProc = Process()
        unlockProc.executableURL = URL(fileURLWithPath: "/usr/bin/chflags")
        unlockProc.arguments = ["nouchg", lockedFile.path]
        try? unlockProc.run()
        unlockProc.waitUntilExit()
        try? FileManager.default.removeItem(at: tmpDir)
    }

    let found = LocalSystemInspector.inspectEligibilityLockedFiles(paths: [lockedFile.path, normalFile.path, symlinkFile.path])
    expect(found.count == 1 && found[0].path == lockedFile.path && found[0].flags == "uchg" && !found[0].isSystemImmutable, "lstat detects uchg regular file while ignoring normal files and symlinks")

    let cmd = EligibilityUnlockCommandBuilder.shellCommand(for: [
        "/private/var/db/eligibilityd/eligibility.plist",
        "/tmp/untrusted-injected; rm -rf /",
        "/private/var/db/os_eligibility/eligibility.plist",
    ])
    expect(
        cmd == "sudo chflags nouchg '/private/var/db/eligibilityd/eligibility.plist' '/private/var/db/os_eligibility/eligibility.plist'",
        "unlock command strictly allowlists official eligibility paths only"
    )

    let snap = makeSnapshot(
        region: .spoofedByKext(code: "LL/A"),
        hasSpoofKext: true,
        eligibilityLockedFiles: [
            EligibilityLockedFile(path: "/private/var/db/eligibilityd/eligibility.plist", flags: "uchg"),
            EligibilityLockedFile(path: "/private/var/db/os_eligibility/eligibility.plist", flags: "uchg"),
        ]
    )
    let evalZH = AppLanguageManager.withLanguage(.zhHans) {
        ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: snap, probesLoading: false)
    }
    expect(evalZH.steps[0].completed == false && (evalZH.steps[0].blockerReason?.contains("uchg") == true), "zh-Hans uchg blocker guides unlock")
    let evalJA = AppLanguageManager.withLanguage(.ja) {
        ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: snap, probesLoading: false)
    }
    expect(evalJA.steps[0].completed == false && (evalJA.steps[0].blockerReason?.contains("ロック解除") == true), "Japanese uchg blocker guides unlock")
    let report = CompanionPromptGenerator.diagnosticReport(snapshot: snap, appVersion: "1.2.0")
    expect(report.contains("EligibilityLocks: /private/var/db/eligibilityd/eligibility.plist (uchg)"), "diagnostic report surfaces EligibilityLocks")
}

test("EXTERNAL_BOOT_DRIVE eligibility block is humanized and flagged in both zh-Hans and ja") {
    let extElig = EligibilitySnapshot(
        greymatter: EligibilityDomainInfo(
            domain: "OS_ELIGIBILITY_DOMAIN_GREYMATTER",
            answer: 2,
            status: [
                "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": 3,
                "OS_ELIGIBILITY_INPUT_EXTERNAL_BOOT_DRIVE": 2,
                "OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE": 3,
                "OS_ELIGIBILITY_INPUT_SIRI_LANGUAGE": 3,
            ],
            eligibleSiriLanguage: "yue-Hant-US",
            linwoodAvailability: nil
        ),
        americium: EligibilityDomainInfo(
            domain: "OS_ELIGIBILITY_DOMAIN_AMERICIUM",
            answer: 2,
            status: [
                "OS_ELIGIBILITY_INPUT_EXTERNAL_BOOT_DRIVE": 2,
                "OS_ELIGIBILITY_INPUT_HAS_LINWOOD": 2,
            ],
            eligibleSiriLanguage: nil,
            linwoodAvailability: 0
        ),
        foundationModels: nil, siriWithAppIntents: nil, personalQA: nil,
        countryLocationCodes: ["HK"], countryLocationSetter: "countryd(9246)",
        iCloudCountryCode: "HK", appStoreCountryCode: "HK", billingCountryCode: "HK",
        deviceLocaleInput: "US", linwoodAvailabilityInput: 0
    )
    expect(extElig.isExternalBootDriveBlocked, "isExternalBootDriveBlocked detects EXTERNAL_BOOT_DRIVE == 2")
    let snap = makeSnapshot(region: .spoofedByKext(code: "LL/A"), hasSpoofKext: true, eligibility: extElig)

    AppLanguageManager.withLanguage(.zhHans) {
        let summary = CompanionParsers.classifyEligibilitySummary(extElig)
        expect(summary.contains("外置硬盘启动"), "zh-Hans summary explains EXTERNAL_BOOT_DRIVE: \(summary)")
        let eval = ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: snap, probesLoading: false)
        expect(eval.steps[0].completed == false && (eval.steps[0].blockerReason?.contains("外置硬盘启动") == true), "zh-Hans step 1 explains external boot drive")
        expect(eval.checks.contains(where: { $0.title == "启动磁盘位置" && $0.status == .fail }), "zh-Hans checks include boot drive failure")
    }
    AppLanguageManager.withLanguage(.ja) {
        let summary = CompanionParsers.classifyEligibilitySummary(extElig)
        expect(summary.contains("外付け起動ディスク"), "ja summary explains EXTERNAL_BOOT_DRIVE: \(summary)")
        let eval = ScenarioEvaluator.evaluate(.appleIntelligence, snapshot: snap, probesLoading: false)
        expect(eval.steps[0].completed == false && (eval.steps[0].blockerReason?.contains("外付けディスク") == true), "ja step 1 explains external boot drive")
        expect(eval.checks.contains(where: { $0.title == "起動ディスク" && $0.status == .fail }), "ja checks include boot drive failure")
    }
}

print("\(passed) CompanionCore & Swift<->JS parity tests passed.")
