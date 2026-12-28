#!/bin/bash
# 只读审计：不修改任何配置。用法：check.sh PORT [EXPECTED_LOC]
PORT="${1:?用法：check.sh PORT [EXPECTED_LOC]，PORT 为代理软件的本机 HTTP/mixed 端口}"
EXPECTED="${2:-}"
ok()   { echo "[OK]   $*"; }
bad()  { echo "[FAIL] $*"; }
warn() { echo "[WARN] $*"; }

LAUNCHER="$HOME/Applications/Claude (Proxy).app/Contents/Resources/Scripts/main.scpt"
if [ -f "$LAUNCHER" ]; then
  src=$(osadecompile "$LAUNCHER" 2>/dev/null)
  if echo "$src" | grep -q -- "--proxy-server=http://127.0.0.1:$PORT"; then ok "启动器参数正确"; else bad "启动器内容不符：$src"; fi
else
  bad "未找到启动器 ~/Applications/Claude (Proxy).app"
fi

main=$(ps -axo args= | grep '^/Applications/Claude.app/Contents/MacOS/Claude' | head -1)
if [ -n "$main" ]; then
  if echo "$main" | grep -q -- "--proxy-server=http://127.0.0.1:$PORT"; then ok "运行中的 Claude Desktop 带代理参数"
  else warn "运行中的 Claude Desktop 未带代理参数，需退出后用启动器重开"; fi
fi

if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  ok "127.0.0.1:$PORT 在监听（$(lsof -nP -iTCP:"$PORT" -sTCP:LISTEN | awk 'NR==2{print $1}')）"
else
  bad "127.0.0.1:$PORT 没有监听"
fi

SETTINGS="$HOME/.claude/settings.json"
if [ -f "$SETTINGS" ]; then
  python3 - "$SETTINGS" "$PORT" <<'PY'
import json, sys
env = json.load(open(sys.argv[1])).get("env", {})
want = f"http://127.0.0.1:{sys.argv[2]}"
miss = [k for k in ("HTTPS_PROXY", "HTTP_PROXY", "https_proxy", "http_proxy") if env.get(k) != want]
print("[OK]   Claude Code 代理变量正确" if not miss else f"[FAIL] Claude Code 代理变量缺失或不符：{', '.join(miss)}")
PY
else
  bad "未找到 ~/.claude/settings.json"
fi

if systemextensionsctl list 2>/dev/null | grep -q 'com.objective-see.lulu.extension.*\[activated enabled\]'; then ok "LuLu 网络扩展已启用"
else bad "LuLu 网络扩展未处于 activated enabled"; fi

RULES=/Library/Objective-See/LuLu/rules.plist
if [ -r "$RULES" ]; then
  python3 - "$RULES" <<'PY2'
import plistlib, sys
p = plistlib.load(open(sys.argv[1], "rb"))
objs = p["$objects"]
def walk(o):
    o = objs[o.data] if isinstance(o, plistlib.UID) else o
    if isinstance(o, dict) and "NS.keys" in o:
        return {walk(k): walk(v) for k, v in zip(o["NS.keys"], o["NS.objects"])}
    if isinstance(o, dict) and "NS.objects" in o:
        return [walk(v) for v in o["NS.objects"]]
    if isinstance(o, dict):
        return {k: walk(v) for k, v in o.items() if k != "$class"}
    return o
root = walk(p["$top"]["root"])
team = ":Developer ID Application: Anthropic PBC (Q6L2SF6YDW)"
for sid in ("com.anthropic.claudefordesktop", "com.anthropic.claudefordesktop.helper", "com.anthropic.claude-code"):
    item = root.get(sid + team)
    rules = item.get("rules", []) if isinstance(item, dict) else []
    live = [r for r in rules if r.get("isDisabled") in (0, None, "$null")]
    allow = any(r.get("endpointAddr") == "127.0.0.1" and r.get("action") == 1 for r in live)
    block = any(r.get("endpointAddr") == "*" and r.get("endpointPort") == "*" and r.get("action") == 0 for r in live)
    desc = ", ".join(f'{r.get("endpointAddr")}:{r.get("endpointPort")}={"允许" if r.get("action") == 1 else "阻止"}' for r in live)
    tag = "[OK]  " if allow and block else "[FAIL]"
    print(f"{tag} LuLu {sid}: {desc or '无规则'}")
import glob, os, subprocess
app = "/Applications/Claude.app/Contents/"
miss = []
for f in sorted(glob.glob(app + "Helpers/*")) + [app + "Frameworks/Squirrel.framework/Resources/ShipIt", app + "Resources/app.asar.unpacked/resources/github-mcp/github-mcp-server"]:
    info = subprocess.run(["codesign", "-dv", f], capture_output=True, text=True).stderr
    sid = next((l.split("=", 1)[1] for l in info.splitlines() if l.startswith("Identifier=")), None)
    if sid and not any(str(k).startswith(sid + ":") for k in root):
        miss.append(os.path.basename(f))
if miss:
    print(f"[WARN] {len(miss)} 个 Claude 辅助程序没有 LuLu 规则（不等于会联网）：{', '.join(miss)}")
PY2
  prefs=$(plutil -p /Library/Objective-See/LuLu/preferences.plist 2>/dev/null)
  echo "$prefs" | grep -q '"disabled" => true' && bad "LuLu 已被禁用"
  echo "$prefs" | grep -q '"passiveMode" => true' && warn "LuLu 被动模式：无规则的程序静默放行"
  echo "$prefs" | grep -q '"allowApple" => true' && warn "LuLu 自动放行 Apple 签名进程"
else
  bad "无法读取 LuLu 规则（未安装或无权限）"
fi

blocks=$(log show --last 6h --style compact --predicate 'subsystem == "com.objective-see.lulu"' 2>/dev/null \
  | grep -E 'blocked .*(Claude\.app|/claude/versions/|claude-code/)' )
if [ -n "$blocks" ]; then
  ok "近 6 小时 LuLu 拦截 Claude 非回环连接 $(echo "$blocks" | wc -l | tr -d ' ') 次，最近一条："
  echo "$blocks" | tail -1 | sed -E 's/.*(blocked [^(]*).*/       \1/'
else
  warn "近 6 小时没有 LuLu 拦截 Claude 的日志（可能只是未触发）"
fi

trace=$(curl -s -m 15 -x "http://127.0.0.1:$PORT" https://claude.ai/cdn-cgi/trace)
loc=$(echo "$trace" | sed -n 's/^loc=//p')
ip=$(echo "$trace" | sed -n 's/^ip=//p')
if [ -z "$loc" ]; then bad "经代理访问 claude.ai 失败"
elif [ -n "$EXPECTED" ] && [ "$loc" != "$EXPECTED" ]; then bad "出口 $ip ($loc)，期望 $EXPECTED"
else ok "出口 $ip ($loc)"; fi

if route -n get 1.1.1.1 2>/dev/null | grep -q 'interface: utun'; then
  tloc=$(curl --noproxy '*' -s -m 15 https://claude.ai/cdn-cgi/trace | sed -n 's/^loc=//p')
  if [ -z "$tloc" ]; then warn "TUN 已接管默认路由，但不指定代理时访问 claude.ai 失败"
  elif [ -n "$loc" ] && [ "$tloc" != "$loc" ]; then warn "TUN 出口为 $tloc，与代理端口出口 $loc 不一致"
  else ok "TUN 生效，不指定代理时出口也是 $tloc"; fi
else
  warn "默认路由未经过 TUN：node、ssh 等不读代理变量的子进程会直连（已跳过直连测试）"
fi
