// sh.cd 在浏览器里打开时的首页 (curl / wget 拿到的仍是脚本本身, 见 server/main.ts)。
//
// 独立的一页 HTML, 无外部依赖: 字体 Ioskeley Mono (SIL OFL 1.1) 由本服务 /fonts/ 提供, 中文回落到系统黑体。
// 示例报告四个标签 (总览 / 硬件 / IP / 网络) 用线上报告同一套排版函数生成 (server/sample.ts), 再把 ANSI 转成 HTML。
// 版式呼应终端报告: 章节标题 = 绿色方块 + 标题 + 细线, 和报告里的阶段标题条一致。
// 访客可见文案不写实现细节 (后端 / 缓存 / 接口名等)。

import { BANNER_LOGO, type Lang } from "./render/base"
import { copyScript, tabScript } from "./page-script"
import {
  COMMAND, COMMAND_CSS, COPY_LABEL, REPORT_CSS, ansiToHtml, cleanipLogo, commandBox,
  escapeHtml, href, icon, pageHead, siteFooter, siteHeader,
} from "./site"
import { VERSION } from "./version"
import { sampleReports, type SampleTab } from "./sample"

/** 报告转 HTML; 开头的字符画单独包一层, 行距设成字体里方块的高度 (1.25em), 上下正好连成片 */
function reportHtml(report: string): string {
  const lines = report.split("\n")
  const at = lines.findIndex((l) => l.replace(/\x1b\[[\d;]*m/g, "") === `  ${BANNER_LOGO[0]}`)
  if (at < 0) return ansiToHtml(report)
  const end = at + BANNER_LOGO.length
  return ansiToHtml(lines.slice(0, at).join("\n"))
    + `<span class="logo">${ansiToHtml(lines.slice(at, end).join("\n"))}</span>`
    + ansiToHtml(lines.slice(end).join("\n"))
}

// —— 文案 ——

interface Copy {
  title: string
  description: string
  eyebrow: string
  changelog: string
  heading: [string, string]
  lead: string
  meta: string[]
  stats: Array<[num: string, unit: string, label: string]>
  sampleTitle: string
  sampleMeta: string
  tabs: Record<SampleTab, [name: string, desc: string]>
  checksTitle: string
  checksMeta: string
  stages: Array<{ name: string, flag: string, time: string, items: string[] }>
  optionsTitle: string
  optionsMeta: string
  options: Array<[string, string]>
  examplesTitle: string
  examples: Array<[string, string]>
  dataTitle: string
  requireTitle: string
  require: string[]
  privacyTitle: string
  privacy: string[]
}

const COPY: Record<Lang, Copy> = {
  zh: {
    title: "sh.cd · 一行命令体检服务器",
    description: "一行命令体检服务器：硬件与性能跑分、IP 纯净度与流媒体解锁、BGP、三网延迟与回程线路、国内外带宽测速。",
    eyebrow: "服务器体检脚本 · {logo} 出品",
    changelog: "更新日志",
    heading: ["一行命令，", "给服务器做一次全面体检"],
    lead: "硬件与性能、IP 纯净度与解锁、BGP 与三网回程、国内外带宽，一口气测完，最后给一屏适合截图的总览。",
    meta: ["只需要 bash 与 curl", "Linux / macOS", "全检约 5 分钟", "中途不用操作", "结果页一键分享"],
    stats: [["31", "省", "三网延迟走势"], ["9", "项", "流媒体与 AI 解锁"], ["12", "家", "邮箱 25 端口握手"], ["3", "城", "三网回程线路识别"]],
    sampleTitle: "示例报告",
    sampleMeta: "洛杉矶 KVM · 示例数据",
    tabs: {
      summary: ["总览", "每项压成两行结论，适合截图分享"],
      hw: ["硬件与性能", "虚拟化、指令集、CPU 与硬盘跑分"],
      ip: ["IP 质量", "纯净度、多源检测、解锁与邮箱"],
      net: ["网络质量", "BGP、31 省延迟、回程与测速"],
    },
    checksTitle: "检测内容",
    checksMeta: "硬件 → IP → 网络",
    stages: [
      {
        name: "硬件与性能", flag: "-H", time: "约 1–2 分钟",
        items: ["系统、内核、虚拟化与温度", "CPU 型号、缓存与指令集", "sysbench 跑分，Geekbench 6（-g）", "内存容量与读写带宽", "fio 4K 与顺序读写，ATTO 表（-d）", "物理机硬盘 SMART 与内存条规格"],
      },
      {
        name: "IP 质量", flag: "-I", time: "约 30 秒",
        items: ["归属、原生或广播、IP 类型", "纯净度、综合与风险评分", "VPN / 代理 / Tor / 滥用多源检测", "Netflix、ChatGPT 等 9 项解锁", "25 端口与 12 家邮箱握手", "DNS 出口与各平台适用分"],
      },
      {
        name: "网络质量", flag: "-N", time: "约 3–5 分钟",
        items: ["NAT 类型（NAT1–4）与 TCP 策略", "BGP 上游、对等与 RPKI", "31 省三网延迟 + 223 个市级节点", "31 省三网回程 + 教育网回程（-R）", "三网与国际测速，分省测速（-p）", "六大洲 36 个国际节点延迟"],
      },
    ],
    optionsTitle: "参数",
    optionsMeta: "完整参数运行 -h 查看",
    options: [
      ["不带参数", "进入菜单；1 一键全检，2 全部检测"],
      ["-A", "跳过菜单，直接一键全检"],
      ["-A -d", "全部检测：一键全检加深度模式、Geekbench、分省测速、全省回程、市级延迟与逐跳详情"],
      ["-H  -I  -N", "只测硬件与性能 / IP 质量 / 网络质量"],
      ["-d", "深度模式：硬盘 ATTO 表、回程每一跳的延迟"],
      ["-g", "Geekbench 6 跑分，结果会公开上传到 Geekbench 官网"],
      ["-p", "国内分省测速，多数节点不接受境外连接"],
      ["-y", "缺少检测工具时直接安装"],
      ["-4  -6", "只检测 IPv4 或 IPv6 的 IP 质量"],
      ["-x PROXY", "检测代理的出口，例 socks5h://127.0.0.1:1080"],
      ["-S LIST", "跳过部分检测：bench,media,mail,dns,latency,route,speed"],
      ["-R", "全省回程：31 省三网 + 大包 + 教育网回程"],
      ["-c", "市级延迟：223 个市级节点"],
      ["-P", "不生成结果页"],
      ["-j  -E  -n", "输出 JSON / 英文报告 / 不显示颜色"],
    ],
    examplesTitle: "常用示例",
    examples: [
      [`${COMMAND} -A`, "跳过菜单，一键全检"],
      [`${COMMAND} -I`, "只看 IP 质量"],
      [`${COMMAND} -I -x socks5h://127.0.0.1:1080`, "检测代理出口"],
      [`${COMMAND} -A -E -j > report.json`, "英文 JSON 存档"],
    ],
    dataTitle: "数据说明",
    requireTitle: "运行要求",
    require: [
      "bash 3.2 及以上与 curl；Linux 上检测最完整，macOS 可测 IP 质量和大部分网络项目。",
      "CPU / 内存跑分与硬盘读写需要 sysbench、fio，物理机读硬盘健康与内存条还需要 smartmontools、dmidecode：缺少时开始前询问一次，15 秒不回答默认安装；不安装则跳过或用系统自带工具近似测量。",
      "Debian / Ubuntu 会在退出时清理本次通过 APT 新装的检测工具和不再需要的新增依赖，保留原有软件；其他包管理器安装的工具目前保留。",
      "除此之外不安装任何软件、不修改系统；硬盘测试的临时文件与 Geekbench 程序测完即删。",
    ],
    privacyTitle: "会发送哪些数据",
    privacy: [
      "检测在你的机器上完成，结果提交到 sh.cd 生成报告：硬件型号与跑分、硬盘健康、解锁与邮箱握手结果、延迟、回程逐跳 IP、测速结果。",
      "使用 -g 时 Geekbench 会把跑分结果公开上传到 Geekbench 官网，报告只附结果页链接。",
      "每次检测生成一个结果页 sh.cd/results/…，可复制链接或导出 Markdown 分享；报告里的 IP 只显示前两段，保存 365 天，不想保存加 -P。",
      "只查询发起请求的出口 IP，不能指定其他 IP。",
      "不读取、不发送主机名、文件或登录信息，也不发送硬盘和内存条的序列号。",
    ],
  },
  en: {
    title: "sh.cd · One-line server check-up",
    description: "One command to check a server: hardware benchmarks, IP purity and streaming unlocks, BGP, latency and return routes to China, and bandwidth.",
    eyebrow: "Server check-up script · by {logo}",
    changelog: "Changelog",
    heading: ["One command,", "a full server check-up"],
    lead: "Hardware and benchmarks, IP purity and unlocks, BGP and return routes to China, bandwidth at home and abroad — all in one run, ending with a one-screen summary.",
    meta: ["bash + curl only", "Linux / macOS", "About 5 min", "No prompts along the way", "Shareable results page"],
    stats: [["31", "", "provinces × 3 carriers"], ["9", "", "streaming & AI unlocks"], ["12", "", "mail providers on port 25"], ["3", "", "cities of return routes"]],
    sampleTitle: "Sample report",
    sampleMeta: "Los Angeles KVM · sample data",
    tabs: {
      summary: ["Summary", "Two lines per section, made for screenshots"],
      hw: ["Hardware", "Virtualization, extensions, CPU and disk scores"],
      ip: ["IP quality", "Purity, multi-source checks, unlocks and mail"],
      net: ["Network", "BGP, latency, return routes and speed"],
    },
    checksTitle: "What it checks",
    checksMeta: "hardware → IP → network",
    stages: [
      {
        name: "Hardware & performance", flag: "-H", time: "1–2 min",
        items: ["OS, kernel, virtualization, temps", "CPU model, cache and extensions", "sysbench, Geekbench 6 (-g)", "Memory size and throughput", "fio 4K and sequential I/O, ATTO (-d)", "Bare metal: disk SMART and DIMMs"],
      },
      {
        name: "IP quality", flag: "-I", time: "30 s",
        items: ["Location, native or broadcast, IP type", "Purity, overall and risk scores", "VPN / proxy / Tor / abuse checks", "9 unlocks incl. Netflix and ChatGPT", "Port 25 and 12 mail providers", "DNS egress and platform fit"],
      },
      {
        name: "Network quality", flag: "-N", time: "3–5 min",
        items: ["NAT type (NAT1–4) and TCP settings", "BGP upstreams, peers and RPKI", "31 provinces plus 223 city nodes", "Routes: 31 provinces + CERNET (-R)", "Speed to China, provinces (-p), abroad", "Latency to 36 sites on 6 continents"],
      },
    ],
    optionsTitle: "Options",
    optionsMeta: "run with -h for all",
    options: [
      ["no options", "Open the menu: 1 full check-up, 2 all checks"],
      ["-A", "Skip the menu and run the full check-up"],
      ["-A -d", "All checks: full check-up plus deep mode, Geekbench, provincial and city tests, routes for all provinces and hop details"],
      ["-H  -I  -N", "Hardware / IP quality / network only"],
      ["-d", "Deep mode: ATTO table, latency per route hop"],
      ["-g", "Geekbench 6; results are uploaded publicly to Geekbench Browser"],
      ["-p", "Speed tests to Chinese provinces; most block traffic from abroad"],
      ["-y", "Install missing tools without asking"],
      ["-4  -6", "IP quality for IPv4 or IPv6 only"],
      ["-x PROXY", "Check a proxy exit, e.g. socks5h://127.0.0.1:1080"],
      ["-S LIST", "Skip: bench,media,mail,dns,latency,route,speed"],
      ["-R", "Routes for 31 provinces, large packets and CERNET"],
      ["-c", "Latency to 223 city-level nodes"],
      ["-P", "Don't create a results page"],
      ["-j  -E  -n", "JSON output / English report / no colors"],
    ],
    examplesTitle: "Examples",
    examples: [
      [`${COMMAND} -A -E`, "Full check-up, English"],
      [`${COMMAND} -I -E`, "IP quality only"],
      [`${COMMAND} -I -E -x socks5h://127.0.0.1:1080`, "Check a proxy exit"],
      [`${COMMAND} -A -E -j > report.json`, "Save as JSON"],
    ],
    dataTitle: "About your data",
    requireTitle: "Requirements",
    require: [
      "bash 3.2+ and curl. Most complete on Linux; macOS covers IP quality and most network checks.",
      "Benchmarks need sysbench and fio; on bare metal, disk health and memory modules also need smartmontools and dmidecode. You are asked once before starting, and they install by default after 15 s. Without them those parts are skipped or measured roughly with built-in tools.",
      "On Debian / Ubuntu, tools installed through APT by this run and unused new dependencies are removed on exit; existing software is kept. Tools installed by other package managers are currently kept.",
      "Nothing else is installed or changed; disk test files and Geekbench are removed afterwards.",
    ],
    privacyTitle: "What is sent",
    privacy: [
      "Checks run on your machine; results are sent to sh.cd to build the report: hardware model and scores, disk health, unlock and SMTP results, latency, per-hop route IPs and speed.",
      "With -g, Geekbench uploads its results publicly to Geekbench Browser; the report only links to that page.",
      "Each run gets a results page at sh.cd/results/… to share as a link or Markdown; IPs show only the first two parts, pages are kept for 365 days, and -P turns it off.",
      "Only the IP making the request is looked up — no other IP can be queried.",
      "No hostname, files or credentials are read or sent, and no disk or memory serial numbers.",
    ],
  },
}

const HOME_CSS = `
.home-hero { padding-block: var(--space-16) var(--space-12); }
.eyebrow-link { margin-left: var(--space-2); color: var(--color-primary-strong); }
.eyebrow-link:hover { text-decoration: underline; text-underline-offset: 3px; }

.cursor { display: inline-block; width: 0.6em; height: 1.1em; margin-left: var(--space-1); background: var(--color-primary); vertical-align: text-bottom; animation: blink 1.1s steps(1) infinite; }
@keyframes blink { 50% { opacity: 0; } }
.term .cursor { height: 1.2em; margin: 0; }
.term .logo { display: block; line-height: 1.25; }

.stats { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); margin-top: var(--space-12); border-top: 1px solid var(--color-neutral-200); }
.stat { padding: var(--space-4) var(--space-4) 0 0; }
.stat b { display: flex; align-items: baseline; gap: var(--space-1); font-size: var(--text-2xl); font-weight: 600; line-height: 1.25; }
.stat small { font-size: var(--text-sm); font-weight: 400; color: var(--color-neutral-500); }
.stat span { font-size: var(--text-sm); color: var(--color-neutral-500); }

/* —— 章节标题: 呼应终端报告的阶段标题条 —— */
.sec-head { display: flex; align-items: center; gap: var(--space-3); margin-bottom: var(--space-6); }
.sec-head::before { content: ""; width: var(--space-3); height: var(--space-3); background: var(--color-primary); }
.sec-head h2 { margin: 0; font-size: var(--text-lg); font-weight: 600; line-height: 1.25; white-space: nowrap; }
.sec-head .rule { flex: 1; height: 1px; background: var(--color-neutral-200); }
.sec-head .sec-meta { font-size: var(--text-sm); color: var(--color-neutral-400); white-space: nowrap; }

/* —— 检测内容 —— */
.stages { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: var(--space-8); margin: 0; padding: 0; list-style: none; }
.stage { padding-top: var(--space-4); border-top: 2px solid var(--color-neutral-900); }
.stage-top { display: flex; align-items: baseline; justify-content: space-between; gap: var(--space-3); }
.stage-no { font-size: var(--text-sm); color: var(--color-primary-strong); font-weight: 600; }
.stage-flag { font-size: var(--text-xs); padding: 0 var(--space-2); border: 1px solid var(--color-neutral-300); border-radius: var(--radius-sm); color: var(--color-neutral-500); }
.stage h3 { margin: var(--space-2) 0 0; font-size: var(--text-lg); font-weight: 600; line-height: 1.25; }
.stage-time { margin: var(--space-1) 0 var(--space-4); font-size: var(--text-sm); color: var(--color-neutral-400); }
.stage li { display: flex; gap: var(--space-2); padding-block: var(--space-2); border-bottom: 1px solid var(--color-neutral-100); }
.stage li::before { content: "·"; color: var(--color-neutral-400); }

/* —— 参数与示例 —— */
.opts { display: grid; grid-template-columns: max-content minmax(0, 1fr); margin: 0; font-size: var(--text-sm); }
.opts dt, .opts dd { margin: 0; padding-block: var(--space-2); border-bottom: 1px solid var(--color-neutral-100); }
.opts dt { padding-right: var(--space-6); font-weight: 600; white-space: pre; }
.opts dd { color: var(--color-neutral-500); overflow-wrap: anywhere; }
.examples { display: grid; grid-template-columns: minmax(0, 1fr); gap: var(--space-3); margin: 0; padding: 0; list-style: none; }
.example { border: 1px solid var(--color-neutral-200); border-radius: var(--radius-md); background: var(--color-neutral-50); }
.example-note { padding: var(--space-2) var(--space-4) 0; font-size: var(--text-xs); color: var(--color-neutral-500); }
.example-row { display: flex; align-items: flex-start; gap: var(--space-2); padding: var(--space-1) var(--space-2) var(--space-2) var(--space-4); }
.example code { flex: 1; min-width: 0; overflow-wrap: anywhere; font: 400 var(--text-sm)/1.5 var(--font-mono); }
.btn-ghost { display: inline-flex; align-items: center; justify-content: center; width: var(--space-8); height: var(--space-8); flex: none; border: 0; border-radius: var(--radius-sm); background: transparent; color: var(--color-neutral-500); cursor: pointer; }
.btn-ghost:hover { background: var(--color-neutral-200); color: var(--color-neutral-900); }
.btn-ghost.done { color: var(--color-primary-strong); }

@media (max-width: 960px) {
  .stages { grid-template-columns: minmax(0, 1fr); gap: var(--space-6); }
}

@media (max-width: 720px) {
  .sec-head .rule { display: none; }
  .sec-head .sec-meta { min-width: 0; margin-left: auto; overflow: hidden; text-overflow: ellipsis; font-size: var(--text-xs); }
  .eyebrow-link { margin-left: 0; }
  .home-hero { padding-block: var(--space-12) var(--space-8); }
  .stats { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .stat:nth-child(3) { padding-left: 0; border-left: 0; }
  .stat:nth-child(n + 3) { border-top: 1px solid var(--color-neutral-200); margin-top: var(--space-4); }
  .opts dt { white-space: normal; }
}

@media (prefers-reduced-motion: reduce) {
  .cursor { animation: none; }
}
`

const cache = new Map<Lang, string>()

export function landingPage(lang: Lang): string {
  const hit = cache.get(lang)
  if (hit) return hit
  const t = COPY[lang]
  const reports = sampleReports(lang)
  const order: SampleTab[] = ["summary", "hw", "ip", "net"]

  const html = `${pageHead(lang, "home", t.title, t.description, COMMAND_CSS + REPORT_CSS + HOME_CSS, { analytics: true })}
<body>
${siteHeader(lang, "home")}

<main class="wrap">
  <div class="home-hero">
    <p class="eyebrow">${t.eyebrow.replace("{logo}", cleanipLogo(14))}<a class="eyebrow-link" href="${href("changelog", lang)}">v${VERSION} · ${t.changelog} →</a></p>
    <h1>${t.heading[0]}<br><span class="dim">${t.heading[1]}</span></h1>
    <p class="lead">${t.lead}</p>
    ${commandBox(lang, true)}
    <ul class="meta">
      ${t.meta.map((m) => `<li>${m}</li>`).join("")}
    </ul>
    <div class="stats">
      ${t.stats.map(([n, unit, label]) => `<div class="stat"><b>${n}${unit ? `<small>${unit}</small>` : ""}</b><span>${label}</span></div>`).join("")}
    </div>
  </div>

  <section id="sample" aria-labelledby="sample-title">
    <div class="sec-head"><h2 id="sample-title">${t.sampleTitle}</h2><span class="rule"></span><span class="sec-meta">${t.sampleMeta}</span></div>
    <div class="sample">
      <div class="sample-tabs" role="tablist" aria-label="${t.sampleTitle}" aria-orientation="vertical">
        ${order.map((k, i) => `<button class="sample-tab" type="button" role="tab" id="tab-${k}" aria-controls="panel-${k}" aria-selected="${i === 0}" tabindex="${i === 0 ? 0 : -1}"><span class="tab-name">${t.tabs[k][0]}</span><span class="tab-desc">${t.tabs[k][1]}</span></button>`).join("\n        ")}
      </div>
      <div class="term-win">
        <div class="term-bar"><span class="term-cmd"><b>$</b> ${escapeHtml(COMMAND)} -A${lang === "en" ? " -E" : ""}</span></div>
        ${order.map((k, i) => `<pre class="term" id="panel-${k}" role="tabpanel" aria-labelledby="tab-${k}" tabindex="0"${i === 0 ? "" : " hidden"}>${reportHtml(reports[k])}\n\n  <span class="a-g">$</span> <span class="cursor" aria-hidden="true"></span></pre>`).join("\n        ")}
      </div>
    </div>
  </section>

  <section id="checks" aria-labelledby="checks-title">
    <div class="sec-head"><h2 id="checks-title">${t.checksTitle}</h2><span class="rule"></span><span class="sec-meta">${t.checksMeta}</span></div>
    <ol class="stages">
      ${t.stages.map((s, i) => `<li class="stage">
        <div class="stage-top"><span class="stage-no">0${i + 1}</span><span class="stage-flag">${s.flag}</span></div>
        <h3>${s.name}</h3>
        <p class="stage-time">${s.time}</p>
        <ul>${s.items.map((x) => `<li>${escapeHtml(x)}</li>`).join("")}</ul>
      </li>`).join("\n      ")}
    </ol>
  </section>

  <section id="options" aria-labelledby="options-title">
    <div class="sec-head"><h2 id="options-title">${t.optionsTitle}</h2><span class="rule"></span><span class="sec-meta">${t.optionsMeta}</span></div>
    <div class="two">
      <dl class="opts">
        ${t.options.map(([flag, desc]) => `<dt>${escapeHtml(flag)}</dt><dd>${escapeHtml(desc)}</dd>`).join("\n        ")}
      </dl>
      <div>
        <h3 class="sub">${t.examplesTitle}</h3>
        <ul class="examples">
          ${t.examples.map(([cmd, note]) => `<li class="example"><div class="example-note">${escapeHtml(note)}</div><div class="example-row"><code>${escapeHtml(cmd)}</code><button class="btn-ghost" type="button" data-copy="${escapeHtml(cmd)}" aria-label="${COPY_LABEL[lang]}">${icon("copy", 16)}</button></div></li>`).join("\n          ")}
        </ul>
      </div>
    </div>
  </section>

  <section id="data" aria-labelledby="data-title">
    <div class="sec-head"><h2 id="data-title">${t.dataTitle}</h2><span class="rule"></span></div>
    <div class="two">
      <div><h3 class="sub">${t.requireTitle}</h3><ul class="notes">${t.require.map((x) => `<li>${escapeHtml(x)}</li>`).join("")}</ul></div>
      <div><h3 class="sub">${t.privacyTitle}</h3><ul class="notes">${t.privacy.map((x) => `<li>${escapeHtml(x)}</li>`).join("")}</ul></div>
    </div>
  </section>
</main>

${siteFooter(lang)}
<script>${copyScript(lang)}
${tabScript(true)}</script>
</body>
</html>
`
  cache.set(lang, html)
  return html
}
