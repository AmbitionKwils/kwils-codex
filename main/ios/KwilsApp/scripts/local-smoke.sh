#!/usr/bin/env bash
# Kwils iOS 本地发布 smoke(可重复、确定性、无部署、无 secrets、无真实云)。
#
# 做什么:
#   1) 静态诚实/安全扫描(否定面):旧助手/旧 3D 残留、旧直播中继误导用户文案、
#      明显客户端 secret 样式 —— 命中即失败。
#   2) 静态诚实断言(肯定面):Capture/直播/AI/账号 等处"应该诚实展示 本地/Beta/
#      需登录/离线"的关键字面量必须真实存在于源码里 —— 缺失即失败。
#   3) xcodebuild build + test(scheme Kwils)于一台确定性获取的 iPhone 模拟器
#      (优先已 booted 的;否则确定性 boot 一台可用 iPhone,用 `simctl bootstatus -b`
#       阻塞等待真正就绪,不用猜测性 sleep)。
#   4) Product-flow smoke:不只是"能启动",而是依次走查 App 内 5 个核心产品面
#      (今日/首页、回放/媒体库、录像/直播中继入口、球场/社区、我的/账号)——
#      用已有的 DEBUG-only KWILS_TAB 环境变量钩子(AppShell.swift,仅本地预览/smoke
#      用途,从不出现在 Release 构建)驱动初始 tab,经 SIMCTL_CHILD_ 前缀把该变量
#      转发进被启动的模拟器进程。每个面同时做两层验证:
#        a) 进程存活检测(kill -0)—— 崩溃即失败;
#        b) 一条同样 DEBUG-only、需显式 KWILS_SMOKE=1 才打印的 os.Logger 标记
#           (AppShell.smokeMark,经 `simctl spawn log stream` 捕获并 grep)——
#           证明该面真的挂载渲染了,而不只是进程没崩溃;我的/账号面额外断言
#           标记里带 detail=unauthenticated,证明是诚实的"需登录"态,不是假登录。
#      另截图存证,供人工复核(不做像素/OCR 内容断言)。
#
# 为什么不用 XCUITest:项目当前没有 UI Test target;新增一个需要手工编辑
# project.pbxproj(易破坏工程文件、难以低风险验证),明显超出"最小可维护改动"的
# 范围。上面的 os.Logger 标记 + log stream 方案能达到同等的"确定性验证具体面已
# 渲染"效果,且不依赖 XCUITest 基础设施、不依赖 macOS 辅助功能自动化权限(那类
# 方案在全新环境首次运行可能弹权限对话框,不确定性更高)。
#
# 任何静态扫描(否定/肯定两面)命中失败、build/test 失败、或某个产品面启动后
# 进程消失/标记未出现 → 退出码非 0。
#
# 注意:通过≠发布门禁 READY —— 真机 Capture/直播/生产链路仍未验证。
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"          # ios/KwilsApp
APP_SRC="$IOS_DIR/Kwils"                          # 只扫 App 源码(排除 KwilsTests,避免"禁止"断言误报)
PROJECT="$IOS_DIR/Kwils.xcodeproj"
SCHEME="Kwils"
SCRATCH="${TMPDIR:-/tmp}/kwils-ios-smoke"
SCREEN_DIR="$SCRATCH/screens"
rm -rf "$SCRATCH"
mkdir -p "$SCREEN_DIR"
BUNDLE_ID="com.kwils.app"

fail=0
note() { printf '  - %s\n' "$1"; }
section() { printf '\n=== %s ===\n' "$1"; }

# ---------------------------------------------------------------------------
section "Static honesty / secret scan — negative (App source only)"
# 注意:下面的禁止串用 bash 相邻字符串拼接组装,使本脚本自身不含任何"完整"禁止字面量,
# 从而不会被仓库的旧名/relay/token 残留扫描误报(与 browser-smoke.mjs 的做法一致)。

OLD_NAMES="Ma""vis|Kin""etic Cat|Com""mand Center|指挥""中心|3D 多""智能体|Ask ?""Ma""vis"
if grep -rniE "$OLD_NAMES" "$APP_SRC" --include='*.swift' ; then
  note "FAIL: old assistant / old-3D residue found in App source"
  fail=1
else
  note "OK: no old assistant / old-3D residue"
fi

RELAY_BARE="服务器""待上线"
RELAY_FULL="云中继暂""不可用(""服务器""待上线)"
if grep -rn "$RELAY_FULL" "$APP_SRC" --include='*.swift' ; then
  note "FAIL: old misleading relay user copy present"
  fail=1
else
  bare="$(grep -rn "$RELAY_BARE" "$APP_SRC" --include='*.swift' | grep -vE ':[0-9]+:[[:space:]]*//' || true)"
  if [ -n "$bare" ]; then
    note "FAIL: bare relay copy used outside a comment (possible user copy):"
    printf '%s\n' "$bare"
    fail=1
  else
    note "OK: no misleading relay user copy"
  fi
fi

ADMIN_TOKEN_ENV="KWILS_""ADMIN_""INTERNAL_""TOKEN"
ADMIN_TOKEN_HDR="x-""admin-""token"
OSS_SECRET="OSS_""ACCESS_""KEY_""SECRET"
OSS_KEYID="OSS_""ACCESS_""KEY_""ID"
SECRET_PAT="sk-[A-Za-z0-9_-]{12,}|Bearer [A-Za-z0-9._-]{16,}|$ADMIN_TOKEN_ENV|$ADMIN_TOKEN_HDR|$OSS_SECRET|$OSS_KEYID"
if grep -rnE "$SECRET_PAT" "$APP_SRC" --include='*.swift' ; then
  note "FAIL: possible client secret pattern in App source"
  fail=1
else
  note "OK: no obvious client secret patterns"
fi

if [ "$fail" -ne 0 ]; then
  section "RESULT"
  note "iOS local smoke FAILED (static negative scan)"
  exit 1
fi

# ---------------------------------------------------------------------------
section "Static honesty assertions — positive (local/beta/login-required/offline copy must exist)"

assert_present() {
  local desc="$1" file="$2" pattern="$3"
  if grep -qF "$pattern" "$file" 2>/dev/null ; then
    note "OK: $desc"
  else
    note "FAIL: $desc — expected string not found in $(basename "$file")"
    fail=1
  fi
}

assert_present "Capture: honest simulator camera-unavailable message" \
  "$APP_SRC/Features/CaptureService.swift" "模拟器不支持真实相机，请使用真机录制或从相册导入视频"

assert_present "Live relay: unauthenticated → login-required copy" \
  "$APP_SRC/Features/RecordView.swift" "请先登录后获取 Kwils 云中继地址"

assert_present "Live relay: backend-unavailable copy (not a fake success)" \
  "$APP_SRC/Features/RecordView.swift" "云中继服务暂不可用"

assert_present "AI: cloud job explicitly labeled Beta (not claimed fully live)" \
  "$APP_SRC/Media/MediaWorkbenchView.swift" "云端队列 · Beta"

assert_present "Account: default/local profile nickname is honestly 未登录球友" \
  "$APP_SRC/Core/NetworkModels.swift" "未登录球友"

if [ "$fail" -ne 0 ]; then
  section "RESULT"
  note "iOS local smoke FAILED (static positive honesty assertions)"
  exit 1
fi

# ---------------------------------------------------------------------------
section "Discover / boot iPhone simulator (deterministic)"

BOOTED_DEVICE="$(xcrun simctl list devices booted 2>/dev/null | grep -oE 'iPhone [^(]+' | head -1 | sed 's/[[:space:]]*$//')"
if [ -n "$BOOTED_DEVICE" ]; then
  note "using already-booted simulator: $BOOTED_DEVICE"
else
  read -r UDID DEVICE <<EOF
$(xcrun simctl list devices available 2>/dev/null | grep -E 'iPhone' | head -1 | sed -E 's/^[[:space:]]*(iPhone[^(]+)\(([-A-F0-9]+)\).*/\2 \1/')
EOF
  DEVICE="$(printf '%s' "$DEVICE" | sed 's/[[:space:]]*$//')"
  if [ -z "$UDID" ]; then
    note "FAIL: no available iPhone simulator found (install one via Xcode)"
    exit 1
  fi
  note "booting simulator: $DEVICE ($UDID)"
  xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
  if ! xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 ; then
    note "FAIL: simulator did not reach booted state"
    exit 1
  fi
  BOOTED_DEVICE="$DEVICE"
  note "booted: $BOOTED_DEVICE"
fi
DEST="platform=iOS Simulator,name=$BOOTED_DEVICE"

# ---------------------------------------------------------------------------
section "xcodebuild build + test (scheme $SCHEME)"

DD="$SCRATCH/dd"
TEST_LOG="$SCRATCH/test.log"
if xcodebuild test -project "$PROJECT" -scheme "$SCHEME" -destination "$DEST" -derivedDataPath "$DD" > "$TEST_LOG" 2>&1 ; then
  grep -E "Executed [0-9]+ tests|TEST SUCCEEDED" "$TEST_LOG" | tail -3 | sed 's/^/  /'
  note "OK: build + test succeeded"
else
  note "FAIL: xcodebuild test failed; tail of log:"
  grep -E " error:|TEST FAILED|BUILD FAILED|Executed [0-9]+ tests" "$TEST_LOG" | tail -15 | sed 's/^/    /'
  exit 1
fi

# ---------------------------------------------------------------------------
section "Product-flow surface walk (install + navigate + crash-check + render-marker + screenshot)"

APP_PATH="$(find "$DD/Build/Products" -maxdepth 2 -name 'Kwils.app' 2>/dev/null | head -1)"
if [ -z "$APP_PATH" ]; then
  note "FAIL: could not locate built Kwils.app under $DD"
  exit 1
fi

xcrun simctl uninstall booted "$BUNDLE_ID" >/dev/null 2>&1 || true
if ! xcrun simctl install booted "$APP_PATH" >/dev/null 2>&1 ; then
  note "FAIL: simctl install failed"
  exit 1
fi
note "installed $BUNDLE_ID"

# 用统一日志(os.Logger,与代码库既有日志用法一致,比裸 print() 更可靠地被
# log stream 捕获)持续采集本次 surface walk 全程输出;结束时清理后台进程。
RENDER_LOG="$SCRATCH/render.log"
: > "$RENDER_LOG"
xcrun simctl spawn booted log stream --level debug --predicate 'subsystem == "com.kwils.app"' > "$RENDER_LOG" 2>&1 &
LOG_STREAM_PID=$!
trap 'kill "$LOG_STREAM_PID" >/dev/null 2>&1 || true' EXIT
sleep 2  # 让 log stream 完成 attach,避免错过最早的标记

# 每个产品面:name -> KWILS_TAB 值("" = 默认今日/首页) -> 期望的渲染标记 grep 串。
# 用已有的 DEBUG-only 钩子(AppShell.swift 的 KWILS_TAB 分支 + smokeMark),
# 不需要 XCUITest 基础设施,保持简单确定性。
SURFACES_NAME=(today replay record arena profile)
SURFACES_TAB=("" replay record arena profile)
SURFACES_LABEL=("今日/首页(launch)" "回放/媒体库(Replay Library)" "录像/直播中继入口(Capture + Live Relay entry)" "球场/社区(Arena)" "我的/账号(Login + Account state)")
# profile 额外要求 detail=unauthenticated,证明是诚实的"需登录"态,不是假登录成功。
SURFACES_MARKER=("KWILS_SMOKE_SURFACE=today" "KWILS_SMOKE_SURFACE=replay" "KWILS_SMOKE_SURFACE=record" "KWILS_SMOKE_SURFACE=arena" "KWILS_SMOKE_SURFACE=profile detail=unauthenticated")

surface_fail=0
for i in "${!SURFACES_NAME[@]}"; do
  name="${SURFACES_NAME[$i]}"
  tab="${SURFACES_TAB[$i]}"
  label="${SURFACES_LABEL[$i]}"
  marker="${SURFACES_MARKER[$i]}"

  xcrun simctl terminate booted "$BUNDLE_ID" >/dev/null 2>&1 || true
  sleep 1

  launch_out=""
  if [ -n "$tab" ]; then
    launch_out="$(SIMCTL_CHILD_KWILS_TAB="$tab" SIMCTL_CHILD_KWILS_SMOKE="1" xcrun simctl launch booted "$BUNDLE_ID" 2>&1)"
  else
    launch_out="$(env -u SIMCTL_CHILD_KWILS_TAB SIMCTL_CHILD_KWILS_SMOKE="1" xcrun simctl launch booted "$BUNDLE_ID" 2>&1)"
  fi
  pid="$(printf '%s' "$launch_out" | grep -oE '[0-9]+$' | tail -1)"

  if [ -z "$pid" ]; then
    note "FAIL [$name] $label — launch did not report a PID: $launch_out"
    surface_fail=1
    continue
  fi

  # 等足够久让 splash(1.7s)过去、视图渲染完成并写出标记 —— 经验值,非猜测性竞态。
  sleep 5

  if ! kill -0 "$pid" 2>/dev/null ; then
    note "FAIL [$name] $label — process crashed after navigating to this surface (pid $pid gone)"
    surface_fail=1
    continue
  fi

  if ! grep -qF "$marker" "$RENDER_LOG" ; then
    note "FAIL [$name] $label — process alive but render marker '$marker' not observed (surface may not have actually mounted)"
    surface_fail=1
    continue
  fi

  shot="$SCREEN_DIR/$name.png"
  if xcrun simctl io booted screenshot "$shot" >/dev/null 2>&1 ; then
    note "OK [$name] $label — alive, rendered (marker matched), screenshot: $shot"
  else
    note "WARN [$name] $label — alive + rendered but screenshot capture failed (non-fatal)"
  fi
done

xcrun simctl terminate booted "$BUNDLE_ID" >/dev/null 2>&1 || true
kill "$LOG_STREAM_PID" >/dev/null 2>&1 || true

if [ "$surface_fail" -ne 0 ]; then
  section "RESULT"
  note "iOS local smoke FAILED (product-flow surface walk)"
  exit 1
fi

section "RESULT"
note "iOS local smoke PASSED — static scans clean, build + test succeeded, all ${#SURFACES_NAME[@]} core surfaces reached + rendered (marker-verified) without crashing."
note "Screenshots (for human review, not automated content assertions): $SCREEN_DIR"
note "NOTE: passing this smoke is NOT release-gate READY; real iPhone Capture/live/production chain remains unverified."
exit 0
