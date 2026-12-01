import { afterAll, describe, expect, test } from "bun:test";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const DATA = mkdtempSync(join(tmpdir(), "shcd-market-"));
process.env.DATA_DIR = DATA;
afterAll(() => rmSync(DATA, { recursive: true, force: true }));

const { parseIpcheckFields } = await import("../server/render/local");
const { parseHw } = await import("../server/render/hw");
const M = await import("../server/market");
const { resultId } = await import("../server/results");

const KEY = "0123456789abcdef0123456789abcdef";

describe("交易市场体检要点", () => {
  test("硬件: 型号、核数、内存、硬盘、跑分、4K Q32", () => {
    const hw = parseHw({
      hw_virt: "kvm",
      hw_cpu: "AMD EPYC 7B13|2|2|1|2450|0",
      hw_mem: "2147483648|1|1|0|0",
      hw_disk: "1|42949672960|1|1|1|vda1|",
      bn_cpu: "sysbench|1862.00|3598.00|2",
      bn_r4q32: "319488|79872|900|293888|73472|1200",
    })!;
    expect(M.marketHw(hw)).toEqual({
      virt: "kvm", cpu_model: "AMD EPYC 7B13", cores: 2, mem_bytes: 2147483648, disk_bytes: 42949672960,
      bench_single: 1862, bench_multi: 3598, r4q32_read: 319488, r4q32_write: 293888,
    });
  });

  test("SMTP 25 区分已连通、连不上和未检测", () => {
    const smtp25 = (fields: Record<string, string>) => M.marketLocal(parseIpcheckFields(fields)).smtp25;
    expect(smtp25({ mail_gmx: "reject", mail_sina: "fail" })).toBe(true);
    expect(smtp25({ mail_gmx: "ok" })).toBe(true);
    expect(smtp25({ mail_gmx: "fail", mail_gmx_587: "ok" })).toBe(false);
    expect(smtp25({})).toBeNull();
  });

  test("合并: 各阶段要点累积, IPv4 / IPv6 出口分开记", () => {
    M.mergeMarket(KEY, "k7Q2mX9a", "203.0.113.45", { smtp25: false });
    const r = M.mergeMarket(KEY, "k7Q2mX9a", "2001:db8::1", {})!;
    expect(r.id).toBe(resultId(KEY));
    expect(r.data).toEqual({ smtp25: false, ip4: "203.0.113.45", ip6: "2001:db8::1" });
  });

  test("同一次运行换了码不合并", () => {
    expect(M.mergeMarket(KEY, "OtherCode1", "203.0.113.45", {})).toBeNull();
  });

  test("码格式", () => {
    expect(M.MARKET_CODE.test("k7Q2mX9a")).toBe(true);
    expect(M.MARKET_CODE.test("short")).toBe(false);
    expect(M.MARKET_CODE.test("abc-defgh")).toBe(false);
  });

  test("签名与 CleanIP 一致: HMAC-SHA256 十六进制", () => {
    expect(M.signMarket("{}", "secret")).toBe("77325902caca812dc259733aacd046b73817372c777b8d95b402647474516e13");
  });
});
