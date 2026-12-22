# Mac外区伴侣 · 纯净版 1.3.4

[English](README.en.md) · [日本語](README.ja.md) · [场景指南](docs/index.html) · [更新记录](CHANGELOG.md)

macOS 13 及以上的本机检查与地区设置工具。支持 Apple 智能、ChatGPT 扩展、Apple News、国际版地图、聚焦与天气、iCloud+ 私密代理、TV 与媒体，以及 Siri 多模型桥接。Apple 智能和 ChatGPT 扩展需要 Apple 芯片及匹配的系统版本。实际可用性还取决于账号、网络和服务端资格。

## 使用

主界面提供八个入口。右上角可切换中文、日语和英语。安全回退在顶栏，可还原定位、撤销地区修改、停用桥接或卸载区码扩展。

- 打开应用会读取本机系统、地区、代理和资格状态。点「本机检查」可以刷新，旧的联网结果会被清空。「待联网检测」表示尚无检测结果。
- 「定位」提供预设地点。定位备份与 MacGPS 共用 `/var/db/mac-location-preferences-probe/`。切换之前请确认备份可用。
- 需要排障时，先查看报告，再决定是否复制。报告可能包含机型、系统版本、账号地区、代理软件和资格状态。应用不会自动粘贴、传给网页或写入报告缓存。复制后请留意通用剪贴板和剪贴板管理器。升级不会删除旧版已有的缓存。
- 安装包沿用 `Mac外区伴侣.app` 和 `com.chuupiaye.macoverseas`。与原版共用偏好设置，在同一路径安装会替换原版。更换应用文件不会卸载已安装的驱动或开机项。

Apple News 要求网络出口和系统地区在服务支持范围内。代理规则包含 `gateway.icloud.com` 和 News API 域名。规则仅供手动导入，不会自动改动你的代理配置。

## 网络与隐私

启动、返回应用及本机复查均不发起应用内网络检测。只有在「网络检测」中按「开始检测」才运行一次。常规检测访问下表前四行共 9 个地址。ChatGPT 单独选择，从 ChatGPT 场景进入时会预选，仍需确认开始。

| 用途 | 方法 | HTTPS 目标 |
| --- | --- | --- |
| Apple 识别的出口地区 | GET | `gspe1-ssl.ls.apple.com/pep/gcc` |
| 定位服务证书、国际地图 | HEAD | `gs-loc.apple.com`、`gspe19-ssl.ls.apple.com`、`gspe21-ssl.ls.apple.com` |
| Siri 与 PCC 中继 | HEAD | `guzzoni.apple.com`、`apple-relay.cloudflare.com`、`apple-relay.fastly-edge.com` |
| 私密代理、模型下载 | HEAD | `mask-api.icloud.com`、`updates.cdn-apple.com` |
| 可选的 ChatGPT 出口地区 | GET | `chatgpt.com/cdn-cgi/trace`，仅解析地区码 |

检测使用系统代理设置和临时会话，不跟随 HTTP 重定向，不保存 Cookie 或凭据，不上传报告。Fake-IP 判断会调用系统 DNS 解析表内的 Siri、Cloudflare 中继和模型下载域名。网络服务可看到出口 IP，DNS 服务可看到查询的域名。常规检测不查询 IP 评分，也不额外发起绕过系统代理的直连对照请求。macOS 系统服务和用户另行打开的软件各自管理网络访问。

### IP 纯净度

在「网络检测」中点「IP 纯净度」，再点「查询一次」。每次只向 [IPPure](https://ippure.com/MyIP-Info-API) 的 `https://my.ippure.com/v1/info` 发送一次 GET。服务商会看到这次请求的出口 IP。界面仅显示风险分、地区码和住宅网络分类，关闭后清除结果。不会写入报告、自动重试或改用其他评分服务。

分数越低，IPPure 评估的风险越小。分流规则可能让不同网站使用不同的出口，因此评分不能代表 Claude、ChatGPT 或 Apple 的实际判定。

## Siri 使用任何模型

在支持千问的 macOS 27.3 及以上 Apple 芯片 Mac 上，可选择 OpenAI、Claude、Gemini、Grok、DeepSeek 或自定义兼容接口。模型桥接仅接管所选功能，不等同于取得全部 Apple 智能资格。旧系统可以继续使用原有定位、资格检查和回退功能。

**默认关闭。** 打开设置或输入密钥不发请求。点击刷新模型或测试连通会访问所选接口，可能产生 API 费用。模型服务域名包括 `api.openai.com`、`api.anthropic.com`、`generativelanguage.googleapis.com`、`api.x.ai`、`api.deepseek.com`，或自行填写的服务地址。远程接口要求 HTTPS，回环地址可使用 HTTP。

- 确认并授权后，桥接会注册后台服务，修改 `/etc/hosts`，信任本地限定 CA，在本机回环地址监听 443 端口。涉及 `prod-yabuli.qianwen.com`、`oauth2-open.qianwen.com`、`yabuli-sh-prod.oss-cn-shanghai.aliyuncs.com`。启用期间，同一台 Mac 上访问这些域名的其他程序也会受影响。
- 开启的对话、写作、视觉或绘图功能会把对应的文字、图像等内容发送给选择的模型服务。模型服务与官方登录有各自的数据处理政策。官方登录和透传还会连接相关千问服务，域名解析可能使用系统 DNS 或公共 DNS（223.5.5.5、119.29.29.29、1.1.1.1）。
- 服务配置包含明文密钥，保存在本机 `/Library/Application Support/MacOverseas/QwenBridge/config.json`，权限为 root 专用的 0600。应用不在用户目录额外保存密钥。更换接口后不会继承旧密钥。使用其他绘图服务时请单独填写绘图密钥。
- 在「安全回退」中停用桥接并清理配置、信任和域名映射，再删除应用。退出窗口不会停止已经授权的后台服务。

## 内核扩展与回退

**普通体检无需管理员权限。** 位置修改、恢复备份、资格刷新及驱动操作会请求授权。仅在需要修改国行机型区码的场景考虑 RegionSpoof。驱动在内核中把 `region-info` 和 `country-of-origin` 设为 `LL/A` 和 `USA`。安装脚本还会配置开机加载，并在发现相关 AMFI 绕过参数时尝试清理。安装与本地编译是独立操作。

此路径涉及降低启动安全性和调整 SIP 中的内核扩展签名限制，可能影响系统稳定性和 iOS App 的运行。请先备份。卸载应用前，按需在「安全回退」中恢复位置、卸载扩展，按提示重启，再在恢复环境中手动恢复原来的安全设置。参见 [Apple 内核扩展安全说明](https://support.apple.com/zh-cn/guide/security/sec8e454101b/web)。

## 从源码构建

需要 macOS、Xcode、含 Kernel.framework 头文件的 macOS SDK 和 Python 3。在仓库根目录运行以下命令。

```bash
bash build.sh
SKIP_DMG_LAYOUT=1 bash Tools/package.sh
```

应用、定位助手和模型桥接助手均为 Universal 2，RegionSpoof 仅为 arm64e。构建从随仓库提供的源码编译驱动，校验随包助手和驱动文件的 SHA-256，无需下载预编译驱动，不执行安装或加载。产物在 `dist/` 下，采用本机临时签名（Ad-hoc），未经 Apple 公证。可在安装包目录用 `shasum -a 256 -c MacOverseas-Clean-1.3.4-SHA256.txt` 核对文件。

## 来源与许可

本版基于 [MacOverseas 1.3.4](https://github.com/yushu-ing/MacOverseas/tree/c08550857c9dd12216ca6c79bddf7ff95fe914d0)，按 [GPL-3.0](LICENSE) 分发。保留 [旧版 MIT 声明](LICENSE-MIT.txt) 和 [桥接组件致谢](Helper/NOTICE-QwenBridge.txt)。与 [MacGPS](https://github.com/chuupiAye/macgps) 兼容。内核扩展源码与 [SkyBlue997/enableMacosAI 的固定版本](https://github.com/SkyBlue997/enableMacosAI/tree/b4c0807803e3b4b5358e4d8ec8b82273a3213998/src) 一致，组件遵循 [Apache-2.0](Vendor/enableMacosAI/LICENSE)。安装脚本沿用 MacOverseas 的适配，详见 [NOTICE](Vendor/enableMacosAI/NOTICE.txt)。
