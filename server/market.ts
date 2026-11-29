// CleanIP 交易市场体检: 脚本带 -m <码> 运行时, 每个阶段除了照常生成报告, 还把整理好的要点推给 CleanIP。
//
// 码由 CleanIP 交易市场发给卖家 (发布商品) 或买家 (订单验收), 8–16 位字母数字, 一个码对应一个商品或订单。
// 推送内容只在带码时生成, 包含运行者的完整出口 IP: CleanIP 用它证明这台机器在码的持有人手里。
//
//   POST $CLEANIP_API/api/v2/market/checkup
//   x-market-signature: hex(HMAC-SHA256(MARKET_PUSH_SECRET, body))
//   { code, result_id, result_url, updated, data: MarketData }
//
// 每推一次都是这次运行到目前为止的全部要点 (按结果编号合并, 存 $DATA_DIR/market/<编号>.json), CleanIP 按码覆盖。

import { createHmac } from "node:crypto"
import { mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs"
import { resolve } from "node:path"
import { ipTypeText, type IpReport } from "./render/base"
import type { HwData } from "./render/hw"
import type { IpcheckLocal } from "./render/local"
import type { NetData } from "./render/net"
import { classifyRoute } from "./render/route"
import { bestBandwidth, routeTops } from "./render/summary"
import { median, num, rttSamples } from "./render/util"
import { resultId, resultUrl } from "./results"

export const MARKET_CODE = /^[A-Za-z0-9]{8,16}$/

type Carrier = "ct" | "cu" | "cm"

export interface MarketData {
  ip4?: string
  ip6?: string
  hw?: {
    virt: string | null
    cpu_model: string | null
    cores: number | null
    mem_bytes: number | null
    disk_bytes: number | null
    bench_single: number | null
    bench_multi: number | null
    /** 4K 随机 Q32 读 / 写, KiB/s */
    r4q32_read: number | null
    r4q32_write: number | null
  }
  /** 体检时 CleanIP 对这个出口的结论 */
  ip?: { score: number | null, type: string, native: string, location: string, asn: string }
  media?: Record<string, { status: string, region: string }>
  /** 25 端口能连上任何一家邮箱 = true; 没测为 null */
  smtp25?: boolean | null
  net?: {
    nat: string | null
    v6: boolean | null
    /** 每个运营商三城里最常见的线路 */
    lines: Partial<Record<Carrier, { code: string, label: string }>>
    /** 北京 / 上海 / 广州 (bj / sh / gd) × 三网 */
    routes: Array<{ city: string, carrier: Carrier, code: string, label: string }>
    /** 各运营商全国延迟中位数的平均 (ms) */
    latency: Partial<Record<Carrier, number>>
    down_mbps: number | null
    up_mbps: number | null
  }
}

export function marketHw(hw: HwData): MarketData["hw"] {
  const r4 = hw.bench.disk.r4q32
  const t = r4 ? (r4.length >= 6 ? [r4[0], r4[1], r4[3], r4[4]] : r4) : null
  return {
    virt: hw.virt,
    cpu_model: hw.cpu?.[0] || null,
    cores: hw.cpu?.[1] ? num(hw.cpu[1]) : null,
    mem_bytes: hw.mem ? num(hw.mem[0]) : null,
    disk_bytes: hw.disk ? num(hw.disk[1]) : null,
    bench_single: hw.bench.cpu ? num(hw.bench.cpu[1]) : null,
    bench_multi: hw.bench.cpu ? num(hw.bench.cpu[2]) : null,
    r4q32_read: t ? num(t[0]) : null,
    r4q32_write: t ? num(t[2]) : null,
  }
}

export function marketLocal(local: IpcheckLocal): Pick<MarketData, "media" | "smtp25"> {
  const media: Record<string, { status: string, region: string }> = {}
  for (const [k, v] of Object.entries(local.media)) media[k] = { status: v.status, region: v.region }
  return {
    media,
    smtp25: local.mail ? Object.values(local.mail).some((s) => s === "ok") : null,
  }
}

export function marketIp(r: IpReport): MarketData["ip"] {
  const geo = r.geo || {}
  const net = r.network || {}
  const pur = r.purity || {}
  return {
    score: typeof pur.score === "number" ? pur.score : null,
    type: pur.ip_type ? ipTypeText(String(pur.ip_type), "zh") : "",
    native: pur.native_label ? String(pur.native_label) : "",
    location: [geo.country, geo.region !== geo.city ? geo.region : "", geo.city].filter(Boolean).join(" · "),
    asn: net.asn ? `AS${net.asn}${net.asn_name || net.asn_org ? ` ${net.asn_name || net.asn_org}` : ""}` : "",
  }
}

export function marketNet(net: NetData): MarketData["net"] {
  const lines: Partial<Record<Carrier, { code: string, label: string }>> = {}
  for (const t of routeTops(net)) lines[t.carrier] = { code: t.cls.code, label: t.cls.label[0] }
  // 只取北京 / 上海 / 广州三城 (-R 全省回程时 routes 有 31 省)
  const routes = net.routes.filter((r) => r.hops.length && ["bj", "sh", "gd"].includes(r.city)).map((r) => {
    const cls = classifyRoute(r.carrier, r.hops)
    return { city: r.city, carrier: r.carrier, code: cls.code, label: cls.label[0] }
  })
  const latency: Partial<Record<Carrier, number>> = {}
  for (const c of ["ct", "cu", "cm"] as const) {
    const meds = net.latency.filter((x) => x.carrier === c)
      .map((x) => median(rttSamples(x.samples).values.filter((s): s is number => s !== null)))
      .filter((m): m is number => m !== null)
    if (meds.length) latency[c] = Math.round(meds.reduce((s, m) => s + m, 0) / meds.length)
  }
  const bw = bestBandwidth(net)
  return { nat: net.nat?.kind ?? null, v6: net.v6, lines, routes, latency, down_mbps: bw?.down ?? null, up_mbps: bw?.up ?? null }
}

// —— 合并与推送 ——

const env = (k: string) => String(process.env[k] || "").trim()
const dir = () => resolve(process.env.DATA_DIR || "data", "market")

interface Stored {
  code: string
  data: MarketData
}

function load(id: string): Stored | null {
  try {
    return JSON.parse(readFileSync(resolve(dir(), `${id}.json`), "utf8")) as Stored
  } catch {
    return null
  }
}

/** 把这一阶段的要点并进这次运行的记录, 返回合并后的全部要点 (码与已存的不一致时不合并) */
export function mergeMarket(runKey: string, code: string, caller: string, part: Partial<MarketData>): { id: string, data: MarketData } | null {
  const id = resultId(runKey)
  const prev = load(id)
  if (prev && prev.code !== code) return null
  const data: MarketData = { ...(prev?.data ?? {}), ...part }
  if (caller.includes(":")) data.ip6 = caller
  else if (caller) data.ip4 = caller
  try {
    mkdirSync(dir(), { recursive: true })
    const file = resolve(dir(), `${id}.json`)
    writeFileSync(`${file}.tmp`, JSON.stringify({ code, data } satisfies Stored))
    renameSync(`${file}.tmp`, file)
  } catch (e) {
    console.error(`[sh.cd] market ${id} not saved: ${e instanceof Error ? e.message : e}`)
  }
  return { id, data }
}

export function signMarket(body: string, secret: string): string {
  return createHmac("sha256", secret).update(body).digest("hex")
}

/** 推给 CleanIP; 失败只记日志, 不影响终端报告。返回是否推送成功 */
export async function pushMarket(code: string, id: string, data: MarketData): Promise<boolean> {
  const api = env("CLEANIP_API").replace(/\/+$/, "")
  const secret = env("MARKET_PUSH_SECRET")
  if (!api || !secret) return false
  const body = JSON.stringify({ code, result_id: id, result_url: resultUrl(id), updated: Date.now(), data })
  try {
    const res = await fetch(`${api}/api/v2/market/checkup`, {
      method: "POST",
      headers: { "content-type": "application/json", "user-agent": "sh.cd (+https://sh.cd)", "x-market-signature": signMarket(body, secret) },
      body,
      signal: AbortSignal.timeout(8000),
    })
    if (!res.ok) console.error(`[sh.cd] market push ${id} → HTTP ${res.status}`)
    return res.ok
  } catch (e) {
    console.error(`[sh.cd] market push ${id} failed: ${e instanceof Error ? e.message : e}`)
    return false
  }
}
