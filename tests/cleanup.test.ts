import { describe, expect, test } from "bun:test";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

// Run isolated installation / cleanup functions, never the actual checker or a real package manager.
const source = readFileSync(new URL("../check.sh", import.meta.url), "utf8");
const functions = ["cleanup", "apt_package_snapshot", "apt_record_new_packages", "apt_remove_new_packages", "cleanup_bench_tools", "ensure_bench_tools"].map((name) => {
  const definition = source.match(new RegExp(`^${name}\\(\\) \\{[\\s\\S]*?^\\}`, "m"))?.[0];
  if (!definition) throw new Error(`Missing shell function: ${name}`);
  return definition;
}).join("\n");

const dpkg = `#!/bin/bash
if [ -f "$FIXTURE_ROOT/dpkg-fail-once" ]; then
  rm "$FIXTURE_ROOT/dpkg-fail-once"
  exit 1
fi
cat "$FAKE_DPKG_STATE"
`;

const apt = `#!/bin/bash
printf '%s\\n' "$*" >> "$FAKE_APT_LOG"
simulate=0 operation='' targets=''
for arg in "$@"; do
  if [ -n "$operation" ]; then
    targets="$targets $arg"
  else
    case "$arg" in -s) simulate=1 ;; remove|autoremove|install|update) operation=$arg ;; esac
  fi
done
if [ "$operation" = install ]; then
  for pkg in $targets; do
    case "$pkg" in -*) continue ;; esac
    printf 'installed %s\\n' "$pkg" >> "$FAKE_DPKG_STATE"
  done
  cat "$FIXTURE_ROOT/install-dependencies" >> "$FAKE_DPKG_STATE"
elif [ "$operation" = update ]; then
  exit 0
elif [ "$operation" = autoremove ]; then
  # A real autoremove is an error, even in the fake: historical orphans must survive.
  [ "$simulate" = 1 ] || exit 91
  cat "$FIXTURE_ROOT/autoremove-plan"
elif [ "$operation" = remove ] && [ "$simulate" = 1 ]; then
  for pkg in $targets; do printf 'Remv %s [1.0]\\n' "$pkg"; done
  cat "$FIXTURE_ROOT/extra-plan"
elif [ "$operation" = remove ]; then
  if [ "$FAKE_REMOVE_FAIL" = 1 ]; then
    printf 'package-manager stdout must stay out of JSON\\n'
    printf 'package-manager stderr must stay out of JSON\\n' >&2
    exit 42
  fi
  # Removing an unqualified name also removes other architectures in this fixture.
  awk -v targets="$targets" '
    BEGIN { n=split(targets, names, " "); for (i=1; i<=n; i++) selected[names[i]]=1 }
    { base=$2; sub(/:.*/, "", base); if (!selected[$2] && !selected[base]) print }
  ' "$FAKE_DPKG_STATE" > "$FAKE_DPKG_STATE.next"
  mv "$FAKE_DPKG_STATE.next" "$FAKE_DPKG_STATE"
else
  exit 92
fi
`;

type Fixture = {
  before: string;
  after: string;
  autoremove?: string;
  extraPlan?: string;
  removeFails?: boolean;
  installDependencies?: string;
  body?: string;
};

function runCleanup(fixture: Fixture) {
  const root = mkdtempSync(join(tmpdir(), "shcd-cleanup-test-"));
  const bin = join(root, "bin");
  const work = join(root, "work");
  mkdirSync(bin);
  mkdirSync(work);
  for (const [name, script] of [["apt-get", apt], ["dpkg-query", dpkg]]) {
    const path = join(bin, name!);
    writeFileSync(path, script!);
    chmodSync(path, 0o755);
  }
  writeFileSync(join(root, "state"), fixture.before);
  writeFileSync(join(root, "after"), fixture.after);
  writeFileSync(join(root, "autoremove-plan"), fixture.autoremove ?? "");
  writeFileSync(join(root, "extra-plan"), fixture.extraPlan ?? "");
  writeFileSync(join(root, "install-dependencies"), fixture.installDependencies ?? "");
  writeFileSync(join(root, "calls"), "");
  const script = `
BENCH_PM=apt-get
BENCH_SUDO=''
BENCH_PACKAGES='sysbench fio smartmontools dmidecode'
BENCH_FILE=''
GB_DIR=''
TMP="$FIXTURE_ROOT/work"
t() { printf '%s' "$1"; }
progress_done() { :; }
${functions}
apt_package_snapshot "$TMP/packages.before" || exit 90
cp "$FIXTURE_ROOT/after" "$FAKE_DPKG_STATE"
${fixture.body ?? "apt_record_new_packages && cleanup_bench_tools"}
`;
  try {
    const result = Bun.spawnSync(["/bin/bash", "-c", script], {
      env: {
        PATH: `${bin}:/usr/bin:/bin`,
        FIXTURE_ROOT: root,
        FAKE_DPKG_STATE: join(root, "state"),
        FAKE_APT_LOG: join(root, "calls"),
        FAKE_REMOVE_FAIL: fixture.removeFails ? "1" : "0",
      },
      timeout: 5_000,
    });
    return {
      status: result.exitCode,
      stdout: result.stdout.toString(),
      stderr: result.stderr.toString(),
      calls: readFileSync(join(root, "calls"), "utf8").trim().split("\n").filter(Boolean).map((call) => call.split(" ")),
      packageState: readFileSync(join(root, "state"), "utf8"),
      packages: readFileSync(join(root, "state"), "utf8").trim().split("\n").filter(Boolean).map((line) => line.split(" ")[1]!),
      workExists: existsSync(work),
    };
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

function removed(calls: string[][]) {
  return calls.filter((args) => args.includes("remove") && !args.includes("-s")).flatMap((args) => args.slice(args.indexOf("remove") + 1)).sort();
}

describe("Debian / Ubuntu benchmark package cleanup", () => {
  test("keeps each pre-existing tool, including partially installed packages, and removes new tools", () => {
    const tools = ["sysbench", "fio", "smartmontools", "dmidecode"];
    const states = ["installed", "half-configured", "unpacked", "half-installed"];
    for (let index = 0; index < tools.length; index++) {
      const existing = tools[index]!;
      const result = runCleanup({
        before: `installed curl\n${states[index]} ${existing}\n`,
        after: `installed curl\n${tools.map((name) => `installed ${name}`).join("\n")}\n`,
      });
      expect(result.status).toBe(0);
      expect(result.packages.sort()).toEqual(["curl", existing].sort());
      expect(removed(result.calls)).toEqual(tools.filter((name) => name !== existing).sort());
    }
  });

  test("removes only unused new dependencies and keeps historical orphans and dependencies still in use", () => {
    const result = runCleanup({
      before: "installed curl\ninstalled old-orphan\n",
      after: "installed curl\ninstalled old-orphan\ninstalled sysbench\ninstalled new-unused\ninstalled new-used\n",
      autoremove: "Remv old-orphan [1.0]\nRemv new-unused [1.0]\n",
    });
    expect(result.status).toBe(0);
    expect(result.packages.sort()).toEqual(["curl", "new-used", "old-orphan"]);
    expect(removed(result.calls)).toEqual(["new-unused", "sysbench"]);
    expect(result.calls.filter((args) => args.includes("autoremove"))).toEqual([["-s", "autoremove"]]);
    for (const args of result.calls.filter((args) => args.includes("remove"))) {
      expect(args).toContain("APT::Get::AutomaticRemove=false");
    }
  });

  test("protects tools recorded in dpkg even when their commands are unavailable", () => {
    const packages = "installed curl\ninstalled sysbench\ninstalled fio\ninstalled smartmontools\ninstalled dmidecode\n";
    const result = runCleanup({
      before: packages,
      after: packages,
      body: `
command() { case "$2" in sysbench|fio|smartctl|dmidecode) return 1 ;; *) builtin command "$@" ;; esac; }
for tool in sysbench fio smartctl dmidecode; do command -v "$tool" && exit 88; done
apt_record_new_packages && cleanup_bench_tools
`,
    });
    expect(result.status).toBe(0);
    expect(result.packages).toHaveLength(5);
    expect(result.calls).toEqual([]);
  });

  test("recovers missing added-package records after a partially successful or interrupted install", () => {
    for (const failedSnapshot of [false, true]) {
      const result = runCleanup({
        before: "installed curl\n",
        after: "installed curl\ninstalled sysbench\nunpacked new-dependency\n",
        autoremove: "Remv new-dependency [1.0]\n",
        body: `${failedSnapshot ? 'touch "$FIXTURE_ROOT/dpkg-fail-once"\napt_record_new_packages && exit 89' : ""}\ncleanup_bench_tools`,
      });
      expect(result.status).toBe(0);
      expect(result.packages).toEqual(["curl"]);
      expect(removed(result.calls)).toEqual(["new-dependency", "sysbench"]);
    }
  });

  test("skips an entire unsafe removal plan that affects an existing package or installs another package", () => {
    for (const extraPlan of ["Remv curl [1.0]\n", "Inst unrelated (1.0 repository)\n", "Conf curl (1.0)\n"]) {
      const result = runCleanup({ before: "installed curl\n", after: "installed curl\ninstalled sysbench\n", extraPlan });
      expect(result.status).toBe(0);
      expect(result.packages).toEqual(["curl", "sysbench"]);
      expect(removed(result.calls)).toEqual([]);
      expect(result.calls).toHaveLength(1);
      expect(result.stderr).toContain("工具清理失败或会影响原有软件包");
    }
  });

  test("cleanup failures stay on stderr, preserve JSON stdout and the original exit status, and delete temporary files", () => {
    const result = runCleanup({
      before: "installed curl\n",
      after: "installed curl\ninstalled sysbench\n",
      removeFails: true,
      body: `apt_record_new_packages
trap cleanup EXIT
printf '{"ok":true}\\n'
exit 7`,
    });
    expect(result.status).toBe(7);
    expect(result.stdout).toBe('{"ok":true}\n');
    expect(result.stderr).toContain("工具清理失败或会影响原有软件包");
    expect(result.stderr).not.toContain("package-manager");
    expect(result.workExists).toBe(false);
    expect(result.packages).toEqual(["curl", "sysbench"]);
  });

  test("INT and TERM still clean up and retain the script's interruption status", () => {
    for (const signal of ["INT", "TERM"]) {
      const result = runCleanup({
        before: "installed curl\n",
        after: "installed curl\ninstalled sysbench\n",
        removeFails: true,
        body: `apt_record_new_packages
trap cleanup EXIT
trap 'exit 130' INT TERM
printf '{"interrupted":true}\\n'
kill -${signal} $$
exit 89`,
      });
      expect(result.status).toBe(130);
      expect(result.stdout).toBe('{"interrupted":true}\n');
      expect(result.stderr).toContain("工具清理失败或会影响原有软件包");
      expect(result.workExists).toBe(false);
    }
  });

  test("supports an empty baseline and protects existing package names across architectures", () => {
    const empty = runCleanup({ before: "", after: "installed sysbench\n" });
    expect(empty.status).toBe(0);
    expect(empty.packages).toEqual([]);
    expect(removed(empty.calls)).toEqual(["sysbench"]);

    const multiarch = runCleanup({
      before: "installed curl\ninstalled fio:amd64\n",
      after: "installed curl\ninstalled fio:amd64\ninstalled fio:i386\ninstalled sysbench:arm64\ninstalled new-library:arm64\n",
      autoremove: "Remv fio:i386 [1.0]\nRemv new-library:arm64 [1.0]\n",
    });
    expect(multiarch.status).toBe(0);
    expect(multiarch.packages.sort()).toEqual(["curl", "fio:amd64", "fio:i386"]);
    expect(removed(multiarch.calls)).toEqual(["new-library:arm64", "sysbench"]);
  });

  test("recomputes interrupted temporary records and never accepts a failed write as a complete added-package record", () => {
    for (const partial of ["", "sysbench\\n"]) {
      const result = runCleanup({
        before: "installed curl\n",
        after: "installed curl\ninstalled sysbench\ninstalled fio\ninstalled new-dependency\n",
        autoremove: "Remv new-dependency [1.0]\n",
        body: `printf '${partial}' > "$TMP/packages.added.new"\ncleanup_bench_tools`,
      });
      expect(result.status).toBe(0);
      expect(result.packages).toEqual(["curl"]);
      expect(removed(result.calls)).toEqual(["fio", "new-dependency", "sysbench"]);
    }

    const failedWrite = runCleanup({
      before: "installed curl\n",
      after: "installed curl\ninstalled sysbench\n",
      body: `mkdir "$TMP/packages.added.new"
apt_record_new_packages && exit 89
[ ! -f "$TMP/packages.added" ] || exit 88
rmdir "$TMP/packages.added.new"
cleanup_bench_tools`,
    });
    expect(failedWrite.status).toBe(0);
    expect(failedWrite.packages).toEqual(["curl"]);
    expect(removed(failedWrite.calls)).toEqual(["sysbench"]);
  });

  test("resolves omitted dependency architectures only when the remaining candidate is unique", () => {
    const mixed = runCleanup({
      before: "installed curl\n",
      after: "installed curl\ninstalled sysbench\ninstalled new-library:amd64\ninstalled new-library:arm64\n",
      autoremove: "Remv new-library [1.0]\nRemv new-library:arm64 [1.0]\n",
    });
    expect(mixed.status).toBe(0);
    expect(mixed.packages).toEqual(["curl"]);
    expect(removed(mixed.calls)).toEqual(["new-library:amd64", "new-library:arm64", "sysbench"]);

    const unique = runCleanup({
      before: "installed curl\n",
      after: "installed curl\ninstalled sysbench\ninstalled new-library:amd64\n",
      autoremove: "Remv new-library [1.0]\n",
    });
    expect(unique.status).toBe(0);
    expect(unique.packages).toEqual(["curl"]);
    expect(removed(unique.calls)).toEqual(["new-library:amd64", "sysbench"]);
  });

  test("keeps dependencies when an architecture-free plan is ambiguous or names an unavailable architecture", () => {
    for (const autoremove of ["Remv new-library [1.0]\n", "Remv new-library:i386 [1.0]\n"]) {
      const result = runCleanup({
        before: "installed curl\n",
        after: "installed curl\ninstalled sysbench\ninstalled new-library:amd64\ninstalled new-library:arm64\n",
        autoremove,
      });
      expect(result.status).toBe(0);
      expect(result.packages.sort()).toEqual(["curl", "new-library:amd64", "new-library:arm64"]);
      expect(removed(result.calls)).toEqual(["sysbench"]);
    }
  });

  test("installs only new tools and cleans them on exit without reinstalling an existing tool missing from PATH", () => {
    const baseline = "installed curl\ninstalled fio\ninstalled old-orphan\n";
    const result = runCleanup({
      before: baseline,
      after: baseline,
      installDependencies: "installed new-dependency\n",
      autoremove: "Remv old-orphan [1.0]\nRemv new-dependency [1.0]\n",
      body: `
BENCH_PM=''
BENCH_PACKAGES=''
IS_LINUX=1
AUTO_YES=1
VIRT=none
skipped() { return 1; }
progress() { :; }
id() { printf '0\\n'; }
command() { case "$2" in sysbench|fio|smartctl|dmidecode) return 1 ;; *) builtin command "$@" ;; esac; }
rm "$TMP/packages.before"
trap cleanup EXIT
ensure_bench_tools
printf '{"ok":true}\\n'
exit 0`,
    });
    expect(result.status).toBe(0);
    expect(result.stdout).toBe('{"ok":true}\n');
    expect(result.packages.sort()).toEqual(["curl", "fio", "old-orphan"]);
    const installs = result.calls.filter((args) => args.includes("install"));
    expect(installs).toHaveLength(1);
    expect(installs[0]).not.toContain("fio");
    expect(installs[0]!.filter((arg) => !arg.startsWith("-") && arg !== "install").sort()).toEqual(["dmidecode", "smartmontools", "sysbench"]);
    expect(removed(result.calls)).toEqual(["dmidecode", "new-dependency", "smartmontools", "sysbench"]);
    expect(result.workExists).toBe(false);
  });

  test("skips all APT operations when an existing package is pending configuration or marked reinstreq", () => {
    const pendingStates = ["half-installed", "unpacked", "half-configured", "triggers-awaited", "triggers-pending"];
    const states = [
      ...pendingStates.flatMap((state) => [`${state} redis-server`, `${state} redis-server ok`]),
      ...["installed", "not-installed", "config-files"].map((state) => `${state} redis-server reinstreq`),
    ];
    for (const state of states) {
      const baseline = `installed curl ok\n${state}\n`;
      const result = runCleanup({
        before: baseline,
        after: baseline,
        body: `
BENCH_PM=''
BENCH_PACKAGES=''
IS_LINUX=1
AUTO_YES=1
VIRT=none
skipped() { return 1; }
progress() { :; }
id() { printf '0\\n'; }
command() { case "$2" in sysbench|fio|smartctl|dmidecode) return 1 ;; *) builtin command "$@" ;; esac; }
trap cleanup EXIT
ensure_bench_tools
[ -z "$BENCH_PM" ] && [ -z "$BENCH_PACKAGES" ] || exit 88
printf '{"ok":true}\\n'
exit 0`,
      });
      expect(result.status).toBe(0);
      expect(result.stdout).toBe('{"ok":true}\n');
      expect(result.stderr).toContain("原有软件包尚未配置完成或需要修复");
      expect(result.calls).toEqual([]);
      expect(result.packageState).toBe(baseline);
      expect(result.workExists).toBe(false);
    }
  });

  test("accepts healthy three-column dpkg states and ignores uninstalled package records", () => {
    const baseline = "installed curl ok\ninstalled fio ok\nnot-installed old-absent ok\nconfig-files old-config ok\n";
    const result = runCleanup({
      before: baseline,
      after: baseline,
      body: `
BENCH_PM=''
BENCH_PACKAGES=''
IS_LINUX=1
AUTO_YES=1
VIRT=none
skipped() { return 1; }
progress() { :; }
id() { printf '0\\n'; }
command() { case "$2" in sysbench|fio|smartctl|dmidecode) return 1 ;; *) builtin command "$@" ;; esac; }
trap cleanup EXIT
ensure_bench_tools
exit 0`,
    });
    expect(result.status).toBe(0);
    expect(result.calls.filter((args) => args.includes("install"))).toHaveLength(1);
    expect(result.packageState).toBe(baseline);
    expect(removed(result.calls)).toEqual(["dmidecode", "smartmontools", "sysbench"]);
    expect(result.stderr).not.toContain("原有软件包尚未配置完成或需要修复");
  });
});
