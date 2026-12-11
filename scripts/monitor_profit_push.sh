#!/bin/zsh
# Headless watchdog: re-enable disabled workflows + stale/failure alerts.
# Optional cookie refresh only when workflow was disabled or runs are stale/failing.
# Safe for launchd — no GUI / no Chrome activate.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GH="${GH_BIN:-}"
if [[ -z "$GH" ]]; then
  if command -v gh >/dev/null 2>&1; then
    GH="$(command -v gh)"
  elif [[ -x "/Users/wangyongqiang/Desktop/营收管理/.tools/gh_2.96.0_macOS_arm64/bin/gh" ]]; then
    GH="/Users/wangyongqiang/Desktop/营收管理/.tools/gh_2.96.0_macOS_arm64/bin/gh"
  else
    echo "缺少 gh" >&2
    exit 1
  fi
fi
REPO="${GITHUB_REPO:-wangqiang269101-png/psychic-pancake}"
WF_PATH=".github/workflows/daily-profit-push.yml"
SUPPORT="${PROFIT_PUSH_SUPPORT_DIR:-$HOME/Library/Application Support/profit-push}"
LOG_DIR="$SUPPORT/logs"
mkdir -p "$LOG_DIR"
LOG_FILE="$LOG_DIR/monitor.log"
STALE_HOURS="${STALE_PUSH_HOURS:-36}"
NEED_REFRESH=0

exec >>"$LOG_FILE" 2>&1
echo "---- $(date '+%Y-%m-%d %H:%M:%S %z') monitor start ----"

"$GH" auth status >/dev/null

WF_ID=$("$GH" api "repos/${REPO}/actions/workflows" --jq ".workflows[] | select(.path==\"${WF_PATH}\") | .id")
STATE=$("$GH" api "repos/${REPO}/actions/workflows/${WF_ID}" --jq .state)
echo "workflow_id=${WF_ID} state=${STATE}"

alert() {
  local msg="$1"
  local webhook="${WECOM_WEBHOOK:-}"
  if [[ -z "$webhook" && -f "$SUPPORT/config.json" ]]; then
    webhook=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("wecom_webhook") or "")' "$SUPPORT/config.json" 2>/dev/null || true)
  fi
  if [[ -z "$webhook" ]]; then
    echo "alert_skipped_no_webhook"
    return 0
  fi
  python3 - "$webhook" "$msg" <<'PY'
import json, sys, urllib.request
webhook, msg = sys.argv[1], sys.argv[2]
content = f"## 利润推送监控告警\n> {msg}"
body = json.dumps({"msgtype": "markdown", "markdown": {"content": content}}, ensure_ascii=False).encode()
req = urllib.request.Request(webhook, data=body, headers={"Content-Type": "application/json"}, method="POST")
with urllib.request.urlopen(req, timeout=20) as resp:
    print("alert_sent", resp.read().decode()[:120])
PY
}

if [[ "$STATE" != "active" ]]; then
  "$GH" api -X PUT "repos/${REPO}/actions/workflows/${WF_ID}/enable" >/dev/null
  echo "re-enabled=1"
  NEED_REFRESH=1
  alert "检测到 Daily Profit Push 为 ${STATE}，已自动重新 enable（常见于 disabled_inactivity）。"
fi

LAST=$("$GH" run list --repo "$REPO" --workflow daily-profit-push.yml --limit 5 \
  --json databaseId,conclusion,createdAt,status,url,event)
echo "recent_runs_count=$(print -r -- "$LAST" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')"

python3 - "$LAST" "$STALE_HOURS" <<'PY'
import json, sys, datetime as dt
runs = json.loads(sys.argv[1] or "[]")
stale_h = float(sys.argv[2])
now = dt.datetime.now(dt.timezone.utc)
if not runs:
    flags = {"stale": True, "age_h": None, "recent_failures": 0, "latest_url": "", "latest_conclusion": None}
else:
    latest = runs[0]
    created = dt.datetime.fromisoformat(latest["createdAt"].replace("Z", "+00:00"))
    age_h = (now - created).total_seconds() / 3600
    flags = {
        "stale": age_h > stale_h,
        "age_h": round(age_h, 2),
        "latest_conclusion": latest.get("conclusion"),
        "latest_url": latest.get("url") or "",
        "recent_failures": sum(1 for r in runs if r.get("conclusion") == "failure"),
    }
open("/tmp/profit_monitor_flags.json", "w").write(json.dumps(flags, ensure_ascii=False))
print(json.dumps(flags, ensure_ascii=False))
PY

FLAGS=$(cat /tmp/profit_monitor_flags.json)

if print -r -- "$FLAGS" | python3 -c 'import json,sys; raise SystemExit(0 if json.load(sys.stdin).get("stale") else 1)'; then
  AGE=$(print -r -- "$FLAGS" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("age_h"))')
  URL=$(print -r -- "$FLAGS" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("latest_url",""))')
  NEED_REFRESH=1
  alert "超过 ${STALE_HOURS}h 无新的 Daily Profit Push 运行（age=${AGE}h）。最近: ${URL}"
fi

if print -r -- "$FLAGS" | python3 -c 'import json,sys; raise SystemExit(0 if json.load(sys.stdin).get("recent_failures",0)>=3 else 1)'; then
  NEED_REFRESH=1
  alert "最近 5 次 run 失败偏多，请检查认证/字段/企微。${FLAGS}"
fi

if [[ "$NEED_REFRESH" == "1" && -x "$ROOT/scripts/refresh_powerbi_secret_headless.sh" ]]; then
  if AUTO_REFRESH_COOKIE=0 "$ROOT/scripts/refresh_powerbi_secret_headless.sh"; then
    echo "cookie_refresh=ok"
  else
    echo "cookie_refresh=failed"
    alert "无头刷新 Power BI Cookie 失败：请在本机 Chrome 保持已登录 Power BI（无需前置窗口），再重试 scripts/refresh_powerbi_secret_headless.sh"
  fi
fi

echo "monitor_done"
