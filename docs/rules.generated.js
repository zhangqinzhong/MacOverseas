// Auto-generated from rules.json by Tools/sync-rules.py. Do not edit manually.
const MAC_OVERSEAS_RULES_SHA256 = "7d873b66560b71f386f9de6daea9313bedf8f36943f8dc68fe0380fc249fb527";
const MAC_OVERSEAS_RULES = {
  "schemaVersion": 2,
  "sections": [
    {
      "id": "apple_cdn_direct",
      "title": "Apple 模型 / 系统更新静态 CDN（直连国内满速，防 Apple 智能卡 13%；资格与 Siri/PCC 仍走外区代理）",
      "titleJa": "Apple モデル／OS 更新の静的 CDN（13% 停止防止のため DIRECT 維持、資格・Siri・PCC はプロキシ経由）",
      "titleEn": "Apple Model / OS Update Static CDN (keep DIRECT for full speed & prevent 13% stall; eligibility/Siri/PCC stay proxied)",
      "scenarios": [
        "apple_intelligence",
        "chatgpt_extension"
      ],
      "rules": [
        {
          "type": "DOMAIN-SUFFIX",
          "value": "cdn-apple.com",
          "policy": "DIRECT"
        }
      ]
    },
    {
      "id": "apple_geo",
      "title": "Apple 地图 / 定位 / 地理配置（去高德标 & 防黑格）",
      "titleJa": "Apple マップ／位置・地域設定（高徳切替・黒タイル防止）",
      "titleEn": "Apple Maps / Location / Geo Config (remove AutoNavi & prevent black tiles)",
      "scenarios": [
        "apple_news",
        "intl_maps",
        "apple_intelligence",
        "spotlight_weather",
        "private_relay"
      ],
      "rules": [
        {
          "type": "DOMAIN-SUFFIX",
          "value": "ls.apple.com"
        }
      ]
    },
    {
      "id": "apple_news",
      "title": "Apple News & News+",
      "titleJa": "Apple News & News+",
      "titleEn": "Apple News & News+",
      "scenarios": [
        "apple_news"
      ],
      "rules": [
        {
          "type": "DOMAIN",
          "value": "gateway.icloud.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "news-edge.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "news-todayconfig-edge.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "news-client.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "news-client-search.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "news-events.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "news-sports-events.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "news-assets.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "news.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "apple.news"
        }
      ]
    },
    {
      "id": "siri_pcc",
      "title": "Siri / Spotlight 联网建议 / Apple Intelligence PCC 私有云中继",
      "titleJa": "Siri・Spotlight 検索候補・Apple Intelligence PCC プライベートクラウド中継",
      "titleEn": "Siri / Spotlight Suggestions / Apple Intelligence Private Cloud Compute (PCC)",
      "scenarios": [
        "apple_intelligence",
        "chatgpt_extension",
        "spotlight_weather"
      ],
      "rules": [
        {
          "type": "DOMAIN",
          "value": "guzzoni.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "smoot.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "siri.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "cp4.cloudflare.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "apple-relay.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "apple-relay.cloudflare.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "apple-relay.fastly-edge.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "apple-relay.mask.apple-dns.net"
        }
      ]
    },
    {
      "id": "private_relay",
      "title": "iCloud Private Relay / OHTTP 隐私中继",
      "titleJa": "iCloud プライベートリレー／OHTTP 中継",
      "titleEn": "iCloud Private Relay / OHTTP Relay",
      "scenarios": [
        "private_relay",
        "apple_intelligence"
      ],
      "rules": [
        {
          "type": "DOMAIN-SUFFIX",
          "value": "mask.icloud.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "mask-h2.icloud.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "mask-api.icloud.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "mask-api.fe.apple-dns.net"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "mask.apple-dns.net"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "mask-t.apple-dns.net"
        }
      ]
    },
    {
      "id": "chatgpt_extension",
      "title": "Siri ChatGPT 扩展（OpenAI，需避开香港/大陆节点）",
      "titleJa": "Siri ChatGPT 拡張（OpenAI・香港／中国本土ノードを回避）",
      "titleEn": "Siri ChatGPT Extension (OpenAI — avoid HK/CN nodes)",
      "scenarios": [
        "chatgpt_extension"
      ],
      "rules": [
        {
          "type": "DOMAIN-SUFFIX",
          "value": "openai.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "chatgpt.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "oaistatic.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "oaiusercontent.com"
        }
      ]
    },
    {
      "id": "media_suite",
      "title": "Apple TV+ / Books / Podcasts / Music",
      "titleJa": "Apple TV+ / Books / Podcasts / Music",
      "titleEn": "Apple TV+ / Books / Podcasts / Music",
      "scenarios": [
        "media_suite"
      ],
      "rules": [
        {
          "type": "DOMAIN-SUFFIX",
          "value": "tv.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "uts-api.itunes.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "books.apple.com"
        },
        {
          "type": "DOMAIN-SUFFIX",
          "value": "podcasts.apple.com"
        }
      ]
    }
  ],
  "aiProcesses": [
    "assistantd",
    "Siri",
    "SiriPreferenceExtension",
    "BlackPowderInferenceExtension",
    "generativeexperiencesd",
    "modelmanagerd"
  ],
  "mihomoFakeIPFilter": [
    "+.cdn-apple.com",
    "+.apple-relay.apple.com",
    "+.apple-relay.cloudflare.com",
    "+.apple-relay.fastly-edge.com",
    "+.apple-relay.mask.apple-dns.net",
    "cp4.cloudflare.com",
    "+.mask.icloud.com",
    "guzzoni.apple.com",
    "+.smoot.apple.com"
  ]
};
if (typeof globalThis !== 'undefined') {
  globalThis.MAC_OVERSEAS_RULES = MAC_OVERSEAS_RULES;
  globalThis.MAC_OVERSEAS_RULES_SHA256 = MAC_OVERSEAS_RULES_SHA256;
}
