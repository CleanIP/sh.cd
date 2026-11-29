import { expect, test } from "bun:test";
import { createRenderer } from "../server/render/base";
import { dnsblHits, renderIpDetail, type FullReport } from "../server/render/ip";
import { renderSummary } from "../server/render/summary";

const report = (risk: Record<string, unknown>, withCheck = true): FullReport => ({
  ok: true, ip: "203.0.113.10", purity: { score: 20, grade: "F" }, risk: { dnsbl_checked: true, ...risk },
  checks: [
    { key: "vpn", label: "VPN 检测", verdict: "未检测到 VPN", status: "pass" },
    ...(withCheck ? [{ key: "dnsbl", label: "DNSBL 黑名单", verdict: "命中 3 个 DNSBL", status: "warn" }] : []),
  ],
} as FullReport);

const detail = (r: FullReport) => renderIpDetail(createRenderer("zh", false), r).join("\n");
const summary = (r: FullReport) => renderSummary(createRenderer("zh", false), { ip: r, took: 10 } as any).join("\n");

test("只有数量时按数量算, 不显示未命中", () => {
  expect(dnsblHits({ dnsbl_count: 3 })).toEqual({ names: [], count: 3 });
  expect(dnsblHits({ dnsbl_count: 1, dnsbl_listed: ["a.example", "b.example"] }).count).toBe(2);
  const r = report({ dnsbl_count: 3 });
  expect(detail(r)).not.toContain("未命中");
  expect(detail(r)).not.toMatch(/\n\s+黑名单 /);
  expect(summary(r)).toContain("黑名单 3");
});

test("没有 DNSBL 检测行时单独列出数量", () => {
  expect(detail(report({ dnsbl_count: 3 }, false))).toMatch(/黑名单\s+命中 3 个/);
  expect(detail(report({ dnsbl_count: 0 }, false))).toMatch(/黑名单\s+未命中/);
});

test("有名单名称时照常列出", () => {
  expect(detail(report({ dnsbl_count: 1, dnsbl_listed: ["all.s5h.net"] }))).toMatch(/黑名单\s+all\.s5h\.net/);
});
