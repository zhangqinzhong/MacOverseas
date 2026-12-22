# Changelog

All notable changes to **Mac外区伴侣（MacOverseas）** are documented in this file.

## 纯净版 1.3.4 (13) · 2026-12-22

- 「网络检测」新增可单独使用的 IP 纯净度查询。点击「查询一次」才连接 IPPure，结果不进入报告。
- 新增按功能预览和复制代理规则。补齐 ChatGPT 登录资源和 iCloud 私密代理规则，改进对 Apple 中继、证书异常和 TUN 的判断。
- 国行机型可以比较 Siri 桥接和海外版 Apple 智能两条路线。检查通过后可打开对应应用，恢复模式引导增加返回桥接的入口。
- 改进桥接服务的 hosts 文件写入、跨站请求过滤、图片下载限制、断连与流式输出处理。修改中转地址时清空旧密钥。
- 保留默认离线、报告手动复制、内核扩展源码构建和回退功能。

## 纯净版 1.3.0 (9) · 2026-12-19

- 增加英文界面，修复日区地区覆盖、语言优先级和切换语言后的诊断显示。
- 增加 macOS 27.3 及以上适用机型的 Siri 多模型桥接。安全回退移至顶栏。
- 模型列表改为手动获取。取消用户目录中的密钥副本，隔离不同服务的密钥，并在授权前显示接收数据的域名。
- 改进 Apple News 出口地区检查、分流规则、国行资格缓存识别及文件锁定错误提示。
- 保留默认离线检测、排障预览、驱动源码编译与文件校验。随上游切换至 GPL-3.0。

## 纯净版 1.2.0 (5) · 2026-12-18

- 保留八个场景、代理分流规则、定位备份及安全回退。
- 启动和刷新只检查本机。网络检测须单独确认，ChatGPT 可单独选择。移除第三方 IP 评分、额外直连比对和推广入口。
- 排障文本可预览、手动复制，取消自动打开 AI 客户端、粘贴和缓存文件。
- 从随仓库提供的源码构建 RegionSpoof，无需预编译扩展。安装前提示内核权限、开机加载和安全设置恢复要求。

---

## 上游历史记录 · 2026-12-18（以下内容不代表纯净版现状）

### 更新内容
- **移除首次启动的阻塞式 Star 引导弹窗（响应 Issue #5）**：
  - 首次打开 App 不再弹出「欢迎使用 · 先测一下 GitHub / 打开 GitHub 验网并点 Star」阻塞弹窗，启动即零遮挡直达 8 大场景体检启动台并静默完成后台网络检测。
  - 保留「Apple 智能解锁成功（`aiUnlocked`）」与「8 大场景全解锁（`allUnlocked`）」两次里程碑轻量致谢弹窗，以及顶栏「给作者鼓励」和菜单项常驻手动入口。

### 修改内容
- `Sources/LaunchpadLogic.swift`：从 `StarPromptContext` 移除 `.onboardingNetworkCheck`，从 `StarPromptFlags` 与 `StarPromptCoordinator` 移除 `seenOnboarding` / `shouldShowOnboarding`。
- `Sources/main.swift`：移除 `applicationDidFinishLaunching` 首次启动弹窗调用、`seenOnboardingStarKey`、`refreshAll(preserveOverlay:)` 冗余参数及 `showStarSupportModal` 中的首次引导分支，启动直接执行 `refreshAll()` 与后台 `probeGitHubConnectivity()`。
- `Tests/LaunchpadTests.swift`：移除首次引导弹窗测试，新增首屏零弹窗阻塞断言与 `.allUnlocked` / `.manualSupport` GitHub 连通徽章回归验证。

### 原因与踩坑
- 响应 GitHub Issue #5 用户真实反馈：软件涉及系统提权与 `kext`，首次打开尚未交付任何体检价值就先用阻塞弹窗求 Star 容易引起反感；移除首屏拦截、改为仅在真正完成功能解锁后再轻量致谢，既符合开源工具克制审美，也避免无谓消耗用户信任。

### 验证方式
- `bash build.sh /tmp/MacOverseas-pr6-verify.app && rm -rf /tmp/MacOverseas-pr6-verify.app`：0 警告通过，19/19 `CompanionCore` 与 Swift↔JS 逐字节一致性单测、Launchpad UI（含首屏零弹窗、`aiUnlocked`/`allUnlocked`/`manualSupport` 弹窗及双语布局）单测、Universal 2（`x86_64` + `arm64`）编译及严格 Ad-hoc 验签全部通过。

## [v1.2.0] - 2026-12-18

### 更新内容
- **正式发布 `v1.2.0`（build `4`，Universal 2 DMG + ZIP + SHA-256，聚合全套原生日语、顶栏「中/日」一键切换、跨区定位整理与 Issue #1 / #2 修复）**：
  - 升级版本号至 `v1.2.0`（`CFBundleVersion=4`），同步刷新 `README.md`、`README.ja.md`、首页蓝底下载按钮图（`assets/btn-download.png`）、中/日双语主界面头图（`assets/preview-home.png`、`assets/preview-home-ja.png`）与内置版本号常量（`Sources/NetworkProber.swift`）。
- **全套原生日语支持 + 顶栏独立「中/日」一键语言切换胶囊**：
  - 新增纯 Foundation 轻量多语言引擎（`Sources/Localization.swift`）及 `zh-Hans.lproj` / `ja.lproj` Bundle 本地化声明，默认自动跟随 macOS 系统语言（日语系统自动显示日本語）。
  - 在主窗口顶栏「给作者鼓励」与「更多 (`…`)」之间新增独立原生 Liquid Glass **「中/日」** 胶囊按钮（带 `globe` 地球图标）：**左键单击即刻免重启热切简体中文 ↔ 日本語** 并弹出 HUD 反馈，**右键单击**弹出完整三项语言菜单（跟随系统 / 简体中文 / 日本語），原「更多 (`…`)」与菜单栏「操作」入口同步保留。
  - 主窗口宽度由 `632×396` 微扩至 `700×396`，对称重排 6 枚顶栏胶囊（统一 `6px` 间距、左侧 `88px` 红绿灯安全区、右侧 `14px` 留白，纯净度胶囊放宽至 `150px` 保障 `纯净度 100 · 极纯净` 零截断）与 8 枚功能瓷砖（`28px` 左右对称边距、单砖宽 `152px`）。
  - 全量完成主启动台、8 枚功能瓷砖、顶栏 6 枚液态玻璃胶囊、网络纯净度 6 维体检弹窗、Apple CDN 提速弹窗、安全回退弹窗、恢复模式引导、MacGPS 联动卡片、四渠道问题反馈弹窗、Star 引导弹窗、关于弹窗、脱敏体检报告与全部多 AI 接管提示词的自然地道日语本地化；保持 `ProxyRuleGenerator` 规则输出与 `docs/engine.js` 逐字节一致。
  - 修复 `ScenarioEvaluator` 中 Apple 智能语言检测把非英文语言（如 `ja-JP`）硬编码显示为「中文」的问题，原生准确识别 macOS 15.4+ 日语/中文资格及 macOS 15.1–15.3 门禁提示。
- **项目主页、关于弹窗与文档定位统一整理**：
  - 新增完整日文项目主页 [`README.ja.md`](README.ja.md)，在 [`README.md`](README.md) 顶部添加「简体中文 · 日本語」切换入口与多语言徽章。
  - 统一将中/日主页、GitHub 仓库简介、App 内「关于」弹窗与 `AGENTS.md` 定位由「专为中国大陆」调整为面向多地区用户的「原生 macOS 跨区 Apple 生态体检与解锁启动台」。
  - 在中/日主页首屏、8 大场景表与上手步骤显式注明 **Siri AI / Apple 智能与 ChatGPT 扩展仅支持 Apple Silicon（M 系列），Intel 芯片无法解锁、仅支持其余 6 项免 SIP 外区功能**。
- **修复 Issue #1（[#3](https://github.com/yushu-ing/MacOverseas/pull/3)）：旧方案 `eligibility.plist` `uchg` 只读锁自动检测与一键解锁刷新（中/日双语）**：
  - 零 `sudo` 只读体检新增 `LocalSystemInspector.inspectEligibilityLockedFiles()`，使用 `lstat` 仅检测官方 6 个固定资格文件路径（拒绝符号链接）的 `uchg` / `schg` 锁并输出至脱敏体检报告 `EligibilityLocks`。
  - 在 `Vendor/enableMacosAI/install.sh` 新增严格白名单 `unlock-refresh` 子命令，在启动台 `ai.step1` 与刷新撞锁弹窗中提供「一键解锁旧锁并刷新资格」与可复制终端解锁命令（清晰区分 `uchg` 与受 SIP 保护的 `schg`，无锁用户零 UI 干扰）。
- **修复 Issue #2（[#4](https://github.com/yushu-ing/MacOverseas/pull/4)）：外置硬盘启动 `EXTERNAL_BOOT_DRIVE` 中文/日文识别拦截与旧版 LaunchDaemon 状态兼容**：
  - `EligibilitySnapshot` 新增 `isExternalBootDriveBlocked`，将外置启动盘场景下的 Apple 智能与 ChatGPT 扩展直接标为「暂不支持」并明示系 Apple 官方策略限制（与 kext 无关、需从内置硬盘启动，Apple News/地图等仍免 SIP 可用），彻底避免反复无效点刷新。
  - `install.sh status` 兼容识别旧版 `/usr/local/bin/region-kext-load.sh` LaunchDaemon 路径（改黄字迁移提示，不再误报红字缺失），`do_refresh` 未达 `GREYMATTER=4` 时直接透出 `= 2` 拦截项供 `RegionSpoofParser` 精准解释。
- **升级 Loop 通知脚本支持飞书邮箱 SMTP 后台直发（`mode="smtp"`）**：在 `Tools/loop/notify_feishu.py` 新增标准 `smtplib` SSL/STARTTLS 邮件直发能力（默认适配飞书邮箱 `smtp.feishu.cn:465`，自动生成 `text/plain` + 苹果清爽风格 HTML 双版本邮件），并保留飞书 Webhook、`feishu-mcp` 与本地降级队列兼容；同步更新 `Tools/loop/README.md` 与 `AGENTS.md` 通知口径，邮箱凭据严格以 `0600` 权限存放在仓库外本机私有目录 `~/.yushu/macoverseas-loop/`。

### 修改内容
- `Info.plist`、`Sources/NetworkProber.swift`、`assets/btn-download.png`、`assets/preview-home.png`、`assets/preview-home-ja.png`（新增）、`README.md`、`README.ja.md`、`AGENTS.md`、`.agent/LESSONS.md`、`CHANGELOG.md`：统一升版至 `v1.2.0`（build `4`）、刷新双语主页头图与定位说明、更新窗体基准与错题本 `L-002`。
- `Sources/Localization.swift`（新增）、`Resources/zh-Hans.lproj/InfoPlist.strings`（新增）、`Resources/ja.lproj/InfoPlist.strings`（新增）、`build.sh`：多语言状态管理、系统语言跟随与热切换、`CFBundleLocalizations` 声明及 `.lproj` 打包接入。
- `Sources/CompanionCore.swift`、`Sources/NetworkProber.swift`、`Sources/BuiltInEngines.swift`、`Sources/AIHandoff.swift`、`Sources/LaunchpadLogic.swift`、`Sources/LaunchpadViews.swift`、`Sources/main.swift`：全量日语 UI/文案/提示词本地化、顶栏「中/日」一键切换胶囊与右键菜单、`700×396` 对称布局、关于弹窗跨区文案同步、`ja-JP` Apple 智能检测修复，以及 PR #3（#1 `uchg` 锁解锁刷新）与 PR #4（#2 `EXTERNAL_BOOT_DRIVE` 识别与旧 LaunchDaemon 兼容）。
- `Vendor/enableMacosAI/install.sh`：新增受控白名单 `unlock-refresh` 子命令、兼容旧版 `/usr/local/bin` LaunchDaemon 状态识别并直接输出 `= 2` 拦截项。
- `Tests/main.swift`、`Tests/LaunchpadTests.swift`：补齐 19 项核心单测（日语解析/`ja-JP` 资格、`uchg` 锁与 `EXTERNAL_BOOT_DRIVE` 双语回归）及 UI 单测（顶栏「中/日」一键双向点击热切、右键 3 项菜单、中/日双语 6 胶囊零重叠与像素级零截断校验、日语弹窗回归）。
- `Tools/loop/notify_feishu.py`、`Tools/loop/README.md`：新增 `mode="smtp"` 飞书邮箱 SMTP 后台直发与自动降级本地队列。

### 原因与踩坑
- 此前 `632px` 顶栏 5 枚胶囊净宽已达 `489px`，直接塞入第 6 枚「中/日」胶囊会挤压间距并触发截断；将主窗体微扩至 `700×396` 后，6 枚顶栏胶囊与下方 4×2 瓷砖网格同步实现左右对称留白与零截断，且老用户持久化窗体尺寸会在启动时自动迁移纠偏（同步记录至 `.agent/LESSONS.md` `L-002`）。
- 离线渲染中/日文界面截图核验时，提前捕获并修复了多处日语排版截断与语义重复，并将 `AIAssistantCatalog` 改为计算属性以支持免重启热切全部 AI 入口文案。
- 维护者确认采用飞书邮箱接收 Loop 通知；直连 `smtp.feishu.cn:465`（SSL）在后台定时任务中稳定无浏览器抢焦干扰。

### 验证方式
- `bash Tools/package.sh`（`v1.2.0` build `4` 正式打包）：0 警告通过，19/19 `CompanionCore` 与 Swift↔JS 逐字节一致性单测、Launchpad UI 顶栏「中/日」一键热切/右键菜单/双语 6 胶囊零重叠零截断/SHA-256 回归测试、Universal 2（`x86_64` + `arm64`）编译、严格 Ad-hoc 验签、`plutil -lint`、`hdiutil verify` DMG 完整性校验及 GitHub Release `v1.2.0` 3 份附件（`.dmg`/`.zip`/`SHA256.txt`）上传核对全部通过；中/日文主界面头图人工逐像素核验无误。
- `python3 -m py_compile Tools/loop/notify_feishu.py` 与 `python3 Tools/loop/notify_feishu.py --test` 经 `smtp.feishu.cn:465` 实发测试邮件通过，本机私有配置文件权限核验为 `0600`、未被 Git 追踪。

## [Unreleased] - 2026-12-17

### 更新内容
- **暂时下架 GitHub 主页的微信公众号教程入口卡片与文章外链**：因对应公众号教程文章已删除，已从 `README.md` 顶部、快捷导航与「怎么用」章节移除全部失效外链及 `assets/card-tutorial.png`，待后续补发新教程链接后再恢复挂入。
- **搭建对标 Magpie 的「3 条半自动维护 Loop + 3 项底座」工程基础设施**：在仓库新增 `AGENTS.md`（沉淀原生 Liquid Glass 极简审美、8 大场景边界、提权/SHA-256/脱敏安全红线、初期保守半自动禁令与三振升规规则）、`.agent/LESSONS.md`（技术错题本与 3 天不同日期复发自动升规机制）及 `Tools/loop/` 零 Token 增量采集与通知脚本（GitHub Issues/PR + 人工投喂箱增量检查、X `@xiaoyuboi` 主题帖回复与抗 429 单次合并搜索采集、飞书卡片/本地队列双模式通知）。
- **GitHub 主页首屏新增微信公众号保姆级教程入口卡片（`assets/card-tutorial.png`）**：针对小红书等不方便放外链的平台引流场景，在顶部下载按钮正下方放置高辨识度珠光液态玻璃教程卡片（由 GPT-6.3 Astra Ultra 设计，1728×474 @3x 透明圆角），点击直达微信公众号「小宇黑科技」文章《免费开源！国行 Mac 限制功能一键全开：Siri AI 接入 ChatGPT 保姆级教程》，并同步在顶栏快捷导航与「怎么用」开头补充直达链接。
- **App 图标定稿换新为 `01-Opal`（珠光白液态玻璃解锁图标）**：采用珠光白连续曲率 squircle 底 + 透明玻璃渐变虹彩解锁锁头，精准契合「外区生态解锁 + Apple Intelligence 光晕 + 原生 Liquid Glass」主题；同步更新 GitHub 主页 README 图标（`assets/icon.png`）、`AppIcon.icns`、`Tools/AppIcon.svg`、`Tools/AppIcon-1024.png`、`docs/favicon.svg`、`docs/apple-touch-icon.png`，并重新编译打包替换 `v1.1.0` Release 中的 `.dmg` / `.zip` / `SHA256.txt`。
- **新增标准 macOS `.dmg` 镜像安装包（DMG + ZIP 双发），并将 README 顶部一键下载按钮直连 `.dmg`**：升级 `Tools/package.sh` 在单次构建中同时产出 `MacOverseas-1.1.0-macOS-Universal.dmg`（内置 `Applications` 快捷方式、卷图标与 Finder 拖放窗口布局）、`MacOverseas-1.1.0-macOS-Universal.zip` 与合并 `MacOverseas-1.1.0-SHA256.txt`；同步上传至 `v1.1.0` Release，将 README 顶部主视觉蓝色按钮直指 `MacOverseas-1.1.0-macOS-Universal.dmg` 并在导航栏保留「全部版本 / ZIP」入口。
- **正式发布 GitHub Release `v1.1.0`（含 Universal 2 发行包与 SHA-256 校验文件）**：在 `yushu-ing/MacOverseas` 发布首个 `v1.1.0`（`Latest`）Release，修复点击 README 顶部「下载最新版本」按钮跳转 `/releases` 时提示「There aren't any releases here」的问题；私有仓库本身完整支持 Release，因此保持仓库 `Private` 未提前对外公开。
- **App 图标全面换新为「跨洋定位」简洁科技风（暂定版）**：深夜蓝 `#0D1B32` 渐变 squircle 底 + 海洋蓝 `#1198FF` / 薄荷绿 `#3BE0B8` 亚太地球 + 白色圆角定位箭头指向海外，直接呼应顶栏 MacGPS 定位与「外区/海外」语义，与 App 内部深色 Liquid Glass + 系统蓝界面风格统一。
- 同步替换 GitHub 主页 README 图标（`assets/icon.png`）、`docs/favicon.svg` 与 `docs/apple-touch-icon.png`。

### 修改内容
- `AGENTS.md`（新增）：产品品味、共享规则与高危提权安全红线、外部 PR 实测门禁、初期半自动放权边界与三振升规永久门禁章节。
- `.agent/LESSONS.md`（新增）：仓库级技术错题本，预录 4 条真实历史与运维踩坑观察项（`L-001`～`L-004`）。
- `Tools/loop/fetch_github_delta.py`、`Tools/loop/fetch_x_delta.py`、`Tools/loop/notify_feishu.py`、`Tools/loop/README.md`（新增）：零 Token 增量采集（`check`/`ack` 双阶段幂等提交）、防 X 429 限流保护与飞书通知/本地队列脚本；所有运行期游标、草稿、飞书配置与黑名单均隔离存放于本机 `~/.yushu/macoverseas-loop/`，绝不入公开仓库。
- `.gitignore`：补充忽略 `*.dmg` 与 `.loop-state/`。
- GitHub Release `yushu-ing/MacOverseas` tag `v1.1.0`（指向 `732e00d`，附件 `MacOverseas-1.1.0-macOS-Universal.dmg`、`MacOverseas-1.1.0-macOS-Universal.zip`、`MacOverseas-1.1.0-SHA256.txt`）。
- `Tools/package.sh`：升级为单次构建同步产出 Universal 2 `.dmg`（含 `/Applications` 符号链接、卷图标与 Finder 拖放布局，无 GUI 时自动降级）、`.zip` 及合并 `SHA256.txt`。
- `README.md`：顶部主下载按钮直连 `MacOverseas-1.1.0-macOS-Universal.dmg`，快捷导航新增「全部版本 / ZIP」入口，同步更新「怎么用」与源码校验命令。
- `Tools/AppIcon.svg`：替换为新图标手写矢量源文件（渐变 + 模糊滤镜，复用原连续曲率 squircle 路径 100～924）。
- `Tools/AppIcon-1024.png`（新增）：SVG 的 1024×1024 透明主栅格。
- `Tools/make-icon.swift`：由「CoreGraphics 硬编码绘制橙色开关」改为「读取 `AppIcon-1024.png` 高质量缩放出全部 iconset 尺寸并 `iconutil` 打包」，`build.sh` 缺失 `AppIcon.icns` 时不会再生成旧图标。
- `AppIcon.icns`、`assets/icon.png`、`docs/favicon.svg`、`docs/apple-touch-icon.png`、`CHANGELOG.md`。

### 原因与踩坑
- 软件公开开源后预计将持续涌入 GitHub Issue/PR 与 X 社区反馈，建立半自动巡检底座与安全红线可避免 AI 自动改动破坏提权校验或无脑合入未测试 PR；公开仓库与本机私有状态目录物理隔离可彻底杜绝飞书配置、黑名单用户名等敏感运行态误提交。
- 实测发现 `opencli twitter search` 短时间连续请求会立刻触发 X 的 HTTP 429 限流（冷却 15～30 分钟），因此在 `fetch_x_delta.py` 中收敛为「优先拉取 `@xiaoyuboi` 主题帖回复 + 单轮至多 1 次合并搜索 + 35 分钟 429 自动冷却」并记入错题本 `L-004`；同时修正了 `parse_manual_inbox` 误匹配多行 HTML 注释内 `- [ ]` 示例行的问题。
- 此前仓库虽已将 README 按钮指向 `/releases` 并写明 `v1.1.0`，但尚未执行 `Tools/package.sh` 与 `gh release create`，导致点击下载入口时出现空 Release 页。
- GitHub 私有仓库无需转为公开即可创建与下载 Release（仓库成员可直接访问）；待图标定稿与准备对外发布时再切换 Public 即可自动公开已有 Release。
- 老板反馈旧橙色开关图标「和 App 里面不是一个风格、看不出什么意思、不太好看」；新图标由 ChatGPT Astra（Ultra）出 6 款提案后选定第 04 款，后续仍可能在备选中再调整。
- 新 SVG 使用 `feGaussianBlur` 等滤镜，CoreGraphics / NSImage 无法可靠还原，因此仓库同时保留 SVG 源文件与 1024 主 PNG，打包脚本只依赖 PNG，避免引入 `rsvg-convert` 等额外依赖。

### 验证方式
- `python3 -m py_compile Tools/loop/*.py` 语法编译通过；实跑 `fetch_github_delta.py check/ack` 验证注释示例不误触发且游标落盘正常；实跑 `fetch_x_delta.py check --skip-search` 成功拉取 `@xiaoyuboi` 两条 MacOverseas 主题帖 41 条真实回复并输出 Stage 0 信号分类；实测 `notify_feishu.py` 未配置时无报错降级写入本地队列；全量运行 `bash build.sh /tmp/MacOverseas-loop-verify.app` 16 项核心/Swift↔JS 单测、UI/安全引擎单测及 Universal 2 严签全部通过。
- `bash Tools/package.sh` 完整通过 16 项核心与 Swift↔JS 一致性单测、UI/安全引擎单测、Universal 2 编译及 Ad-hoc 验签，产出 `.dmg` 与 `.zip` 双包；`hdiutil verify` 校验 DMG 完整性通过，只读挂载后核验 `.DS_Store`、`Applications -> /Applications`、`codesign --verify --deep --strict --all-architectures` 与 `lipo -info`（`x86_64 arm64`）全部通过。
- `gh release view v1.1.0 -R yushu-ing/MacOverseas` 核对 `Latest` 标签及 3 份附件（`.dmg` / `.zip` / `SHA256.txt`）上传与校验值一致。
- `swift Tools/make-icon.swift AppIcon.icns` 生成成功，`iconutil -c iconset` 解包核对 16～1024 全部 10 个尺寸均带透明通道；人工查看 256 / 32 像素渲染清晰无破图。
- `bash build.sh <临时目录>` 完整编译、测试、签名验签通过，产物 `Contents/Resources/AppIcon.icns` 与仓库文件逐字节一致。

## [Unreleased] - 2026-12-16

### 更新内容
- **原生 App 主界面顶栏与菜单新增「问题反馈」选项及四渠道分级引导弹窗（快捷键 `⌘/`）**：
  - 顶栏新增「问题反馈」液态玻璃胶囊（同步接入「更多」菜单与顶部「操作」菜单栏），窗口微调至 `632×396`（老用户升级自动纠正已存窗体尺寸），为红绿灯与 5 枚顶栏胶囊提供充裕留白且彻底消除「纯净度 100 · 极纯净」截断。
  - 弹窗严格按优先级呈现 4 个反馈渠道：① **首选推荐：GitHub 提交 Issue**（直达 `yushu-ing/MacOverseas/issues/new`，并配套一键「复制脱敏体检报告」）；② **推荐：QQ 频道「小宇黑科技」**（内置裁切后的高清 1:1 二维码 + 一键复制频道号 `XiaoyuBoi001`）；③ **微信公众号**（内置高清二维码，微信扫码关注留言反馈）；④ **X 私信**（`@xiaoyuboi` / `https://x.com/xiaoyuboi`，支持一键打开与复制链接）。两张二维码均采用纯白底圆角瓷砖确保深浅色模式皆可顺畅扫码，并支持点击放大至 `220×220` 大图扫码模式。
- **升级 GitHub 主页顶部「下载最新版本」为主视觉蓝色大按钮（`assets/btn-download.png`）**：将原文本链接替换为 @3x 透明圆角液态玻璃质感主按钮（内置 `v1.1.0 · Universal 2` 胶囊标签），与次级锚点导航分离，一眼定位下载入口。
- **GitHub 项目主页开头新增「问题反馈与交流」三栏入口（公众号 / QQ 频道优先推荐 / X & Issues）**：
  - 顶部徽章栏与快捷导航同步接入 X（`@xiaoyuboi`）与「问题反馈」锚点，Hero 下方开头处以对称三栏卡片并排展示微信公众号二维码、QQ 频道（小宇黑科技 `XiaoyuBoi001`，标注优先推荐）二维码及 X / GitHub Issues 直达按钮。
  - 将两张二维码统一裁切对齐为 512×512 等留白无损 PNG（`assets/qr-wechat.png`、`assets/qr-qq-channel.png`），并通过 Apple Vision 条码识别校验确保扫码准确。
- **精修 GitHub 项目主页（`README.md`），聚焦原生 App 与仓库直达**：
  - 顶部新增居中 Hero 展示区（原生 App 图标、定位标语、平台/版本/许可徽章、快捷锚点导航与「全部已就绪」实机主界面大图），与配套项目 `MacGPS` 保持一致的清爽苹果原生审美。
  - 新增「界面一览」三栏实机画廊（网络纯净度 6 维体检、安全回退与升级准备、顶栏 MacGPS 联动）及醒目 `> [!IMPORTANT]` Gatekeeper 首次放行卡片，同时将权限边界、隐私说明与源码构建整理为按需展开折叠区，主视觉更克制易读。
  - 移除 README 与仓库简介中对独立自建网站（GitHub Pages 网页指南）的依赖与入口引导，全部收敛至 GitHub 项目主页与 Releases。

### 修改内容
- `Resources/qr-qq-channel.png`、`Resources/qr-wechat-mp.jpg`、`build.sh`、`Sources/CompanionCore.swift`、`Sources/LaunchpadViews.swift`、`Sources/main.swift`、`Tests/LaunchpadTests.swift`：内置打包两张反馈二维码（`Contents/Resources/`），新增反馈常量、`FeedbackAssetLoader` / `FeedbackCardView` / `FeedbackQRButton` 组件、顶栏与菜单「问题反馈」入口、四渠道分级弹窗、二维码放大弹窗及自动化回归测试。
- `README.md`、`assets/icon.png`、`assets/btn-download.png`、`assets/preview-home.png`、`assets/preview-purity.png`、`assets/preview-rollback.png`、`assets/preview-macgps.png`、`assets/qr-wechat.png`、`assets/qr-qq-channel.png`、`CHANGELOG.md`。

### 原因与踩坑
- `LaunchActionButton` 使用单色 `paletteColors` 渲染 SF Symbol 时，带镂空的 `.fill` 图标（如 `arrow.up.right.square.fill`）在主色按钮上会被整块填白，改用线性轮廓图标 `arrow.up.right.square` 保持锐利清晰；同时深色模式下二维码外层保持纯白静区底框以保障手机相机瞬时识别。
- 无需额外维护独立网页指南，直接把 GitHub 项目主页装修到位即可承接说明与下载入口；保留仓库内 `docs/` 规则脚本不动，确保 `build.sh` 与 Swift↔JS 一致性单测继续零回归通过。

### 验证方式
- `bash build.sh` 0 警告编译通过，新增二维码 `CIDetectorTypeQRCode` 真解码校验、顶栏 5 枚胶囊防重叠校验、四渠道按钮/脱敏报告复制/频道号复制/X 链接复制与二维码放大返回测试全部通过；离线渲染浅色/深色主界面与反馈弹窗截图人工核验无误，已同步安装至 `/Applications/Mac外区伴侣.app` 并通过 `codesign --verify --deep --strict --all-architectures` 验签。
- 核对 `README.md` 全部本地图片相对路径（`assets/*.png`）均存在且已完成脱敏（无真实 IP/隐私信息），确认 README 零 `github.io` 外链残留，并推送 GitHub 后在真实仓库页验证渲染效果。

## [1.1.0] - 2026-12-16

### 更新内容
- **全套原生 Liquid Glass 丝滑加载与过渡动效升级（告别生硬弹出）**：
  - 统一 `GlassMotion` 原生物理动效引擎（居中 `CATransform3D` 变换不干扰 AppKit 锚点与命中测试，实时响应系统「减少动态效果」设置）：窗口启动轻柔淡入 + 8 宫格按 24ms 波浪依次落位（全程约 0.45s）；体检中瓷砖状态行、浅光晕、顶栏「网络体检中…」与状态胶囊轻缓呼吸；检测完成后按 26ms 波浪依次揭晓结果并平滑缩放状态胶囊宽度；弹窗切换共用底层暗幕防双层闪烁、居中弹簧入场 + 160ms 优雅退场（关闭瞬间即释放背景点击与键盘响应）；修复图标与弹窗缩放锚点偏左下角问题，优化按钮按压回弹与粘贴提示 HUD 滑入衔接。
- **v1.1.0 发版前安全与逻辑全面加固（联合审查 P0 / P1 全部清零）**：
  1. **提权边界与 `enableMacosAI` 供应链加固**：root `LaunchDaemon` 指向路径由用户可写目录 `/usr/local/bin/region-kext-load.sh` 迁至 root-only `/Library/Application Support/MacOverseas/region-kext-load.sh`（启动安装前验证父目录非 symlink 且属 `root`，并清理旧版路径）；`BuiltInRegionSpoofRunner` 放弃从 `/tmp` 做 `cp -R`，改为逐文件按原始字节拷贝 7 项白名单文件（含第 7 项 `RegionSpoof.kext/Contents/_CodeSignature/CodeResources` SHA-256 校验、拒绝 symlink、核验文件数精确为 7）；`osascript` 提权弹窗新增 `with prompt` 中文说明；按 Apache-2.0 第 4(b) 条在 `Vendor/enableMacosAI/NOTICE.txt` 补充改动声明。
  2. **macOS 系统版本 / Beta 门禁与诊断准确度修复**：修复 `isDaemonTrafficRouted` 在中国直连无代理环境下误报绿色通过的缺陷；新增 `osMajorVersion` / `osMinorVersion` / `osBuildVersion` / `isBetaOS` 识别，拦截 `< macOS 15.1`（Apple 智能）与 `< macOS 15.2`（ChatGPT 扩展），明确 macOS `15.1–15.3` 需 English (US)、`15.4+` 支持中文，强制核验 `GREYMATTER == 4` 防止假全绿，并在 Beta 系统显示徽章与升级前先回退提示；修复 Rosetta 下误判 Intel、IPv6 ULA TUN 假告警、`amfi_get_out_of_my_way=0` 误报与 `amfi=0x80` 漏检、大小写重复 HTTP 响应头崩溃、`docs/engine.js` 把 `Apple pep/gcc: unavailable` 误匹配为 `UN`、`NetworkProber` 容灾竞态及新增 `gs-loc.apple.com` 旧版 wloc MITM 探针。
  3. **Apple 模型下载 CDN 安全与代理规则防踩坑**：v1.1.0 彻底移除写死 `updates.cdn-apple.com` 到 `/etc/hosts` 的界面入口与底层提权写入代码（缩减提权面），改为主推永久无副作用的 `DOMAIN-SUFFIX,cdn-apple.com,DIRECT` 直连规则与 AI 自动配置，同时保留旧版 hosts 标记检测与「一键还原临时 CDN 加速」；代理分组名清洗新增过滤 `# / ' / "` 并对 Clash YAML 规则行加单引号包裹，醒目提示把 `PROXY` 替换为订阅真实分组名；精准 `awk` token 过滤清理 `boot-args` 中的 `amfi_get_out_of_my_way` 与 `amfi=0x80`（避免 `xargs` 引号报错与相邻参数漏删，保留用户其他启动参数）；修复分流模式下 Apple 出口为 `CN` 但 Cloudflare 为 `US` 的误绿；地图缓存重置移至后台线程防卡顿；中国大陆直连出口自动隐藏城市、运营商与 ASN 保护隐私。
  4. **文档与网页指南诚实重构**：重写 `README.md`、`docs/index.html` 与 `docs/app.js`，移除不实的「全程免 sudo」表述，在最顶部补齐 macOS 15+ Gatekeeper 首次打开指南（`xattr -dr com.apple.quarantine`、SHA-256 核验与覆盖升级后辅助功能重勾提示）、管理员改动路径清单、Time Machine 备份与风险边界、网络外连与隐私披露。
- **主界面顶栏新增「MacGPS 定位」液态玻璃小胶囊与联动弹窗（快捷键 `⌘L`）**：
  - 与「纯净度」「给作者鼓励」统一 29px 胶囊视觉语言排布在顶栏，点击弹出 MacGPS 配套卡片：自动识别本机是否已装 MacGPS 与版本号，已安装时支持一键「打开 MacGPS 自由选点」与「给 MacGPS 点 Star」，未安装时提供「前往 GitHub 下载 MacGPS」或「先用内置一键切美区定位」，并支持一键复制 `chuupiAye/macgps` 项目链接；同时将原「给作者加 Star」顶栏胶囊收短为「给作者鼓励」（点过后显示「感谢鼓励」），优化顶栏留白。
- **新增三段式「GitHub 验网 + 解锁里程碑」有机点 Star 引导（全程免费用爱发电、零强制、防打扰）**：
  1. **首次启动「GitHub 连通性验网 + 顺手点 Star」引导**：应用首次打开时实时探测 `api.github.com/repos/yushu-ing/MacOverseas`（超时自动回退 `HEAD github.com`）展示毫秒级延迟与 Star 数，说明能顺畅访问 GitHub 是解锁外区功能的最低网络门槛；后台并行完成 8 项体检，可一键「打开 GitHub 验网并点 Star」或点「先直接体检，稍后再说」零门槛进入。
  2. **Apple 智能（Siri AI）完美解锁庆祝弹窗**：仅在真实完成从「未就绪 → 已可用」（支持跨 Mac 重启状态持久化）后触发一次，引导用爱发电点 Star 支持持续更新免费黑科技软件。
  3. **全功能大满贯解锁庆祝弹窗**：本机全部外区功能就绪时触发一次；若与 Siri AI 同时达成，仅弹出大满贯弹窗绝不连环打扰；一旦用户点过任意 Star 按钮，所有自动引导永久静默。
- 将应用内与文档中的项目仓库、点 Star 按钮、GitHub Star 数接口及网页指南地址全部更新为正式仓库 `https://github.com/yushu-ing/MacOverseas`（GitHub API：`https://api.github.com/repos/yushu-ing/MacOverseas`，GitHub Pages：`https://yushu-ing.github.io/MacOverseas/`）。

### 修改内容
- `Vendor/enableMacosAI/com.local.regionkext.plist`、`Vendor/enableMacosAI/install.sh`、`Vendor/enableMacosAI/NOTICE.txt`、`build.sh`、`Sources/BuiltInEngines.swift`：LaunchDaemon 路径迁至 root-only `/Library/Application Support/MacOverseas/`、7 文件白名单逐字节拷贝与 SHA-256 校验（含 `CodeResources`）、symlink 防护、`with prompt` 提权中文提示及 Apache-2.0 改动声明。
- `Sources/CompanionCore.swift`、`Sources/NetworkProber.swift`、`Sources/LaunchpadLogic.swift`、`Sources/main.swift`：修复 `isDaemonTrafficRouted` 直连误绿、macOS 15.1/15.2/15.4 版本与 Beta 识别、Rosetta/IPv6 ULA/AMFI `=0`/`0x80`/重复 HTTP Header、中国直连隐私脱敏、移除 `/etc/hosts` 写入入口并保留旧 hosts 一键还原、精准 `boot-args` 清理、异步重置地图缓存、顶栏「MacGPS 定位」与「给作者鼓励」胶囊及三段式 Star 引导。
- `docs/engine.js`、`docs/index.html`、`docs/app.js`、`README.md`：修复 `pep/gcc: unavailable` 正则、同步 YAML 分组清洗与单引号规则、重写发版文档与 Gatekeeper 首次打开引导。
- `Tests/main.swift`、`Tests/LaunchpadTests.swift`：补齐全部 P0/P1 安全与回归测试（16/16 核心与 Swift↔JS 一致性单测 + 7 文件校验 + macOS 14/15.1/Beta/CDN/Star 全流程 UI 测试）。

### 原因与踩坑
- LaunchDaemon 若以 `root` 运行 `/usr/local/bin` 下的脚本，在 Intel Mac / Homebrew 环境下存在本地提权面；迁至 `/Library/Application Support/MacOverseas/` 并由安装脚本验证父目录属主与非 symlink，彻底消除该攻击面。
- 把临时解析的 `updates.cdn-apple.com` IP 写死进 `/etc/hosts` 在带电脑跨网/出国或卸载软件后会造成 macOS 系统更新异常，改为长期无副作用的代理直连规则并保留旧标记清理入口最稳妥。
- 仓库已正式托管至 `yushu-ing/MacOverseas`；保留 `CFBundleIdentifier`（`com.chuupiaye.macoverseas`）与配套 `MacGPS`（`chuupiAye/macgps`）不变，确保已存偏好与辅助功能授权兼容。

### 验证方式
- `bash -n` 校验全部内置脚本、`plutil -lint` 校验 plist、`node --check docs/engine.js docs/app.js`、全仓 0 源码 emoji 检查通过。
- `bash build.sh` 0 警告编译通过，16/16 `CompanionCore` 与 Swift↔JS 逐字节一致性单测及 Launchpad UI / 7 文件 SHA-256 校验全部通过；已安装至 `/Applications/Mac外区伴侣.app` 并通过 `codesign --verify --deep --strict --all-architectures` 验签启动。

## [Unreleased] - 2026-12-15

### 更新内容
- **新增「Apple 智能 / Siri 模型下载防卡 13%（Apple CDN 误走慢速代理检测与优化）」**：
  - **源头治本规则**：`rules.json` 新增顶部直连段 `DOMAIN-SUFFIX,cdn-apple.com,DIRECT`（支持规则级 `policy` 字段），并在 `mihomoFakeIPFilter` 追加 `+.cdn-apple.com`；同步 `Tools/sync-rules.py`、`GeneratedRules.swift`、`docs/rules.generated.js` 与 `docs/engine.js`，4 种客户端生成结果保持 Swift↔JS 逐字节一致；AI 提示词严格区分 `DIRECT` 静态 CDN 与海外代理规则，绝不把 `cdn-apple.com` 误导走代理。
  - **只读探针与下载现场检测**：`NetworkProber` 并行探测 `HEAD https://updates.cdn-apple.com/`，基于 `URLSessionTaskMetrics` 实测 TCP+TLS 握手耗时（规避根目录回源 MISS 干扰）+ 国内/海外 CDN 响应头 + Fake-IP DNS 判定，准确识别误走慢速代理（海外用户或 `< 350ms` 高速线路零误报）；`LocalSystemInspector` 免密码只读检测 `/System/Library/AssetsV2/downloadDir/` 活跃 `UAF_*` 下载及 `/etc/hosts` 临时加速标记（兼容 `# macoverseas-apple-cdn-speedup` 与 `# temp-apple-cdn-speedup`）。
  - **零臃肿 UI 融合 & 安全临时加速引擎**：保持 8 瓷砖启动台不变，将 Apple 模型 CDN 状态融入「网络纯净度」弹窗底部状态条、「Apple 智能」弹窗按需提示条（仅慢速/下载中/临时加速生效时出现）与「安全回退」一键还原；内置 `BuiltInAppleCDNSpeedupRunner`（不改默认网关、最多轮询 4 个主路由国内公网 IPv4 候选并先 `curl --resolve` 实测国内高速边缘才写 `/etc/hosts`、过滤组播/保留段与无尾换行保护、失败自动回滚路由、不杀 `mobileassetd` 防丢模型队列）。
- **新增「网络纯净度体检」功能（Liquid Glass 顶栏实时徽章 + 体检弹窗）**：
  - 并行探测 `my.ippure.com/v1/info`（主源，含 `fraudScore`、`isResidential`、`isBroadcast`、ASN/组织）并自带 `ipinfo.io/json` 自动容灾降级，复用 `chatgpt.com/cdn-cgi/trace` 解析 `loc/colo/warp` 与双出口 IP 一致性。
  - 严格隐私保护：原始完整 IP 仅在内存中完成分流比对后即刻脱敏为 `a.b.*.*` 并丢弃，任何界面展示、复制报告与 AI 提示词均绝不包含完整真实 IP。
  - 综合 6 大维度输出 `0～100` 纯净度评分与 4 档评级（`极纯净 / 较纯净 / 一般 / 偏低高风险`）：纯净度评分（含风险分）、住宅/机房类型、原生/广播属性、多出口一致性（防送中/防香港漂移）、隧道与 IPv6 防泄漏、Apple MITM 与 AI/PCC 连通性。
  - 启动台顶部栏常驻实时「纯净度」胶囊按钮（快捷键 `⌘K`），点击打开 6 格体检面板，支持「重新测速体检」「复制脱敏报告」与「让 AI 帮优化」；同时同步接入 `diagnosticReport` 与网页诊断器 `docs/engine.js`。
- **第二轮全仓深度 Bug 修复（8 组）**：
  1. 修复 `AppleTLSMITMInspector` 证书链 MITM 检测形同虚设的严重缺陷（原逻辑把叶证书 CN 混入白名单匹配，因 `*.apple.com` 必含 `apple` 导致永远检不出 Surge/Charles/mitmproxy/wloc 拦截）。
  2. 修复内置定位与恢复引擎（`BuiltInLocationRunner`）吞掉 helper 返回的 `country_error:` / `location_error:` 而误报绿色成功的隐患；`CountryCacheEngine` 改为先验证补丁再写原始备份。
  3. 修复 TUN 代理识别漏检 sing-box / SFM / FlClash 默认 `172.18.0.0/15` 网段，以及透明旁路由 + 本地 HTTP 代理共存时未利用 `pepGccDirect` 导致误报「未开 TUN」的问题。
  4. 修复 Apple 智能第 2 步未校验 `OS_ELIGIBILITY_INPUT_DEVICE_AND_SIRI_LANGUAGE_MATCH` / `SIRI_LANGUAGE` 导致系统语言与 Siri 语言不一致时漏检；修复原生外版机型含 `amfi_get_out_of_my_way` 时误引导安装国行 `RegionSpoof.kext`；补齐 `evaluateSpotlightWeather` 的 `countrydPresent` 校验；为 `Apple News` 和 `聚焦与天气` 接入已有的免密码一键切美区地区（保中文）按钮。
  5. 修复 `BuiltInLocaleHelper.targetLocale` 误把 `zh_Hans_CN` / `zh_Hant_TW` 截断丢失脚本子标签的问题；`LocalSystemInspector` 改为 `CFPreferencesSynchronize` + `CFPreferencesCopyValue` 实时读取系统语言与地区，避免切换后读到旧缓存。
  6. 修复 `runReadOnlyCommand` 先 `waitUntilExit` 再读 stdout 的管道死锁风险并增加超时保护；修复 `NetworkProber` 超时取消竞态与 `URLSession` delegate 泄漏；代理客户端探测改为优先当前运行客户端、支持 `~/Applications` 与 `Clash Party / ClashX / SFM / Hiddify / v2rayN` 并记录真实路径。
  7. 修复 `showNotice` 固定 54px 高度导致长警告文案被截断、忙碌弹窗仍显示无效 `✕` 按钮、`LaunchActionButton` 长文案溢出胶囊边框、`FloatingPasteHUD` 淡出竞态、`refreshAll` 遗留 `recheckOnReturn`、PCC 冷却在时钟回拨时异常锁死，以及冷启动 Electron AI 自动粘贴等待过短问题。
  8. 修复网页诊断器 `docs/engine.js` 的 `combined=US,CN` 逗号截断正则漏洞，并补齐 `PCC/ChatGPT/IntlMaps/Siri/PrivateRelay` 的 `TIMEOUT/BLOCKED/FAIL` 识别。
- **第一轮实机误报修复（3 组）**：
  - 修复「Apple 智能」第 3 步（海外定位与 `countryd`）在国内 Wi-Fi 环境下反复提示未完成、重启也无法变绿的死循环问题。
  - 修复「国际版地图」网络探针因 Fastly/Varnish 对 `gspe19-ssl.ls.apple.com/` 根目录正常返回 `HTTP 403` 而误报受限的问题（新增 `gspe21-ssl.ls.apple.com` 并行探测与 CDN 响应头识别）。
  - 修复「私密代理」网络探针因直接请求 MASQUE 入口 `mask.icloud.com` 触发 `TLS Alert 40 (handshake_failure)` 导致永远报错的问题（改用标准 HTTPS 端点 `mask-api.icloud.com` 探测）。

### 修改内容
- `Sources/CompanionCore.swift`、`Sources/NetworkProber.swift`、`Sources/BuiltInEngines.swift`、`Sources/LaunchpadLogic.swift`、`Sources/LaunchpadViews.swift`、`Sources/AIHandoff.swift`、`Sources/main.swift`
- `Helper/LocationCore.swift`
- `docs/engine.js`
- `Tests/main.swift`、`Tests/LaunchpadTests.swift`

### 原因与踩坑
- 给 `/private/var/db/com.apple.countryd/countryCodeCache.plist` 加 `uchg` 锁只能防止磁盘缓存被改回 `CN`，无法阻止 `countryd` 每次开机后在内存扫描周边国内 Wi-Fi 802.11d `CN` 广播并经 XPC 写入 `eligibility_inputs.plist`（`OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION = 2`），但苹果 `GREYMATTER` 并不因此拦截（`answer = 4`）。
- macOS 下 `SecTrustCopyCertificateChain` 第 0 项为站点叶证书，对 `*.apple.com` 必然包含 `"apple"`，必须在 `SecTrustEvaluateWithError` 后剔除叶证书、仅校验签发 CA 链。
- `HelperCoordinator` 在部分失败（`country_error:` / `location_error:`）时退出码仍为 0，上层必须显式解析 `|` 分隔状态，绝不可在系统升级前把解锁失败误报为绿色「已恢复」。

### 验证方式
- `bash build.sh`：0 警告编译，13/13 `CompanionCore` 与 Swift↔JS 一致性单测 + Launchpad UI / 内置引擎 / SHA-256 校验测试全部通过，产出 Universal 2（`x86_64` + `arm64`）签名包。
- 本机实测运行探针与评估器，确认所有状态正常并已更新重开 `/Applications/Mac外区伴侣.app`。
