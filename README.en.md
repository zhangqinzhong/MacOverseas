# MacOverseas Clean 1.3.4

[简体中文](README.md) · [日本語](README.ja.md) · [Changes](CHANGELOG.md)

MacOverseas checks regional settings on macOS 13 and later. It covers Apple Intelligence, the ChatGPT extension, Siri model selection, Apple News, Maps, Spotlight and Weather, iCloud Private Relay, and media services. Use **Restore** in the toolbar to revert changes. The three interface languages are Simplified Chinese, Japanese and English.

## Local checks and network access

Startup and **Local check** read local settings only. In **Network**, press **Start check** to run the Apple service checks. The optional ChatGPT check is preselected when opened from ChatGPT. No automatic IP scoring, direct comparison or report upload is performed.

The Apple check uses HTTPS GET on `gspe1-ssl.ls.apple.com/pep/gcc` and HEAD on `gs-loc.apple.com`, `gspe19-ssl.ls.apple.com`, `gspe21-ssl.ls.apple.com`, `guzzoni.apple.com`, `apple-relay.cloudflare.com`, `apple-relay.fastly-edge.com`, `mask-api.icloud.com` and `updates.cdn-apple.com`. The optional check uses GET on `chatgpt.com/cdn-cgi/trace` and reads the country code only. These checks use system proxy settings and ephemeral sessions. They do not follow redirects. Fake-IP detection uses system DNS for three of the same hosts. Services see your exit IP. DNS resolvers see queried names.

Review troubleshooting text before copying it. It may include device, OS, region, proxy and model information. The app does not automatically open an AI client, paste or send reports, or write report caches.

### IP reputation

Choose **Network → IP reputation → Check once**. Each click sends a single GET to `https://my.ippure.com/v1/info`. IPPure sees the exit IP for that request. Only the risk score, country code and connection type appear in the window. Closing it discards the result. Local and Apple checks never call IPPure. There is no automatic fallback or report entry.

Lower scores indicate lower estimated risk according to IPPure. Other services may use different proxy routes or rating methods.

## Optional Siri model bridge

On eligible Macs with Apple silicon running macOS 27.3 or later on the Qwen track, choose a provider or a compatible endpoint. Fetching models and testing the API require an explicit click and can incur charges. Remote APIs require HTTPS. Loopback APIs may use HTTP. A different image provider needs its own key.

Enabling the bridge requires administrator approval. It installs a startup service, a scoped local CA and hosts entries for three Qwen-related domains. Other programs accessing those domains on this Mac may be affected. Selected requests and media are sent to the configured providers. Official sign-in uses the Qwen service. DNS lookups can also use public resolvers. [Endpoint details](README.md#siri-使用任何模型)

Keys are stored in plaintext in the root-only service configuration at `/Library/Application Support/MacOverseas/QwenBridge/config.json` after activation or save. The app keeps no second user-level key cache. Use **Restore** to stop and remove the bridge. Quitting the app will leave any authorized service running.

## Region extension and backups

Ordinary checks need no administrator approval. Location backups are shared with MacGPS under `/var/db/mac-location-preferences-probe/`. Installing the optional RegionSpoof extension requires reduced startup security and a change to SIP's kext signing policy. It runs in the kernel at startup. Back up your Mac first. Remove the extension before deleting the app, then restore the original security settings in Recovery. Replacing an app bundle alone does not change installed services.

## Build

Use Xcode with macOS SDK kernel headers and Python 3. Build and package from the repository root.

```bash
bash build.sh
SKIP_DMG_LAYOUT=1 bash Tools/package.sh
```

The app and both helpers are Universal 2. RegionSpoof is compiled from local arm64e sources. These builds are ad-hoc signed and have no Apple notarization.

Based on [MacOverseas](https://github.com/yushu-ing/MacOverseas/tree/c08550857c9dd12216ca6c79bddf7ff95fe914d0). [GPL-3.0](LICENSE) · [Legacy MIT notice](LICENSE-MIT.txt) · [QwenBridge attribution](Helper/NOTICE-QwenBridge.txt) · [RegionSpoof Apache-2.0 license](Vendor/enableMacosAI/LICENSE) · [Modifications](Vendor/enableMacosAI/NOTICE.txt)
