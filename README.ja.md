# MacOverseas クリーン版 1.3.4

[简体中文](README.md) · [English](README.en.md) · [変更履歴](CHANGELOG.md)

macOS 13 以降で使える地域設定と診断のためのアプリです。Apple Intelligence、ChatGPT 拡張、Apple News、海外版マップ、Spotlight と天気、iCloud+ プライベートリレー、TV とメディア、安全な復元に対応します。Apple Intelligence と ChatGPT 拡張には Apple シリコンと対応 OS が必要です。実際の利用可否はアカウント、回線、サービス側の判定にも依存します。

## 診断とプライバシー

起動時、アプリへの復帰時、本体の再確認時はローカル情報だけを確認します。回線未診断は接続失敗を意味しません。回線診断で「診断を開始」を押すと、その回だけ次の 9 件に HTTPS で接続します。

- 地域判定は `gspe1-ssl.ls.apple.com/pep/gcc` への GET です。
- 位置情報とマップの確認に `gs-loc.apple.com`、`gspe19-ssl.ls.apple.com`、`gspe21-ssl.ls.apple.com` へ HEAD を送ります。
- Siri、PCC、プライベートリレー、モデル配信の確認に `guzzoni.apple.com`、`apple-relay.cloudflare.com`、`apple-relay.fastly-edge.com`、`mask-api.icloud.com`、`updates.cdn-apple.com` へ HEAD を送ります。
- ChatGPT の診断を選んだ場合のみ `chatgpt.com/cdn-cgi/trace` に GET を追加し、地域コードだけを読み取ります。ChatGPT の画面からは選択済みになります。開始前にキャンセルできます。

システムのプロキシ設定と一時セッションを使用します。HTTP リダイレクトを追跡せず、Cookie や認証情報を保存しません。Fake-IP 判定では上記の Siri、Cloudflare 中継、モデル配信のドメインをシステム DNS で照会します。接続先には出口 IP、DNS には照会名が伝わります。OS や別のアプリの通信はそれぞれの設定に従います。

診断文はプレビューしてから手動でコピーできます。機種、OS、アカウントの地域、プロキシ名などを共有してよいか確認してください。自動送信、自動貼り付け、診断ファイルの自動保存は行いません。旧版のキャッシュは消去されません。

### IP リスク

「回線診断」→「IP リスク」→「今回のみ照会」を選ぶと、`https://my.ippure.com/v1/info` に GET リクエストを 1 回送信します。IPPure には接続元 IP が伝わります。表示項目はリスク値、地域コード、回線種別のみです。画面を閉じると結果は消え、診断レポートには残りません。通常の診断での自動照会や他社への再照会はありません。

数値が低いほど IPPure の推定リスクは低くなります。サービスごとに通信経路や判定が異なる場合があります。

## Siri のモデル選択

中国本土向けの Qwen に対応する macOS 27.3 以降の Apple シリコン Mac で利用できます。通常の診断では無効です。キーの入力だけでは通信しません。モデルの更新と接続テストでは指定した API にアクセスします。

有効化を承認すると、ローカル証明書、hosts の変更、バックグラウンドサービスを利用し、対象のテキストや画像を選択した API に送信します。設定ファイルにはキーが平文で保存され、root のみ読み書きできます。ユーザー用の別のキーキャッシュは作成しません。画像サービスが異なる場合は専用のキーが必要です。削除前に上部の「安全な復元」で停止・削除してください。[接続先と保存場所の一覧](README.md#siri-使用任何模型)

## インストールと復元

アプリ名と識別子は従来版と同じです。同じ場所にインストールすると従来版を置き換え、設定を引き継ぎます。既存のドライバはそのまま残ります。位置情報のバックアップは MacGPS と共通の `/var/db/mac-location-preferences-probe/` です。

通常の診断には管理者権限は不要です。中国本土向けモデルの地域を LL/A に変更する RegionSpoof は、起動時にカーネル権限で動作します。導入には起動セキュリティと SIP の署名制限の変更が伴います。システムの安定性や iOS アプリの動作に影響が出る可能性があります。事前にバックアップし、削除時はアプリから位置情報を復元して拡張を削除した後、再起動し、復旧環境で元のセキュリティ設定に戻してください。

## ビルド

Xcode、Kernel.framework のヘッダを含む macOS SDK、Python 3 が必要です。

```bash
bash build.sh
SKIP_DMG_LAYOUT=1 bash Tools/package.sh
```

アプリと両ヘルパーは Universal 2、カーネル拡張は arm64e です。拡張は同梱ソースからコンパイルします。ビルド中にインストールや読み込みは行いません。成果物は `dist/` 配下に出力されます。Ad-hoc 署名で Apple の公証は受けていません。

[原作 MacOverseas](https://github.com/yushu-ing/MacOverseas) は [GPL-3.0](LICENSE)（[旧版の MIT 表示](LICENSE-MIT.txt)、[Qwen のクレジット](Helper/NOTICE-QwenBridge.txt)）、[enableMacosAI](https://github.com/SkyBlue997/enableMacosAI/tree/b4c0807803e3b4b5358e4d8ec8b82273a3213998/src) は [Apache-2.0](Vendor/enableMacosAI/LICENSE) です。[変更点とクレジット](Vendor/enableMacosAI/NOTICE.txt)
