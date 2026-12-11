#!/bin/zsh
# Headless refresh of POWERBI_STORAGE_STATE_B64 from local Chrome cookie DB.
# Does NOT open/activate any browser window.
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
CLOUD="$ROOT/cloud_push"
URL="${POWERBI_REPORT_URL:-https://app.powerbi.com/reportEmbed?reportId=aa5bfe1a-b218-4be5-83e3-ce61bfd8d6c2&autoAuth=true&ctid=7c792a97-2300-4444-aa97-172fed9b0501}"
SUPPORT_DIR="${PROFIT_PUSH_SUPPORT_DIR:-$HOME/Library/Application Support/profit-push}"
export PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-$HOME/Library/Caches/ms-playwright}"

"$GH" auth status >/dev/null

python3 - <<PY
import base64, json, os, subprocess, sys
from pathlib import Path

REPO = ${(q)REPO}
GH = ${(q)GH}
CLOUD = Path(${(q)CLOUD})
URL = ${(q)URL}
SUPPORT = Path(${(q)SUPPORT_DIR})
SUPPORT.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(CLOUD))
from powerbi_scraper import load_browser_cookies, scrape_powerbi_payload

cookies = load_browser_cookies()
state = {"cookies": cookies, "origins": []}
b64 = base64.b64encode(json.dumps(state, ensure_ascii=False, separators=(",", ":")).encode()).decode()
print(f"cookies={len(cookies)} b64_len={len(b64)}")
if len(b64) > 60000:
    raise SystemExit("Cookie 导出过大")

(SUPPORT / "powerbi_storage_state.json").write_text(json.dumps(state, ensure_ascii=False), encoding="utf-8")
(SUPPORT / "powerbi_storage_state.b64").write_text(b64, encoding="utf-8")
tmp = Path("/tmp/powerbi_state_refresh.b64")
tmp.write_text(b64, encoding="utf-8")
with tmp.open("rb") as fh:
    subprocess.run([GH, "secret", "set", "POWERBI_STORAGE_STATE_B64", "--repo", REPO], stdin=fh, check=True)
tmp.unlink(missing_ok=True)

os.environ["POWERBI_STORAGE_STATE_B64"] = b64
os.environ.pop("GITHUB_ACTIONS", None)
rows = scrape_powerbi_payload(URL)
company = next(r for r in rows if r.get("类型") == "公司")
regions = sum(1 for r in rows if r.get("类型") == "区域")
cities = sum(1 for r in rows if r.get("类型") == "城市")
print(f"local_verify date={company.get('日期')} regions={regions} cities={cities}")
if regions <= 0 or cities <= 0:
    raise SystemExit("抓取结果异常：区域/城市为空")
PY

echo "Done (headless). Secret updated for ${REPO}."
