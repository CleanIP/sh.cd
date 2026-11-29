#!/usr/bin/env bash
#
# sh.cd — 服务器全面体检: 硬件与性能 · IP 质量 · 网络质量 (CleanIP 出品)
#
#   bash <(curl -Ls https://sh.cd)
#
# 在终端里运行会进入菜单, 一键全检按 硬件 → IP → 网络 的顺序一口气测完, 每一项测完立即显示结果, 最后一屏总览。
# IP 情报与评分、BGP 信息来自 CleanIP; 硬件跑分、解锁、邮件端口、三网延迟与回程、测速都在本机实测,
# 测完把结果提交给 sh.cd 排版成报告。
#
# 默认不安装任何软件、不修改系统, 只依赖 bash 与 curl。CPU / 内存跑分与硬盘读写需要 sysbench、fio,
# 系统里没有时先询问, 同意才安装 (-y 直接安装); 不安装则用系统自带工具近似测量。
# Debian / Ubuntu 退出时移除本次新装的检测工具与不再需要的新增依赖, 保留原有软件包。
# 兼容 bash 3.2 (macOS 自带版本): 不用关联数组 / mapfile / ${var,,}; 变量后面紧跟中文或符号时要写 ${var}
# (UTF-8 区域设置下 bash 3.2 会把后面字符的首字节当成变量名, 输出乱码)。
#
# 源码: https://github.com/CleanIP/sh.cd    许可: MIT

VERSION="1.3.8"
API="${SHCD_API:-https://sh.cd}"

UA_BROWSER='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36'
UA_SELF="sh.cd/$VERSION (+https://sh.cd)"

# ── 参数 ────────────────────────────────────────────────────────────────

LANG_OPT=zh
ONLY_FAMILY=""
PROXY=""
IFACE=""
JSON=0
PRIVATE=0
MARKET=""
OPT_NOCOLOR=0
DEEP=0
AUTO_YES=0
FULL=0
GEEKBENCH=0
CN_SPEED=0
ROUTE_FULL=0
CITY_LAT=0
ROUTE_REUSED=0
VIRT=""
STAGES=""
SKIP=","

t() { if [ "$LANG_OPT" = en ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }

usage() {
	if [ "$LANG_OPT" = en ]; then
		cat <<EOF
sh.cd v$VERSION — server check-up by CleanIP: hardware · IP quality · network

Usage: bash <(curl -Ls https://sh.cd) [options]
Run without options in a terminal to open the menu.

  -H            Hardware & performance
  -I            IP quality
  -N            Network quality
  -A            Full check-up: hardware → IP → network (menu option 1)
  -A -d         All checks: full check-up + deep mode + Geekbench + provincial speed + hop routes (menu 2)
  -d            Deep mode: ATTO disk table, latency per route hop
  -g            Geekbench 6 (downloads about 220 MB; results are uploaded publicly to Geekbench Browser)
  -p            Speed tests to Chinese provincial servers (most block traffic from abroad)
  -R            Return routes for all 31 provinces x 3 carriers, plus large packets (menu 7)
  -c            Latency to 223 city-level nodes (on top of the 31 provinces)
  -y            Install missing tools (sysbench, fio, …) without asking

  -4 / -6       IPv4 or IPv6 only (IP quality)
  -x PROXY      Check a proxy exit, e.g. socks5h://user:pass@host:1080
  -i IFACE      Use a network interface, e.g. eth0
  -S LIST       Skip: bench,media,mail,dns,latency,route,speed
  -j            JSON output (no results page)
  -P            Don't create a results page (sh.cd/results/…)
  -m CODE       CleanIP Market check-up: send the results to the listing or order with this code
  -n            No colors
  -l zh|en      Language (-E = English)
  -h / -v       Help / version

Source: https://github.com/CleanIP/sh.cd
EOF
	else
		cat <<EOF
sh.cd v$VERSION — CleanIP 服务器全面体检: 硬件与性能 · IP 质量 · 网络质量

用法: bash <(curl -Ls https://sh.cd) [参数]
在终端里不带参数运行会进入菜单。

  -H            硬件与性能
  -I            IP 质量
  -N            网络质量
  -A            一键全检: 硬件 → IP → 网络 (同菜单第 1 项)
  -A -d         全部检测: 一键全检 + 深度模式 + Geekbench + 分省测速 + 回程详情 (同菜单第 2 项)
  -d            深度模式: 硬盘 ATTO 块大小表、回程每一跳的延迟
  -g            Geekbench 6 跑分 (下载约 220 MB, 结果会公开上传到 Geekbench 官网)
  -p            国内分省测速 (多数节点拦截境外来源, 国内服务器上测得全)
  -R            全省回程: 31 省 × 三网 + 大包 + 教育网回程 (同菜单第 7 项)
  -c            市级延迟: 在 31 省之外再测 223 个市级节点
  -y            缺少检测工具 (sysbench / fio 等) 时直接安装, 不询问

  -4 / -6       只检测 IPv4 或 IPv6 (IP 质量)
  -x PROXY      通过代理检测代理的出口, 例: socks5h://user:pass@host:1080
  -i IFACE      指定网卡, 例: eth0
  -S LIST       跳过部分检测: bench,media,mail,dns,latency,route,speed
  -j            输出 JSON (不生成结果页)
  -P            不生成结果页 (sh.cd/results/…)
  -m 码         CleanIP 交易市场体检: 结果提交给这个码对应的商品或订单
  -n            不显示颜色
  -l zh|en      语言 (-E 等同 -l en)
  -h / -v       帮助 / 版本

源码: https://github.com/CleanIP/sh.cd
EOF
	fi
}

# 先扫一遍语言参数, 让 -h 的帮助和参数报错也用对语言
for a in "$@"; do case "$a" in -E | -len* | -lEN*) LANG_OPT=en ;; esac; done

add_stage() { case " $STAGES " in *" $1 "*) ;; *) STAGES="$STAGES $1" ;; esac; }

# -a / -s 是 v0.2 的参数 (全国延迟 / 测速), 现在网络质量默认就包含, 保留兼容
while getopts ":HINAdgpRcy46x:i:asS:jPm:nl:Ehv" opt; do
	case "$opt" in
	H) add_stage hw ;;
	I) add_stage ip ;;
	N) add_stage net ;;
	A) add_stage hw; add_stage ip; add_stage net; FULL=1 ;;
	d) DEEP=1 ;;
	g) GEEKBENCH=1; add_stage hw ;;
	p) CN_SPEED=1; add_stage net ;;
	R) ROUTE_FULL=1; add_stage route ;;
	c) CITY_LAT=1; add_stage net ;;
	y) AUTO_YES=1 ;;
	4) ONLY_FAMILY=4 ;;
	6) ONLY_FAMILY=6 ;;
	x) PROXY="$OPTARG" ;;
	i) IFACE="$OPTARG" ;;
	a | s) ;;
	S) SKIP="$SKIP$OPTARG," ;;
	j) JSON=1 ;;
	P) PRIVATE=1 ;;
	m) MARKET="$OPTARG" ;;
	n) OPT_NOCOLOR=1 ;;
	l) case "$OPTARG" in en* | EN*) LANG_OPT=en ;; *) LANG_OPT=zh ;; esac ;;
	E) LANG_OPT=en ;;
	h) usage; exit 0 ;;
	v) echo "sh.cd $VERSION"; exit 0 ;;
	:) printf '%s\n' "$(t "参数 -$OPTARG 缺少值" "Option -$OPTARG requires a value")" >&2; exit 2 ;;
	*) usage >&2; exit 2 ;;
	esac
done

# 交易市场体检 (-m): 要保存结果页才能提交, 检测的必须是本机出口; 没指定检测项时跑一键全检
if [ -n "$MARKET" ]; then
	case "$MARKET" in *[!A-Za-z0-9]*) MARKET_BAD=1 ;; *) [ "${#MARKET}" -ge 8 ] && [ "${#MARKET}" -le 16 ] || MARKET_BAD=1 ;; esac
	if [ -n "${MARKET_BAD:-}" ]; then
		printf '%s\n' "$(t "-m 后面的码不对, 请从交易市场页面复制完整命令" "Invalid code after -m; copy the full command from the market page")" >&2
		exit 2
	fi
	if [ "$PRIVATE" = 1 ] || [ "$JSON" = 1 ] || [ -n "$PROXY" ]; then
		printf '%s\n' "$(t "-m 不能与 -P、-j、-x 同时使用" "-m cannot be combined with -P, -j or -x")" >&2
		exit 2
	fi
	[ -z "$STAGES" ] && { add_stage hw; add_stage ip; add_stage net; FULL=1; }
fi

skipped() { case "$SKIP" in *",$1,"*) return 0 ;; esac; return 1; }

# -A -d = 全部检测: 一键全检 + 深度模式 + Geekbench + 分省测速 + 回程路由详情 (同菜单第 2 项)
if [ "$FULL" = 1 ] && [ "$DEEP" = 1 ]; then
	add_stage route
	GEEKBENCH=1
	CN_SPEED=1
	ROUTE_FULL=1
	CITY_LAT=1
fi

if ! command -v curl >/dev/null 2>&1; then
	printf '%s\n' "$(t "需要 curl, 请先安装: apt install -y curl 或 yum install -y curl" "curl is required: apt install -y curl or yum install -y curl")" >&2
	exit 1
fi

# 颜色由服务端按这个开关输出; 重定向到文件或管道时自动关闭。遵循 NO_COLOR 约定。
COLOR=1
if [ "$OPT_NOCOLOR" = 1 ] || [ -n "${NO_COLOR:-}" ] || [ ! -t 1 ]; then COLOR=0; fi

# 终端里交互 (菜单 / 阶段之间询问 / 询问安装); 输出 JSON 或被重定向时不交互
INTERACTIVE=0
if [ "$JSON" = 0 ] && [ -t 1 ] && { [ -t 0 ] || [ -r /dev/tty ]; }; then INTERACTIVE=1; fi

if [ "$COLOR" = 1 ]; then
	C_G=$'\033[38;2;53;169;82m' C_Y=$'\033[33m' C_R=$'\033[31m' C_K=$'\033[90m' C_B=$'\033[1m' C_0=$'\033[0m'
else
	C_G="" C_Y="" C_R="" C_K="" C_B="" C_0=""
fi

IS_LINUX=0
[ "$(uname -s)" = Linux ] && IS_LINUX=1

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t shcd)
BENCH_FILE=""
BENCH_PM=""
BENCH_SUDO=""
BENCH_PACKAGES=""
cleanup() {
	local exit_code=$?
	# shellcheck disable=SC2086
	pids=$(jobs -p 2>/dev/null)
	[ -n "$pids" ] && kill -9 $pids 2>/dev/null
	[ -n "$BENCH_FILE" ] && rm -f "$BENCH_FILE" 2>/dev/null
	[ -n "$GB_DIR" ] && rm -rf "$GB_DIR" 2>/dev/null
	cleanup_bench_tools
	rm -rf "$TMP"
	return "$exit_code"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# ── 进度提示 (只写 stderr, 且只在终端里显示) ────────────────────────────────

progress() {
	[ -t 2 ] || return 0
	printf '\r\033[K  \033[38;2;53;169;82m██\033[0m %s' "$1" >&2
}
progress_done() {
	[ -t 2 ] && printf '\r\033[K' >&2
	return 0
}

# ── 网络参数 ────────────────────────────────────────────────────────────
# NET 按当前检测的出口重建; 所有出站请求 (含最后提交报告) 都走同一组参数,
# 服务端看到的来源 IP 才是正在检测的那个出口。

NET=()
NET_V6=no
set_net() {
	NET=()
	[ -n "$1" ] && NET+=("-$1")
	[ -n "$IFACE" ] && NET+=(--interface "$IFACE")
	[ -n "$PROXY" ] && NET+=(-x "$PROXY")
}
ccurl() { curl "${NET[@]}" "$@"; }
web() { ccurl -sL -m 10 -A "$UA_BROWSER" -H 'Accept-Language: en-US,en;q=0.9' "$@"; }

# 结果写成 "键=值" 一行一个, 提交报告时逐行作为表单字段
put() { printf '%s=%s\n' "$2" "$3" >>"$1/fields"; }

# 字段值去掉竖线与控制字符, 压缩空白
clean() { printf '%s' "$1" | tr -d '\000-\037|' | sed 's/  */ /g; s/^ //; s/ $//'; }

# 在 Linux 上给命令加超时; 没有 timeout 命令时原样执行
with_timeout() {
	local s="$1"
	shift
	if command -v timeout >/dev/null 2>&1; then timeout "$s" "$@"; else "$@"; fi
}

# 按 TCP 建连耗时量延迟 (秒)
# TCP 建连耗时 (秒), 扣掉 DNS 解析; 连不上输出 0。
# time_connect 从请求开始算, 含域名解析: 不缓存 DNS 的机器每次都要重新解析, 2026-09-18 香港机并发解析一次 0.4–2.4 秒,
# 不扣掉会把延迟算高, 解析超过 1 秒还会被当成 SYN 重传。超时放宽到 3 秒也是为了给慢解析留时间。
connect_time() {
	ccurl -s -o /dev/null -m 4 --connect-timeout 3 -w '%{time_namelookup} %{time_connect}' "http://$1:$2/" 2>/dev/null |
		awk '{ v = $2 - $1; printf "%.6f", ($2 > 0 && v > 0) ? v : 0 }'
}
positive() { awk -v v="$1" 'BEGIN { exit !(v + 0 > 0) }'; }

# ════════════════════════════════════════════════════════════════════════
# 一、硬件与性能
# ════════════════════════════════════════════════════════════════════════
# 字段 (报告按语言排版):
#   hw_os=系统|内核|架构   hw_virt=虚拟化代码   hw_uptime=秒|负载   hw_procs=进程|登录用户|运行服务|全部服务
#   hw_tz=时区|UTC偏移|区域设置   hw_board=厂商|型号|BIOS厂商|BIOS版本   hw_chipset / hw_nic / hw_gpu=名称;名称
#   hw_cpu=型号|核心|线程|插槽|MHz|占用%   hw_cache=L1d|L1i|L2|L3   hw_flags=aes,avx2,...
#   hw_csteal=宿主偷用%|IO等待% (Linux /proc 两次采样, 非 Linux 不报)   hw_ntp=时钟偏移毫秒|chrony (无 chrony 时不报)
#   hw_mem=总|已用|可用|Swap总|Swap已用 (字节)   hw_overcommit=balloon,ksm|KSM 是否可用
#   hw_disk=块设备数|总容量|测试分区容量|已用|可用|设备名|ssd/hdd
#   bn_cpu=工具|单线程|多线程|线程数   bn_mem=工具|读|写   bn_r4q1 / bn_r4q32 / bn_s1q1 / bn_s1q8=读KiB/s|读IOPS|读p99微秒|写KiB/s|写IOPS|写p99微秒 (ATTO 同格式)
#   bn_atto_<块大小>=同上 (-d)   bn_dd=顺序写字节/秒|顺序读字节/秒|4K同步写IOPS (没有 fio 时)
#   hw_temp=cpu:52.0,nvme:41.0,…   sm_* / mm_* 物理机硬盘 SMART 与内存条 (见 hw_collect_physical)   bn_gb Geekbench (-g)

# 虚拟化 / 容器类型, 输出 systemd-detect-virt 风格的代码, 报告里再翻译
detect_virt() {
	local v
	if [ -f /.dockerenv ]; then echo docker; return; fi
	v=$(tr '\0' '\n' 2>/dev/null </proc/1/environ | sed -n 's/^container=//p' | head -n1)
	if [ -n "$v" ]; then echo "$v"; return; fi
	if [ -d /proc/vz ] && [ ! -d /proc/bc ]; then echo openvz; return; fi
	if command -v systemd-detect-virt >/dev/null 2>&1; then
		v=$(systemd-detect-virt 2>/dev/null)
		if [ -n "$v" ] && [ "$v" != none ]; then echo "$v"; return; fi
	fi
	v="$(cat /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name 2>/dev/null | tr '\n' ' ')"
	case "$v" in
	*KVM* | *QEMU* | *OpenStack* | *Bochs*) echo kvm ;;
	*VMware*) echo vmware ;;
	*VirtualBox*) echo oracle ;;
	*Xen* | *"HVM domU"*) echo xen ;;
	*Hyper-V* | *"Virtual Machine"*) echo microsoft ;;
	*Amazon*) echo amazon ;;
	*Google*) echo google ;;
	*)
		if grep -q '^flags.* hypervisor' /proc/cpuinfo 2>/dev/null; then echo vm
		elif [ "$IS_LINUX" = 1 ]; then echo none
		elif [ "$(sysctl -n kern.hv_vmm_present 2>/dev/null)" = 1 ]; then echo vm
		else echo none; fi
		;;
	esac
}

# lspci 的行只留设备名, 去掉地址与版本号, 同名去重
pci_names() {
	sed -E 's/^[0-9a-fA-F:.]+ [^:]+: //; s/ \(rev [0-9a-f]+\)$//' | tr -d '|;' | awk '!s[$0]++' | head -n 4 | paste -sd';' -
}

cpu_usage() {
	[ -r /proc/stat ] || return 0
	local a b
	a=$(head -n1 /proc/stat)
	sleep 0.5
	b=$(head -n1 /proc/stat)
	printf '%s\n%s\n' "$a" "$b" | awk '{ idle = $5 + $6; tot = 0; for (i = 2; i <= NF; i++) tot += $i
		if (NR == 1) { i1 = idle; t1 = tot } else if (tot > t1) printf "%.0f", (1 - (idle - i1) / (tot - t1)) * 100 }'
}

# 宿主偷用 (steal) 与 IO 等待占比: /proc/stat 第一行第 9 列是 steal、第 6 列是 iowait, 都是累计值, 同样采两次算差值。
# 虚拟机看超售主要看这一项, 输出 steal%|iowait% (取整)
cpu_steal() {
	[ -r /proc/stat ] || return 0
	local a b
	a=$(head -n1 /proc/stat)
	sleep 0.5
	b=$(head -n1 /proc/stat)
	printf '%s\n%s\n' "$a" "$b" | awk '{ st = $9; io = $6; tot = 0; for (i = 2; i <= NF; i++) tot += $i
		if (NR == 1) { s1 = st; w1 = io; t1 = tot } else if (tot > t1) printf "%d|%d", (st - s1) / (tot - t1) * 100, (io - w1) / (tot - t1) * 100 }'
}

# 跑分目录: 当前目录、家目录等里第一个可写且不是内存盘的
bench_dir() {
	local dir fs
	for dir in "$PWD" "$HOME" /var/tmp /root /opt /; do
		[ -d "$dir" ] && [ -w "$dir" ] || continue
		fs=$(stat -f -c %T "$dir" 2>/dev/null)
		case "$fs" in tmpfs | ramfs | proc | sysfs) continue ;; esac
		echo "$dir"
		return
	done
}

hw_collect() {
	local d="$1" os kernel arch up load procs users sa="" st="" tz dmi=/sys/class/dmi/id pci ntp_off
	mkdir -p "$d"

	arch=$(uname -m)
	kernel=$(uname -r)
	if [ -r /etc/os-release ]; then
		os=$(. /etc/os-release && printf '%s' "${PRETTY_NAME:-$NAME $VERSION_ID}")
	elif [ "$(uname -s)" = Darwin ]; then
		os="$(sw_vers -productName 2>/dev/null) $(sw_vers -productVersion 2>/dev/null)"
	else
		os=$(uname -s)
	fi
	put "$d" hw_os "$(clean "$os")|$(clean "$kernel")|$(clean "$arch")"
	[ -n "$VIRT" ] || VIRT=$(detect_virt)
	put "$d" hw_virt "$(clean "$VIRT")"

	if [ -r /proc/uptime ]; then
		up=$(cut -d. -f1 /proc/uptime)
		load=$(cut -d' ' -f1-3 /proc/loadavg)
	else
		# macOS: "{ sec = 1789500000, usec = 123456 } ..."; 贪婪匹配会取到 usec, 算出两万天
		up=$(($(date +%s) - $(sysctl -n kern.boottime 2>/dev/null | sed -E 's/^\{ sec = ([0-9]+),.*/\1/')))
		load=$(sysctl -n vm.loadavg 2>/dev/null | tr -d '{}' | awk '{ print $1, $2, $3 }')
	fi
	put "$d" hw_uptime "$up|$load"

	procs=$(ps -e 2>/dev/null | tail -n +2 | wc -l | tr -d ' ')
	users=$(who 2>/dev/null | wc -l | tr -d ' ')
	if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
		sa=$(systemctl list-units --type=service --state=running --no-legend 2>/dev/null | wc -l | tr -d ' ')
		st=$(systemctl list-units --type=service --all --no-legend 2>/dev/null | wc -l | tr -d ' ')
	fi
	put "$d" hw_procs "$procs|$users|$sa|$st"

	tz=$(timedatectl show -p Timezone --value 2>/dev/null)
	[ -z "$tz" ] && [ -L /etc/localtime ] && tz=$(readlink /etc/localtime | sed 's#.*zoneinfo/##')
	[ -z "$tz" ] && [ -r /etc/timezone ] && tz=$(cat /etc/timezone)
	put "$d" hw_tz "$(clean "${tz:-$(date +%Z)}")|$(date +%z)|$(clean "${LC_ALL:-${LANG:-C}}")"
	# 时钟偏移 (毫秒, local 落后为负): 只读 chronyd, 不发包, 没有 chrony 时不报
	ntp_off=$(chronyc tracking 2>/dev/null | awk '/slow of NTP time/ { printf "-%.0f", $4 * 1000 } /fast of NTP time/ { printf "%.0f", $4 * 1000 }')
	[ -n "$ntp_off" ] && put "$d" hw_ntp "$ntp_off|chrony"

	put "$d" hw_board "$(clean "$(cat $dmi/sys_vendor 2>/dev/null)")|$(clean "$(cat $dmi/product_name 2>/dev/null)")|$(clean "$(cat $dmi/bios_vendor 2>/dev/null)")|$(clean "$(cat $dmi/bios_version 2>/dev/null)")"
	if command -v lspci >/dev/null 2>&1; then
		pci=$(lspci 2>/dev/null)
		put "$d" hw_chipset "$(printf '%s\n' "$pci" | grep -E 'Host bridge|ISA bridge' | pci_names)"
		put "$d" hw_nic "$(printf '%s\n' "$pci" | grep -E 'Ethernet controller|Network controller' | pci_names)"
		put "$d" hw_gpu "$(printf '%s\n' "$pci" | grep -E 'VGA compatible|3D controller|Display controller' | pci_names)"
	fi

	hw_collect_cpu "$d"
	hw_collect_mem "$d"
	hw_collect_disk "$d"
	hw_collect_temp "$d"
	hw_collect_physical "$d"
}

hw_collect_cpu() {
	local d="$1" info model threads sockets per cores mhz flags="" fl x s
	info=$(LC_ALL=C lscpu 2>/dev/null)
	lv() { printf '%s\n' "$info" | sed -n "s/^$1:[[:space:]]*//p" | head -n1; }
	model=$(lv 'Model name')
	[ -z "$model" ] && model=$(grep -m1 -E '^(model name|Hardware|cpu model)' /proc/cpuinfo 2>/dev/null | cut -d: -f2-)
	[ -z "$model" ] && model=$(sysctl -n machdep.cpu.brand_string 2>/dev/null)
	threads=$(lv 'CPU(s)')
	[ -z "$threads" ] && threads=$(getconf _NPROCESSORS_ONLN 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null)
	sockets=$(lv 'Socket(s)')
	per=$(lv 'Core(s) per socket')
	if [ -n "$sockets" ] && [ -n "$per" ]; then cores=$((sockets * per)); else cores=$(sysctl -n hw.physicalcpu 2>/dev/null || echo "$threads"); fi
	mhz=$(lv 'CPU MHz')
	[ -z "$mhz" ] && mhz=$(grep -m1 'cpu MHz' /proc/cpuinfo 2>/dev/null | cut -d: -f2 | tr -d ' ')
	[ -z "$mhz" ] && mhz=$(lv 'CPU max MHz')
	put "$d" hw_cpu "$(clean "$model")|$cores|$threads|${sockets:-1}|${mhz%%.*}|$(cpu_usage)"
	s=$(cpu_steal)
	[ -n "$s" ] && put "$d" hw_csteal "$s"
	# 新版 lscpu 给的是所有实例的合计, 例 "512 KiB (16 instances)"; 原样交上去, 报告里换算成每个实例
	put "$d" hw_cache "$(clean "$(lv 'L1d cache')")|$(clean "$(lv 'L1i cache')")|$(clean "$(lv 'L2 cache')")|$(clean "$(lv 'L3 cache')")"
	fl=" $(grep -m1 -E '^(flags|Features)' /proc/cpuinfo 2>/dev/null | cut -d: -f2) $(sysctl -n machdep.cpu.features machdep.cpu.leaf7_features 2>/dev/null | tr 'A-Z.' 'a-z_' | tr '\n' ' ') "
	# Apple 芯片: sysctl hw.optional.arm.FEAT_* 为 1 表示支持
	[ "$(sysctl -n hw.optional.arm.FEAT_AES 2>/dev/null)" = 1 ] && fl="$fl aes "
	[ "$(sysctl -n hw.optional.arm.FEAT_SHA256 2>/dev/null)" = 1 ] && fl="$fl sha2 "
	for x in vmx svm aes avx avx2 avx512f bmi1 bmi2 sha_ni ept npt sha1 sha2 hypervisor; do
		case "$fl" in *" $x "*) flags="$flags,$x" ;; esac
	done
	put "$d" hw_flags "${flags#,}"
}

hw_collect_mem() {
	local d="$1" oc="" ksm=0
	if [ -r /proc/meminfo ]; then
		put "$d" hw_mem "$(awk '/^MemTotal:/ { t = $2 } /^MemAvailable:/ { a = $2 } /^SwapTotal:/ { st = $2 } /^SwapFree:/ { sf = $2 }
			END { printf "%.0f|%.0f|%.0f|%.0f|%.0f", t * 1024, (t - a) * 1024, a * 1024, st * 1024, (st - sf) * 1024 }' /proc/meminfo)"
	elif [ "$(uname -s)" = Darwin ]; then
		put "$d" hw_mem "$(sysctl -n hw.memsize 2>/dev/null)||||"
	fi
	# 超开迹象: virtio 气球回收设备、KSM 内存合并
	ls /sys/bus/virtio/drivers/virtio_balloon 2>/dev/null | grep -q virtio && oc="balloon"
	[ -e /sys/kernel/mm/ksm/run ] && ksm=1
	[ "$(cat /sys/kernel/mm/ksm/run 2>/dev/null)" = 1 ] && oc="$oc,ksm"
	[ "$IS_LINUX" = 1 ] && put "$d" hw_overcommit "${oc#,}|$ksm"
}

hw_collect_disk() {
	local d="$1" n=0 total=0 dev sz dir df src parent rota type=""
	for dev in /sys/block/*; do
		case "${dev##*/}" in loop* | ram* | zram* | sr* | fd* | dm-* | md* | nbd* | "*") continue ;; esac
		sz=$(cat "$dev/size" 2>/dev/null)
		[ "${sz:-0}" -gt 0 ] 2>/dev/null || continue
		n=$((n + 1))
		total=$((total + sz * 512))
	done
	dir=$(bench_dir)
	BENCH_DIR="$dir"
	[ -n "$dir" ] || return 0
	df=$(df -Pk "$dir" 2>/dev/null | tail -n1)
	src=$(printf '%s' "$df" | awk '{ print $1 }')
	parent=$(lsblk -no PKNAME "$src" 2>/dev/null | head -n1)
	[ -z "$parent" ] && parent=$(basename "$src" | sed -E 's/p?[0-9]+$//')
	rota=$(cat "/sys/block/$parent/queue/rotational" 2>/dev/null)
	case "$rota" in 0) type=ssd ;; 1) type=hdd ;; esac
	put "$d" hw_disk "$n|$total|$(printf '%s' "$df" | awk '{ printf "%.0f|%.0f|%.0f", $2 * 1024, $3 * 1024, $4 * 1024 }')|$(clean "$(basename "$src")")|$type"
}

# ── 温度: 读内核 hwmon / thermal, 不用装 lm-sensors ──────────────────────────
# 每类取最高值: cpu (coretemp 的 Package / k10temp 的 Tctl·Tdie / ARM 的 cpu_thermal) · nvme (Composite) ·
# disk (drivetemp) · gpu · board (主板 / ACPI)。虚拟机通常读不到, 读不到就不报。
hw_collect_temp() {
	local d="$1" out
	[ "$IS_LINUX" = 1 ] || return 0
	out=$(temp_lines | awk '$2 > 0 && $2 < 150000 { if (!($1 in m) || $2 > m[$1]) m[$1] = $2 } END { for (k in m) printf "%s:%.1f\n", k, m[k] / 1000 }' | sort | paste -sd, -)
	[ -n "$out" ] && put "$d" hw_temp "$out"
	return 0
}

# 每行 "类别 毫摄氏度"。单独成函数: bash 3.2 解析 $( ) 里嵌套的 case 会报语法错误
temp_lines() {
	local h name f v label z type
	for h in /sys/class/hwmon/hwmon*; do
		[ -d "$h" ] || continue
		name=$(cat "$h/name" 2>/dev/null)
		for f in "$h"/temp*_input; do
			[ -r "$f" ] || continue
			v=$(cat "$f" 2>/dev/null)
			label=$(cat "${f%_input}_label" 2>/dev/null)
			case "$name" in
			coretemp) case "$label" in Package*) echo "cpu $v" ;; esac ;;
			k10temp | zenpower) case "$label" in Tctl | Tdie | "") echo "cpu $v" ;; esac ;;
			cpu_thermal | cpu-thermal | soc_thermal) echo "cpu $v" ;;
			nvme) case "$label" in Composite | "") echo "nvme $v" ;; esac ;;
			drivetemp) echo "disk $v" ;;
			amdgpu | nouveau | radeon) echo "gpu $v" ;;
			acpitz | pch_*) echo "board $v" ;;
			esac
		done
	done
	for z in /sys/class/thermal/thermal_zone*; do
		[ -r "$z/temp" ] || continue
		type=$(cat "$z/type" 2>/dev/null)
		case "$type" in x86_pkg_temp | *cpu* | soc*) echo "cpu $(cat "$z/temp" 2>/dev/null)" ;; esac
	done
}

# ── 物理机: 硬盘 SMART 与内存条 (虚拟机上这些都是虚拟化平台模拟的, 不采) ──────────────
# 需要 root (或免密 sudo) 与 smartmontools / dmidecode, 缺工具时随跑分工具一起询问安装。
#   sm_<n>=接口|型号|容量字节|nvme/ssd/hdd|pass/fail|通电小时|温度|已用寿命%|累计写入字节|重映射扇区|待映射扇区|无法修复扇区|介质错误
#   mm_array=最大容量字节|插槽数|纠错类型     mm_<n>=条数|单条字节|类型|额定速率|实际速率|厂商|型号|Rank|外形
hw_collect_physical() {
	local d="$1" sudo="" n=0 dev typ line
	[ "$IS_LINUX" = 1 ] && [ "$VIRT" = none ] || return 0
	if [ "$(id -u)" != 0 ]; then
		if command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then sudo="sudo -n"; else put "$d" hw_noroot 1; return 0; fi
	fi
	if command -v smartctl >/dev/null 2>&1; then
		$sudo smartctl --scan 2>/dev/null | head -n 8 | while read -r dev _ typ _; do
			line=$($sudo smartctl -i -H -A -d "$typ" "$dev" 2>/dev/null | smart_parse)
			[ -n "$line" ] || continue
			n=$((n + 1))
			put "$d" "sm_$n" "$line"
		done
	fi
	if command -v dmidecode >/dev/null 2>&1; then
		$sudo dmidecode -t 16,17 2>/dev/null | dimm_parse "$d"
	fi
}

# smartctl -i -H -A 的文本输出 → 一行 sm 字段; 虚拟盘 / 读不到 SMART 的输出空
smart_parse() {
	awk '
	function num(s) { gsub(/[^0-9]/, "", s); return s }
	function after(s) { sub(/^[^:]*:[ \t]*/, "", s); return s }
	/^(Device Model|Model Number|Product):/ { model = after($0) }
	/^Vendor:/ { vendor = after($0) }
	/^User Capacity:/ { cap = num(substr($0, 1, index($0, "bytes"))) }
	/^(Total NVM Capacity|Namespace 1 Size\/Capacity):/ && !cap { s = after($0); sub(/\[.*/, "", s); cap = num(s) }
	/^Rotation Rate:/ { rot = after($0) }
	/^NVMe Version:|NVMe Log/ { proto = "nvme" }
	/^ATA Version is:|^SATA Version is:/ { proto = "ata" }
	/^Transport protocol:|^Logical Unit id:/ { if (!proto) proto = "scsi" }
	/SMART overall-health self-assessment test result:/ { health = ($NF == "PASSED") ? "pass" : "fail" }
	/^SMART Health Status:/ { health = ($NF == "OK") ? "pass" : "fail" }
	/^Temperature:/ { temp = num($2) }
	/^Current Drive Temperature:/ { temp = num($4) }
	/^Percentage Used:/ { used = num($3) }
	/^Data Units Written:/ { s = $4; w = num(s) * 512000 }
	/^Power On Hours:/ { hours = num($4) }
	/^Accumulated power on time, hours:minutes/ { s = $NF; sub(/:.*/, "", s); hours = num(s) }
	/^Media and Data Integrity Errors:/ { media = num($NF) }
	/^Elements in grown defect list:/ { realloc = num($NF) }
	# ATA 属性表: ID 名称 标志 当前值 最差 阈值 类型 更新 失败时间 原始值
	$1 ~ /^[0-9]+$/ && NF >= 10 {
		id = $1; val = $4 + 0; raw = $10
		if (id == 9) hours = num(raw)
		else if (id == 194 || (id == 190 && !temp)) temp = num(raw)
		else if (id == 5) realloc = num(raw)
		else if (id == 197) pending = num(raw)
		else if (id == 198) uncorrect = num(raw)
		else if (id == 241) w = num(raw) * 512
		else if (id == 177 || id == 231 || id == 233 || id == 202) { if (used == "") used = 100 - val }
	}
	END {
		if (!proto) proto = (rot == "" ? "" : "ata")
		if (model == "" || model ~ /QEMU|VBOX|VMware|Virtual/) exit
		if (vendor != "" && index(model, vendor) != 1) model = vendor " " model
		gsub(/\|/, " ", model)
		kind = proto == "nvme" ? "nvme" : (rot ~ /Solid State/ ? "ssd" : (rot ~ /rpm/ ? "hdd" : ""))
		# 大数字用 %.0f 输出, 否则 awk 会写成 6.3e+12
		printf "%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n", proto, model, cap, kind, health, hours, temp, used, (w == "" ? "" : sprintf("%.0f", w)), realloc, pending, uncorrect, media
	}'
}

# dmidecode -t 16,17 → mm_array 与按规格合并的 mm_<n>
dimm_parse() {
	local d="$1"
	awk '
	function bytes(s,   n) { n = s + 0; if (s ~ /TB/) return n * 1099511627776; if (s ~ /GB/) return n * 1073741824; if (s ~ /MB/) return n * 1048576; if (s ~ /kB|KB/) return n * 1024; return 0 }
	function flush() {
		if (dev && size > 0) {
			key = sprintf("%.0f|%s|%s|%s|%s|%s|%s|%s", size, type, speed, conf, manu, part, rank, form)
			if (!(key in cnt)) order[++n] = key
			cnt[key]++
		}
		dev = 0; size = 0; type = speed = conf = manu = part = rank = form = ""
	}
	/^Handle / { flush() }
	/^Physical Memory Array/ { arr = 1; dev = 0 }
	/^Memory Device/ { dev = 1; arr = 0 }
	{ line = $0; sub(/^[ \t]+/, "", line); k = line; sub(/:.*/, "", k); v = line; sub(/^[^:]*:[ \t]*/, "", v); gsub(/\|/, " ", v) }
	arr && k == "Maximum Capacity" { maxcap = bytes(v) }
	arr && k == "Number Of Devices" { slots += v + 0 }
	arr && k == "Error Correction Type" { ecc = v }
	dev && k == "Size" { size = (v ~ /No Module|Not Installed|Unknown/) ? 0 : bytes(v) }
	dev && k == "Type" { type = v }
	dev && k == "Speed" { speed = (v ~ /MT\/s|MHz/) ? v + 0 : "" }
	dev && k == "Configured Memory Speed" { conf = (v ~ /MT\/s|MHz/) ? v + 0 : "" }
	dev && k == "Configured Clock Speed" && conf == "" { conf = (v ~ /MT\/s|MHz/) ? v + 0 : "" }
	dev && k == "Manufacturer" { manu = (v ~ /Not Specified|Unknown|^0000|NO DIMM/) ? "" : v }
	dev && k == "Part Number" { part = (v ~ /Not Specified|Unknown|NO DIMM/) ? "" : v; gsub(/ +$/, "", part) }
	dev && k == "Rank" { rank = (v ~ /Unknown/) ? "" : v + 0 }
	dev && k == "Form Factor" { form = v }
	END {
		flush()
		if (maxcap || slots) printf "mm_array=%.0f|%s|%s\n", maxcap, slots, ecc
		for (i = 1; i <= n && i <= 6; i++) printf "mm_%d=%d|%s\n", i, cnt[order[i]], order[i]
	}' >>"$d/fields"
}

# ── Debian / Ubuntu: 记录本次安装, 退出时限范围清理 ──────────────────────

apt_package_snapshot() {
	local dest="$1"
	LC_ALL=C dpkg-query -W -f '${db:Status-Status} ${binary:Package} ${db:Status-Eflag}\n' >"$dest.raw" 2>/dev/null || return 1
	# 半安装状态也算原有包, 不能把安装前已存在但没配置完成的包认作本次新增。
	awk '$1 != "not-installed" && $1 != "config-files" && $2 ~ /^[a-z0-9][a-z0-9+.:_-]*$/ { print $2 }' "$dest.raw" >"$dest.list" || return 1
	sort -u "$dest.list" >"$dest.new" && mv "$dest.new" "$dest"
}

apt_record_new_packages() {
	[ -f "$TMP/packages.before" ] || return 1
	apt_package_snapshot "$TMP/packages.after" || return 1
	# 同名包的其他架构也保留, 避免不带架构的卸载参数选中原有版本。
	awk 'FILENAME == ARGV[1] { p=$0; sub(/:.*/, "", p); old[p]=1; next }
		{ p=$0; sub(/:.*/, "", p); if (!old[p]) print $0 }' "$TMP/packages.before" "$TMP/packages.after" >"$TMP/packages.added.new" &&
		mv "$TMP/packages.added.new" "$TMP/packages.added"
}

apt_remove_new_packages() {
	[ "$#" -gt 0 ] || return 0
	# 关闭 APT 配置里的自动清理; 先检查解析后的完整删除计划, 禁止连带删除原有包或安装其他包。
	if ! $BENCH_SUDO env LC_ALL=C DEBIAN_FRONTEND=noninteractive apt-get -s \
		-o APT::Get::AutomaticRemove=false -o APT::Get::Purge=false remove "$@" >"$TMP/packages.plan" 2>&1; then
		return 1
	fi
	if ! awk 'FILENAME == ARGV[1] { p=$0; sub(/:.*/, "", p); added[p]=1; next }
		$1 == "Inst" || $1 == "Conf" { bad=1 }
		$1 == "Remv" || $1 == "Purg" { p=$2; sub(/:.*/, "", p); if (!added[p]) bad=1 }
		END { exit bad ? 1 : 0 }' "$TMP/packages.added" "$TMP/packages.plan"; then
		return 1
	fi
	$BENCH_SUDO env LC_ALL=C DEBIAN_FRONTEND=noninteractive apt-get -y -qq \
		-o APT::Get::AutomaticRemove=false -o APT::Get::Purge=false remove "$@" >"$TMP/packages.remove.log" 2>&1
}

cleanup_bench_tools() {
	local pkg tools="" deps=""
	[ "$BENCH_PM" = apt-get ] && [ -f "$TMP/packages.before" ] || return 0
	# 安装中断或部分成功时也重新读取包状态; 正常安装已有 added 记录, 不把后续其他安装算进来。
	if [ ! -f "$TMP/packages.added" ] && ! apt_record_new_packages; then
		printf '\n  %s\n' "$(t "无法读取包状态, 未自动卸载检测工具, 请检查:$BENCH_PACKAGES" "Cannot read package state; benchmark tools were left installed. Please check:$BENCH_PACKAGES")" >&2
		return 0
	fi
	[ -s "$TMP/packages.added" ] || return 0
	for pkg in $BENCH_PACKAGES; do
		if awk -v wanted="$pkg" '{ p=$0; sub(/:.*/, "", p); if (p == wanted) found=1 } END { exit found ? 0 : 1 }' "$TMP/packages.added"; then
			tools="$tools $pkg"
		fi
	done
	progress_done
	printf '\n  %s\n' "$(t "清理本次安装的检测工具与不再需要的新增依赖…" "Removing tools installed by this run and their unused new dependencies…")" >&2
	if [ -n "$tools" ] && ! apt_remove_new_packages $tools; then
		printf '  %s\n' "$(t "工具清理失败或会影响原有软件包, 清理未完成, 请手动检查剩余软件包:$tools" "Tool cleanup failed or would affect existing packages. Please check remaining packages:$tools")" >&2
		return 0
	fi
	# autoremove 只模拟: 从结果里筛出本次新增的包, 再逐范围卸载, 不执行全系统 autoremove。
	if ! $BENCH_SUDO env LC_ALL=C apt-get -s autoremove >"$TMP/packages.autoremove" 2>&1; then
		printf '  %s\n' "$(t "无法检查新增依赖是否仍被使用, 已保留这些依赖。" "Could not check whether new dependencies are still needed; left them installed.")" >&2
		return 0
	fi
	# 优先匹配完整架构名; APT 省略架构时只在候选唯一时匹配, 不猜测删除另一架构。
	deps=$(awk 'FILENAME == ARGV[1] { added[$0]=1; next }
		$1 == "Remv" { planned[$2]=1 }
		END {
			for (p in planned) {
				if (p in added) { print p; continue }
				n=0; candidate=""
				for (pkg in added) { base=pkg; sub(/:.*/, "", base); if (base == p && !(pkg in planned)) { candidate=pkg; n++ } }
				if (n == 1) print candidate
			}
		}' "$TMP/packages.added" "$TMP/packages.autoremove")
	if [ -n "$deps" ] && ! apt_remove_new_packages $deps; then
		printf '  %s\n' "$(t "新增依赖清理失败或会影响其他软件, 清理未完成, 请手动检查剩余软件包:$deps" "New dependency cleanup failed or would affect other software. Please check remaining packages:$deps")" >&2
	fi
	return 0
}

# ── 跑分工具: 缺 sysbench / fio 时询问安装 ────────────────────────────────

ensure_bench_tools() {
	local missing="" pkgs="" sudo="" ans pm rc pkg new_pkgs=""
	[ "$IS_LINUX" = 1 ] || return 0
	if ! skipped bench; then
		command -v sysbench >/dev/null 2>&1 || { missing="$missing sysbench"; pkgs="$pkgs sysbench"; }
		command -v fio >/dev/null 2>&1 || { missing="$missing fio"; pkgs="$pkgs fio"; }
	fi
	# 物理机才读硬盘 SMART 与内存条, 虚拟机上装了也读不到
	if [ "$VIRT" = none ]; then
		command -v smartctl >/dev/null 2>&1 || { missing="$missing smartctl"; pkgs="$pkgs smartmontools"; }
		command -v dmidecode >/dev/null 2>&1 || { missing="$missing dmidecode"; pkgs="$pkgs dmidecode"; }
	fi
	[ -n "$missing" ] || return 0
	if [ "$(id -u)" != 0 ]; then
		if command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then sudo="sudo -n"; else return 0; fi
	fi
	for pm in apt-get dnf yum apk pacman zypper; do command -v "$pm" >/dev/null 2>&1 && break; pm=""; done
	[ -n "$pm" ] || return 0

	if [ "$AUTO_YES" != 1 ]; then
		[ "$INTERACTIVE" = 1 ] || return 0
		progress_done
		printf '\n  %s%s%s %s\n' "$C_Y" "!" "$C_0" "$(t "缺少测试工具:$missing" "Missing benchmark tools:$missing")"
		printf '    %s\n' "$(t "用于 CPU 跑分、硬盘读写与物理机的硬盘健康、内存条信息; 不安装则跳过或用系统自带工具近似测量" "Used for CPU scores, disk I/O, and disk health / memory modules on bare metal; without them those parts are skipped or approximated")"
		[ "$pm" = apt-get ] && printf '    %s\n' "$(t "本次新装的工具与不再需要的新增依赖会在退出时自动移除, 原有软件包保留。" "Tools installed by this run and unused new dependencies are removed on exit; existing packages are kept.")"
		printf '    %s [Y/n] ' "$(t "现在用 $pm 安装? 15 秒不回答默认安装" "Install with $pm now? Defaults to yes in 15 s")"
		# 超时按默认 (安装) 继续, 一键全检无人值守时不卡在这里; 读不到终端才当作不安装
		read -r -t 15 ans 2>/dev/null </dev/tty
		rc=$?
		if [ "$rc" -gt 128 ]; then ans=y; printf '\n'; elif [ "$rc" != 0 ]; then ans=n; fi
		case "$ans" in n | N | no | No) return 0 ;; esac
	fi
	if [ "$pm" = apt-get ]; then
		if ! apt_package_snapshot "$TMP/packages.before"; then
			printf '  %s\n' "$(t "无法记录安装前的软件包状态, 已跳过自动安装。" "Cannot record existing packages; automatic installation skipped.")" >&2
			return 0
		fi
		# APT 安装会配置其他挂起的包; 原有包未完成配置或需要修复时不启动任何 APT 操作。
		if ! awk '$3 == "reinstreq" || ($1 != "installed" && $1 != "not-installed" && $1 != "config-files") { bad=1 }
			END { exit bad ? 1 : 0 }' "$TMP/packages.before.raw"; then
			printf '  %s\n' "$(t "原有软件包尚未配置完成或需要修复, 已跳过自动安装, 请先检查 dpkg 状态。" "Existing packages are not fully configured or require repair; automatic installation skipped. Please check dpkg state first.")" >&2
			return 0
		fi
		# 命令不在 PATH 不代表包没装; 不重新请求原有包, 避免改变其手动 / 自动安装标记。
		for pkg in $pkgs; do
			if ! awk -v wanted="$pkg" '{ p=$0; sub(/:.*/, "", p); if (p == wanted) found=1 } END { exit found ? 0 : 1 }' "$TMP/packages.before"; then
				new_pkgs="$new_pkgs $pkg"
			fi
		done
		pkgs=$new_pkgs
		[ -n "$pkgs" ] || return 0
		BENCH_PM=$pm
		BENCH_SUDO=$sudo
		BENCH_PACKAGES=$pkgs
	fi
	progress "$(t "安装$pkgs …" "Installing$pkgs …")"
	case "$pm" in
	apt-get)
		$sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends --no-remove --no-upgrade $pkgs >/dev/null 2>&1 ||
			{ $sudo apt-get update -qq >/dev/null 2>&1 && $sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends --no-remove --no-upgrade $pkgs >/dev/null 2>&1; }
		;;
	dnf | yum)
		case "$pkgs" in *sysbench*) $sudo "$pm" install -y -q epel-release >/dev/null 2>&1 ;; esac
		$sudo "$pm" install -y -q $pkgs >/dev/null 2>&1
		;;
	apk) $sudo apk add -q $pkgs >/dev/null 2>&1 ;;
	pacman) $sudo pacman -Sy --noconfirm $pkgs >/dev/null 2>&1 ;;
	zypper) $sudo zypper -n -q install $pkgs >/dev/null 2>&1 ;;
	esac
	if [ "$pm" = apt-get ] && ! apt_record_new_packages; then
		printf '  %s\n' "$(t "安装后包状态读取失败, 退出时会重试清理。" "Could not read package state after installation; cleanup will retry on exit.")" >&2
	fi
	progress_done
}

# ── 跑分 ────────────────────────────────────────────────────────────────

FIO_ENGINE=psync

# 输出 读KiB/s|读IOPS|读p99微秒 或 写KiB/s|写IOPS|写p99微秒。
# 带宽与 IOPS 在 terse v3 固定列 (读 7/8, 写 48/49); p99 按名取 ("99.00%=123" 这类字段, 取微秒值),
# 不依赖列号: 不同 fio 版本的百分位集合可能不一样, 按列数死取会错位。取不到就留空, 报告里跳过。
fio_run() {
	local rw="$1" bs="$2" depth="$3" secs="$4" out
	out=$(cd "$BENCH_DIR" && with_timeout $((secs + 60)) fio --name=shcd --filename=.shcd-fio --size=512M --direct=1 \
		--rw="$rw" --bs="$bs" --iodepth="$depth" --ioengine="$FIO_ENGINE" --runtime="$secs" --time_based \
		--group_reporting --output-format=terse --terse-version=3 2>/dev/null | tail -n1)
	case "$rw" in
	*read) printf '%s' "$out" | awk -F';' '{ p = ""; for (i = 18; i <= 37 && p == ""; i++) if ($i ~ /^99(\.0+)?%=/) { p = $i; sub(/^[^=]*=/, "", p) } printf "%s|%s|%s", $7, $8, p }' ;;
	*) printf '%s' "$out" | awk -F';' '{ p = ""; for (i = 59; i <= 78 && p == ""; i++) if ($i ~ /^99(\.0+)?%=/) { p = $i; sub(/^[^=]*=/, "", p) } printf "%s|%s|%s", $48, $49, p }' ;;
	esac
}

# dd 统计行换算成 字节/秒。GNU: "8589934592 bytes (8.6 GB, 8.0 GiB) copied, 1.2 s, 7.0 GB/s";
# busybox: "... copied, 1.2 seconds, ..."。容量括号里也有逗号, 不能按逗号拆 (2026-09-16 香港机实测全算成 1 GB/s)
dd_secs() { awk '/copied/ { t = $0; sub(/.*copied, /, "", t); sub(/ s.*/, "", t); print t }'; }
dd_rate() {
	awk '/copied/ { b = $1; t = $0; sub(/.*copied, /, "", t); sub(/ s.*/, "", t); if (t + 0 > 0) printf "%.0f", b / t }'
}

hw_bench() {
	local d="$1" threads s1 sn r w k
	threads=$(getconf _NPROCESSORS_ONLN 2>/dev/null || nproc 2>/dev/null || echo 1)

	progress "$(t "[硬件] CPU 跑分…" "[Hardware] CPU benchmark…")"
	if command -v sysbench >/dev/null 2>&1; then
		s1=$(sysbench cpu --threads=1 --time=5 run 2>/dev/null | awk '/events per second/ { print $4 }')
		sn=$(sysbench cpu --threads="$threads" --time=5 run 2>/dev/null | awk '/events per second/ { print $4 }')
		put "$d" bn_cpu "sysbench|${s1:-fail}|${sn:-fail}|$threads"
	elif command -v openssl >/dev/null 2>&1; then
		# 16KB 块的 SHA-256 吞吐 (MB/s), 与 sysbench 分数不可比, 报告里注明
		s1=$(openssl speed -seconds 3 -evp sha256 2>/dev/null | awk '/^sha256/ { v = $NF; sub(/k$/, "", v); printf "%.1f", v / 1024 }')
		sn=$(openssl speed -multi "$threads" -seconds 3 -evp sha256 2>/dev/null | awk '/^sha256/ { v = $NF; sub(/k$/, "", v); printf "%.1f", v / 1024 }')
		put "$d" bn_cpu "openssl|${s1:-fail}|${sn:-fail}|$threads"
	fi

	progress "$(t "[硬件] 内存读写…" "[Hardware] Memory throughput…")"
	if command -v sysbench >/dev/null 2>&1; then
		r=$(sysbench memory --memory-block-size=1M --memory-total-size=1000G --memory-oper=read --time=3 run 2>/dev/null | grep -oE '[0-9.]+ MiB/sec' | cut -d' ' -f1)
		w=$(sysbench memory --memory-block-size=1M --memory-total-size=1000G --memory-oper=write --time=3 run 2>/dev/null | grep -oE '[0-9.]+ MiB/sec' | cut -d' ' -f1)
		put "$d" bn_mem "sysbench|${r:-fail}|${w:-fail}"
	fi
	# 没有 sysbench 时不测内存: dd 读 /dev/zero 写 /dev/null 测的是系统调用开销, 不是内存带宽 (香港单核机测出 30 GB/s)

	[ -n "$BENCH_DIR" ] || return 0
	BENCH_FILE="$BENCH_DIR/.shcd-fio"
	if command -v fio >/dev/null 2>&1; then
		for k in libaio io_uring posixaio; do
			if fio --enghelp 2>/dev/null | grep -qw "$k"; then FIO_ENGINE=$k; break; fi
		done
		progress "$(t "[硬件] 硬盘 4K 随机读写…" "[Hardware] Disk 4K random I/O…")"
		put "$d" bn_r4q1 "$(fio_run randread 4k 1 4)|$(fio_run randwrite 4k 1 4)"
		put "$d" bn_r4q32 "$(fio_run randread 4k 32 4)|$(fio_run randwrite 4k 32 4)"
		progress "$(t "[硬件] 硬盘顺序读写…" "[Hardware] Disk sequential I/O…")"
		put "$d" bn_s1q1 "$(fio_run read 1m 1 4)|$(fio_run write 1m 1 4)"
		put "$d" bn_s1q8 "$(fio_run read 1m 8 4)|$(fio_run write 1m 8 4)"
		if [ "$DEEP" = 1 ]; then
			for k in 512 1k 2k 4k 8k 16k 32k 64k 128k 256k 512k 1m 2m 4m 8m 16m 32m 64m; do
				progress "$(t "[硬件] ATTO 块大小 ${k}…" "[Hardware] ATTO block size ${k}…")"
				put "$d" "bn_atto_$k" "$(fio_run read "$k" 4 2)|$(fio_run write "$k" 4 2)"
			done
		fi
		rm -f "$BENCH_FILE"
	elif [ "$IS_LINUX" = 1 ]; then
		progress "$(t "[硬件] 硬盘读写 (dd)…" "[Hardware] Disk I/O (dd)…")"
		BENCH_FILE="$BENCH_DIR/.shcd-dd"
		w=$(dd if=/dev/zero of="$BENCH_FILE" bs=1M count=1024 oflag=direct 2>&1 | dd_rate)
		r=$(dd if="$BENCH_FILE" of=/dev/null bs=1M iflag=direct 2>&1 | dd_rate)
		k=$(dd if=/dev/zero of="$BENCH_FILE" bs=4k count=2000 oflag=dsync 2>&1 | dd_secs | awk '$1 + 0 > 0 { printf "%.0f", 2000 / $1 }')
		put "$d" bn_dd "${w:-fail}|${r:-fail}|${k:-fail}"
		rm -f "$BENCH_FILE"
	fi
	progress_done
}

# ── Geekbench 6 (-g / 全部检测) ────────────────────────────────────────────────
# 从 Geekbench 官方 CDN 下载命令行版 (约 220 MB, 只有 IPv4), 跑完上传到 Geekbench Browser (免费版必须上传, 结果公开), 跑完即删。
# 命令行免费版不在本地输出分数; 结果页有人机验证 (2026-09-17 洛杉矶与本地 curl 都是 403), 不去绕过, 只给出结果页链接。
# 带 key 的「认领结果」链接不提交。
# 官方 CDN 到部分机房很慢 (2026-09-17 洛杉矶机 50 KB/s, 香港与本地 10 MB/s 以上), 连续 20 秒低于 100 KB/s 就放弃。
#   bn_gb=版本|ok|||结果页 (单核 / 多核留空)   或 版本|<unsupported|lowmem|nospace|download|fail>
GB_VERSION=6.7.1
GB_DIR=""

hw_geekbench() {
	local d="$1" url mem_kb free_kb out result
	[ "$IS_LINUX" = 1 ] && [ -n "$BENCH_DIR" ] || return 0
	case "$(uname -m)" in
	x86_64 | amd64) url="https://cdn.geekbench.com/Geekbench-$GB_VERSION-Linux.tar.gz" ;;
	aarch64 | arm64) url="https://cdn.geekbench.com/Geekbench-$GB_VERSION-LinuxARMPreview.tar.gz" ;;
	*) put "$d" bn_gb "$GB_VERSION|unsupported"; return 0 ;;
	esac
	# 内存 1 GB 以下 Geekbench 6 常跑不完 (内存 + Swap 合计不足 1.5 GB 时跳过)
	mem_kb=$(awk '/^(MemTotal|SwapTotal):/ { s += $2 } END { print s + 0 }' /proc/meminfo)
	[ "$mem_kb" -ge 1500000 ] || { put "$d" bn_gb "$GB_VERSION|lowmem"; return 0; }
	free_kb=$(df -Pk "$BENCH_DIR" 2>/dev/null | awk 'NR == 2 { print $4 }')
	[ "${free_kb:-0}" -ge 1048576 ] || { put "$d" bn_gb "$GB_VERSION|nospace"; return 0; }

	GB_DIR="$BENCH_DIR/.shcd-geekbench"
	rm -rf "$GB_DIR"
	mkdir -p "$GB_DIR"
	progress "$(t "[硬件] 下载 Geekbench $GB_VERSION (约 220 MB)…" "[Hardware] Downloading Geekbench $GB_VERSION (about 220 MB)…")"
	if ! curl -4 -sL --speed-limit 102400 --speed-time 20 -m 900 "$url" | tar xz --strip-components=1 -C "$GB_DIR" 2>/dev/null || [ ! -x "$GB_DIR/geekbench6" ]; then
		rm -rf "$GB_DIR"
		put "$d" bn_gb "$GB_VERSION|download"
		return 0
	fi
	progress "$(t "[硬件] Geekbench $GB_VERSION 跑分, 约 3–10 分钟…" "[Hardware] Geekbench $GB_VERSION, 3–10 minutes…")"
	out=$(cd "$GB_DIR" && with_timeout 1800 ./geekbench6 --upload 2>/dev/null)
	rm -rf "$GB_DIR"
	result=$(printf '%s\n' "$out" | grep -oE 'https://browser\.geekbench\.com/v6/cpu/[0-9]+' | head -n1)
	[ -n "$result" ] || { put "$d" bn_gb "$GB_VERSION|fail"; return 0; }
	# 免费版命令行不输出分数, 结果页有人机验证, 只给出结果页链接 (单核 / 多核两栏留空)
	put "$d" bn_gb "$GB_VERSION|ok|||$result"
}

stage_hw() {
	local d="$TMP/hw"
	mkdir -p "$d"
	: >"$d/fields"
	# 先判断虚拟化: 物理机才需要装 SMART / 内存条工具, 工具要在采集前装好
	VIRT=$(detect_virt)
	ensure_bench_tools
	progress "$(t "[硬件] 读取系统与硬件信息…" "[Hardware] Reading system information…")"
	hw_collect "$d"
	if ! skipped bench; then
		hw_bench "$d"
		[ "$GEEKBENCH" = 1 ] && hw_geekbench "$d"
	fi
	progress_done
}

# ════════════════════════════════════════════════════════════════════════
# 二、IP 质量
# ════════════════════════════════════════════════════════════════════════
# ── 流媒体 / AI 解锁 ─────────────────────────────────────────────────────
# 值: yes | no | originals (Netflix 仅自制剧) | web (ChatGPT 仅网页版) | nov6 (检测 IPv6 出口, 但该网站不支持 IPv6) | fail (请求失败或无法判断)
# 地区附在竖线后, 例: yes|US
# 判定依据 2026-09-15 在洛杉矶 (全部可用)、英国与香港 (ChatGPT / Claude / Gemini / TikTok 不可用) 实测过。

probe_netflix() {
	local d="$1" c1 c2 region ok=0 reach=0
	# 两部非自制剧: 能打开 = 完整解锁; 页面在但片子看不了 = 仅自制剧
	c1=$(web -o "$d/nf1" -w '%{http_code}' https://www.netflix.com/title/81280792) || c1=000
	c2=$(web -o "$d/nf2" -w '%{http_code}' https://www.netflix.com/title/70143836) || c2=000
	region=$(cat "$d/nf1" "$d/nf2" 2>/dev/null | grep -oE '"id":"[A-Z]{2}","countryName"' | head -n1 | cut -d'"' -f4)
	if [ "$c1" = 200 ] && ! grep -q 'Oh no' "$d/nf1"; then ok=1; fi
	if [ "$c2" = 200 ] && ! grep -q 'Oh no' "$d/nf2"; then ok=1; fi
	case "$c1$c2" in *200* | *404*) reach=1 ;; esac
	if [ $ok = 1 ]; then echo "yes|$region"
	elif [ $reach = 1 ]; then echo "originals|$region"
	elif [ "$c1" = 403 ] || [ "$c2" = 403 ]; then echo "no|$region"
	else echo "fail"; fi
}

probe_youtube() {
	local d="$1" region
	web -o "$d/yt" -b 'CONSENT=YES+cb' https://www.youtube.com/premium >/dev/null 2>&1
	region=$(grep -oE '"contentRegion":"[A-Z]{2}"' "$d/yt" 2>/dev/null | head -n1 | cut -d'"' -f4)
	if grep -q 'www.google.cn' "$d/yt" 2>/dev/null; then echo "no|CN"
	# 不支持的国家页面里的 contentRegion 会回落成 US, 地区不能用
	elif grep -q 'Premium is not available in your country' "$d/yt" 2>/dev/null; then echo "no|"
	elif grep -q 'ad-free' "$d/yt" 2>/dev/null; then echo "yes|$region"
	else echo "fail"; fi
}

probe_tiktok() {
	local d="$1" out region
	out=$(web -o "$d/tt" -w '%{http_code} %{url_effective}' https://www.tiktok.com/explore) || out=000
	region=$(grep -oE '"region":"[A-Z]+"' "$d/tt" 2>/dev/null | head -n1 | cut -d'"' -f4)
	case "$out" in
	000*)
		# 连不上 TikTok 但能连上别的网站: 当地网络封锁, 算不可用 (2026-09-17 乌兹别克斯坦家宽实测 TCP 超时);
		# 对照站点也连不上才是本机网络问题, 记检测失败
		if ccurl -s -m 6 -o /dev/null https://www.google.com/generate_204 2>/dev/null; then echo "no|"; else echo "fail"; fi
		;;
	# 不可用地区会被跳到 /xx/about 介绍页, region 也不再是两位国家码 (香港实测为 ALISG)
	*/about*) echo "no|" ;;
	*) if [ ${#region} = 2 ]; then echo "yes|$region"; else echo "fail"; fi ;;
	esac
}

probe_prime() {
	local d="$1" region
	web -o "$d/pv" https://www.primevideo.com >/dev/null 2>&1
	region=$(grep -oE '"currentTerritory":"[A-Z]{2}"' "$d/pv" 2>/dev/null | head -n1 | cut -d'"' -f4)
	if grep -q '"isServiceRestricted":true' "$d/pv" 2>/dev/null; then echo "no|$region"
	elif [ -n "$region" ]; then echo "yes|$region"
	else echo "fail"; fi
}

cf_loc() { ccurl -s -m 8 "https://$1/cdn-cgi/trace" 2>/dev/null | sed -n 's/^loc=\([A-Z][A-Z]\)$/\1/p'; }

probe_chatgpt() {
	local d="$1" code region
	code=$(ccurl -s -m 10 -A "$UA_BROWSER" -o "$d/oa1" -w '%{http_code}' \
		-H 'authorization: Bearer null' -H 'origin: https://platform.openai.com' \
		https://api.openai.com/compliance/cookie_requirements) || code=000
	ccurl -s -m 10 -A "$UA_BROWSER" -o "$d/oa2" https://ios.chat.openai.com/ >/dev/null 2>&1
	region=$(cf_loc chatgpt.com)
	if grep -q 'unsupported_country' "$d/oa1" "$d/oa2" 2>/dev/null; then echo "no|$region"
	elif grep -q 'VPN' "$d/oa2" 2>/dev/null; then echo "web|$region"
	elif [ "$code" = 200 ]; then echo "yes|$region"
	else echo "fail"; fi
}

probe_claude() {
	local out="" region i
	region=$(cf_loc claude.ai)
	# 不支持的地区 302 到 claude.com/app-unavailable-in-region。
	# claude.ai 会随机给非浏览器请求弹 Cloudflare 验证页 (403 "Just a moment", 洛杉矶实测 3 次 2 次), 多试几次
	for i in 1 2 3; do
		out=$(ccurl -s -m 10 -A "$UA_BROWSER" -o /dev/null -w '%{http_code} %{redirect_url}' https://claude.ai/) || out=000
		case "$out" in 403*) sleep 1 ;; *) break ;; esac
	done
	case "$out" in
	*unavailable-in-region*) echo "no|$region" ;;
	2* | 3*) echo "yes|$region" ;;
	403*)
		# 一直被验证页挡着看不到跳转, 退回按出口地区判断 (只列确定不支持的地区)
		case "$region" in
		CN | HK | MO | RU | BY | IR | KP | SY | CU) echo "no|$region" ;;
		"") echo "fail" ;;
		*) echo "yes|$region" ;;
		esac
		;;
	*) echo "fail" ;;
	esac
}

probe_gemini() {
	local d="$1" code region
	code=$(web -o "$d/gm" -w '%{http_code}' https://gemini.google.com/) || code=000
	# 页面里带出口的三位国家码 (USA / GBR / HKG)。按国家判断, 只列确定不支持的地区。
	# 不用页面里的功能开关判断: 常被引用的 45631641 在英国 (可用) 也是 false, 实为美国功能灰度,
	# 2026-09-15 用美 / 英 / 港三地页面对比确认; 其余随地区变化的开关也都是灰度, 随时会变。
	region=$(grep -oE ',2,1,200,"[A-Z]{3}"' "$d/gm" 2>/dev/null | head -n1 | cut -d'"' -f2)
	if [ "$code" != 200 ] || [ -z "$region" ]; then echo "fail"; return; fi
	case "$region" in
	CHN | HKG | RUS | BLR | IRN | PRK | SYR | CUB) echo "no|$region" ;;
	*) echo "yes|$region" ;;
	esac
}

# Disney+: 网页客户端的公开设备注册流程, 最后一步返回出口国家与是否在服务地区 (2026-09-16 洛杉矶 / 香港实测)
DISNEY_CLIENT='ZGlzbmV5JmJyb3dzZXImMS4wLjA.Cu56AgSfBTDag5NiRA81oLHkDZfu5L3CKadnefEAY84'

probe_disney() {
	local r a tk rt g region sup
	r=$(ccurl -s -m 10 -A "$UA_BROWSER" -X POST https://disney.api.edge.bamgrid.com/devices \
		-H "authorization: Bearer $DISNEY_CLIENT" -H 'content-type: application/json; charset=UTF-8' \
		-d '{"deviceFamily":"browser","applicationRuntime":"chrome","deviceProfile":"windows","attributes":{}}' 2>/dev/null)
	a=$(printf '%s' "$r" | grep -oE '"assertion":"[^"]+"' | cut -d'"' -f4)
	[ -n "$a" ] || { echo fail; return; }
	tk=$(ccurl -s -m 10 -A "$UA_BROWSER" -X POST https://disney.api.edge.bamgrid.com/token \
		-H "authorization: Bearer $DISNEY_CLIENT" \
		--data-urlencode 'grant_type=urn:ietf:params:oauth:grant-type:token-exchange' \
		--data-urlencode 'latitude=0' --data-urlencode 'longitude=0' --data-urlencode 'platform=browser' \
		--data-urlencode "subject_token=$a" \
		--data-urlencode 'subject_token_type=urn:bamtech:params:oauth:token-type:device' 2>/dev/null)
	case "$tk" in *forbidden-location*) echo "no|"; return ;; esac
	rt=$(printf '%s' "$tk" | grep -oE '"refresh_token":"[^"]+"' | cut -d'"' -f4)
	[ -n "$rt" ] || { echo fail; return; }
	g=$(ccurl -s -m 10 -A "$UA_BROWSER" -X POST https://disney.api.edge.bamgrid.com/graph/v1/device/graphql \
		-H "authorization: $DISNEY_CLIENT" -H 'content-type: application/json' \
		-d "{\"query\":\"mutation refreshToken(\$input: RefreshTokenInput!) { refreshToken(refreshToken: \$input) { activeSession { sessionId } } }\",\"variables\":{\"input\":{\"refreshToken\":\"$rt\"}}}" 2>/dev/null)
	region=$(printf '%s' "$g" | grep -oE '"countryCode":"[A-Z]{2}"' | head -n1 | cut -d'"' -f4)
	sup=$(printf '%s' "$g" | grep -oE '"inSupportedLocation":(true|false)' | head -n1 | cut -d: -f2)
	if [ -z "$region" ]; then echo fail
	elif [ "$sup" = false ]; then echo "no|$region"
	else echo "yes|$region"; fi
}

# Reddit: 被封的出口直接 403, 正常返回页面并带国家码
probe_reddit() {
	local d="$1" code region
	code=$(web -o "$d/rd" -w '%{http_code}' https://www.reddit.com/svc/shreddit/reddit-chat) || code=000
	region=$(grep -oE 'country="[A-Z]{2}"' "$d/rd" 2>/dev/null | head -n1 | cut -d'"' -f2)
	case "$code" in
	200) echo "yes|$region" ;;
	403) echo "no|" ;;
	*) echo fail ;;
	esac
}

# 各服务检测时访问的主域名, 检测 IPv6 出口时先看它有没有 IPv6 地址
MEDIA_HOSTS="netflix:www.netflix.com disney:disney.api.edge.bamgrid.com youtube:www.youtube.com tiktok:www.tiktok.com prime:www.primevideo.com reddit:www.reddit.com chatgpt:api.openai.com claude:claude.ai gemini:gemini.google.com"

run_media() {
	local d="$1" fam="$2" item name host
	for item in $MEDIA_HOSTS; do
		name=${item%%:*}
		host=${item#*:}
		mkdir -p "$d/m_$name"
		# 网站本身没有 IPv6 (TikTok / Prime Video / Reddit, 2026-09-17 核实) 时 IPv6 出口必然连不上, 记 nov6 而不是检测失败
		if [ "$fam" = 6 ] && command -v getent >/dev/null 2>&1 && [ -z "$(getent ahostsv6 "$host" 2>/dev/null | grep -v '::ffff:')" ]; then
			put "$d/m_$name" "media_$name" nov6
			continue
		fi
		(put "$d/m_$name" "media_$name" "$("probe_$name" "$d/m_$name")") &
	done
	wait
}
# ── 邮件: 各大邮箱 MX 的 25 端口握手 ─────────────────────────────────────
# 用 bash 的 /dev/tcp 读 SMTP 欢迎语 (220 开头); 自己计时杀进程, 因为 macOS 没有 timeout 命令。
# /dev/tcp 走系统默认出口, 无法绑定网卡也不能走代理, 所以 -x / -i 模式下跳过。
# 25 不通时再试 587 提交端口, 通则记 mail_<名>_587=ok (只记通的): 区分服务商封 25 还是真的不可达。

# 输出 ok (220 欢迎语) | reject (连上了但回 4xx/5xx, 多为对方按 IP 信誉拒收) | fail (连不上或 10 秒内没有欢迎语)
smtp_banner() {
	local host="$1" out="$2" port="${3:-25}" i=0 pid
	rm -f "$out"
	(exec 3<>"/dev/tcp/$host/$port" && IFS= read -r line <&3 && printf '%s' "$line" >"$out") 2>/dev/null &
	pid=$!
	# 欢迎语慢的邮局要好几秒 (新浪实测 2.9 秒), 12 家并发时更慢, 等 10 秒
	while kill -0 "$pid" 2>/dev/null && [ $i -lt 100 ]; do
		sleep 0.1
		i=$((i + 1))
	done
	# 必须 -9: 子 shell 继承了顶层的 TERM trap, 而 bash 要等阻塞中的 connect 返回才执行 trap ——
	# 25 端口被静默丢包时 connect 会挂两分钟以上 (2026-09-15 香港机实测整个脚本卡死)
	kill -9 "$pid" 2>/dev/null
	wait "$pid" 2>/dev/null
	case "$(cat "$out" 2>/dev/null)" in
	220*) echo ok ;;
	[45][0-9][0-9]*) echo reject ;;
	*) echo fail ;;
	esac
}

MAIL_HOSTS="gmail:gmail-smtp-in.l.google.com outlook:outlook-com.olc.protection.outlook.com yahoo:mta5.am0.yahoodns.net icloud:mx01.mail.icloud.com qq:mx1.qq.com 163:163mx01.mxmail.netease.com mailru:mxs.mail.ru aol:mx-aol.mail.gm0.yahoodns.net gmx:mx00.gmx.net mailcom:mx00.mail.com sohu:sohumx.h.a.sohu.com sina:freemx1.sinamail.sina.com.cn"

run_mail() {
	local d="$1" item r a
	mkdir -p "$d/mail"
	for item in $MAIL_HOSTS; do
		(
			# 2>/dev/null: macOS 的 bash 3.2 在强杀超时连接后会往 stderr 打 "Killed: 9" 作业通知
			r=$(smtp_banner "${item#*:}" "$d/mail/banner_${item%%:*}" 2>/dev/null)
			# 连不上的再试一次: 同一出口并发连十几家时, 个别邮局会慢一拍 (2026-09-17 洛杉矶 Yahoo 并发时超时, 单独连 0.2 秒)
			if [ "$r" = fail ]; then
				sleep 1
				r=$(smtp_banner "${item#*:}" "$d/mail/banner_${item%%:*}" 2>/dev/null)
			fi
			put "$d/mail" "mail_${item%%:*}" "$r"
			# 25 不通时试一次 587: 通说明只是服务商封 25, 发信走提交端口仍可用
			if [ "$r" = fail ]; then
				a=$(smtp_banner "${item#*:}" "$d/mail/banner_${item%%:*}_587" 587 2>/dev/null)
				[ "$a" = ok ] && put "$d/mail" "mail_${item%%:*}_587" ok
			fi
		) &
	done
	wait
}

# ── DNS 出口 ─────────────────────────────────────────────────────────────
# 按系统 DNS 解析几个一次性子域名, CleanIP 的权威 DNS 会记下是哪台递归服务器来问的。

run_dns() {
	local d="$1" resp uuid host p
	mkdir -p "$d/dns"
	resp=$(ccurl -s -m 8 -X POST -A "$UA_SELF" "$API/dns/start" 2>/dev/null)
	uuid=$(printf '%s' "$resp" | grep -oE '"uuid":"[0-9a-f]{32}"' | cut -d'"' -f4)
	host=$(printf '%s' "$resp" | grep -oE '"probeHost":"[^"]+"' | cut -d'"' -f4)
	[ -n "$uuid" ] && [ -n "$host" ] || return 0
	for p in a1 b2 c3 d4; do
		(
			if [ -z "$PROXY" ] && command -v getent >/dev/null 2>&1; then
				getent ahosts "$p.$host" >/dev/null 2>&1
			else
				# 代理模式交给 curl: socks5h / http 代理由代理端解析, 测到的正是代理用的 DNS
				ccurl -s -o /dev/null -m 4 "http://$p.$host/" >/dev/null 2>&1
			fi
		) &
	done
	wait
	put "$d/dns" dns "$uuid"
}

# 单个出口: $1 = 4 | 6 | p (代理出口, 不强制协议栈); 本地检测结果写进 $TMP/ip<出口>/fields
stage_ip_exit() {
	local ex="$1" seq="$2" d="$TMP/ip$1" fam="$1" label ip
	[ "$ex" = p ] && fam=""
	case "$ex" in 4) label=IPv4 ;; 6) label=IPv6 ;; *) label=$(t "代理出口" "Proxy exit") ;; esac
	mkdir -p "$d"
	: >"$d/fields"
	set_net "$fam"

	# Cloudflare 的 /cdn-cgi/trace 在 v4 / v6 都能回显来源 IP, 顺便确认连得上 sh.cd
	ip=$(ccurl -s -m 8 "$API/cdn-cgi/trace" 2>/dev/null | sed -n 's/^ip=//p')
	if [ -z "$ip" ]; then
		progress_done
		# 默认双栈检测时, 没有 IPv6 很常见, 不当成错误
		if [ "$JSON" != 1 ] && { [ -n "$ONLY_FAMILY" ] || [ "$ex" != 6 ]; }; then
			printf '  %s\n' "$(t "$label 无法连接到 sh.cd, 已跳过" "$label cannot reach sh.cd, skipped")" >&2
		fi
		return 1
	fi

	# DNS 出口与协议栈无关, 只在第一个出口测一次, 和解锁检测并行
	if ! skipped dns && [ "$seq" = 1 ]; then run_dns "$d" & fi
	if ! skipped media; then
		progress "$(t "[IP $label] 检测流媒体与 AI 解锁…" "[IP $label] Checking streaming & AI…")"
		run_media "$d" "$fam"
	fi
	if ! skipped mail && [ "$ex" = 4 ] && [ -z "$PROXY" ] && [ -z "$IFACE" ]; then
		progress "$(t "[IP $label] 检测邮件端口…" "[IP $label] Checking mail ports…")"
		run_mail "$d"
	fi
	wait
	cat "$d"/*/fields >>"$d/fields" 2>/dev/null
	progress_done
}

# ════════════════════════════════════════════════════════════════════════
# 三、网络质量
# ════════════════════════════════════════════════════════════════════════
# 字段:
#   nt_nat=<open|firewall|full_cone|restricted|port_restricted|symmetric|nat|blocked>|公网IP 或 fail
#   nt_tcp=拥塞控制|队列|rmem|wmem   nt_v6=yes|no   nt_dns=域名解析毫秒 (单次, 延迟统计已剔除解析时间)   nt_tls=TLS握手毫秒 (单次, 到 sh.cd 本身)
#   lat_<省>_<ct|cu|cm>=10 次采样毫秒 (0 = 丢包), 逗号分隔
#   rt_<bj|sh|gd>_<ct|cu|cm>=TTL:IP,…  (深度模式 TTL:IP:毫秒)   一跳都没回应为 none
#   lat6_* / rt6_*=同上的 IPv6 版本, rt6 用斜杠分隔: TTL/IP[/毫秒] (有 IPv6 时才测)
#   sp_<n>=<ct|cu|cm|intl|near>|<地点代码或城市名>|下载Mbps|上传Mbps  (fail = 连不上, stall = 节点不收发)
#   il_<地点代码>=中位数毫秒|丢包数 (10 次采样) 或 fail
#   spc_<省>_<ct|cu|cm>=城市|下载Mbps|上传Mbps 或 fail   分省测速 (-p)
#   rt_<省>_<运营商>=TTL:IP[:毫秒],…  回程逐跳 (全省模式是 31 省 × 三网)   rtl_* 大包回程   rt6_* IPv6
#   rte_<省> / rte6_<省>=教育网回程逐跳   late_<省> / late6_<省>=到教育网节点的握手毫秒
#   latc_<省>_<城市>_<运营商>=毫秒,… (10 次)   市级延迟 (-c)

# ── 本地网络策略: NAT 类型 (纯 bash 发 STUN 请求)、TCP 拥塞控制与缓冲区 ──
# bash 的 UDP 连接每次换源端口, 无法用同一端口问两台 STUN 服务器, 所以只区分「公网直连」与「在 NAT 后」。

stun_mapped() {
	local ip tid req hex i type len v port a
	ip=$(getent ahostsv4 "$1" 2>/dev/null | awk 'NR == 1 { print $1 }')
	[ -n "$ip" ] || return 0
	tid=$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')
	req="\\x00\\x01\\x00\\x00\\x21\\x12\\xa4\\x42$(printf '%s' "$tid" | sed 's/../\\x&/g')"
	hex=$(with_timeout 3 bash -c "exec 3<>/dev/udp/$ip/$2; printf '$req' >&3; dd bs=1024 count=1 <&3 2>/dev/null | od -An -tx1 -v" 2>/dev/null | tr -d ' \n')
	i=40
	while [ $i -lt ${#hex} ]; do
		type=${hex:$i:4}
		len=$((16#${hex:$((i + 4)):4}))
		v=${hex:$((i + 8)):$((len * 2))}
		if { [ "$type" = 0020 ] || [ "$type" = 0001 ]; } && [ "${v:2:2}" = 01 ]; then
			port=$((16#${v:4:4}))
			a=${v:8:8}
			if [ "$type" = 0020 ]; then a=$(printf '%08x' $((16#$a ^ 0x2112a442))); fi
			echo "$((16#${a:0:2})).$((16#${a:2:2})).$((16#${a:4:2})).$((16#${a:6:2}))"
			return 0
		fi
		i=$((i + 8 + ((len + 3) / 4) * 8))
	done
}

net_local() {
	local d="$1" mapped="" s local_ips cc qd rm wm v6 nat dns_tls dnsms tlsms
	# NAT 类型: 有 python3 就按 RFC 3489 细分 (全锥 / 限制锥 / 端口限制锥 / 对称), 没有就用纯 bash 只分公网直连 / NAT 后
	nat=$(nat_type)
	if [ -n "$nat" ]; then
		put "$d" nt_nat "$nat"
	elif [ "$IS_LINUX" = 1 ]; then
		for s in stun.cloudflare.com:3478 stun.l.google.com:19302; do
			mapped=$(stun_mapped "${s%:*}" "${s#*:}")
			[ -n "$mapped" ] && break
		done
		if [ -z "$mapped" ]; then put "$d" nt_nat fail
		else
			local_ips=" $(ip -4 -o addr show 2>/dev/null | awk '{ sub(/\/.*/, "", $4); printf "%s ", $4 }')"
			case "$local_ips" in *" $mapped "*) put "$d" nt_nat "open|$mapped" ;; *) put "$d" nt_nat "nat|$mapped" ;; esac
		fi
	fi
	if [ "$IS_LINUX" = 1 ]; then
		cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)
		qd=$(sysctl -n net.core.default_qdisc 2>/dev/null)
		rm=$(sysctl -n net.ipv4.tcp_rmem 2>/dev/null | tr -s '\t ' ' ')
		wm=$(sysctl -n net.ipv4.tcp_wmem 2>/dev/null | tr -s '\t ' ' ')
		put "$d" nt_tcp "$(clean "$cc")|$(clean "$qd")|$(clean "$rm")|$(clean "$wm")"
	fi
	v6=no
	[ -n "$(curl ${IFACE:+--interface "$IFACE"} -6 -s -m 5 "$API/cdn-cgi/trace" 2>/dev/null | sed -n 's/^ip=//p')" ] && v6=yes
	NET_V6=$v6
	put "$d" nt_v6 "$v6"
	# DNS 解析耗时 (毫秒, 单次): 延迟统计刻意剔除了域名解析, 这里单独报一项; 慢解析 (>1s) 的机器延迟读数会被拖高
	# TLS 握手耗时 (毫秒, 单次, 到 sh.cd 本身): 区分连得慢还是握手慢, 非 HTTPS/失败时不报
	dns_tls=$(curl ${IFACE:+--interface "$IFACE"} -s -o /dev/null -m 8 -w '%{time_namelookup} %{time_appconnect}' "$API/" 2>/dev/null | awk '{ printf "%.0f %.0f", $1 * 1000, $2 * 1000 }')
	dnsms=${dns_tls%% *}; tlsms=${dns_tls##* }
	[ "${dnsms:-0}" -gt 0 ] 2>/dev/null && put "$d" nt_dns "$dnsms"
	[ "${tlsms:-0}" -gt 0 ] 2>/dev/null && put "$d" nt_tls "$tlsms"
}

# NAT 类型 (RFC 3489 经典分类), 输出 类型|公网映射 IP:
#   open 公网直连 · firewall 公网 IP 但入站 UDP 被过滤 · full_cone 全锥形 (NAT1) · restricted 限制锥形 (NAT2)
#   port_restricted 端口限制锥形 (NAT3) · symmetric 对称形 (NAT4) · nat 在 NAT 后但类型没测全 · blocked 出站 UDP 不通
# 要用同一个本地端口先后问 STUN 服务器, 并请它换 IP / 换端口回包, bash 的 /dev/udp 做不到, 所以用 python3。
# 支持换地址回包 (CHANGE-REQUEST) 的公共服务器不多, 2026-09-17 洛杉矶实测前 4 个可用, 按顺序试;
# 最后两个只回映射地址, 前面都不通时至少分出公网直连 / NAT 后。
NAT_STUN="stun.miwifi.com:3478 stun.fitauto.ru:3478 stun.voipgate.com:3478 stun.ekiga.net:3478 stun.cloudflare.com:3478 stun.l.google.com:19302"

nat_type() {
	command -v python3 >/dev/null 2>&1 || return 0
	# shellcheck disable=SC2086
	with_timeout 45 python3 -c "$NAT_PY" $NAT_STUN 2>/dev/null
}

NAT_PY='
import os, socket, struct, sys
MAGIC = 0x2112A442

def query(sock, addr, change=0, tries=2, timeout=1.5):
    tid = os.urandom(12)
    attrs = struct.pack("!HHI", 0x0003, 4, change) if change else b""
    msg = struct.pack("!HHI", 0x0001, len(attrs), MAGIC) + tid + attrs
    for _ in range(tries):
        try:
            sock.sendto(msg, addr)
            sock.settimeout(timeout)
            while True:
                data, _src = sock.recvfrom(2048)
                if len(data) >= 20 and data[8:20] == tid:
                    return parse(data)
        except socket.timeout:
            continue
        except OSError:
            return None
    return None

def parse(data):
    out, i = {}, 20
    while i + 4 <= len(data):
        t, l = struct.unpack("!HH", data[i:i + 4])
        v = data[i + 4:i + 4 + l]
        if t in (0x0001, 0x0020, 0x0005, 0x802C) and l >= 8 and v[1] == 1:
            port = struct.unpack("!H", v[2:4])[0]
            ip = bytes(v[4:8])
            if t == 0x0020:
                port ^= MAGIC >> 16
                ip = bytes(a ^ b for a, b in zip(ip, struct.pack("!I", MAGIC)))
            addr = (socket.inet_ntoa(ip), port)
            if t == 0x0020 or (t == 0x0001 and "mapped" not in out):
                out["mapped"] = addr
            elif t in (0x0005, 0x802C):
                out["other"] = addr
        i += 4 + l + (-l % 4)
    return out

servers = []
for item in sys.argv[1:]:
    host, port = item.rsplit(":", 1)
    try:
        servers.append((socket.gethostbyname(host), int(port)))
    except OSError:
        pass

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.bind(("0.0.0.0", 0))
full = plain = None
for addr in servers:
    r = query(sock, addr)
    if not r or "mapped" not in r:
        continue
    if "other" in r:
        full = (addr, r)
        break
    plain = plain or (addr, r)

best = full or plain
if not best:
    print("blocked|")
    sys.exit()
addr, r = best
mapped = r["mapped"]
probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
probe.connect(addr)
local_ip = probe.getsockname()[0]
probe.close()
public = mapped[0] == local_ip
if not full:
    print(("open" if public else "nat") + "|" + mapped[0])
elif public:
    print(("open" if query(sock, addr, change=0x06) else "firewall") + "|" + mapped[0])
elif query(sock, addr, change=0x06):
    print("full_cone|" + mapped[0])
else:
    r2 = query(sock, r["other"])
    if not r2 or "mapped" not in r2:
        print("nat|" + mapped[0])
    elif r2["mapped"] != mapped:
        print("symmetric|" + mapped[0])
    elif query(sock, addr, change=0x02):
        print("restricted|" + mapped[0])
    else:
        print("port_restricted|" + mapped[0])
'

# ── 三网延迟: 全国 31 省 × 电信 / 联通 / 移动, TCP 握手, 每节点 10 次 ──────────────
# 节点与 CleanIP 后台三网监测相同: <省>-<ct|cu|cm>-dualstack.ip.zstaticcdn.com。
# 只量 curl 的 time_connect (TCP 建连耗时), 不依赖 ping —— 很多机器禁 ICMP 或没有 ping 权限。
# 优先测 80 端口: 北京联通节点的 443 会丢掉第一个 SYN, 每次都多出 1 秒重传
# (2026-09-15 洛杉矶实测 443 ≈ 1180ms, 80 ≈ 156ms); 80 不通再退回 443。

PROVINCES="bj tj he sx nm ln jl hl sh js zj ah fj jx sd ha hb hn gd gx hi cq sc gz yn xz sn gs qh nx xj"

lat_node() {
	local host="$1" i s out="" port=80
	positive "$(connect_time "$host" 80)" || port=443
	# 10 次采样 (mtr 默认同级): 中位数稳定, 丢包率到 10% 一档; 超时记 0
	for i in $(seq 1 10); do
		s=$(connect_time "$host" "$port")
		if positive "$s"; then out="$out,$(awk -v v="$s" 'BEGIN { printf "%.1f", v * 1000 }')"; else out="$out,0"; fi
	done
	echo "${out#,}"
}

# $2 = 6 时走 IPv6 (zstatic 的 dualstack 节点双栈都有), 字段前缀 lat6_
run_latency() {
	local d="$1" fam="${2:-4}" p c n=0 key=lat
	[ "$fam" = 6 ] && key=lat6
	mkdir -p "$d/$key"
	for p in $PROVINCES; do
		for c in ct cu cm; do
			(put "$d/$key" "${key}_${p}_$c" "$(lat_node "$p-$c-dualstack.ip.zstaticcdn.com")") &
			n=$((n + 1))
			# 93 个节点分批并发, 同时发起太多连接会互相挤占, 测出来偏高
			[ $((n % 18)) = 0 ] && wait
		done
	done
	wait
}

# ── 市级延迟 (-c / 全部检测): zstatic 的市级节点, 223 个 (联通居多), 字段 latc_<省>_<城市>_<运营商> ─────
# 清单 2026-09-18 取自 zstaticcdn.com 的公开节点查询, 逐个解析后按归属库核对过城市。
CITY_NODES="
ah_anqing_cu|ah-anqing-cu-v4.ip.zstaticcdn.com
ah_bengbu_cu|ah-bengbu-cu-v4.ip.zstaticcdn.com
ah_bozhou_cu|ah-bozhou-cu-v4.ip.zstaticcdn.com
ah_hefei_cm|ah-hefei-cm-v4.ip.zstaticcdn.com
ah_hefei_ct|ah-hefei-ct-v4.ip.zstaticcdn.com
ah_hefei_cu|ah-hefei-cu-v4.ip.zstaticcdn.com
ah_suzhou_cu|ah-suzhou-cu-v4.ip.zstaticcdn.com
ah_wuhu_ct|ah-wuhu-ct-v4.ip.zstaticcdn.com
fj_fuzhou_ct|fj-fuzhou-ct-v4.ip.zstaticcdn.com
fj_longyan_cu|fj-longyan-cu-v4.ip.zstaticcdn.com
fj_nanping_cu|fj-nanping-cu-v4.ip.zstaticcdn.com
fj_ningde_cu|fj-ningde-cu-v4.ip.zstaticcdn.com
fj_putian_cu|fj-putian-cu-v4.ip.zstaticcdn.com
fj_quanzhou_cu|fj-quanzhou-cu-v4.ip.zstaticcdn.com
fj_sanming_cu|fj-sanming-cu-v4.ip.zstaticcdn.com
fj_xiamen_cu|fj-xiamen-cu-v4.ip.zstaticcdn.com
fj_zhangzhou_cu|fj-zhangzhou-cu-v4.ip.zstaticcdn.com
gd_chaozhou_cu|gd-chaozhou-cu-v4.ip.zstaticcdn.com
gd_dongguan_cm|gd-dongguan-cm-v4.ip.zstaticcdn.com
gd_dongguan_cu|gd-dongguan-cu-v4.ip.zstaticcdn.com
gd_foshan_cu|gd-foshan-cu-v4.ip.zstaticcdn.com
gd_guangzhou_cm|gd-guangzhou-cm-v4.ip.zstaticcdn.com
gd_guangzhou_ct|gd-guangzhou-ct-v4.ip.zstaticcdn.com
gd_guangzhou_cu|gd-guangzhou-cu-v4.ip.zstaticcdn.com
gd_heyuan_cu|gd-heyuan-cu-v4.ip.zstaticcdn.com
gd_huizhou_cu|gd-huizhou-cu-v4.ip.zstaticcdn.com
gd_jiangmen_cu|gd-jiangmen-cu-v4.ip.zstaticcdn.com
gd_jieyang_ct|gd-jieyang-ct-v4.ip.zstaticcdn.com
gd_maoming_cu|gd-maoming-cu-v4.ip.zstaticcdn.com
gd_shantou_cu|gd-shantou-cu-v4.ip.zstaticcdn.com
gd_shanwei_cu|gd-shanwei-cu-v4.ip.zstaticcdn.com
gd_shaoguan_cu|gd-shaoguan-cu-v4.ip.zstaticcdn.com
gd_shenzhen_ct|gd-shenzhen-ct-v4.ip.zstaticcdn.com
gd_yangjiang_cu|gd-yangjiang-cu-v4.ip.zstaticcdn.com
gd_yunfu_cu|gd-yunfu-cu-v4.ip.zstaticcdn.com
gd_zhanjiang_cu|gd-zhanjiang-cu-v4.ip.zstaticcdn.com
gd_zhaoqing_cu|gd-zhaoqing-cu-v4.ip.zstaticcdn.com
gd_zhongshan_cu|gd-zhongshan-cu-v4.ip.zstaticcdn.com
gd_zhuhai_cu|gd-zhuhai-cu-v4.ip.zstaticcdn.com
gs_lanzhou_ct|gs-lanzhou-ct-v4.ip.zstaticcdn.com
gs_qingyang_ct|gs-qingyang-ct-v4.ip.zstaticcdn.com
gs_zhongwei_ct|gs-zhongwei-ct-v4.ip.zstaticcdn.com
gx_guilin_cu|gx-guilin-cu-v4.ip.zstaticcdn.com
gx_liuzhou_cu|gx-liuzhou-cu-v4.ip.zstaticcdn.com
gx_nanning_cu|gx-nanning-cu-v4.ip.zstaticcdn.com
gz_guiyang_cm|gz-guiyang-cm-v4.ip.zstaticcdn.com
gz_guiyang_cu|gz-guiyang-cu-v4.ip.zstaticcdn.com
ha_anyang_cu|ha-anyang-cu-v4.ip.zstaticcdn.com
ha_hebi_cu|ha-hebi-cu-v4.ip.zstaticcdn.com
ha_jiaozuo_cu|ha-jiaozuo-cu-v4.ip.zstaticcdn.com
ha_jiyuan_cu|ha-jiyuan-cu-v4.ip.zstaticcdn.com
ha_kaifeng_cu|ha-kaifeng-cu-v4.ip.zstaticcdn.com
ha_luohe_cu|ha-luohe-cu-v4.ip.zstaticcdn.com
ha_luoyang_cu|ha-luoyang-cu-v4.ip.zstaticcdn.com
ha_nanyang_cu|ha-nanyang-cu-v4.ip.zstaticcdn.com
ha_pingdingshan_cu|ha-pingdingshan-cu-v4.ip.zstaticcdn.com
ha_sanmenxia_cu|ha-sanmenxia-cu-v4.ip.zstaticcdn.com
ha_shangqiu_cu|ha-shangqiu-cu-v4.ip.zstaticcdn.com
ha_xinxiang_cu|ha-xinxiang-cu-v4.ip.zstaticcdn.com
ha_xinyang_cu|ha-xinyang-cu-v4.ip.zstaticcdn.com
ha_xuchang_cu|ha-xuchang-cu-v4.ip.zstaticcdn.com
ha_zhengzhou_cm|ha-zhengzhou-cm-v4.ip.zstaticcdn.com
ha_zhengzhou_ct|ha-zhengzhou-ct-v4.ip.zstaticcdn.com
ha_zhoukou_cu|ha-zhoukou-cu-v4.ip.zstaticcdn.com
ha_zhumadian_cu|ha-zhumadian-cu-v4.ip.zstaticcdn.com
hb_ezhou_cu|hb-ezhou-cu-v4.ip.zstaticcdn.com
hb_huanggang_cu|hb-huanggang-cu-v4.ip.zstaticcdn.com
hb_huangshi_cu|hb-huangshi-cu-v4.ip.zstaticcdn.com
hb_jingmen_cu|hb-jingmen-cu-v4.ip.zstaticcdn.com
hb_jingzhou_cu|hb-jingzhou-cu-v4.ip.zstaticcdn.com
hb_shiyan_cu|hb-shiyan-cu-v4.ip.zstaticcdn.com
hb_suizhou_cu|hb-suizhou-cu-v4.ip.zstaticcdn.com
hb_wuhan_ct|hb-wuhan-ct-v4.ip.zstaticcdn.com
hb_xiangyang_ct|hb-xiangyang-ct-v4.ip.zstaticcdn.com
hb_xiaogan_ct|hb-xiaogan-ct-v4.ip.zstaticcdn.com
hb_yichang_ct|hb-yichang-ct-v4.ip.zstaticcdn.com
he_baoding_cu|he-baoding-cu-v4.ip.zstaticcdn.com
he_cangzhou_cu|he-cangzhou-cu-v4.ip.zstaticcdn.com
he_chengde_cu|he-chengde-cu-v4.ip.zstaticcdn.com
he_handan_cu|he-handan-cu-v4.ip.zstaticcdn.com
he_hengshui_cu|he-hengshui-cu-v4.ip.zstaticcdn.com
he_langfang_cu|he-langfang-cu-v4.ip.zstaticcdn.com
he_shijiazhuang_cu|he-shijiazhuang-cu-v4.ip.zstaticcdn.com
he_tangshan_cu|he-tangshan-cu-v4.ip.zstaticcdn.com
he_xingtai_cu|he-xingtai-cu-v4.ip.zstaticcdn.com
he_xiongan_ct|he-xiongan-ct-v4.ip.zstaticcdn.com
hi_haikou_ct|hi-haikou-ct-v4.ip.zstaticcdn.com
hl_daqing_cu|hl-daqing-cu-v4.ip.zstaticcdn.com
hl_daxinganling_cu|hl-daxinganling-cu-v4.ip.zstaticcdn.com
hl_haerbin_cu|hl-haerbin-cu-v4.ip.zstaticcdn.com
hl_hegang_cu|hl-hegang-cu-v4.ip.zstaticcdn.com
hl_heihe_cu|hl-heihe-cu-v4.ip.zstaticcdn.com
hl_jiamusi_cu|hl-jiamusi-cu-v4.ip.zstaticcdn.com
hl_jixi_cu|hl-jixi-cu-v4.ip.zstaticcdn.com
hl_mudanjiang_cu|hl-mudanjiang-cu-v4.ip.zstaticcdn.com
hl_qiqihaer_cu|hl-qiqihaer-cu-v4.ip.zstaticcdn.com
hl_qitaihe_cu|hl-qitaihe-cu-v4.ip.zstaticcdn.com
hl_shuangyashan_cu|hl-shuangyashan-cu-v4.ip.zstaticcdn.com
hl_suihua_cu|hl-suihua-cu-v4.ip.zstaticcdn.com
hl_yichun_cu|hl-yichun-cu-v4.ip.zstaticcdn.com
hn_changsha_ct|hn-changsha-ct-v4.ip.zstaticcdn.com
hn_changsha_cu|hn-changsha-cu-v4.ip.zstaticcdn.com
hn_chenzhou_ct|hn-chenzhou-ct-v4.ip.zstaticcdn.com
hn_hengyang_cu|hn-hengyang-cu-v4.ip.zstaticcdn.com
hn_huaihua_ct|hn-huaihua-ct-v4.ip.zstaticcdn.com
hn_loudi_cu|hn-loudi-cu-v4.ip.zstaticcdn.com
hn_shaoyang_cu|hn-shaoyang-cu-v4.ip.zstaticcdn.com
hn_xiangtan_cu|hn-xiangtan-cu-v4.ip.zstaticcdn.com
hn_xiangxi_cu|hn-xiangxi-cu-v4.ip.zstaticcdn.com
hn_yongzhou_ct|hn-yongzhou-ct-v4.ip.zstaticcdn.com
hn_zhangjiajie_cu|hn-zhangjiajie-cu-v4.ip.zstaticcdn.com
hn_zhuzhou_cm|hn-zhuzhou-cm-v4.ip.zstaticcdn.com
hn_zhuzhou_ct|hn-zhuzhou-ct-v4.ip.zstaticcdn.com
jl_changchun_cu|jl-changchun-cu-v4.ip.zstaticcdn.com
jl_jilin_cu|jl-jilin-cu-v4.ip.zstaticcdn.com
jl_siping_cu|jl-siping-cu-v4.ip.zstaticcdn.com
jl_songyuan_cu|jl-songyuan-cu-v4.ip.zstaticcdn.com
jl_tonghua_cu|jl-tonghua-cu-v4.ip.zstaticcdn.com
js_lianyungang_cu|js-lianyungang-cu-v4.ip.zstaticcdn.com
js_nanjing_cm|js-nanjing-cm-v4.ip.zstaticcdn.com
js_nanjing_ct|js-nanjing-ct-v4.ip.zstaticcdn.com
js_nanjing_cu|js-nanjing-cu-v4.ip.zstaticcdn.com
js_nantong_cu|js-nantong-cu-v4.ip.zstaticcdn.com
js_suzhou_cm|js-suzhou-cm-v4.ip.zstaticcdn.com
js_suzhou_ct|js-suzhou-ct-v4.ip.zstaticcdn.com
js_taizhou_cu|js-taizhou-cu-v4.ip.zstaticcdn.com
js_wuxi_cm|js-wuxi-cm-v4.ip.zstaticcdn.com
js_xuzhou_cu|js-xuzhou-cu-v4.ip.zstaticcdn.com
js_yancheng_cu|js-yancheng-cu-v4.ip.zstaticcdn.com
js_yangzhou_cu|js-yangzhou-cu-v4.ip.zstaticcdn.com
js_zhenjiang_ct|js-zhenjiang-ct-v4.ip.zstaticcdn.com
jx_fuzhou_cu|jx-fuzhou-cu-v4.ip.zstaticcdn.com
jx_jian_cu|jx-jian-cu-v4.ip.zstaticcdn.com
jx_jingdezhen_cu|jx-jingdezhen-cu-v4.ip.zstaticcdn.com
jx_jiujiang_cu|jx-jiujiang-cu-v4.ip.zstaticcdn.com
jx_nanchang_cu|jx-nanchang-cu-v4.ip.zstaticcdn.com
jx_shangrao_cu|jx-shangrao-cu-v4.ip.zstaticcdn.com
jx_xinyu_cu|jx-xinyu-cu-v4.ip.zstaticcdn.com
jx_yichun_cu|jx-yichun-cu-v4.ip.zstaticcdn.com
jx_yingtan_cu|jx-yingtan-cu-v4.ip.zstaticcdn.com
ln_chaoyang_cu|ln-chaoyang-cu-v4.ip.zstaticcdn.com
ln_dalian_cu|ln-dalian-cu-v4.ip.zstaticcdn.com
ln_dandong_cu|ln-dandong-cu-v4.ip.zstaticcdn.com
ln_fushun_cu|ln-fushun-cu-v4.ip.zstaticcdn.com
ln_fuxin_cu|ln-fuxin-cu-v4.ip.zstaticcdn.com
ln_huludao_cu|ln-huludao-cu-v4.ip.zstaticcdn.com
ln_jinzhou_cu|ln-jinzhou-cu-v4.ip.zstaticcdn.com
ln_liaoyang_ct|ln-liaoyang-ct-v4.ip.zstaticcdn.com
ln_shenyang_cu|ln-shenyang-cu-v4.ip.zstaticcdn.com
ln_tieling_cu|ln-tieling-cu-v4.ip.zstaticcdn.com
ln_yingkou_cu|ln-yingkou-cu-v4.ip.zstaticcdn.com
nm_baotou_cu|nm-baotou-cu-v4.ip.zstaticcdn.com
nm_bayannaoer_cu|nm-bayannaoer-cu-v4.ip.zstaticcdn.com
nm_chifeng_cu|nm-chifeng-cu-v4.ip.zstaticcdn.com
nm_huhehaote_cm|nm-huhehaote-cm-v4.ip.zstaticcdn.com
nm_huhehaote_ct|nm-huhehaote-ct-v4.ip.zstaticcdn.com
nm_huhehaote_cu|nm-huhehaote-cu-v4.ip.zstaticcdn.com
nm_hulunbeier_cu|nm-hulunbeier-cu-v4.ip.zstaticcdn.com
nm_tongliao_cu|nm-tongliao-cu-v4.ip.zstaticcdn.com
nm_wuhai_cu|nm-wuhai-cu-v4.ip.zstaticcdn.com
nm_wulanchabu_cu|nm-wulanchabu-cu-v4.ip.zstaticcdn.com
nm_xilinguole_cu|nm-xilinguole-cu-v4.ip.zstaticcdn.com
nm_xingan_cu|nm-xingan-cu-v4.ip.zstaticcdn.com
nx_yinchuan_cu|nx-yinchuan-cu-v4.ip.zstaticcdn.com
qh_xining_cu|qh-xining-cu-v4.ip.zstaticcdn.com
sc_chengdu_cm|sc-chengdu-cm-v4.ip.zstaticcdn.com
sc_dazhou_cu|sc-dazhou-cu-v4.ip.zstaticcdn.com
sc_leshan_cu|sc-leshan-cu-v4.ip.zstaticcdn.com
sc_liangshan_cu|sc-liangshan-cu-v4.ip.zstaticcdn.com
sc_luzhou_cu|sc-luzhou-cu-v4.ip.zstaticcdn.com
sc_mianyang_cu|sc-mianyang-cu-v4.ip.zstaticcdn.com
sc_neijiang_cu|sc-neijiang-cu-v4.ip.zstaticcdn.com
sc_ziyang_cu|sc-ziyang-cu-v4.ip.zstaticcdn.com
sd_binzhou_cu|sd-binzhou-cu-v4.ip.zstaticcdn.com
sd_dongying_cu|sd-dongying-cu-v4.ip.zstaticcdn.com
sd_heze_cu|sd-heze-cu-v4.ip.zstaticcdn.com
sd_jinan_cm|sd-jinan-cm-v4.ip.zstaticcdn.com
sd_jining_cu|sd-jining-cu-v4.ip.zstaticcdn.com
sd_linyi_cu|sd-linyi-cu-v4.ip.zstaticcdn.com
sd_qingdao_ct|sd-qingdao-ct-v4.ip.zstaticcdn.com
sd_taian_cu|sd-taian-cu-v4.ip.zstaticcdn.com
sd_weifang_cu|sd-weifang-cu-v4.ip.zstaticcdn.com
sd_weihai_cu|sd-weihai-cu-v4.ip.zstaticcdn.com
sd_yantai_cu|sd-yantai-cu-v4.ip.zstaticcdn.com
sd_zaozhuang_cu|sd-zaozhuang-cu-v4.ip.zstaticcdn.com
sd_zibo_cu|sd-zibo-cu-v4.ip.zstaticcdn.com
sn_ankang_cu|sn-ankang-cu-v4.ip.zstaticcdn.com
sn_baoji_cu|sn-baoji-cu-v4.ip.zstaticcdn.com
sn_shangluo_cu|sn-shangluo-cu-v4.ip.zstaticcdn.com
sn_weinan_cu|sn-weinan-cu-v4.ip.zstaticcdn.com
sn_xian_cm|sn-xian-cm-v4.ip.zstaticcdn.com
sn_xian_ct|sn-xian-ct-v4.ip.zstaticcdn.com
sn_xianyang_cu|sn-xianyang-cu-v4.ip.zstaticcdn.com
sn_yulin_cu|sn-yulin-cu-v4.ip.zstaticcdn.com
sx_changzhi_cu|sx-changzhi-cu-v4.ip.zstaticcdn.com
sx_jinzhong_cu|sx-jinzhong-cu-v4.ip.zstaticcdn.com
sx_linfen_cu|sx-linfen-cu-v4.ip.zstaticcdn.com
sx_lvliang_cu|sx-lvliang-cu-v4.ip.zstaticcdn.com
sx_shuozhou_cu|sx-shuozhou-cu-v4.ip.zstaticcdn.com
sx_taiyuan_ct|sx-taiyuan-ct-v4.ip.zstaticcdn.com
sx_yangquan_cu|sx-yangquan-cu-v4.ip.zstaticcdn.com
sx_yuncheng_cu|sx-yuncheng-cu-v4.ip.zstaticcdn.com
xj_bayinguoleng_cu|xj-bayinguoleng-cu-v4.ip.zstaticcdn.com
xj_hami_cu|xj-hami-cu-v4.ip.zstaticcdn.com
xj_hetian_cu|xj-hetian-cu-v4.ip.zstaticcdn.com
xj_shihezi_cu|xj-shihezi-cu-v4.ip.zstaticcdn.com
xj_tulufan_cu|xj-tulufan-cu-v4.ip.zstaticcdn.com
xj_wulumuqi_ct|xj-wulumuqi-ct-v4.ip.zstaticcdn.com
xz_lasa_ct|xz-lasa-ct-v4.ip.zstaticcdn.com
yn_dehong_cu|yn-dehong-cu-v4.ip.zstaticcdn.com
yn_kunming_cu|yn-kunming-cu-v4.ip.zstaticcdn.com
yn_puer_cu|yn-puer-cu-v4.ip.zstaticcdn.com
yn_qujing_cu|yn-qujing-cu-v4.ip.zstaticcdn.com
yn_xishuangbanna_cu|yn-xishuangbanna-cu-v4.ip.zstaticcdn.com
zj_hangzhou_ct|zj-hangzhou-ct-v4.ip.zstaticcdn.com
zj_huzhou_cu|zj-huzhou-cu-v4.ip.zstaticcdn.com
zj_jiaxing_cu|zj-jiaxing-cu-v4.ip.zstaticcdn.com
zj_jinhua_cu|zj-jinhua-cu-v4.ip.zstaticcdn.com
zj_lishui_cu|zj-lishui-cu-v4.ip.zstaticcdn.com
zj_ningbo_cm|zj-ningbo-cm-v4.ip.zstaticcdn.com
zj_shaoxing_cu|zj-shaoxing-cu-v4.ip.zstaticcdn.com
zj_taizhou_ct|zj-taizhou-ct-v4.ip.zstaticcdn.com
zj_wenzhou_cu|zj-wenzhou-cu-v4.ip.zstaticcdn.com
"

run_latency_city() {
	local d="$1" key host n=0
	mkdir -p "$d/latc"
	# 循环不能放在管道里 (printf | while): 那样后台任务属于管道的子 shell, 最后的 wait 等不到它们,
	# 脚本结束删了临时目录它们还在写 (2026-09-28 macOS 上报 "fields: No such file or directory")
	while IFS='|' read -r key host; do
		[ -n "$host" ] || continue
		(put "$d/latc" "latc_$key" "$(lat_node "$host")") &
		n=$((n + 1))
		[ $((n % 18)) = 0 ] && wait
	done <<EOF
$CITY_NODES
EOF
	wait
}

# ── 三网回程线路: 用系统 ping 按 TTL 逐跳, 线路类型 (CN2 GIA / 9929 / CMIN2 …) 由报告按骨干网段判定 ──
# 不依赖 traceroute: TTL 1–30 并行各发 3 个包, 收集「TTL 超时」回包的来源 IP。
# TTL 超时的回包不带耗时, 深度模式下再对每个跳点单独 ping 取延迟 —— 不能拿并发 ping 的进程耗时凑数,
# 180 个 ping 同时起进程时第一跳内网网关都会算出 100ms 以上 (2026-09-16 洛杉矶实测)。
# Linux 的 ping 不需要 root (2026-09-15 洛杉矶机 root 与 nobody 实测结果一致)。
# IPv6 (只在 Linux 上测): ping -6 -t 设的是跳数限制, 目标沿用 oneclickvirt/backtrace 的三网 IPv6 地址;
# IPv6 地址本身带冒号, 逐跳记录与字段改用斜杠分隔: rt6_<城市>_<运营商>=TTL/IP[/毫秒],…

ROUTE_TARGETS="bj_ct:219.141.140.10 bj_cu:202.106.195.68 bj_cm:221.179.155.161 sh_ct:202.96.209.133 sh_cu:210.22.97.1 sh_cm:211.136.112.200 gd_ct:58.60.188.222 gd_cu:210.21.196.6 gd_cm:120.196.165.24"
ROUTE_TARGETS6="bj_ct=2400:89c0:1053:3::69 bj_cu=2400:89c0:1013:3::54 bj_cm=2409:8c00:8421:1303::55 sh_ct=240e:e1:aa00:4000::24 sh_cu=2408:80f1:21:5003::a sh_cm=2409:8c1e:75b0:3003::26 gd_ct=240e:97c:2f:3000::44 gd_cu=2408:8756:f50:1001::c gd_cm=2409:8c54:871:1001::12"

# $3 = 6 时走 IPv6, 输出 TTL/IP; 否则输出 TTL:IP
hop_probe() {
	local ttl="$1" target="$2" fam="${3:-4}" size="${4:-0}" ip pad=""
	# 大包回程: 有些线路只对大包绕路或限速, 用 1400 字节的包再扫一遍能看出来
	[ "$size" != 0 ] && pad="-s $size"
	if [ "$fam" = 6 ]; then
		# 到达目标时回复行是 "bytes from 地址: icmp_seq", 地址后面紧跟冒号要去掉; 但 "…::" 结尾的地址本身合法, 只去多出的那一个
		ip=$(ping -6 -n -c 1 -W 1 -t "$ttl" $pad ${IFACE:+-I "$IFACE"} "$target" 2>/dev/null | grep -oE '[Ff]rom [0-9a-fA-F:]+' | head -n1 | cut -d' ' -f2 | sed -E 's/:::$/::/; s/([0-9a-fA-F]):$/\1/')
		[ -n "$ip" ] && echo "$ttl/$ip"
		return 0
	fi
	if [ "$(uname -s)" = Darwin ]; then
		# macOS: -m 是 TTL, -W 单位毫秒; -t 在 macOS 上是总超时
		ip=$(ping -n -c 1 -W 1000 -m "$ttl" $pad "$target" 2>/dev/null | grep -oE '[Ff]rom ([0-9]{1,3}\.){3}[0-9]{1,3}' | head -n1 | cut -d' ' -f2)
	else
		ip=$(ping -n -c 1 -W 1 -t "$ttl" $pad ${IFACE:+-I "$IFACE"} "$target" 2>/dev/null | grep -oE '[Ff]rom ([0-9]{1,3}\.){3}[0-9]{1,3}' | head -n1 | cut -d' ' -f2)
	fi
	[ -n "$ip" ] && echo "$ttl:$ip"
}

# 对一个 IP 直接 ping 3 次, 输出最小耗时毫秒 (取整)
hop_rtt() {
	local w=1 v=""
	[ "$(uname -s)" = Darwin ] && w=1000
	case "$1" in *:*) v=-6 ;; esac
	ping $v -n -c 3 -i 0.2 -W "$w" ${IFACE:+-I "$IFACE"} "$1" 2>/dev/null | grep -oE 'time=[0-9.]+' | cut -d= -f2 | sort -n | head -n1 | awk '{ printf "%.0f", $1 }'
}

# 第一轮: TTL 1–30 并发各发 3 个包
route_trace() {
	local target="$1" out="$2" fam="${3:-4}" ttl k
	for ttl in $(seq 1 30); do
		for k in 1 2 3; do
			(hop_probe "$ttl" "$target" "$fam" >>"$out") &
		done
	done
	wait
}

# 第二轮: 骨干路由器对「TTL 超时」回包按秒限速, 几十个包同时打过去会丢一部分 ——
# 少了 CN2 段的跳会把 GIA 误判成混合 (2026-09-16 洛杉矶到上海电信实测时有时无)。
# 到达目标 (或最后一个回应) 之前缺的跳, 按顺序间隔 0.3 秒各补 2 次。
route_retry() {
	local target="$1" out="$2" fam="${3:-4}" sep=: ttl k last
	[ "$fam" = 6 ] && sep=/
	last=$(awk -F"$sep" -v t="$target" '$2 == t { print $1; exit }' "$out" 2>/dev/null)
	[ -z "$last" ] && last=$(cut -d"$sep" -f1 "$out" 2>/dev/null | sort -n | tail -n1)
	[ -n "$last" ] || return 0
	for ttl in $(seq 2 "$last"); do
		grep -q "^$ttl$sep" "$out" 2>/dev/null && continue
		for k in 1 2; do
			hop_probe "$ttl" "$target" "$fam" >>"$out"
			grep -q "^$ttl$sep" "$out" && break
			sleep 0.3
		done
	done
}

# ── 全省回程 (-R / 全部检测): 31 省 × 三网, 目标就是三网延迟用的那批节点, 线路与延迟一一对应 ──────
# 3 城市模式用 backtrace 的固定 IP 精扫 (TTL 1–30, 每跳 3 个包); 全省 93 个目标那样扫要十几分钟,
# 所以收窄到 TTL 3–16、每跳 1 个包 —— 骨干跳都落在这一段 (2026-09-18 洛杉矶实测 93 条线路全部识别出来, 94 秒)。
# 大包回程: 同一批目标改发 1400 字节的包再扫一遍, 有些线路只对大包绕路或限速。
#   rt_<省>_<运营商>   普通包 IPv4      rtl_<省>_<运营商>  大包 IPv4      rt6_<省>_<运营商>  IPv6

# 解析主机名: getent 不是哪儿都有, 用 curl 的 remote_ip 兜底
resolve_ip() {
	local host="$1" fam="${2:-4}" ip=""
	command -v getent >/dev/null 2>&1 && ip=$(getent "ahostsv$fam" "$host" 2>/dev/null | awk 'NR == 1 { print $1 }')
	[ -n "$ip" ] || ip=$(ccurl -"$fam" -s -o /dev/null -m 4 --connect-timeout 3 -w '%{remote_ip}' "http://$host/" 2>/dev/null)
	printf '%s' "$ip"
}

# 每个目标同时起十几个 ping, 小机器上并发要收着点
route_batch() {
	local n
	n=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)
	case "$n" in
	'' | *[!0-9]*) echo 4 ;;
	*) if [ "$n" -ge 4 ]; then echo 8; elif [ "$n" -ge 2 ]; then echo 6; else echo 4; fi ;;
	esac
}

# 一个目标扫一遍 TTL 3–16 (并发), 结果追加到文件
route_sweep() {
	local target="$1" out="$2" fam="${3:-4}" size="${4:-0}" ttl
	for ttl in 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do
		(hop_probe "$ttl" "$target" "$fam" "$size" >>"$out") &
	done
	wait
}

# ── 教育网回程 (随全省回程一起测): 每省一所高校官网, IPv4 走 CERNET (AS4538), IPv6 走 CERNET2 ──────
# 2026-09-18 逐个解析并核对过 ASN 与所在省 (西藏用西藏农牧学院图书馆, 浙江用浙大 my 站; 各省高校主站
# 不少挂在电信 / 联通或 CDN 上, 只留确认在教育网的)。地址写死: 同一域名在不同解析器上给的结果不一样。
#   rte_<省>=TTL:IP,…  教育网 IPv4 回程    rte6_<省>=TTL/IP,…  CERNET2 IPv6 回程
#   late_<省> / late6_<省>=毫秒,…  到该节点的 TCP 握手 (443 端口)
EDU_NODES="
bj|101.6.15.66|2402:f000:1:402:101:6:15:66
tj|202.113.2.198|2001:da8:a000:ab23::10
he|202.206.100.34|2001:250:800:1::34
sx|202.207.240.104|2001:250:c01:5000:cacf:f068::
nm|183.175.40.132|2001:da8:21d:c101::2
ln|202.118.76.222|2001:da8:a800:7::222
jl|202.198.16.83|2001:da8:b000::80
hl|202.118.254.135|2001:da8:b800:253::c0a8:3208
sh|202.120.2.114|2001:da8:8000:6181:202:120:2:114
js|202.119.32.7|2001:da8:1007::9999
zj|210.32.159.211|2001:da8:e000:8003::215
ah|101.76.160.55|2001:250:5401:160::55
fj|219.229.81.211|2001:da8:e800:251c::211
jx|222.204.6.206|2001:250:6c00:60::4
sd|202.194.7.118|2001:da8:7000:7:202:194:7:118
ha|202.196.64.194|2001:da8:5000:6c00::47
hb|115.156.123.19|2001:250:4001:4::8
hn|202.197.61.57|2001:250:4400:64::57
gd|202.38.193.28|2001:da8:2000:2193::28
gx|210.36.16.35|2001:250:3401:1::35
hi|210.37.8.40|2001:250:3800:18::40
cq|202.202.2.6|2001:da8:c800:2::6
sc|211.83.159.99|
gz|210.40.12.58|2001:250:2c00::60
yn|113.55.13.95|2001:250:2800:0:28:0:13:95
xz|222.19.73.23|
sn|202.117.1.13|2001:250:1001:1::ca75:10d
gs|202.201.0.81|2001:da8:c000:2::2026
qh|210.27.177.240|2001:250:1e01:1::240
nx|222.23.220.245|2001:250:1c00:1::245
xj|111.115.76.75|2001:250:1800:1997::4
"

run_route_edu() {
	local d="$1" fam="${2:-4}" dir=edu prefix=rte lkey=late sep=: batch line prov v4 v6 ip n=0 hops
	command -v ping >/dev/null 2>&1 || return 0
	if [ "$fam" = 6 ]; then
		[ "$IS_LINUX" = 1 ] || return 0
		dir=edu6 prefix=rte6 lkey=late6 sep=/
	fi
	mkdir -p "$d/$dir"
	batch=$(route_batch)
	# 不用 printf | while: 后台任务要属于当前 shell, 下面的 wait 才等得到 (见 run_latency_city)
	while IFS='|' read -r prov v4 v6; do
		[ -n "$prov" ] || continue
		ip=$v4
		[ "$fam" = 6 ] && ip=$v6
		[ -n "$ip" ] || continue
		(
			route_sweep "$ip" "$d/$dir/$prov.hops" "$fam" 0
			hops=$(sort -t"$sep" -k1,1n "$d/$dir/$prov.hops" 2>/dev/null | awk -F"$sep" '!seen[$2]++' | paste -sd, -)
			put "$d/$dir" "${prefix}_$prov" "${hops:-none}"
			put "$d/$dir" "${lkey}_$prov" "$(lat_node "$ip")"
		) &
		n=$((n + 1))
		[ $((n % batch)) = 0 ] && wait
	done <<EOF
$EDU_NODES
EOF
	wait
	[ "$DEEP" = 1 ] && route_rtt "$d/$dir" "$sep"
	return 0
}

run_route_full() {
	local d="$1" fam="${2:-4}" size="${3:-0}" dir=route prefix=rt sep=: batch p c key host ip n=0 hops
	command -v ping >/dev/null 2>&1 || return 0
	if [ "$fam" = 6 ]; then
		[ "$IS_LINUX" = 1 ] || return 0
		dir=route6 prefix=rt6 sep=/
	elif [ "$size" != 0 ]; then
		dir=routel prefix=rtl
	fi
	mkdir -p "$d/$dir"
	batch=$(route_batch)
	for p in $PROVINCES; do
		for c in ct cu cm; do
			key="${p}_$c"
			host="$p-$c-dualstack.ip.zstaticcdn.com"
			(
				ip=$(resolve_ip "$host" "$fam")
				if [ -z "$ip" ]; then
					put "$d/$dir" "${prefix}_$key" none
					exit 0
				fi
				route_sweep "$ip" "$d/$dir/$key.hops" "$fam" "$size"
				# 回包被限速时头几跳会缺, 补扫一遍
				[ "$(wc -l <"$d/$dir/$key.hops" 2>/dev/null || echo 0)" -ge 4 ] || route_sweep "$ip" "$d/$dir/$key.hops" "$fam" "$size"
				hops=$(sort -t"$sep" -k1,1n "$d/$dir/$key.hops" 2>/dev/null | awk -F"$sep" '!seen[$2]++' | paste -sd, -)
				put "$d/$dir" "${prefix}_$key" "${hops:-none}"
			) &
			n=$((n + 1))
			[ $((n % batch)) = 0 ] && wait
		done
	done
	wait
	[ "$DEEP" = 1 ] && route_rtt "$d/$dir" "$sep"
	return 0
}

# $2 = 6 时测 IPv6, 结果写进 $1/route6, 字段 rt6_*
run_route() {
	local d="$1" fam="${2:-4}" item key target hops dir=route prefix=rt sep=: targets="$ROUTE_TARGETS"
	command -v ping >/dev/null 2>&1 || return 0
	if [ "$fam" = 6 ]; then
		[ "$IS_LINUX" = 1 ] || return 0
		dir=route6 prefix=rt6 sep=/ targets=$(printf '%s' "$ROUTE_TARGETS6" | tr '=' ':')
	fi
	mkdir -p "$d/$dir"
	# 第一轮一个目标一个目标地扫, 几个目标同时扫会一起挤爆同一批骨干路由器的回包限速
	for item in $targets; do
		route_trace "${item#*:}" "$d/$dir/${item%%:*}.hops" "$fam"
	done
	# 第二轮各目标同时补, 每个目标内部按顺序
	for item in $targets; do
		route_retry "${item#*:}" "$d/$dir/${item%%:*}.hops" "$fam" &
	done
	wait
	for item in $targets; do
		key="${item%%:*}"
		# 按跳数排序; 到达目标后后面的 TTL 都是目标自己回的, 同一个 IP 只留第一次
		hops=$(sort -t"$sep" -k1,1n "$d/$dir/$key.hops" 2>/dev/null | awk -F"$sep" '!seen[$2]++' | paste -sd, -)
		put "$d/$dir" "${prefix}_$key" "${hops:-none}"
	done
	if [ "$DEEP" = 1 ]; then route_rtt "$d/$dir" "$sep"; fi
}

# 深度模式: 给每个跳点补上直接 ping 的延迟 (每批 16 个并发), 字段变成 TTL:IP:毫秒 (IPv6 为 TTL/IP/毫秒)
route_rtt() {
	local d="$1" sep="${2:-:}" ip n=0
	for ip in $(sed -n 's/^rt6*_[a-z_]*=//p' "$d/fields" | tr ',' '\n' | cut -d"$sep" -f2 | sort -u); do
		(r=$(hop_rtt "$ip") && [ -n "$r" ] && echo "$ip $r" >>"$d/rtt") &
		n=$((n + 1))
		[ $((n % 16)) = 0 ] && wait
	done
	wait
	[ -s "$d/rtt" ] || return 0
	awk -v sep="$sep" 'NR == FNR { r[$1] = $2; next }
		{
			split($0, kv, "=")
			if (kv[2] == "none") { print; next }
			n = split(kv[2], hops, ","); out = kv[1] "="
			for (i = 1; i <= n; i++) { split(hops[i], h, sep); out = out (i > 1 ? "," : "") hops[i] ((h[2] in r) ? sep r[h[2]] : "") }
			print out
		}' "$d/rtt" "$d/fields" >"$d/fields.new" && mv "$d/fields.new" "$d/fields"
}

# ── 带宽测速: Speedtest 节点的 TCP 协议, 4 条并发取第 2–6 秒的平均速度 ──────────────
# 不下载任何测速客户端: 用 /dev/tcp 发 Speedtest 服务器的 DOWNLOAD / UPLOAD 指令, dd 计量。
# dd 在后台时 SIGINT 会被忽略, 所以用两次 SIGUSR1 各取一次累计字节数, 相减去掉 TCP 慢启动的前 2 秒。
# 依赖 GNU / busybox dd 的 SIGUSR1 统计输出, 只在 Linux 上跑。
#
# 节点清单 2026-09-16 从 speedtest.net 与 speedtest.cn 的公开节点逐个实测 (洛杉矶 + 香港):
# 国内电信、联通只有下面几个接受境外连接且速度正常; 国内移动的节点全部封境外或限速到接近 0,
# 移动改用中国移动香港 (报告里标明是香港)。国际节点优先用 GSL Networks, 各地之间才有可比性;
# GSL 东京的 8080 时通时拒 (2026-09-16), 备用 Verizon 东京。
# 一行一个: 组|运营商|地点代码|主机:端口; 同一组按顺序测, 前一个连不上才换下一个。
SPEED_NODES='ct|ct|sh|speedtest1.online.sh.cn:8080
ct|ct|js|5gnanjing.speedtest.jsinfo.net:8080
cu|cu|sh|mobile.shunicomtest.com:8080
cu|cu|bj|beijing.unicomtest.com:8080
cm|cm|hk|speedtestbb.hk.chinamobile.com:8080
hk|intl|hk|hk1.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net:8080
tyo|intl|tyo|ty8.speedtest.gslnetworks.com:8080
tyo|intl|tyo|jp-nperf.verizon.net.prod.hosts.ooklaserver.net:8080
sgp|intl|sgp|sg3.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net:8080
lax|intl|lax|la2.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net:8080
fra|intl|fra|fr5.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net:8080
lon|intl|lon|thn.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net:8080'

# 国际延迟节点: 地点代码:主机[|备用主机], 都是 Speedtest 公开节点 (8080 端口), 主机连不上才测备用。
# 覆盖各大洲: 亚洲 11 · 中东 3 · 欧洲 9 · 非洲 3 · 北美 6 · 南美 2 · 大洋洲 2。优先机房 / 骨干网节点 (GSL Networks 等),
# 当地没有时用当地主要运营商; 2026-09-18 在洛杉矶、香港与本地逐个实测都能连上、延迟与地理位置相符后选用。
# 不用 Misaka 约翰内斯堡 (洛杉矶连它每次 SYN 重传, 1.3 秒)、Etisalat Misr 开罗 (香港 460ms 绕路)、Freshtel 吉隆坡 (香港绕路 180ms)。
INTL_NODES="
hk:hk1.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net|hk-hkg12.speed.misaka.one
tpe:tpe.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net
tyo:ty8.speedtest.gslnetworks.com|jp-nperf.verizon.net.prod.hosts.ooklaserver.net
sel:seoul.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net
sgp:sg3.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net
kul:speedtestkul.u.net.my|speedkl.time.com.my.prod.hosts.ooklaserver.net
bkk:speedtest.siamcolo.net.prod.hosts.ooklaserver.net|sp1.uih.cloud.prod.hosts.ooklaserver.net
jkt:speedtest.cbn.id|speedtest.indosatooredoo.com.prod.hosts.ooklaserver.net
mnl:mnl-speedtest.globe.com.ph.prod.hosts.ooklaserver.net|speedtest2.infinivan.services
sgn:speedtestkv3b.viettel.vn|speedtest.hqg.vn
bom:mumbooklaspeed1.jioconnect.com.prod.hosts.ooklaserver.net|speedtestmh.airtelbroadband.in.prod.hosts.ooklaserver.net
dxb:speedtest1.etisalat.ae|dxbsouth.speedtest.du.ae.prod.hosts.ooklaserver.net
ruh:speedtest.saudi.net.sa|speedtest-riyadhnew.sa.zain.com.prod.hosts.ooklaserver.net
tlv:speedtest.il-ta.kamatera.com.prod.hosts.ooklaserver.net|fibertest.bezeq.co.il
lon:thn.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net
fra:fr5.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net
ams:am5.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net
par:par.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net
mad:mad.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net
war:war.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net
hel:hls.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net|speedtest-hki.retn.net.prod.hosts.ooklaserver.net
mow:speedtest.dme.fdcservers.net|speedtest.omega-connect.net
ist:ookla.premierdc.com.tr.prod.hosts.ooklaserver.net|umr1speedtest.turktelekom.com.tr
jnb:zatjnb01-ookla1.syrex.co.za.prod.hosts.ooklaserver.net|jhbspeed.rain.co.za
cai:speedtest12.vodafone.com.eg.prod.hosts.ooklaserver.net|speedtestob.orange.eg.prod.hosts.ooklaserver.net
cas:casablancast.iam.ma.prod.hosts.ooklaserver.net|speedtestcasa3.meditel.net.ma.prod.hosts.ooklaserver.net
lax:la2.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net
sjc:speedtest-sjc.sectrify.com.prod.hosts.ooklaserver.net|speedtest.sjc.sonic.net
sea:sea.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net|speedtest01.wowrack.com
dfw:dal.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net
nyc:ny2.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net
yyz:sttoronto.rogers.com|wirelinespeedtesttoronto.srvr.bell.ca.prod.hosts.ooklaserver.net
gru:gru-eqx4-ookla-1.99.network.prod.hosts.ooklaserver.net|saopaulo.speedtest.ciriontechnologies.com
scl:speedtest1.entelchile.net|nacional.grupogtd.com
syd:sy5.test.gslnetworks.com.au
akl:akl.speedtest.gslnetworks.com.prod.hosts.ooklaserver.net
"

dd_bytes_secs() {
	# 从 dd 的统计输出取每一次的 "字节数 秒数"
	grep -E 'bytes.*copied' "$1" 2>/dev/null | sed -E 's/^([0-9]+) bytes.*copied, ([0-9.]+) s.*/\1 \2/'
}

speed_stream() {
	local dir="$1" host="${2%:*}" port="${2##*:}" err="$3" pid
	exec 3<>"/dev/tcp/$host/$port" || return 1
	if [ "$dir" = down ]; then
		printf 'DOWNLOAD 4000000000\n' >&3
		dd of=/dev/null bs=65536 <&3 2>"$err" &
	else
		printf 'UPLOAD 4000000000 0\n' >&3
		dd if=/dev/zero bs=65536 count=61035 >&3 2>"$err" &
	fi
	pid=$!
	# 默认去掉前 2 秒慢启动、计量 4 秒; 分省测速缩短为 1 + 3 秒
	sleep "${SPEED_WARM:-2}"
	kill -USR1 "$pid" 2>/dev/null
	sleep "${SPEED_SPAN:-4}"
	kill -USR1 "$pid" 2>/dev/null
	sleep 0.2
	kill -9 "$pid" 2>/dev/null
	wait "$pid" 2>/dev/null
	exec 3<&-
}

# 4 条并发, 输出 Mbps (保留 1 位), 失败输出空; 每条连接在计量窗口里都几乎没有进展时输出 stall ——
# 节点不接收时, 前 2 秒写进去的只是本机发送缓冲区, 之后停住 (2026-09-16 香港上传到国内节点实测),
# 这时报「节点受限」, 不能报成本机只有 0.1 Mbps
speed_dir() {
	local dir="$1" hostport="$2" d="$3" i
	for i in 1 2 3 4; do
		(speed_stream "$dir" "$hostport" "$d/$dir.$i.err") 2>/dev/null &
	done
	wait
	for i in 1 2 3 4; do dd_bytes_secs "$d/$dir.$i.err" | tail -n 2 | paste -sd' ' -; done |
		awk 'NF == 4 && $4 > $2 { bps += ($3 - $1) / ($4 - $2); n++; if ($3 - $1 > 262144) moving++ }
			END { if (n && !moving) print "stall"; else if (n) printf "%.1f", bps * 8 / 1e6 }'
}

speed_hello() {
	(exec 3<>"/dev/tcp/${1%:*}/${1##*:}" && printf 'HI\n' >&3 && IFS= read -r -t 3 line <&3 && [ "${line#HELLO}" != "$line" ]) 2>/dev/null &
	local pid=$! i=0
	while kill -0 "$pid" 2>/dev/null && [ $i -lt 40 ]; do sleep 0.1; i=$((i + 1)); done
	if kill -0 "$pid" 2>/dev/null; then kill -9 "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; return 1; fi
	wait "$pid"
}

# 数值且不低于 1 Mbps 才算测成功 (stall / fail / 0.x 都不算)
speed_ok() { case "$1" in "" | fail | stall) return 1 ;; esac; awk -v v="$1" 'BEGIN { exit !(v + 0 >= 1) }'; }

run_speed() {
	local d="$1" nodes="$SPEED_NODES" n=0 idx=0 group carrier place hostport down up near total cur="" best="" best_score=-1 score settled=0
	[ "$IS_LINUX" = 1 ] || return 0
	mkdir -p "$d/speed"
	# 就近节点: Speedtest 按来源 IP 就近排序的公开列表, 取第一个, 代表这台机器本地的带宽
	near=$(ccurl -s -m 10 https://www.speedtest.net/speedtest-servers-static.php 2>/dev/null | grep -oE '<server [^>]+>' | head -n3)
	# 取最近的 3 个作同一组: 最近的那个有时自己限速 (2026-09-16 洛杉矶排到西雅图, 下载只有 9.7 Mbps)
	if [ -n "$near" ]; then
		nodes="$(printf '%s\n' "$near" | sed -E 's/.* name="([^"|]*)".* host="([^"]*)".*/near|near|\1|\2/; s/.* host="([^"]*)".* name="([^"|]*)".*/near|near|\2|\1/')
$nodes"
	fi
	total=$(printf '%s\n' "$nodes" | cut -d'|' -f1 | sort -u | wc -l | tr -d ' ')
	# 同组节点按顺序测, 上下行都正常且相差不到 5 倍就结束这一组; 否则换同组下一个:
	# 连不上、能连上但不传数据 (2026-09-16 洛杉矶测上海联通下载为 0)、或某个方向被节点限速。
	# 全组测完仍不理想时, 取上下行里较小值最大的一次; 都没有数值时, 受限 (stall) 好过连接失败。
	while IFS='|' read -r group carrier place hostport; do
		[ -n "$hostport" ] || continue
		if [ "$group" != "$cur" ]; then
			if [ -n "$cur" ]; then n=$((n + 1)); put "$d/speed" "sp_$n" "$best"; fi
			cur=$group
			best=""
			best_score=-1
			settled=0
		fi
		[ "$settled" = 1 ] && continue
		progress "$(t "[网络] 带宽测速 $((n + 1))/${total}…" "[Network] Bandwidth $((n + 1))/${total}…")"
		idx=$((idx + 1))
		if ! speed_hello "$hostport" </dev/null; then
			[ -n "$best" ] || best="$carrier|$place|fail|fail"
			continue
		fi
		mkdir -p "$d/speed/$idx"
		down=$(speed_dir down "$hostport" "$d/speed/$idx" </dev/null)
		up=$(speed_dir up "$hostport" "$d/speed/$idx" </dev/null)
		score=$(awk -v a="$down" -v b="$up" 'BEGIN { a += 0; b += 0; printf "%.1f", a < b ? a : b }')
		if speed_ok "$down" && speed_ok "$up" && awk -v a="$down" -v b="$up" 'BEGIN { exit !(a * 5 >= b && b * 5 >= a) }'; then
			best="$carrier|$place|$down|$up"
			settled=1
		elif awk -v s="$score" -v b="$best_score" 'BEGIN { exit !(s > b) }' || [ "${best%|fail|fail}" != "$best" ]; then
			best="$carrier|$place|${down:-fail}|${up:-fail}"
			best_score=$score
		fi
	done <<EOF
$nodes
EOF
	if [ -n "$cur" ]; then n=$((n + 1)); put "$d/speed" "sp_$n" "$best"; fi
}

# ── 分省测速 (-p / 全部检测): 国内各省三网的 Speedtest 节点 ────────────────────────
# 节点取自 speedtest.cn 的公开节点清单 (整理: github.com/spiritLHLS/speedtest.cn-CN-ID, MIT), 只收能用上面
# Speedtest TCP 协议测的 (8080 / 8088 端口), 2026-09-17 共 9 个省。这些节点大多拦截境外来源:
# 从洛杉矶只能连上北京、上海、江苏的几个; 在国内的服务器上跑才测得全。
# 先并发发 HI 看哪些能连上, 每个「省 × 运营商」只测第一个连得上的节点, 计量窗口缩短到 3 秒控制总时长。
#   spc_<省>_<ct|cu|cm>=城市|下载Mbps|上传Mbps  或 fail (该组节点都连不上)
CN_SPEED_NODES='bj|cu|北京|beijing.unicomtest.com:8080
tj|cu|天津|speedtest3.online.tj.cn:8080
sh|ct|上海|speedtest1.online.sh.cn:8080
sh|cu|上海|5g.shunicomtest.com:8088
sh|cu|上海|mobile.shunicomtest.com:8080
js|ct|南京|5gnanjing.speedtest.jsinfo.net:8080
js|ct|镇江|5gzhenjiang.speedtest.jsinfo.net:8080
js|ct|苏州|4gsuzhou1.speedtest.jsinfo.net:8080
js|cm|苏州|speedtest.jsqiuying.com:8080
zj|ct|杭州|cesu-hz.zjtelecom.com.cn:8080
zj|ct|宁波|cesu-nb.zjtelecom.com.cn:8080
zj|cm|杭州|speedtest.139play.com:8080
fj|cu|福州|36.250.1.90:8080
fj|cm|福州|csfw.fj.chinamobile.com:8080
hb|ct|武汉|vipspeedtest8.wuhan.net.cn:8080
hn|ct|长沙|hntelecom5g.cn:8080
sc|ct|成都|speedtest1.sc.189.cn:8080
sc|cu|成都|cuscspeed.169ol.com:8080
sc|cu|绵阳|mycuspeed.169ol.com:8080
sc|cm|成都|speedtest1.sc.chinamobile.com:8080'

run_speed_cn() {
	local d="$1" n=0 prov carrier city hostport group cur="" done_group="" down up total=0 i=0
	[ "$IS_LINUX" = 1 ] || return 0
	mkdir -p "$d/spcn"
	progress "$(t "[网络] 分省测速: 检查节点连通…" "[Network] Provincial speed: checking servers…")"
	# 并发打招呼, 连得上的写进 ok 文件 (每批 10 个)
	while IFS='|' read -r prov carrier city hostport; do
		[ -n "$hostport" ] || continue
		(speed_hello "$hostport" </dev/null && echo "$hostport" >>"$d/spcn/ok") &
		n=$((n + 1))
		[ $((n % 10)) = 0 ] && wait
	done <<EOF
$CN_SPEED_NODES
EOF
	wait
	total=$(printf '%s\n' "$CN_SPEED_NODES" | cut -d'|' -f1,2 | sort -u | wc -l | tr -d ' ')
	while IFS='|' read -r prov carrier city hostport; do
		[ -n "$hostport" ] || continue
		group="${prov}_$carrier"
		if [ "$group" != "$cur" ]; then
			# 上一组一个都没连上
			[ -n "$cur" ] && [ "$done_group" != "$cur" ] && put "$d/spcn" "spc_$cur" fail
			cur=$group
			i=$((i + 1))
		fi
		[ "$done_group" = "$group" ] && continue
		grep -qx "$hostport" "$d/spcn/ok" 2>/dev/null || continue
		progress "$(t "[网络] 分省测速 $i/${total}…" "[Network] Provincial speed $i/${total}…")"
		mkdir -p "$d/spcn/$group"
		down=$(SPEED_WARM=1 SPEED_SPAN=3 speed_dir down "$hostport" "$d/spcn/$group" </dev/null)
		up=$(SPEED_WARM=1 SPEED_SPAN=3 speed_dir up "$hostport" "$d/spcn/$group" </dev/null)
		put "$d/spcn" "spc_$group" "$city|${down:-fail}|${up:-fail}"
		done_group=$group
	done <<EOF
$CN_SPEED_NODES
EOF
	[ -n "$cur" ] && [ "$done_group" != "$cur" ] && put "$d/spcn" "spc_$cur" fail
	return 0
}

run_intl_latency() {
	local d="$1" item n=0
	mkdir -p "$d/intl"
	for item in $INTL_NODES; do
		(
			# 每点 10 次取中位数 + 丢包数 (与三网同口径, 落盘行的分母恒为 10); 主机 3 连败且一次没通就换备用
			vals=""; fails=0
			for host in $(printf '%s' "${item#*:}" | tr '|' ' '); do
				vals=""; fails=0; consec=0
				for i in $(seq 1 10); do
					s=$(connect_time "$host" 8080)
					if positive "$s"; then vals="$vals $s"; consec=0
					else fails=$((fails + 1)); consec=$((consec + 1)); fi
					[ "$consec" -ge 3 ] && [ -z "$vals" ] && break
				done
				[ -n "$vals" ] && break
			done
			if [ -z "$vals" ]; then
				put "$d/intl" "il_${item%%:*}" fail
			else
				put "$d/intl" "il_${item%%:*}" "$(printf '%s\n' $vals | sort -n | awk '{ a[NR] = $1 } END { printf "%.1f", a[int((NR + 1) / 2)] * 1000 }')|$fails"
			fi
		) &
		# 分两批并发: 36 个节点同时解析域名, 慢的 DNS 会拖到超时
		n=$((n + 1))
		[ $((n % 18)) = 0 ] && wait
	done
	wait
}

stage_net() {
	local d="$TMP/net"
	mkdir -p "$d"
	: >"$d/fields"
	set_net 4
	progress "$(t "[网络] 本地网络策略…" "[Network] Local network policy…")"
	net_local "$d"
	# 国际延迟放在最前面: 后面的三网延迟与回程会一次发出几千个包, 小机器上紧接着测会偏高或超时
	# (2026-09-16 香港单核机全检时香港节点测出 133ms, 单独测是 4ms)
	progress "$(t "[网络] 国际延迟…" "[Network] International latency…")"
	run_intl_latency "$d"
	if ! skipped latency; then
		progress "$(t "[网络] 三网延迟 (31 省)…" "[Network] China latency (31 provinces)…")"
		run_latency "$d"
		if [ "$CITY_LAT" = 1 ]; then
			progress "$(t "[网络] 市级延迟 (223 个节点)…" "[Network] City latency (223 nodes)…")"
			run_latency_city "$d"
		fi
		if [ "$NET_V6" = yes ]; then
			progress "$(t "[网络] 三网延迟 IPv6…" "[Network] China latency over IPv6…")"
			set_net 6
			run_latency "$d" 6
			set_net 4
		fi
	fi
	if ! skipped route; then
		if [ "$ROUTE_FULL" = 1 ]; then
			progress "$(t "[网络] 全省回程线路 (31 省)…" "[Network] Return routes (31 provinces)…")"
			run_route_full "$d"
			progress "$(t "[网络] 全省回程线路 · 大包…" "[Network] Return routes with large packets…")"
			run_route_full "$d" 4 1400
			progress "$(t "[网络] 教育网回程…" "[Network] CERNET return routes…")"
			run_route_edu "$d"
			if [ "$NET_V6" = yes ]; then
				progress "$(t "[网络] 教育网回程 CERNET2…" "[Network] CERNET2 return routes…")"
				run_route_edu "$d" 6
				progress "$(t "[网络] 全省回程线路 IPv6…" "[Network] Return routes over IPv6…")"
				run_route_full "$d" 6
			fi
		else
			progress "$(t "[网络] 三网回程线路…" "[Network] Return routes to China…")"
			run_route "$d"
			if [ "$NET_V6" = yes ]; then
				progress "$(t "[网络] 三网回程线路 IPv6…" "[Network] Return routes over IPv6…")"
				run_route "$d" 6
			fi
		fi
	fi
	if ! skipped speed; then
		run_speed "$d"
		[ "$CN_SPEED" = 1 ] && run_speed_cn "$d"
	fi
	cat "$d"/*/fields >>"$d/fields" 2>/dev/null
	[ "$DEEP" = 1 ] && put "$d" deep 1
	progress_done
}

stage_route() {
	local d="$TMP/route"
	mkdir -p "$d"
	: >"$d/fields"
	if [ -s "$TMP/net/route/fields" ]; then
		# 网络阶段已经追踪过回程, 直接复用, 不再扫一遍 (全省 93 条要几分钟); 不报用时 (报 0 秒会让人误解)。
		# 深度模式下网络阶段已经量过每跳延迟, 否则在这里补上。
		for sub in route routel route6 edu edu6; do
			[ -s "$TMP/net/$sub/fields" ] || continue
			mkdir -p "$d/$sub"
			cp "$TMP/net/$sub/fields" "$d/$sub/fields"
			if [ "$DEEP" != 1 ]; then
				progress "$(t "[网络] 补每跳延迟…" "[Network] Latency per hop…")"
				case "$sub" in
				*6) route_rtt "$d/$sub" / ;;
				*) route_rtt "$d/$sub" : ;;
				esac
			fi
		done
		cat "$d"/*/fields >>"$d/fields" 2>/dev/null
		DEEP=1
		ROUTE_REUSED=1
	else
		set_net 4
		DEEP=1
		if [ "$ROUTE_FULL" = 1 ]; then
			progress "$(t "[网络] 全省回程线路 (31 省)…" "[Network] Return routes (31 provinces)…")"
			run_route_full "$d"
			progress "$(t "[网络] 全省回程线路 · 大包…" "[Network] Return routes with large packets…")"
			run_route_full "$d" 4 1400
			progress "$(t "[网络] 教育网回程…" "[Network] CERNET return routes…")"
			run_route_edu "$d"
		else
			progress "$(t "[网络] 逐跳回程路由…" "[Network] Hop-by-hop return routes…")"
			run_route "$d"
		fi
		set_net 6
		if [ -n "$(ccurl -s -m 5 "$API/cdn-cgi/trace" 2>/dev/null | sed -n 's/^ip=//p')" ]; then
			progress "$(t "[网络] 逐跳回程路由 IPv6…" "[Network] Hop-by-hop routes over IPv6…")"
			if [ "$ROUTE_FULL" = 1 ]; then run_route_full "$d" 6; run_route_edu "$d" 6; else run_route "$d" 6; fi
		fi
		cat "$d"/*/fields >>"$d/fields" 2>/dev/null
	fi
	put "$d" deep 1
	progress_done
}

# ════════════════════════════════════════════════════════════════════════
# 菜单、阶段之间的询问、提交报告
# ════════════════════════════════════════════════════════════════════════

stage_name() {
	case "$1" in
	hw) t "硬件与性能" "Hardware & performance" ;;
	ip) t "IP 质量" "IP quality" ;;
	net) t "网络质量" "Network quality" ;;
	route) t "回程路由详情" "Hop-by-hop routes" ;;
	esac
}

# 开头的 CLEAN IP 字符画 (ANSI Shadow 字体): 方块用品牌绿, 阴影线用灰色。
# 首页示例用的 server/render/base.ts BANNER_LOGO 必须与这里逐字一致 (tests/banner.test.ts 核对)。
SHCD_LOGO=' ██████╗██╗     ███████╗ █████╗ ███╗   ██╗   ██╗██████╗
██╔════╝██║     ██╔════╝██╔══██╗████╗  ██║   ██║██╔══██╗
██║     ██║     █████╗  ███████║██╔██╗ ██║   ██║██████╔╝
██║     ██║     ██╔══╝  ██╔══██║██║╚██╗██║   ██║██╔═══╝
╚██████╗███████╗███████╗██║  ██║██║ ╚████║   ██║██║
 ╚═════╝╚══════╝╚══════╝╚═╝  ╚═╝╚═╝  ╚═══╝   ╚═╝╚═╝'

print_banner() {
	local line
	printf '\n'
	while IFS= read -r line; do
		# 整行先设灰色, 每个方块切成绿色再切回灰色
		printf '  %s%s%s\n' "$C_K" "${line//█/${C_G}█${C_K}}" "$C_0"
	done <<EOF
$SHCD_LOGO
EOF
	printf '\n  %s%s%s\n' "$C_B" "$(t "服务器体检 · 硬件与性能 · IP 质量 · 网络质量" "Server check-up · Hardware · IP quality · Network")" "$C_0"
	printf '  %s%s%s\n\n' "$C_K" "v$VERSION · $(t "CleanIP 出品" "by CleanIP") · https://sh.cd" "$C_0"
}

menu_select() {
	local choice
	if [ "$LANG_OPT" = en ]; then
		printf '  %s%s1%s  Full check-up    hardware → IP → network   %sabout 6 min%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s2%s  All checks       everything incl. Geekbench (public upload)  %sabout 20 min%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s3%s  Hardware         CPU memory disk scores    %sabout 2 min%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s4%s  IP quality       purity unlocks blacklists %sabout 30 s%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s5%s  Network          BGP latency routes speed  %sabout 3 min%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s6%s  Routes: 3 cities location & ASN per hop    %sabout 1 min%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s7%s  Routes: 31 provs 3 carriers + large packets %sabout 5 min%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s8%s  Speed tests      nearby, China, abroad, provinces %sabout 4 min%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s0  Exit%s\n\n  Choose [1]: ' "$C_K" "$C_0"
	else
		printf '  %s%s1%s  一键全检      硬件 → IP → 网络      %s约 6 分钟%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s2%s  全部检测      下面各项全测一遍(含 Geekbench,结果公开)      %s约 20 分钟%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s3%s  硬件与性能    系统 CPU 内存 硬盘    %s约 2 分钟%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s4%s  IP 质量       纯净度 解锁 黑名单    %s约 30 秒%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s5%s  网络质量      BGP 延迟 回程 测速    %s约 3 分钟%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s6%s  回程线路 三城 逐跳位置与 ASN        %s约 1 分钟%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s7%s  回程线路 全省 31 省三网 + 大包       %s约 5 分钟%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s%s8%s  带宽测速      就近 三网 国际 分省      %s约 4 分钟%s\n' "$C_G" "$C_B" "$C_0" "$C_K" "$C_0"
		printf '  %s0  退出%s\n\n  请选择 [1]: ' "$C_K" "$C_0"
	fi
	read -r choice </dev/tty || choice=1
	case "$choice" in
	2)
		STAGES=" hw ip net route"
		DEEP=1
		GEEKBENCH=1
		CN_SPEED=1
		ROUTE_FULL=1
		CITY_LAT=1
		;;
	3) STAGES=" hw" ;;
	4) STAGES=" ip" ;;
	5) STAGES=" net" ;;
	6) STAGES=" route" ;;
	7) STAGES=" route"; ROUTE_FULL=1 ;;
	8) STAGES=" net"; SKIP=",latency,route,"; CN_SPEED=1 ;;
	0 | q | Q) exit 0 ;;
	*) STAGES=" hw ip net" ;;
	esac
	printf '\n'
}

SEQ=1

# 结果页: 每次运行生成一个随机密钥随各阶段提交, 服务端据此保存报告, 最后给出 https://sh.cd/results/<编号>。
# 密钥只在本次运行里用, 别人拿到结果链接也写不了; -P 或 JSON 输出时不生成。
RUN_KEY=""
if [ "$PRIVATE" = 0 ] && [ "$JSON" = 0 ]; then
	RUN_KEY=$(od -An -tx1 -N16 /dev/urandom 2>/dev/null | tr -d ' \n')
	case "$RUN_KEY" in *[!0-9a-f]* | "") RUN_KEY="" ;; esac
	[ "${#RUN_KEY}" = 32 ] || RUN_KEY=""
fi

# 提交一个阶段的本机检测结果, 服务端返回排好版的报告 (或 JSON)
post_report() {
	local stage="$1" file="$2" out="$3" fam="$4" args line code body
	# 调试: SHCD_DUMP=1 只打印本机检测结果, 不提交
	if [ -n "${SHCD_DUMP:-}" ]; then
		printf '== %s\n' "$stage"
		sort "$file"
		echo '{}' >"$out"
		return 0
	fi
	set_net "$fam"
	args=(-d "v=$VERSION" -d "lang=$LANG_OPT" -d "color=$COLOR" -d "stage=$stage" -d "seq=$SEQ" -d "stages=$STAGE_COUNT" -d "banner=$BANNER")
	[ "$JSON" = 1 ] && args+=(-d format=json)
	[ -n "$PROXY" ] && args+=(-d via=proxy)
	[ -n "$RUN_KEY" ] && args+=(-d "run=$RUN_KEY")
	[ -n "$RUN_KEY" ] && [ -n "$MARKET" ] && args+=(-d "market=$MARKET")
	while IFS= read -r line; do
		[ -n "$line" ] && args+=(--data-urlencode "$line")
	done <"$file"
	progress "$(t "生成报告…" "Building report…")"
	body=$(ccurl -s -m 60 -A "$UA_SELF" -w '\n%{http_code}' "${args[@]}" "$API/report" 2>/dev/null)
	code=${body##*$'\n'}
	body=${body%$'\n'*}
	progress_done
	if [ "$code" != 200 ] || [ -z "$body" ]; then
		[ -n "$body" ] && printf '%s\n' "$body" >&2
		printf '  %s\n' "$(t "[$(stage_name "$stage")] 生成报告失败 (HTTP $code), 请稍后重试" "[$(stage_name "$stage")] Report failed (HTTP $code), please retry later")" >&2
		return 1
	fi
	SEQ=$((SEQ + 1))
	printf '%s\n' "$body" >"$out"
	[ "$JSON" = 1 ] || cat "$out"
}

# ── 主流程 ──────────────────────────────────────────────────────────────

# 字符画开头 (JSON 输出时不打印); 打印过就告诉服务端, 报告里不再重复报告头
BANNER=0
if [ "$JSON" = 0 ]; then
	print_banner
	BANNER=1
fi

if [ -z "$STAGES" ]; then
	if [ "$INTERACTIVE" = 1 ]; then menu_select; else STAGES=" ip"; fi
fi

# 阶段按固定顺序跑, 与参数先后无关: 回程详情排在网络质量后面才能复用它测过的回程
# (此前 -R -c 会先跑回程再跑网络, 全省 93 条扫两遍)
ordered=""
for s in hw ip net route; do
	case " $STAGES " in *" $s "*) ordered="$ordered $s" ;; esac
done
STAGES=$ordered
STAGE_COUNT=$(printf '%s' "$STAGES" | wc -w | tr -d ' ')
ALL="$TMP/all.fields"
: >"$ALL"
JSON_PARTS=""
DONE_STAGES=0
set -- $STAGES
while [ $# -gt 0 ]; do
	stage="$1"
	shift
	start=$(date +%s)
	case "$stage" in
	hw)
		stage_hw
		put "$TMP/hw" dur $(($(date +%s) - start))
		if post_report hw "$TMP/hw/fields" "$TMP/hw/report" ""; then
			cat "$TMP/hw/fields" >>"$ALL"
			JSON_PARTS="$JSON_PARTS,\"hardware\":$(cat "$TMP/hw/report")"
			DONE_STAGES=$((DONE_STAGES + 1))
		fi
		;;
	ip)
		if [ -n "$PROXY" ]; then exits="p"; elif [ -n "$ONLY_FAMILY" ]; then exits="$ONLY_FAMILY"; else exits="4 6"; fi
		n=0
		ipjson=""
		for ex in $exits; do
			n=$((n + 1))
			stage_ip_exit "$ex" "$n" || continue
			put "$TMP/ip$ex" dur $(($(date +%s) - start))
			if post_report ip "$TMP/ip$ex/fields" "$TMP/ip$ex/report" "$([ "$ex" = p ] || echo "$ex")"; then
				[ "$ipjson" = "" ] && cat "$TMP/ip$ex/fields" >>"$ALL"
				case "$ex" in 4) key=ipv4 ;; 6) key=ipv6 ;; *) key=proxy ;; esac
				ipjson="$ipjson,\"$key\":$(cat "$TMP/ip$ex/report")"
			fi
		done
		if [ -n "$ipjson" ]; then
			JSON_PARTS="$JSON_PARTS,\"ip\":{${ipjson#,}}"
			DONE_STAGES=$((DONE_STAGES + 1))
		fi
		;;
	net | route)
		if [ -n "$PROXY" ]; then
			printf '  %s\n' "$(t "代理模式下网络质量测的是本机而不是代理出口, 已跳过" "Network checks measure this machine, not the proxy exit — skipped")" >&2
		else
			"stage_$stage"
			[ "$ROUTE_REUSED" = 1 ] && [ "$stage" = route ] || put "$TMP/$stage" dur $(($(date +%s) - start))
			if post_report "$stage" "$TMP/$stage/fields" "$TMP/$stage/report" 4; then
				# 回程详情和网络质量的逐跳字段同名, 两段都跑时总览只收一份 (同名字段会被解析成数组), 用时照加
				if [ "$stage" = route ] && grep -q '^rt6*_' "$ALL"; then
					grep '^dur=' "$TMP/$stage/fields" >>"$ALL"
				else
					cat "$TMP/$stage/fields" >>"$ALL"
				fi
				JSON_PARTS="$JSON_PARTS,\"$([ "$stage" = net ] && echo network || echo routes)\":$(cat "$TMP/$stage/report")"
				DONE_STAGES=$((DONE_STAGES + 1))
			fi
		fi
		;;
	esac
done

# 跑了两项以上时出一屏总览
if [ "$DONE_STAGES" -ge 2 ] && [ "$JSON" = 0 ]; then
	post_report summary "$ALL" "$TMP/summary" 4
fi

if [ "$JSON" = 1 ]; then
	if [ -z "$JSON_PARTS" ]; then exit 1; fi
	printf '{"version":"%s"%s}\n' "$VERSION" "$JSON_PARTS"
elif [ "$DONE_STAGES" = 0 ]; then
	printf '%s\n' "$(t "没有完成任何检测, 请检查网络或代理设置。" "Nothing was checked. Please check your network or proxy settings.")" >&2
	exit 1
fi
