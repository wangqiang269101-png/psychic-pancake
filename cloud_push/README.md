# 每日利润云端推送（GitHub Actions）

本目录提供**不依赖本机前台操作**的利润播报方案：由 GitHub Actions 全天约每 1.5 小时检查一次（北京时间 00:00–22:30），数据更新后自动推送企业微信（文本 + 图片）。

调度（UTC cron，对应北京时间）：

- `0 1,4,7,10,13,16,19,22 * * *` → 北京 00:00 / 03:00 / 06:00 / 09:00 / 12:00 / 15:00 / 18:00 / 21:00
- `30 2,5,8,11,14,17,20,23 * * *` → 北京 01:30 / 04:30 / 07:30 / 10:30 / 13:30 / 16:30 / 19:30 / 22:30

## 能力说明

- 数据抓取：`powerbi_scrape`（Playwright + `POWERBI_STORAGE_STATE_B64`），含区域与城市下钻
- 去重：数据指纹不变则 `skip`（不算失败）
- 失败告警：硬失败会向企业微信发送根因摘要（认证失效 / 字段解析 / 发送失败等）
- Keepalive：每周仓库活动 + 本机 monitor 自动 re-enable，避免 `disabled_inactivity` 静默停推

## 必填 Secrets

- `WECOM_WEBHOOK`：企业微信机器人 webhook
- `POWERBI_STORAGE_STATE_B64`：Playwright storage state（cookies）的 base64
- `PROFIT_DATA_JSON_URL`：可选备用 HTTP JSON

**禁止**把上述 Secret 写入仓库文件或提交到 git。

## 本机无头刷新 Cookie（推荐）

前置：Chrome **已登录** Power BI（不必把窗口弹到前台；后台有有效会话即可）。

```bash
# 从 Chrome Cookie DB 无头导出并更新 GitHub Secret，再本地 headless 验证抓取
./scripts/refresh_powerbi_secret_headless.sh
```

旧版带 GUI 轮询的脚本仅作兼容，日常请用 headless 版本，避免抢占桌面。

## 本机监控（防再停推）

```bash
# 检查 workflow 是否被 disabled_inactivity；若是则自动 enable 并告警
# 可选：AUTO_REFRESH_COOKIE=1 时顺带无头刷新 Cookie
./scripts/monitor_profit_push.sh
```

建议用 launchd 每 6 小时跑一次（本机开机时生效）。安装示例：

```bash
SUPPORT="$HOME/Library/Application Support/profit-push"
cp "$SUPPORT/github-cloud/scripts/com.wangyongqiang.profit-push-monitor.plist" \
  "$HOME/Library/LaunchAgents/"
launchctl unload "$HOME/Library/LaunchAgents/com.wangyongqiang.profit-push-monitor.plist" 2>/dev/null || true
launchctl load "$HOME/Library/LaunchAgents/com.wangyongqiang.profit-push-monitor.plist"
```

## 手动触发真实推送

```bash
gh workflow run daily-profit-push.yml -R wangqiang269101-png/psychic-pancake \
  -f source_mode=powerbi_scrape -f dry_run=false
```

成功日志应出现 `"event": "sent_ok"`（或指纹未变时的 `"event": "skip"`）。`sample` 数据源在云端被禁止。

## 故障排查

| 现象 | 处理 |
| --- | --- |
| workflow `disabled_inactivity` | `gh api -X PUT repos/<owner>/<repo>/actions/workflows/<id>/enable`；确认 keepalive / 本机 monitor 在跑 |
| 认证 / Cookie 过期 | 本机 Chrome 保持 Power BI 登录后执行 `refresh_powerbi_secret_headless.sh` |
| `权责总利润(万) (Blank)` | 报表当日 KPI 尚未刷新，属间歇性；硬失败会告警，下个 schedule 重试 |
| 指纹 skip | 数据未变，属正常去重，不是停推 |
| 城市数 = 0 | 检查矩阵字段别名（`总利润(万)` / `权责总利润(万)`）与 `REQUIRE_CITY_DETAILS` |

## 本地验证（headless）

```bash
python3 -m pip install -r cloud_push/requirements.txt
python3 -m playwright install chromium
export POWERBI_STORAGE_STATE_B64="$(cat "$HOME/Library/Application Support/profit-push/powerbi_storage_state.b64")"
export PLAYWRIGHT_BROWSERS_PATH="$HOME/Library/Caches/ms-playwright"
python3 - <<'PY'
from cloud_push.powerbi_scraper import scrape_powerbi_payload
rows = scrape_powerbi_payload(
  "https://app.powerbi.com/reportEmbed?reportId=aa5bfe1a-b218-4be5-83e3-ce61bfd8d6c2&autoAuth=true&ctid=7c792a97-2300-4444-aa97-172fed9b0501"
)
print("rows", len(rows))
PY
```
