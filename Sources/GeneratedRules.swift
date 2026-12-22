// Auto-generated from rules.json by Tools/sync-rules.py. Do not edit manually.
import Foundation

struct RuleEntrySpec: Equatable {
    let type: String
    let value: String
    let policy: String?
}

struct RuleSectionSpec: Equatable {
    let id: String
    let title: String
    let titleJa: String
    let titleEn: String
    let scenarios: Set<ScenarioID>
    let rules: [RuleEntrySpec]
}

enum SharedRuleCatalog {
    static let sha256 = "7d873b66560b71f386f9de6daea9313bedf8f36943f8dc68fe0380fc249fb527"
    static let sections: [RuleSectionSpec] = [
        RuleSectionSpec(
            id: "apple_cdn_direct",
            title: "Apple 模型 / 系统更新静态 CDN（直连国内满速，防 Apple 智能卡 13%；资格与 Siri/PCC 仍走外区代理）",
            titleJa: "Apple モデル／OS 更新の静的 CDN（13% 停止防止のため DIRECT 維持、資格・Siri・PCC はプロキシ経由）",
            titleEn: "Apple Model / OS Update Static CDN (keep DIRECT for full speed & prevent 13% stall; eligibility/Siri/PCC stay proxied)",
            scenarios: [ScenarioID(rawValue: "apple_intelligence")!, ScenarioID(rawValue: "chatgpt_extension")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "cdn-apple.com", policy: "DIRECT"),
            ]
        ),
        RuleSectionSpec(
            id: "apple_geo",
            title: "Apple 地图 / 定位 / 地理配置（去高德标 & 防黑格）",
            titleJa: "Apple マップ／位置・地域設定（高徳切替・黒タイル防止）",
            titleEn: "Apple Maps / Location / Geo Config (remove AutoNavi & prevent black tiles)",
            scenarios: [ScenarioID(rawValue: "apple_news")!, ScenarioID(rawValue: "intl_maps")!, ScenarioID(rawValue: "apple_intelligence")!, ScenarioID(rawValue: "spotlight_weather")!, ScenarioID(rawValue: "private_relay")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "ls.apple.com", policy: nil),
            ]
        ),
        RuleSectionSpec(
            id: "apple_news",
            title: "Apple News & News+",
            titleJa: "Apple News & News+",
            titleEn: "Apple News & News+",
            scenarios: [ScenarioID(rawValue: "apple_news")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN", value: "gateway.icloud.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "news-edge.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "news-todayconfig-edge.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "news-client.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "news-client-search.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "news-events.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "news-sports-events.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "news-assets.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "news.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "apple.news", policy: nil),
            ]
        ),
        RuleSectionSpec(
            id: "siri_pcc",
            title: "Siri / Spotlight 联网建议 / Apple Intelligence PCC 私有云中继",
            titleJa: "Siri・Spotlight 検索候補・Apple Intelligence PCC プライベートクラウド中継",
            titleEn: "Siri / Spotlight Suggestions / Apple Intelligence Private Cloud Compute (PCC)",
            scenarios: [ScenarioID(rawValue: "apple_intelligence")!, ScenarioID(rawValue: "chatgpt_extension")!, ScenarioID(rawValue: "spotlight_weather")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN", value: "guzzoni.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "smoot.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "siri.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "cp4.cloudflare.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "apple-relay.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "apple-relay.cloudflare.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "apple-relay.fastly-edge.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "apple-relay.mask.apple-dns.net", policy: nil),
            ]
        ),
        RuleSectionSpec(
            id: "private_relay",
            title: "iCloud Private Relay / OHTTP 隐私中继",
            titleJa: "iCloud プライベートリレー／OHTTP 中継",
            titleEn: "iCloud Private Relay / OHTTP Relay",
            scenarios: [ScenarioID(rawValue: "private_relay")!, ScenarioID(rawValue: "apple_intelligence")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "mask.icloud.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "mask-h2.icloud.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "mask-api.icloud.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "mask-api.fe.apple-dns.net", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "mask.apple-dns.net", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "mask-t.apple-dns.net", policy: nil),
            ]
        ),
        RuleSectionSpec(
            id: "chatgpt_extension",
            title: "Siri ChatGPT 扩展（OpenAI，需避开香港/大陆节点）",
            titleJa: "Siri ChatGPT 拡張（OpenAI・香港／中国本土ノードを回避）",
            titleEn: "Siri ChatGPT Extension (OpenAI — avoid HK/CN nodes)",
            scenarios: [ScenarioID(rawValue: "chatgpt_extension")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "openai.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "chatgpt.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "oaistatic.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "oaiusercontent.com", policy: nil),
            ]
        ),
        RuleSectionSpec(
            id: "media_suite",
            title: "Apple TV+ / Books / Podcasts / Music",
            titleJa: "Apple TV+ / Books / Podcasts / Music",
            titleEn: "Apple TV+ / Books / Podcasts / Music",
            scenarios: [ScenarioID(rawValue: "media_suite")!],
            rules: [
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "tv.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "uts-api.itunes.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "books.apple.com", policy: nil),
                RuleEntrySpec(type: "DOMAIN-SUFFIX", value: "podcasts.apple.com", policy: nil),
            ]
        ),
    ]
    static let aiProcesses: [String] = ["assistantd", "Siri", "SiriPreferenceExtension", "BlackPowderInferenceExtension", "generativeexperiencesd", "modelmanagerd"]
    static let mihomoFakeIPFilter: [String] = ["+.cdn-apple.com", "+.apple-relay.apple.com", "+.apple-relay.cloudflare.com", "+.apple-relay.fastly-edge.com", "+.apple-relay.mask.apple-dns.net", "cp4.cloudflare.com", "+.mask.icloud.com", "guzzoni.apple.com", "+.smoot.apple.com"]
}
