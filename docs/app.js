const SCENARIOS = [
  {
    id: "apple_intelligence",
    title: "Siri AI / Apple 智能",
    short: "写作工具、图乐园、照片消除扩图与新版 Siri（需 macOS 15.1+）",
    gates: "Apple Silicon + macOS 15.1+（中文 15.4+）+ 硬件区码 + 定位与 countryd + 外区 ID + TUN / PCC",
    macgps: "已内置（可选 MacGPS）",
    sip: "仅国行需调 SIP（外版免）",
    sipRequiredForCH: true,
  },
  {
    id: "chatgpt_extension",
    title: "Siri ChatGPT 扩展",
    short: "Siri 转交 OpenAI 处理联网查询与深度写作（需 macOS 15.2+）",
    gates: "依赖 Apple 智能前置 + OpenAI 支持节点（避开香港/大陆）+ SiriPreferenceExtension 走 TUN",
    macgps: "联动 Apple 智能",
    sip: "仅国行需调 SIP（外版免）",
    sipRequiredForCH: true,
  },
  {
    id: "apple_news",
    title: "Apple News & News+",
    short: "美/英/加/澳区新闻聚合，可保留中文系统界面",
    gates: "内置一键美区定位（或 MacGPS）+ 锁定 countryd + 系统地区与出口为 US/GB/CA/AU，代理覆盖 gateway.icloud.com 和 News API",
    macgps: "已内置（可选 MacGPS）",
    sip: "无需关闭 SIP",
    sipRequiredForCH: false,
  },
  {
    id: "intl_maps",
    title: "国际版苹果地图 & 3D",
    short: "去高德标，解锁 3D 精美城市、街景与海外公交",
    gates: "内置一键旧金山定位（或 MacGPS）+ 锁定 countryd 抵御国内 Wi-Fi + 代理 TUN 接管 ls.apple.com",
    macgps: "已内置（可选 MacGPS）",
    sip: "无需关闭 SIP",
    sipRequiredForCH: false,
  },
  {
    id: "spotlight_weather",
    title: "聚焦搜索与国际天气",
    short: "海外 Spotlight 知识卡片、Wiki 建议与国际气象雷达",
    gates: "系统地区非 CN + countryd 非 CN + 代理放行 *.smoot.apple.com",
    macgps: "已内置（可选 MacGPS）",
    sip: "无需关闭 SIP",
    sipRequiredForCH: false,
  },
  {
    id: "private_relay",
    title: "iCloud+ 私密代理",
    short: "非云上贵州外区 Apple ID 启用 Safari 双跳隐私中继",
    gates: "外区 iCloud+ 账号（与系统地区无关）+ 代理放行 mask.icloud.com 与 *.apple-dns.net",
    macgps: "不需要",
    sip: "无需关闭 SIP",
    sipRequiredForCH: false,
  },
  {
    id: "media_suite",
    title: "TV+ / 图书 / 播客 / 音乐",
    short: "Apple TV+、外区图书商店、播客榜单与 Apple Music",
    gates: "「媒体与购买项目」切外区 Apple ID（无需退主 iCloud，注意 90 天关联冷却）+ 媒体代理",
    macgps: "不需要",
    sip: "无需关闭 SIP",
    sipRequiredForCH: false,
  },
  {
    id: "dev_and_safety",
    title: "开发调试与安全回退",
    short: "升级前一键还原定位/国家码、卸载区码扩展，或配合 MacGPS 自由选点",
    gates: "软件内置一键安全回退；自由地图选点与大陆纠偏可搭配 MacGPS（备份互通）",
    macgps: "已内置（自由选点用 MacGPS）",
    sip: "无需关闭 SIP",
    sipRequiredForCH: false,
  },
];

const DONE_STORAGE_KEY = "macoverseas_web_done_steps_v11";

const state = {
  region: "ch",
  proxy: "clash_yaml",
  proxyGroup: "PROXY",
  selected: new Set(["apple_intelligence", "chatgpt_extension", "apple_news", "intl_maps"]),
  doneSteps: new Set(),
};

function loadPersistedState() {
  try {
    const savedDone = JSON.parse(localStorage.getItem(DONE_STORAGE_KEY) || "[]");
    if (Array.isArray(savedDone)) state.doneSteps = new Set(savedDone);
  } catch {}

  // Restore shareable config from # hash fragment (never contains IP/report)
  const hash = window.location.hash.replace(/^#/, "");
  if (hash.startsWith("cfg=")) {
    const params = new URLSearchParams(hash.slice(4));
    const r = params.get("r");
    if (["ch", "spoofed", "overseas", "unknown"].includes(r)) state.region = r;
    const p = params.get("p");
    if (["clash_yaml", "clash_script", "surge_sgmodule", "router"].includes(p)) state.proxy = p;
    const g = params.get("g");
    if (g) state.proxyGroup = MacOverseasEngine.sanitizeProxyGroup(g);
    const s = params.get("s");
    if (s !== null) {
      const validIds = new Set(SCENARIOS.map((x) => x.id));
      const picked = s.split(",").filter((x) => validIds.has(x));
      state.selected = new Set(picked);
    }
  }
}

function saveDoneSteps() {
  try {
    localStorage.setItem(DONE_STORAGE_KEY, JSON.stringify([...state.doneSteps]));
  } catch {}
}

function buildShareURL() {
  const params = new URLSearchParams();
  params.set("r", state.region);
  params.set("p", state.proxy);
  params.set("g", MacOverseasEngine.sanitizeProxyGroup(state.proxyGroup));
  params.set("s", [...state.selected].join(","));
  const base = window.location.href.split("#")[0];
  return `${base}#cfg=${params.toString()}`;
}

function showToast(msg) {
  const el = document.getElementById("toast");
  el.textContent = msg;
  el.classList.add("show");
  clearTimeout(showToast._t);
  showToast._t = setTimeout(() => el.classList.remove("show"), 2600);
}

async function copyText(text, toastMsg) {
  try {
    await navigator.clipboard.writeText(text);
    showToast(toastMsg || "已复制到剪贴板");
  } catch {
    const ta = document.createElement("textarea");
    ta.value = text;
    document.body.appendChild(ta);
    ta.select();
    document.execCommand("copy");
    ta.remove();
    showToast(toastMsg || "已复制到剪贴板");
  }
}

function escapeHTML(str) {
  return String(str)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function renderMatrix() {
  const tbody = document.getElementById("matrix-body");
  tbody.innerHTML = SCENARIOS.map((s) => {
    const sipClass = s.sipRequiredForCH ? "orange" : "green";
    return `<tr>
      <td><strong>${s.title}</strong><br/><span style="color:var(--subtle);font-size:12px">${s.short}</span></td>
      <td>${s.gates}</td>
      <td><span class="badge accent">${s.macgps}</span></td>
      <td><span class="badge ${sipClass}">${s.sip}</span></td>
    </tr>`;
  }).join("");
}

function renderScenarioCards() {
  const wrap = document.getElementById("scenario-cards");
  wrap.innerHTML = SCENARIOS.map((s) => {
    const sel = state.selected.has(s.id) ? "selected" : "";
    return `<button type="button" class="sc-card ${sel}" data-sc="${s.id}" aria-pressed="${state.selected.has(s.id)}">
      <strong>${state.selected.has(s.id) ? "✓ " : ""}${s.title}</strong>
      <span>${s.short}</span>
    </button>`;
  }).join("");

  wrap.querySelectorAll(".sc-card").forEach((btn) => {
    btn.addEventListener("click", () => {
      const id = btn.dataset.sc;
      if (state.selected.has(id)) {
        state.selected.delete(id);
      } else {
        state.selected.add(id);
      }
      renderAll();
    });
  });
}

function buildSteps() {
  const s = state.selected;
  if (!s.size) return { steps: [], needsSIP: false };
  if (s.size === 1 && s.has("dev_and_safety")) {
    return {
      needsSIP: false,
      steps: [{
        id: "web.restore",
        title: "在 Mac外区伴侣 中打开「安全回退」",
        doneSummary: "已检查回退选项",
        desc: "按需选择还原项目，保留现有代理配置。",
      }],
    };
  }
  const wantsAI = s.has("apple_intelligence") || s.has("chatgpt_extension");
  const isCH = state.region === "ch" || state.region === "unknown";
  const isSpoofed = state.region === "spoofed";
  const needsSIP = wantsAI && isCH;
  const needsMacGPS = s.has("apple_intelligence") || s.has("chatgpt_extension") || s.has("apple_news") || s.has("intl_maps") || s.has("spotlight_weather") || s.has("dev_and_safety");

  const steps = [];
  if (needsSIP) {
    steps.push({
      id: "web.sip",
      title: "国行前置：用 enableMacosAI 伪装设备区码（LL/A）",
      doneSummary: "已伪装区码",
      desc: "仅部分国行 Apple 芯片机型需要。此扩展以内核权限运行并配置开机加载。请先备份，再按纯净版应用内的提示核对启动安全性和 SIP 要求。卸载后需在恢复环境中手动还原安全设置。",
    });
  } else if (wantsAI && isSpoofed) {
    steps.push({
      id: "web.spoofed_ok",
      title: "设备硬件区码已通过（已装 RegionSpoof.kext）",
      doneSummary: "已伪装 LL/A",
      autoDone: true,
      desc: "你的设备已通过 kext 伪装区码，切勿重新开启完整 SIP 或误删 kext，直接继续后续步骤即可。",
    });
  } else if (wantsAI) {
    steps.push({
      id: "web.overseas_ok",
      title: "外版 Mac 原生满足硬件资格（免关 SIP）",
      doneSummary: "原生外版免 SIP",
      autoDone: true,
      desc: "原生海外机型无需关 SIP 或安装任何 kext，直接进行账号、定位与代理配置即可。",
    });
  }

  if (wantsAI || s.has("media_suite") || s.has("private_relay") || s.has("apple_news")) {
    const langNote = wantsAI
      ? "基础 Apple 智能已支持中文；如需新版 LLM Siri 可设为 <strong>English (US)</strong> 并配合 <code>perapp-zh</code> 逐 App 汉化。"
      : "无需改英文，保留中文系统界面即可（Apple News 由 MacGPS 仅切地区为 <code>zh-Hans_US</code>）。";
    const idNote = s.has("private_relay")
      ? "iCloud+ 私密代理要求主 iCloud 账户为非云上贵州的外区账号。"
      : "在「系统设置 → 你的名字 → 媒体与购买项目」切换外区 Apple ID，不影响主 iCloud 照片。";
    steps.push({
      id: "web.account_lang",
      title: "配置外区 Apple ID 与语言 / 地区",
      doneSummary: "外区 ID 与语言就绪",
      desc: `${idNote} ${langNote}`,
    });
  }

  if (needsMacGPS) {
    const extra = s.has("apple_news")
      ? "点「一键切美区定位（保中文）」同步地区为 US 并重启即可。"
      : "点「一键切海外定位」授权并重启 Mac 生效。";
    steps.push({
      id: "web.macgps",
      title: "一键海外定位并锁定 countryd（软件已内置，亦可用 MacGPS 自由选点）",
      doneSummary: "海外定位与 countryd 已就绪",
      desc: `直接在 <strong>Mac外区伴侣 App</strong> 内点击一键海外定位即可自动锁定 <code>countryCodeCache.plist</code> 抵御国内 Wi-Fi 干扰（与 <strong>MacGPS</strong> 备份互通）；${extra}`,
    });
  }

  const proxyHint = state.proxy === "surge_sgmodule"
    ? "打开 Surge → 顶部菜单栏<strong>只勾选「增强模式」、取消勾选「设为系统代理」</strong>，选一个美国 / 日本节点。若规则模式下不通，可先切「全局」测试，或直接点下方「让 AI 帮我改好」。"
    : state.proxy === "router"
      ? "确认软路由已选海外节点并放行 UDP 443；看不懂规则可直接复制下方 AI 提示词让 AI 帮查。"
      : "打开 Clash Verge / FlClash → 左侧「设置」打开 <strong>「TUN 模式」</strong> 开关并选一个美国 / 日本节点。<strong>不用学什么覆写代码</strong>：规则模式不通时可先切「全局」直接用，或直接点下方「复制给 AI 帮我改」让 AI 自动替你配好。";
  steps.push({
    id: "web.proxy",
    title: "打开代理「TUN / 增强模式」并选海外节点（不懂规则可让 AI 代改）",
    doneSummary: "代理 TUN 与节点已就绪",
    desc: `${proxyHint}（若以前用过旧版 <code>wloc</code>，请顺手关掉 Apple MITM 解密。）`,
    jumpRules: true,
  });

  if (s.has("chatgpt_extension")) {
    steps.push({
      id: "web.chatgpt",
      title: "在系统设置中激活 Siri ChatGPT 扩展",
      doneSummary: "ChatGPT 扩展已开启",
      desc: "确保 OpenAI 域名与 <code>SiriPreferenceExtension</code> 走美/日/新节点（避开香港）。如报 <code>unavailable</code>，临时切全局 + TUN，在系统设置关开一次「使用 ChatGPT」。",
    });
  }

  steps.push({
    id: "web.verify",
    title: "重启 Mac 并用原生伴侣 App 验收",
    doneSummary: "已重启验收通过",
    desc: "重启后看本机苹果「地图」蓝点与左下角「法律」跳转 <code>gspe21-ssl</code>；若云端 Siri 连接异常可运行下方免 sudo 刷新命令（5 分钟内勿连点，防 32001 限流）。",
    cmd: "launchctl kickstart -k gui/$(id -u)/com.apple.privatecloudcomputed; launchctl kickstart -k gui/$(id -u)/com.apple.networkserviceproxy; launchctl kickstart -k gui/$(id -u)/com.apple.swtransparencyd",
  });

  return { steps, needsSIP };
}

function buildAIPrompt() {
  if (!state.selected.size) return "";
  if (state.selected.size === 1 && state.selected.has("dev_and_safety")) {
    return "请帮我只读检查 Mac外区伴侣的安全回退选项，保留现有代理配置和原始备份。";
  }
  const chosen = SCENARIOS.filter((x) => state.selected.has(x.id)).map((x) => x.title).join("、");
  const regionMap = { ch: "国行 Mac（CH/A）", spoofed: "国行已伪装（RegionSpoof.kext）", overseas: "原生海外版 Mac", unknown: "未确认区码" };
  const proxyLabel = {
    clash_yaml: "Clash Verge / FlClash / Mihomo",
    clash_script: "Clash Verge Rev",
    surge_sgmodule: "Surge Mac / 小火箭",
    router: "软路由 / 旁路由",
  }[state.proxy];
  const { steps, needsSIP } = buildSteps();
  const doneLines = steps
    .filter((st) => st.autoDone || state.doneSteps.has(st.id))
    .map((st, i) => `- 已完成：${st.title}（请跳过不要重复修改）`);
  const todoLines = steps
    .filter((st) => !(st.autoDone || state.doneSteps.has(st.id)))
    .map((st, i) => `- 第 ${i + 1} 项：${st.title}`);

  return [
    `我想在这台 Mac（${regionMap[state.region]}，代理：${proxyLabel}）上把「${chosen}」整个流程一次搞定，不想自己研究各种术语和配置。请你全程接管，按顺序一项项帮我做完！`,
    `（SIP 说明：${needsSIP ? "仅国行解锁 Apple 智能需要调 SIP" : "本次选中的场景全程无需关闭 SIP，千万不要让我关 SIP"}）`,
    "",
    "### 已完成（直接跳过）",
    ...(doneLines.length ? doneLines : ["- 暂无"]),
    "",
    "### 剩下待完成步骤（按顺序帮我搞定）",
    ...(todoLines.length ? todoLines : ["- 全部已完成，如使用仍有异常请帮我排查网络分流与账号地区"]),
    "",
    "### 请这样帮我操作（零门槛交互）",
    "1. 先在本机只读核查，联网检测须另行征得同意。",
    "   - ioreg -ard1 -c IOPlatformExpertDevice | plutil -p - | grep region-info",
    "   - sw_vers && uname -m && defaults read -g AppleLanguages | head -n 4 && defaults read -g AppleLocale",
    "   - csrutil status; nvram boot-args 2>/dev/null || true",
    "   - ls -lO /private/var/db/com.apple.countryd/countryCodeCache.plist 2>&1",
    "   - scutil --proxy && scutil <<< 'show State:/Network/Global/IPv4'",
    "2. 能你代劳的请先备份再经我同意直接改好：自动查找我本机代理软件的真实配置文件与真实节点分组名，置顶相关域名/进程并确认开启 TUN（Surge 只开增强模式、关闭系统代理），彻底关闭旧版 wloc 残留的 Apple MITM；Mihomo fake-ip-filter 请用 '+.' 前缀。",
    "3. 必须我本人点的（输密码、登录外区 ID、进恢复模式、重启 Mac）：用最简短的 1-2-3 步大白话告诉我点哪里，等我回「好了」再做下一步。",
    "4. 安全红线：严禁删除 /var/db/mac-location-preferences-probe/；遇 32001 限流勿连点；所有修改前先备份并向我确认。",
  ].join("\n");
}

function renderAll() {
  document.querySelectorAll("#region-options .chip").forEach((b) => {
    b.classList.toggle("active", b.dataset.region === state.region);
  });
  document.querySelectorAll("#proxy-options .chip").forEach((b) => {
    b.classList.toggle("active", b.dataset.proxy === state.proxy);
  });
  const groupInput = document.getElementById("proxy-group-input");
  if (document.activeElement !== groupInput) groupInput.value = state.proxyGroup;

  renderScenarioCards();
  document.getElementById("region-check-tip").classList.toggle("hidden", state.region !== "unknown");

  const { steps, needsSIP } = buildSteps();
  const sipBadge = document.getElementById("roadmap-sip-badge");
  sipBadge.textContent = needsSIP ? "国行 AI 需调整 SIP" : "全程无需关闭 SIP";
  sipBadge.className = steps.length ? `badge ${needsSIP ? "orange" : "green"}` : "hidden";

  const remaining = steps.filter((st) => !(st.autoDone || state.doneSteps.has(st.id))).length;
  document.getElementById("roadmap-summary").textContent = !steps.length
    ? "请选择目标场景"
    : remaining === 0 ? `全部 ${steps.length} 步已完成` : `还差 ${remaining} / ${steps.length} 步 · 已完成项自动收起`;

  const ol = document.getElementById("roadmap-steps");
  ol.innerHTML = steps.map((st, idx) => {
    const isDone = Boolean(st.autoDone || state.doneSteps.has(st.id));
    if (isDone) {
      return `<li class="step-item done">
        <div class="step-item-head">
          <span class="step-num done">✓</span>
          <strong class="done-title">第 ${idx + 1} 步 · ${st.title}</strong>
          <span class="badge green small-badge">${st.doneSummary || "已完成"}</span>
          ${st.autoDone ? "" : `<button type="button" class="mini-ghost" data-toggle-done="${st.id}">重开</button>`}
        </div>
      </li>`;
    }
    const parts = [];
    for (const l of st.links || []) {
      parts.push(`<a class="mini-copy" style="text-decoration:none" href="${l.href}" target="_blank" rel="noopener">${l.label} ↗</a>`);
    }
    if (st.jumpRules) {
      parts.push(`<a class="mini-copy" style="text-decoration:none" href="#rules">查看并复制下方规则 ↓</a>`);
    }
    if (st.cmd) {
      parts.push(`<button type="button" class="mini-copy" data-copy="${escapeHTML(st.cmd)}">复制终端命令</button>`);
    }
    parts.push(`<button type="button" class="mini-done" data-toggle-done="${st.id}">✓ 标记已完成</button>`);

    return `<li class="step-item">
      <div class="step-item-head">
        <span class="step-num">${idx + 1}</span>
        <strong>${st.title}</strong>
      </div>
      <p>${st.desc}</p>
      <div class="step-actions">${parts.join("")}</div>
    </li>`;
  }).join("");

  const proxyNames = {
    clash_yaml: "Clash Verge / FlClash / Mihomo",
    clash_script: "Clash Verge Rev（进阶脚本）",
    surge_sgmodule: "Surge Mac / 小火箭",
    router: "软路由 / 旁路由",
  };
  const proxyHowTo = {
    clash_yaml: "<strong>怎么用：</strong>不会改代码请先直接切「全局模式」+ 开「TUN 模式」，或点右侧让 AI 自动帮你改。如果要手动改：打开 Clash Verge → 左侧「订阅」→ 编辑「全局扩展覆写配置」→ 把下方 PROXY 改成你自己的节点分组名后粘贴保存。",
    clash_script: "<strong>进阶说明：</strong>仅适合熟悉 Clash Verge Rev 的用户：左侧「订阅」→ 编辑「全局扩展脚本」→ 粘贴进去保存即可自动置顶；看不懂直接点右侧让 AI 帮改。",
    surge_sgmodule: "<strong>怎么用：</strong>Surge 顶部菜单栏只勾选「增强模式」、取消「设为系统代理」；把下方规则粘贴到配置文件 [Rule] 最顶部，或点右侧让 AI 帮改。",
    router: "<strong>怎么用：</strong>把下方规则放到软路由规则最顶部，并放行 UDP 443；不会改点右侧让 AI 帮改。",
  };
  const activeScenarios = [...state.selected];
  const group = MacOverseasEngine.sanitizeProxyGroup(state.proxyGroup);
  const rules = MacOverseasEngine.generateProxyRules(state.proxy, activeScenarios, group);
  const prompt = buildAIPrompt();
  const features = SCENARIOS.filter((s) => state.selected.has(s.id) && s.id !== "dev_and_safety");
  document.getElementById("rules-subtitle").textContent = rules
    ? `${features.map((s) => s.title).join("、")} · ${proxyNames[state.proxy]} · ${group}`
    : (activeScenarios.length ? "当前场景无需代理规则" : "请先选择要查看规则的功能");
  const howtoEl = document.getElementById("rules-howto");
  howtoEl.hidden = !rules;
  howtoEl.innerHTML = rules ? proxyHowTo[state.proxy] : "";
  document.getElementById("rules-output").textContent = rules;
  document.getElementById("copy-rules-btn").disabled = !rules;
  document.getElementById("ai-prompt-output").textContent = prompt;
  document.getElementById("copy-ai-prompt-btn").disabled = !prompt;
  document.getElementById("do-it-all-ai-btn").disabled = !prompt;
  document.getElementById("ai-prompt-hint").hidden = !prompt;
  document.querySelectorAll("#rules pre").forEach((block) => { block.hidden = !block.textContent; });

  document.querySelectorAll("[data-copy]").forEach((btn) => {
    btn.onclick = () => copyText(btn.dataset.copy, "已复制命令到剪贴板");
  });
  document.querySelectorAll("[data-toggle-done]").forEach((btn) => {
    btn.onclick = () => {
      const id = btn.dataset.toggleDone;
      if (state.doneSteps.has(id)) {
        state.doneSteps.delete(id);
      } else {
        state.doneSteps.add(id);
        showToast("已收起该已完成步骤");
      }
      saveDoneSteps();
      renderAll();
    };
  });
}

function renderReportAnalysis(raw) {
  const box = document.getElementById("report-result");
  const res = MacOverseasEngine.analyzeSanitizedReport(raw);
  if (!res) {
    box.classList.add("hidden");
    box.innerHTML = "";
    return;
  }
  box.classList.remove("hidden");
  const blocks = [];
  if (res.issues.length === 0) {
    blocks.push(`<div class="an-item ok"><strong>✓ 未检出明显阻塞项</strong><p>报告中的关键环境信号看起来正常；若仍异常，可复制上方 AI 排障提示词进一步核查代理分流明细。</p></div>`);
  } else {
    for (const item of res.issues) {
      const cls = item.level === "blocker" ? "blocker" : item.level === "warn" ? "warn" : "info";
      const tag = item.level === "blocker" ? "卡点" : item.level === "warn" ? "注意" : "说明";
      blocks.push(`<div class="an-item ${cls}"><strong>[${tag}] ${escapeHTML(item.title)}</strong><p>${escapeHTML(item.fix)}</p></div>`);
    }
  }
  if (res.ok.length > 0) {
    blocks.push(`<div class="an-ok-strip">已通过项：${res.ok.map((x) => `<span>✓ ${escapeHTML(x)}</span>`).join(" ")}</div>`);
  }
  box.innerHTML = blocks.join("");
}

document.querySelectorAll("#region-options .chip").forEach((btn) => {
  btn.addEventListener("click", () => {
    state.region = btn.dataset.region;
    renderAll();
  });
});

document.querySelectorAll("#proxy-options .chip").forEach((btn) => {
  btn.addEventListener("click", () => {
    state.proxy = btn.dataset.proxy;
    renderAll();
  });
});

document.getElementById("proxy-group-input").addEventListener("input", (e) => {
  state.proxyGroup = MacOverseasEngine.sanitizeProxyGroup(e.target.value);
  renderAll();
});

document.getElementById("share-link-btn").addEventListener("click", () => {
  const url = buildShareURL();
  history.replaceState(null, "", url);
  copyText(url, "已复制当前路线分享链接（仅含选项，不含任何隐私）");
});

document.querySelectorAll(".preset-btn").forEach((btn) => {
  btn.addEventListener("click", () => {
    const p = btn.dataset.preset;
    if (p === "news_maps") {
      state.selected = new Set(["apple_news", "intl_maps", "spotlight_weather"]);
    } else if (p === "siri_ai") {
      state.selected = new Set(["apple_intelligence", "chatgpt_extension", "intl_maps"]);
    } else {
      state.selected = new Set(SCENARIOS.map((s) => s.id));
    }
    renderAll();
    showToast("已切换场景预设");
  });
});

document.getElementById("copy-rules-btn").addEventListener("click", () => {
  const text = document.getElementById("rules-output").textContent;
  if (text) copyText(text, "已复制所选功能的代理规则");
});

document.getElementById("copy-ai-prompt-btn").addEventListener("click", () => {
  const text = buildAIPrompt();
  if (text) copyText(text, "已复制「一键交给 AI 搞定」提示词，直接发给电脑上的 AI 即可");
});

const doItAllBtn = document.getElementById("do-it-all-ai-btn");
if (doItAllBtn) {
  doItAllBtn.addEventListener("click", () => {
    const text = buildAIPrompt();
    if (text) copyText(text, "已复制「一键交给 AI 搞定」全流程指令，粘贴给 ChatGPT / Claude / Cursor 即可");
  });
}

const reportInput = document.getElementById("report-input");
reportInput.addEventListener("input", () => renderReportAnalysis(reportInput.value));
document.getElementById("clear-report-btn").addEventListener("click", () => {
  reportInput.value = "";
  renderReportAnalysis("");
});

loadPersistedState();
renderMatrix();
renderAll();
