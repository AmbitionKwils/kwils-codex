#!/usr/bin/env bash
# Kwils 真机 Field QA 证据采集器(可重复、确定性、不部署 backend、不接付费/OSS/AI/支付/
# 真实云、不写入或打印任何真实 secret)。
#
# 目的:让"真实 iPhone Capture → 上传/直播/SRS/DVR/存储/admin 可见"这个最大的发布阻塞项
# 变成一件"可执行、可审计"的事——即使当前没有接真机,也要产出诚实的 BLOCKED 证据,
# 绝不假装 ready。
#
# 做什么(自动化部分):
#   1) 用 `xcrun devicectl` 检测已连接/已配对的真实 iPhone(不是模拟器)。
#      找不到、未配对、开发者模式未开启 → 明确 BLOCKED + 下一步人工动作,仍产出证据目录。
#   2) 若设备就绪:用工程里已有的签名设置(Automatic + 已配置的 DEVELOPMENT_TEAM,
#      不发明任何新凭证)构建 Debug 配置、安装、启动 App。任何一步失败都记录真实错误
#      原因(来自 devicectl/xcodebuild 的输出),不猜测、不假装成功。
#   3) 记录环境摘要(Xcode/macOS 版本、Team ID——这是公开的开发者标识不是 secret、
#      bundle id、scheme、可选的本地 API base 是否配置及其分类 offline/local/prod)。
#   4) 生成人工核对清单(相机权限、开始录像、停止录像、直播中继登录、上传可见、
#      admin 后台可见)——这些脚本做不到,只列出需要人工产出的证据文件路径;
#      文件不存在 → BLOCKED(no evidence);文件存在 → MANUAL(evidence present,
#      仍需人工确认内容正确,脚本从不代替人工判定 PASS)。
#
# 不做什么:不做真机上的自动化点击/输入(无 XCUITest,复用 ios:smoke 已有的边界判断);
# 不启动/部署 Node 后端;不接真实 OSS/AI/支付/云服务;不发明或打印任何 secret 值。
#
# 输出:runs/field-qa/<timestamp>/(SUMMARY.md + 各阶段日志/JSON + evidence/ 人工产出目录)。
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"                    # ios/KwilsApp
REPO_ROOT="$(cd "$IOS_DIR/../.." && pwd)"
PROJECT="$IOS_DIR/Kwils.xcodeproj"
SCHEME="Kwils"
BUNDLE_ID="com.kwils.app"

BUILD_SCRATCH="${TMPDIR:-/tmp}/kwils-field-qa-dd"   # 构建产物放共享 scratch,不进证据目录/仓库

note() { printf '  - %s\n' "$1"; }
section() { printf '\n=== %s ===\n' "$1"; }

# 防御性脱敏:即便某条日志意外带出类似 secret 的样式,写入证据前统一擦掉。
redact() {
  sed -E \
    -e 's/(Bearer )[A-Za-z0-9._-]{12,}/\1<redacted>/g' \
    -e 's/(sk-)[A-Za-z0-9_-]{8,}/\1<redacted>/g' \
    -e 's/[A-Fa-f0-9]{8}-[A-Fa-f0-9]{16}/<device-udid-redacted>/g' \
    -e 's#(://)[^/@[:space:]]+:[^/@[:space:]]+@#\1<redacted>@#g'
}

mask_device_id() {
  local id="${1:-}"
  if [ "${#id}" -le 8 ]; then
    printf '%s' "${id:-unknown}"
  else
    printf '%s…%s' "${id:0:8}" "${id: -4}"
  fi
}

usage() {
  cat <<'EOF'
Usage:
  npm run ios:field-qa
  npm run ios:field-qa -- --device <udid>
  npm run ios:field-qa -- --resume runs/field-qa/<timestamp>
  npm run ios:field-qa -- --resume runs/field-qa/<timestamp> --device <udid>
  npm run ios:field-qa -- --open-summary [--resume runs/field-qa/<timestamp>]

--resume keeps the same evidence folder so manual screenshots/text can be added
once and the SUMMARY.md refreshed without losing those files to a new timestamp.

--open-summary opens SUMMARY.md and the evidence/ folder (Finder + default
viewer via macOS `open`) right after the run finishes, so you don't have to
hunt for the printed path yourself. Combine with --resume to jump straight to
an existing run's evidence folder after adding files.
EOF
}

DEVICE_UDID=""
RESUME_RUN_DIR=""
OPEN_SUMMARY=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --device)
      if [ -z "${2:-}" ]; then
        echo "ERROR: --device requires a UDID" >&2
        usage >&2
        exit 2
      fi
      DEVICE_UDID="$2"
      shift 2
      ;;
    --resume)
      if [ -z "${2:-}" ]; then
        echo "ERROR: --resume requires runs/field-qa/<timestamp>" >&2
        usage >&2
        exit 2
      fi
      RESUME_RUN_DIR="$2"
      shift 2
      ;;
    --open-summary)
      OPEN_SUMMARY=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ -n "$RESUME_RUN_DIR" ]; then
  case "$RESUME_RUN_DIR" in
    /*) RESUME_PATH="$RESUME_RUN_DIR" ;;
    *) RESUME_PATH="$REPO_ROOT/$RESUME_RUN_DIR" ;;
  esac
  if [ ! -d "$RESUME_PATH" ]; then
    echo "ERROR: --resume directory does not exist: $RESUME_RUN_DIR" >&2
    exit 2
  fi
  RESUME_ABS="$(cd "$(dirname "$RESUME_PATH")" && pwd)/$(basename "$RESUME_PATH")"
  case "$RESUME_ABS" in
    "$REPO_ROOT/runs/field-qa/"*) ;;
    *)
      echo "ERROR: --resume must point inside runs/field-qa" >&2
      exit 2
      ;;
  esac
  RUN_DIR="$RESUME_ABS"
  TS="$(basename "$RUN_DIR")"
else
  TS="$(date +%Y%m%dT%H%M%S)"
  RUN_DIR="$REPO_ROOT/runs/field-qa/$TS"
fi

EVIDENCE_DIR="$RUN_DIR/evidence"
SCREEN_DIR="$EVIDENCE_DIR/screenshots"
mkdir -p "$SCREEN_DIR"
RUN_DIR_REL="${RUN_DIR#"$REPO_ROOT"/}"

# 人工填写指引模板:每次运行都刷新,纯说明性质,不是证据文件本身,
# 不会被 BLOCKED/MANUAL 判定读取,只是让人知道每个文件该拍什么、怎么拍。
cat > "$EVIDENCE_DIR/README.md" <<EOF
# 这份 evidence/ 目录该怎么填

脚本只检查文件是否存在且非空,从不检查截图内容是否真的对——内容对不对由人判断。

1. \`screenshots/01-camera-permission.png\` — 打开录制页面,系统相机权限弹窗出现时截图(或权限已授予后的设置页截图)。
2. \`screenshots/02-capture-start.png\` — 点击开始录制,倒计时/录制中状态可见时截图。
3. \`screenshots/03-capture-stop.png\` — 停止录制后,素材已出现在媒体工作台素材库列表中的截图。
4. \`screenshots/04-live-relay-ingest.png\` — 登录后在录制页点「获取中继地址并填入」,状态变为已取到/已填入时截图。
5. \`screenshots/05-upload-visible.png\` — 上传同步中心里该素材显示「已完成」时截图。
6. \`screenshots/06-admin-visible.png\` — 用浏览器打开 /admin/media/dashboard 或 /admin/media/recordings,该素材真实出现在列表里时截图。
7. \`field-release-qa-summary.txt\` — App 内「媒体工作台 → 现场 QA」页面底部「复制 QA 摘要」按钮复制的文本,原样粘贴保存。

放完文件后运行:
\`npm run ios:field-qa -- --resume $RUN_DIR_REL\`
刷新 SUMMARY.md(会保留这个目录,不会另开新时间戳)。
EOF

OVERALL_BLOCKED=0
declare -a SUMMARY_LINES=()
add_summary() { SUMMARY_LINES+=("$1"); }

# ---------------------------------------------------------------------------
section "1) Detect connected iPhone (xcrun devicectl, xctrace fallback)"

DEVICE_JSON="$RUN_DIR/01-device-detection.json"
DEVICE_RAW_JSON="${TMPDIR:-/tmp}/kwils-field-qa-device-$TS.json"
DEVICE_FOUND=0
DEV_NAME=""; DEV_MODEL=""; DEV_OS=""; DEV_UDID_MASKED=""
DEV_DEVMODE=""; DEV_PAIRING=""; DEV_TUNNEL=""; DEV_DDI=""
# 兜底:即便脚本被中断(Ctrl-C/崩溃)导致内联 rm -f 没跑到,退出时也统一清掉未脱敏的
# 原始临时 JSON(可能含真实 UDID),不依赖每条代码路径都能走到结尾。
cleanup() { rm -f "$DEVICE_RAW_JSON" "${INSTALL_RAW_JSON:-}" "${LAUNCH_RAW_JSON:-}"; }
trap cleanup EXIT
xcrun devicectl list devices --json-output "$DEVICE_RAW_JSON" >/dev/null 2>&1 || true
[ -s "$DEVICE_RAW_JSON" ] && redact < "$DEVICE_RAW_JSON" > "$DEVICE_JSON"

XCTRACE_LOG="$RUN_DIR/01-xctrace-fallback.log"
if [ ! -s "$DEVICE_JSON" ]; then
  # devicectl 不可用/未返回结果时的兜底:xctrace 只输出人读文本,不含
  # developerModeStatus/pairingState 等字段,所以只能证明"有没有物理 iPhone",
  # 无法证明"是否就绪可安装",因此这条路径下 3) 构建/安装/启动一律 SKIPPED。
  note "devicectl produced no output, falling back to xcrun xctrace"
  xcrun xctrace list devices > "$XCTRACE_LOG" 2>&1 || true
fi

if [ ! -s "$DEVICE_JSON" ] && [ -s "$XCTRACE_LOG" ] && grep -qiE '\(iPhone[0-9,]*\)' "$XCTRACE_LOG" && ! grep -qi 'simulator' <(grep -iE '\(iPhone[0-9,]*\)' "$XCTRACE_LOG"); then
  XCTRACE_LINE="$(grep -iE '\(iPhone[0-9,]*\)' "$XCTRACE_LOG" | grep -vi simulator | head -1)"
  note "xctrace fallback found a physical iPhone (limited info, no readiness fields): $XCTRACE_LINE"
  add_summary "### 1) 设备检测: BLOCKED — devicectl 无输出,xctrace 兜底检测到物理 iPhone,但缺少就绪信息"
  add_summary "- xctrace 输出: $XCTRACE_LINE"
  add_summary "下一步人工动作: xctrace 只能证明设备存在,无法证明已配对/已信任/开发者模式已开启;请确认 Xcode 命令行工具完整安装(\`xcode-select -p\`、必要时 \`sudo xcodebuild -runFirstLaunch\`)后重跑本脚本以获得 devicectl 的完整就绪信息,3) 构建/安装/启动本次 SKIPPED。"
  OVERALL_BLOCKED=1
elif [ ! -s "$DEVICE_JSON" ]; then
  note "FAIL: devicectl did not produce device list output, and xctrace fallback found no physical iPhone either (is Xcode/CoreDevice available?)"
  add_summary "### 1) 设备检测: BLOCKED — devicectl 与 xctrace 兜底均未发现设备"
  add_summary "下一步人工动作: 确认已安装 Xcode 且命令行工具可用(\`xcode-select -p\`),用数据线或 Wi-Fi 调试连接 iPhone 后重跑本脚本。"
  OVERALL_BLOCKED=1
else
  # 只挑物理 iPhone(reality=physical, deviceType=iPhone),排除模拟器/其他设备类型。
  if [ -n "$DEVICE_UDID" ]; then
    DEVICE_FILTER=".result.devices[] | select(.hardwareProperties.udid == \"$DEVICE_UDID\")"
  else
    DEVICE_FILTER='.result.devices[] | select(.hardwareProperties.reality == "physical" and .hardwareProperties.deviceType == "iPhone")'
  fi
  DEVICE_ROW="$(jq -c "[$DEVICE_FILTER] | .[0] // empty" "$DEVICE_RAW_JSON" 2>/dev/null || true)"

  if [ -z "$DEVICE_ROW" ] || [ "$DEVICE_ROW" = "null" ]; then
    note "BLOCKED: no physical iPhone found (simulators don't count)"
    add_summary "### 1) 设备检测: BLOCKED — 未发现已连接/已配对的真实 iPhone"
    add_summary "下一步人工动作: 用数据线连接 iPhone 或确保已通过 Wi-Fi 调试配对并互相信任,然后重跑本脚本(\`npm run ios:field-qa\`)。"
    OVERALL_BLOCKED=1
    DEVICE_UDID=""
  else
    DEVICE_FOUND=1
    DEV_NAME="$(printf '%s' "$DEVICE_ROW" | jq -r '.deviceProperties.name // "?"')"
    DEV_UDID="$(printf '%s' "$DEVICE_ROW" | jq -r '.hardwareProperties.udid // "?"')"
    DEV_MODEL="$(printf '%s' "$DEVICE_ROW" | jq -r '.hardwareProperties.marketingName // .hardwareProperties.productType // "?"')"
    DEV_OS="$(printf '%s' "$DEVICE_ROW" | jq -r '.deviceProperties.osVersionNumber // "?"')"
    DEV_DEVMODE="$(printf '%s' "$DEVICE_ROW" | jq -r '.deviceProperties.developerModeStatus // "unknown"')"
    DEV_PAIRING="$(printf '%s' "$DEVICE_ROW" | jq -r '.connectionProperties.pairingState // "unknown"')"
    DEV_TUNNEL="$(printf '%s' "$DEVICE_ROW" | jq -r '.connectionProperties.tunnelState // "unknown"')"
    DEV_DDI="$(printf '%s' "$DEVICE_ROW" | jq -r '.deviceProperties.ddiServicesAvailable // false')"
    DEV_UDID_MASKED="$(mask_device_id "$DEV_UDID")"

    note "found: $DEV_NAME ($DEV_MODEL, iOS $DEV_OS, udid $DEV_UDID_MASKED)"
    note "developerModeStatus=$DEV_DEVMODE pairingState=$DEV_PAIRING tunnelState=$DEV_TUNNEL ddiServicesAvailable=$DEV_DDI"

    add_summary "### 1) 设备检测: 找到设备"
    add_summary "- 名称/型号: $DEV_NAME / $DEV_MODEL,iOS $DEV_OS"
    add_summary "- UDID: $DEV_UDID_MASKED"
    add_summary "- developerModeStatus=$DEV_DEVMODE · pairingState=$DEV_PAIRING · tunnelState=$DEV_TUNNEL · ddiServicesAvailable=$DEV_DDI"

    if [ "$DEV_PAIRING" != "paired" ]; then
      note "BLOCKED: device found but not paired/trusted"
      add_summary "**BLOCKED** — 设备未配对/未信任。下一步人工动作: 解锁 iPhone,连接后点「信任此电脑」,然后重跑本脚本。"
      OVERALL_BLOCKED=1
      DEVICE_UDID=""
    elif [ "$DEV_DEVMODE" != "enabled" ]; then
      note "BLOCKED: Developer Mode not enabled on device"
      add_summary "**BLOCKED** — 设备未开启开发者模式。下一步人工动作: iPhone 上「设置 → 隐私与安全性 → 开发者模式」打开并重启,然后重跑本脚本。"
      OVERALL_BLOCKED=1
      DEVICE_UDID=""
    else
      DEVICE_UDID="$DEV_UDID"
      if [ "$DEV_DDI" != "true" ]; then
        add_summary "- 提醒: ddiServicesAvailable=false,安装/启动可能失败;若失败请在 Xcode 打开「Window → Devices and Simulators」让设备完成一次准备(mount Developer Disk Image)后重跑。"
      fi
    fi
  fi
fi

# ---------------------------------------------------------------------------
section "2) Environment summary (no secrets)"

ENV_MD="$RUN_DIR/02-environment.md"
XCODE_VER="$(xcodebuild -version 2>/dev/null | tr '\n' ' ')"
MAC_VER="$(sw_vers -productVersion 2>/dev/null || echo unknown)"
TEAM_ID="$(grep -m1 'DEVELOPMENT_TEAM = ' "$PROJECT/project.pbxproj" | sed -E 's/.*DEVELOPMENT_TEAM = ([A-Z0-9]+);.*/\1/')"
SIGN_STYLE="$(grep -m1 'CODE_SIGN_STYLE = ' "$PROJECT/project.pbxproj" | sed -E 's/.*CODE_SIGN_STYLE = ([A-Za-z]+);.*/\1/')"

# 可选本地 API base:只记录是否配置及分类,值本身不是 secret(只是网络地址),
# 但防御性擦掉任何意外嵌入的 user:pass@ 形式。
API_BASE_RAW="${FIELD_QA_API_BASE_URL:-}"
if [ -z "$API_BASE_RAW" ]; then
  API_BASE_CLASS="未配置 — App 将走内置离线/本地占位回退(与 Xcode DEBUG 默认行为一致)"
  API_BASE_DISPLAY="(未配置)"
else
  API_BASE_DISPLAY="$(printf '%s' "$API_BASE_RAW" | redact)"
  case "$API_BASE_RAW" in
    *127.0.0.1*|*localhost*) API_BASE_CLASS="本机(127.0.0.1/localhost)—— 真机无法访问 Mac 的 localhost,通常需要改成 Mac 的局域网 IP" ;;
    *192.168.*|*10.*|*172.1[6-9].*|*172.2[0-9].*|*172.3[0-1].*) API_BASE_CLASS="局域网本地地址(local network)" ;;
    https://*) API_BASE_CLASS="⚠️ 看起来像生产/公网地址 —— 请确认这是你有意要连的环境,不要在未获授权时对生产下单/写入" ;;
    *) API_BASE_CLASS="未知分类,请人工确认" ;;
  esac
fi

{
  echo "# 运行环境摘要(不含任何 secret 值)"
  echo
  echo "- 时间: $TS"
  echo "- Xcode: $XCODE_VER"
  echo "- macOS: $MAC_VER"
  echo "- 工程签名: CODE_SIGN_STYLE=$SIGN_STYLE, DEVELOPMENT_TEAM=$TEAM_ID(团队 ID 是公开的开发者账户标识,不是 secret;本脚本不发明、不修改签名配置)"
  echo "- Bundle ID: $BUNDLE_ID · Scheme: $SCHEME"
  echo "- 可选本地 API Base(FIELD_QA_API_BASE_URL): $API_BASE_DISPLAY"
  echo "  - 分类: $API_BASE_CLASS"
  echo "- 本脚本绝不读取、记录或打印: 密码、Apple ID 凭证、JWT、后台内部令牌环境变量一类的敏感凭据。"
} > "$ENV_MD"
note "wrote $ENV_MD"
if [ -n "$RESUME_RUN_DIR" ]; then
  note "resume mode: reusing evidence folder $RUN_DIR_REL"
fi

add_summary ""
add_summary "### 2) 运行环境"
add_summary "- Xcode: $XCODE_VER · macOS: $MAC_VER"
add_summary "- 签名: $SIGN_STYLE / team $TEAM_ID(已有工程配置,未发明新凭证)"
add_summary "- 本地 API Base: $API_BASE_DISPLAY — $API_BASE_CLASS"
if [ -n "$RESUME_RUN_DIR" ]; then
  add_summary "- 证据目录: $RUN_DIR_REL(本次为 --resume 刷新,人工截图/文本会被保留)"
else
  add_summary "- 证据目录: $RUN_DIR_REL"
fi

# ---------------------------------------------------------------------------
section "3) Build + install + launch on device (only if device ready)"

BUILD_STATUS="skipped"
INSTALL_STATUS="skipped"
LAUNCH_STATUS="skipped"
LAUNCH_PID=""
if [ -z "$DEVICE_UDID" ]; then
  note "SKIPPED: no ready device (see step 1)"
  add_summary ""
  add_summary "### 3) 构建/安装/启动: SKIPPED(无就绪设备,见第 1 步)"
  OVERALL_BLOCKED=1
else
  BUILD_LOG="$RUN_DIR/03-build.log"
  if xcodebuild build \
      -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
      -destination "platform=iOS,id=$DEVICE_UDID" \
      -derivedDataPath "$BUILD_SCRATCH" \
      -allowProvisioningUpdates \
      2>&1 | redact > "$BUILD_LOG" ; then
    :
  fi
  if grep -q "BUILD SUCCEEDED" "$BUILD_LOG" ; then
    BUILD_STATUS="pass"
    note "OK: build succeeded (Debug, device destination)"
    add_summary ""
    add_summary "### 3a) 构建(真机 Debug): PASS"
    APP_PATH="$(find "$BUILD_SCRATCH/Build/Products" -maxdepth 2 -iname 'Kwils.app' 2>/dev/null | head -1)"

    if [ -z "$APP_PATH" ]; then
      INSTALL_STATUS="blocked"
      note "FAIL: build reported success but Kwils.app not found under $BUILD_SCRATCH"
      add_summary "### 3b) 安装: BLOCKED — 构建产物未找到"
      OVERALL_BLOCKED=1
    else
      INSTALL_JSON="$RUN_DIR/04-install.json"
      INSTALL_RAW_JSON="${TMPDIR:-/tmp}/kwils-field-qa-install-$TS.json"
      INSTALL_LOG="$RUN_DIR/04-install.log"
      if xcrun devicectl device install app --device "$DEVICE_UDID" "$APP_PATH" \
          --json-output "$INSTALL_RAW_JSON" > >(redact > "$INSTALL_LOG") 2>&1 ; then
        [ -s "$INSTALL_RAW_JSON" ] && redact < "$INSTALL_RAW_JSON" > "$INSTALL_JSON"
        rm -f "$INSTALL_RAW_JSON"
        INSTALL_STATUS="pass"
        note "OK: install succeeded"
        add_summary "### 3b) 安装(devicectl install app): PASS"

        LAUNCH_JSON="$RUN_DIR/05-launch.json"
        LAUNCH_RAW_JSON="${TMPDIR:-/tmp}/kwils-field-qa-launch-$TS.json"
        LAUNCH_LOG="$RUN_DIR/05-launch.log"
        LAUNCH_ENV=()
        if [ -n "$API_BASE_RAW" ]; then
          export DEVICECTL_CHILD_KWILS_API_BASE_URL="$API_BASE_RAW"
        fi
        if xcrun devicectl device process launch --device "$DEVICE_UDID" --terminate-existing "$BUNDLE_ID" \
            --json-output "$LAUNCH_RAW_JSON" > >(redact > "$LAUNCH_LOG") 2>&1 ; then
          [ -s "$LAUNCH_RAW_JSON" ] && redact < "$LAUNCH_RAW_JSON" > "$LAUNCH_JSON"
          rm -f "$LAUNCH_RAW_JSON"
          LAUNCH_STATUS="pass"
          LAUNCH_PID="$(jq -r '.result.process.processIdentifier // empty' "$LAUNCH_JSON" 2>/dev/null || true)"
          note "OK: launched (pid ${LAUNCH_PID:-unknown})"
          add_summary "### 3c) 启动(devicectl process launch): PASS(pid ${LAUNCH_PID:-unknown})"
        else
          [ -s "$LAUNCH_RAW_JSON" ] && redact < "$LAUNCH_RAW_JSON" > "$LAUNCH_JSON"
          rm -f "$LAUNCH_RAW_JSON"
          LAUNCH_STATUS="blocked"
          note "FAIL: launch failed; see $LAUNCH_LOG"
          if grep -q "has not been explicitly trusted by the user" "$LAUNCH_LOG" 2>/dev/null ; then
            add_summary "### 3c) 启动: BLOCKED — 开发者证书未在设备上受信任(常见首次安装场景)"
            add_summary "下一步人工动作: 在 iPhone 上打开「设置 → 通用 → VPN 与设备管理」,找到对应的开发者 App,点「信任」,然后重跑本脚本。"
          else
            add_summary "### 3c) 启动: BLOCKED — devicectl 启动失败,详见 05-launch.log(下一步:检查设备是否解锁、是否需要在设备上确认首次运行提示)"
          fi
          OVERALL_BLOCKED=1
        fi
      else
        [ -s "$INSTALL_RAW_JSON" ] && redact < "$INSTALL_RAW_JSON" > "$INSTALL_JSON"
        rm -f "$INSTALL_RAW_JSON"
        INSTALL_STATUS="blocked"
        REASON="$(jq -r '.error.userInfo.NSLocalizedDescription.string // .error.userInfo.NSLocalizedDescription // .error.description // "见 04-install.log"' "$INSTALL_JSON" 2>/dev/null || echo "见 04-install.log")"
        note "FAIL: install failed — $REASON"
        add_summary "### 3b) 安装: BLOCKED — $REASON"
        add_summary "下一步人工动作: 若提示 Developer Disk Image / 设备未就绪,在 Xcode「Window → Devices and Simulators」里让设备完成准备后重跑;若提示描述文件/设备未注册,确认 Apple 开发者账号里已包含该设备 UDID($(mask_device_id "$DEVICE_UDID"))。"
        OVERALL_BLOCKED=1
      fi
    fi
  else
    BUILD_STATUS="blocked"
    note "FAIL: build failed; tail of $BUILD_LOG"
    tail -20 "$BUILD_LOG" | sed 's/^/    /'
    add_summary ""
    add_summary "### 3a) 构建: BLOCKED — 见 03-build.log"
    OVERALL_BLOCKED=1
  fi
fi

# ---------------------------------------------------------------------------
section "4) Manual field checklist (script cannot do these — human + device required)"

# 每项:人工需要产出的证据文件路径。文件不存在 → BLOCKED;存在 → MANUAL(仍需人工确认内容)。
declare -a CHECK_ID=(
  "camera-permission"
  "capture-start"
  "capture-stop"
  "live-relay-ingest"
  "upload-visible"
  "admin-visible"
)
declare -a CHECK_LABEL=(
  "相机权限已授予(App 弹窗点「允许」)"
  "已开始一次真实录像(Capture start)"
  "已停止并保存该次录像(Capture stop → 本地资产生成)"
  "已登录账号并成功获取直播中继地址(Live Relay ingest,登录后台点「获取中继地址并填入」)"
  "录像/直播产物在 App 内可见为已上传(Upload visibility)"
  "该资产在 /admin/media/dashboard 或 /admin/media/recordings 可见(Admin visibility)"
)
declare -a CHECK_FILE=(
  "$SCREEN_DIR/01-camera-permission.png"
  "$SCREEN_DIR/02-capture-start.png"
  "$SCREEN_DIR/03-capture-stop.png"
  "$SCREEN_DIR/04-live-relay-ingest.png"
  "$SCREEN_DIR/05-upload-visible.png"
  "$SCREEN_DIR/06-admin-visible.png"
)
declare -a CHECKLIST_JSON_ITEMS=()

add_summary ""
add_summary "### 4) 人工核对清单(脚本无法自动完成,需要真人 + 真机操作)"
add_summary "把对应截图放到下面的路径里,再运行 \`npm run ios:field-qa -- --resume $RUN_DIR_REL\` 刷新本文件;文件缺失或为空一律 BLOCKED,存在也只是 MANUAL(证据在,但脚本不代替人工判断截图内容是否正确)。"
add_summary ""

for i in "${!CHECK_LABEL[@]}"; do
  id="${CHECK_ID[$i]}"
  label="${CHECK_LABEL[$i]}"
  file="${CHECK_FILE[$i]}"
  rel="${file#"$RUN_DIR"/}"
  if [ -s "$file" ]; then
    note "MANUAL (evidence present, needs human confirmation): $label -> $rel"
    add_summary "- [ ] **MANUAL**(证据已放,待人工确认内容)$label — \`$rel\`"
    item_status="manual"
  else
    note "BLOCKED (no evidence yet): $label -> $rel"
    add_summary "- [ ] **BLOCKED**(尚无证据)$label — 请把截图存到 \`$rel\`"
    OVERALL_BLOCKED=1
    item_status="blocked"
  fi
  CHECKLIST_JSON_ITEMS+=("$(jq -nc --arg id "$id" --arg label "$label" --arg file "$rel" --arg status "$item_status" '{id:$id,label:$label,file:$file,status:$status}')")
done

# 现场 QA 文字摘要(从 App 内「媒体工作台 → 现场 QA」的复制按钮粘贴而来)。
FIELD_QA_TXT="$EVIDENCE_DIR/field-release-qa-summary.txt"
FIELD_QA_TXT_REL="${FIELD_QA_TXT#"$RUN_DIR"/}"
add_summary ""
if [ -s "$FIELD_QA_TXT" ]; then
  note "MANUAL (evidence present, needs human confirmation): 现场 QA 文字摘要 -> evidence/field-release-qa-summary.txt"
  add_summary "- [ ] **MANUAL**(证据已放,待人工确认内容)App 内「现场 QA」复制摘要 — \`evidence/field-release-qa-summary.txt\`"
  field_qa_txt_status="manual"
else
  note "BLOCKED (no evidence yet): 现场 QA 文字摘要 -> evidence/field-release-qa-summary.txt"
  add_summary "- [ ] **BLOCKED**(尚无证据)在 App「媒体工作台 → 现场 QA」点复制,把文本粘贴保存到 \`evidence/field-release-qa-summary.txt\`"
  OVERALL_BLOCKED=1
  field_qa_txt_status="blocked"
fi
CHECKLIST_JSON_ITEMS+=("$(jq -nc --arg id "field-release-qa-summary" --arg label "App 内「现场 QA」复制摘要" --arg file "$FIELD_QA_TXT_REL" --arg status "$field_qa_txt_status" '{id:$id,label:$label,file:$file,status:$status}')")

# ---------------------------------------------------------------------------
section "5) Write SUMMARY.md"

SUMMARY_FILE="$RUN_DIR/SUMMARY.md"
{
  echo "# Kwils 真机 Field QA 证据 — $TS"
  echo
  if [ "$OVERALL_BLOCKED" -eq 0 ]; then
    echo "**整体状态: 自动化阶段 PASS,人工清单待确认(不代表发布门禁 READY)。**"
  else
    echo "**整体状态: BLOCKED —— 见下方具体阶段。这是诚实结论,不是失败;请按「下一步人工动作」处理后重跑。**"
  fi
  echo
  printf '%s\n' "${SUMMARY_LINES[@]}"
  echo ""
  echo "---"
  echo "本次运行不构成发布门禁 READY 的证据。要把这次结果计入 Kwils 发布证据归档/审批闭环,"
  echo "把这份 SUMMARY.md 的脱敏内容粘贴进 \`/admin/media/dashboard\` 的发布证据面板"
  echo "(environment 可填 \`device-field-qa\`),经 reviewer 审批 accepted 后才计入 accepted-evidence gate。"
  echo "归档本身不等于发布批准。"
  echo ""
  echo "若已补充人工截图/文本,请复用同一目录刷新摘要:"
  echo "\`npm run ios:field-qa -- --resume $RUN_DIR_REL\`"
} > "$SUMMARY_FILE"

note "wrote $SUMMARY_FILE"

# 机器可读摘要:供后台/其他脚本消费(例如未来把这份 JSON 直接喂给 admin 归档表单),
# 不含任何 secret;UDID 只带脱敏后的掩码形式,跟 SUMMARY.md 一致。
SUMMARY_JSON_FILE="$RUN_DIR/SUMMARY.json"
CHECKLIST_JSON="$(printf '%s\n' "${CHECKLIST_JSON_ITEMS[@]}" | jq -s .)"
jq -n \
  --arg timestamp "$TS" \
  --arg runDir "$RUN_DIR_REL" \
  --argjson resumed "$([ -n "$RESUME_RUN_DIR" ] && echo true || echo false)" \
  --argjson overallBlocked "$([ "$OVERALL_BLOCKED" -eq 0 ] && echo false || echo true)" \
  --argjson deviceFound "$([ "$DEVICE_FOUND" -eq 1 ] && echo true || echo false)" \
  --arg deviceName "$DEV_NAME" \
  --arg deviceModel "$DEV_MODEL" \
  --arg deviceOS "$DEV_OS" \
  --arg deviceUdidMasked "$DEV_UDID_MASKED" \
  --arg developerModeStatus "$DEV_DEVMODE" \
  --arg pairingState "$DEV_PAIRING" \
  --arg tunnelState "$DEV_TUNNEL" \
  --arg ddiServicesAvailable "$DEV_DDI" \
  --arg buildStatus "$BUILD_STATUS" \
  --arg installStatus "$INSTALL_STATUS" \
  --arg launchStatus "$LAUNCH_STATUS" \
  --arg launchPid "${LAUNCH_PID:-}" \
  --argjson manualChecklist "$CHECKLIST_JSON" \
  --arg resumeCommand "npm run ios:field-qa -- --resume $RUN_DIR_REL" \
  '{
    timestamp: $timestamp,
    runDir: $runDir,
    resumed: $resumed,
    overallBlocked: $overallBlocked,
    device: {
      found: $deviceFound,
      name: $deviceName,
      model: $deviceModel,
      os: $deviceOS,
      udidMasked: $deviceUdidMasked,
      developerModeStatus: $developerModeStatus,
      pairingState: $pairingState,
      tunnelState: $tunnelState,
      ddiServicesAvailable: $ddiServicesAvailable
    },
    stages: {
      build: $buildStatus,
      install: $installStatus,
      launch: $launchStatus,
      launchPid: (($launchPid | select(length > 0)) // null)
    },
    manualChecklist: $manualChecklist,
    resumeCommand: $resumeCommand
  }' > "$SUMMARY_JSON_FILE"
note "wrote $SUMMARY_JSON_FILE"
note "evidence dir: $RUN_DIR"

if [ "$OPEN_SUMMARY" -eq 1 ]; then
  open "$SUMMARY_FILE" >/dev/null 2>&1 || true
  open "$EVIDENCE_DIR" >/dev/null 2>&1 || true
fi

section "RESULT"
if [ "$OVERALL_BLOCKED" -eq 0 ]; then
  note "Automated stages PASSED; manual checklist still needs human evidence + confirmation (see SUMMARY.md)."
  echo "$SUMMARY_FILE"
  exit 0
else
  note "Field QA run is BLOCKED — see $SUMMARY_FILE for exact reasons and next human actions."
  echo "$SUMMARY_FILE"
  exit 1
fi
