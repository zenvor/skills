---
name: claude-forced-proxy-egress
description: 为 Claude Desktop 与 Claude Code 部署、审计或排障“强制代理出口”。基本使用：3X-UI/Xray 把 Claude 域名经固定出口转发并阻断 UDP；进阶配置：应用显式走本机代理，LuLu 按签名只放行回环，代理挂了 Claude 断网而不直连。macOS 步骤实践过；Windows 只有未经实践、不保证可行的参考方案。仅供位于 Anthropic 支持地区的用户固定出口使用；不用于 Linux、通用节点搭建或其他应用分流。
---

# Claude 强制代理出口

进阶配置的目标：Claude 只有一条出路——本机代理 → 自建节点 → 固定出口 IP。代理不可用时 Claude 断网，不会直连暴露本地 IP；Claude 调起的子进程例外，见第 3 步。固定出口只对域名列表内的请求生效，列表外的请求同样经过自建节点，但从 VPS IP 出去（见第 1 步末尾）。

```
Claude Desktop / Claude Code
  └─ 显式代理 http://127.0.0.1:<PORT>      本机代理客户端（如 v2rayN 的 mixed 入站）
       └─ 节点协议 → VPS 上 3X-UI 入站 <INBOUND_TAG>（需开启 sniffing）
            ├─ Claude 域名 + IP 检测站, TCP → 固定出口 <EXIT_TAG>
            ├─ 同上域名, UDP          → blocked
            └─ 其他流量               → 按原有规则
LuLu：Anthropic 签名的程序只允许连 127.0.0.1，其余一律阻止
```

上图和示意图 [assets/architecture.png](assets/architecture.png)（源文件 `assets/architecture.svg`）画的都是进阶配置，可直接展示给用户；基本使用没有 LuLu 这一层。

## 适用前提

使用者须位于 [Anthropic 支持的地区](https://www.anthropic.com/supported-countries)。该政策按使用者实际所在地判断，固定出口 IP 不改变这一点；不在支持地区时，说明后停止。

## 先选配置级别

先问用户要哪一级；没有明确要求“代理挂了也不能直连”时，做基本使用即可。

| | 基本使用 | 进阶配置（在基本使用之上） |
|---|---|---|
| 要做什么 | 第 1 步：3X-UI 固定出口与分流；本机代理客户端开启系统代理或 TUN | 第 2 步：Claude Code 与 Desktop 显式走 `127.0.0.1:<PORT>`，用 `Claude (Proxy)` 启动 Desktop；第 3 步：LuLu 阻断规则；建议同时开 TUN，兜住 LuLu 管不到的子进程 |
| 效果 | 代理客户端正常运行时，Claude 走固定出口 | 代理挂了 Claude 断网，不会直连 |
| 局限 | 代理客户端退出或没有接管流量时，Claude 可能直连，暴露本地 IP | 步骤多；LuLu 仅限 macOS；Claude Code 调起的子进程不受 LuLu 规则约束，其中 `node`、`ssh` 等不读代理变量的程序，没开 TUN 时一直直连 |

UDP 阻断规则和 TCP 分流规则一起添加，属于基本使用：少了它，QUIC 流量会从 VPS IP 出去。

## 开始前确定参数

向用户确认或从现有配置读取，后文用占位符指代：

| 占位符 | 含义 | 获取方式 |
|---|---|---|
| `<PORT>` | 本机代理的 HTTP/mixed 端口 | 按用户实际使用的代理软件确定，见表下说明 |
| `<INBOUND_TAG>` | 客户端所连的服务器入站 tag | 3X-UI 入站列表或 Xray 配置 |
| `<EXIT_TAG>` | 固定出口的出站 tag | 现有出站；没有则按第 1 步新建 |
| `<EXPECTED_LOC>` | 期望的出口国家代码，如 `TW` | 用户告知 |

**确定 `<PORT>`**：不要照抄 10808，它只是 v2rayN 的默认值。

- 在代理软件的设置里找 HTTP 或 mixed（混合）端口；也可以在软件运行时用 `lsof -nP -iTCP -sTCP:LISTEN | grep -E '127\.0\.0\.1|\*:'` 查看它监听了哪些端口（允许局域网连接时显示为 `*:端口`）。不能用纯 SOCKS 端口，Claude Code 不支持 SOCKS 代理。
- 用“基本使用”第 2 项的放行检查确认，通过才算找对。
- 这个端口与 TUN 是两回事，开不开 TUN 都要按实际端口填写。软件只开了 TUN、没有本机端口时：基本使用跳过放行检查，直接做“基本使用”第 3 项的 TUN 检查，`ip` 和 `loc` 按放行检查的标准核对；进阶配置必须先在软件里开启 HTTP 或 mixed 端口。

不要在对话、文件或日志中输出节点 UUID、Reality 私钥、socks 账号密码、上游出口地址、面板路径和面板账号。截图同样要先脱敏。

## 先判断平台

- macOS：按本文步骤。进阶配置的最终结果在一台 Mac 上逐项核实过，但没有在全新 Mac 上从头演练过。基本使用只验证过 v2rayN 开 TUN 时，不指定代理的 `curl` 也走固定出口；系统代理方式、只做基本使用的设备、v2rayN 以外的代理软件都没有实测过。
- Windows：未实践，不保证可行。服务端第 1 步与参数表照用；基本使用时在代理客户端开启 TUN 或系统代理；检查命令的 Windows 写法和进阶配置的客户端部分见 [references/windows.md](references/windows.md)。不要套用本文的 macOS 命令、路径或脚本，核查不通过就如实告知用户。
- Linux 或其他：不在本 skill 范围，说明后停止。

## 新设备部署顺序

### 基本使用

1. 完成下文第 1 步（服务端）。多台设备共用，已配置过的核对规则仍在即可。
2. 安装并启动代理客户端，导入节点，确认 `127.0.0.1:<PORT>` 在监听，然后做**放行检查**：
   ```bash
   curl -s -m 15 -x http://127.0.0.1:<PORT> https://claude.ai/cdn-cgi/trace | grep -E '^(ip|loc)='
   ```
   `ip` 应为固定出口 IP，`loc` 应为 `<EXPECTED_LOC>`。不符合就回到第 1 步排查，不要继续。
3. 让代理客户端接管 Claude 的流量，二选一：
   - **TUN 模式**：Desktop 和 Claude Code 都会被接管。先运行 `route -n get 1.1.1.1 | grep interface`，确认是 `utun` 开头，否则下面的测试会直连；再运行 `curl --noproxy '*' -s -m 15 https://claude.ai/cdn-cgi/trace | grep -E '^(ip|loc)='`，结果应与放行检查相同。
   - **系统代理**：只对 Desktop 有效。`scutil --proxy` 中 `HTTPSEnable` 应为 1，`HTTPSProxy` 和 `HTTPSPort` 应指向 `127.0.0.1:<PORT>`；再用 Safari 打开 `https://claude.ai/cdn-cgi/trace`，`ip` 和 `loc` 应与放行检查相同。终端里的 Claude Code 不要依赖系统代理（[官方文档](https://code.claude.com/docs/en/network-config)只提到代理环境变量），要按第 2 步的“Claude Code”部分设置 `env`。
4. 安装并使用 Claude。只开系统代理时，安装 Claude Code 前先按下面进阶配置第 2 项 `export` 代理变量。基本使用到此完成；不要运行「验证」中的审计脚本，它按进阶配置检查，会报缺少启动器和 LuLu 规则。

### 进阶配置

1. 完成上面基本使用的第 1、2 项。
2. 安装 Claude Desktop、Claude Code。安装 Claude Code 前先在终端 `export HTTPS_PROXY=http://127.0.0.1:<PORT> HTTP_PROXY=http://127.0.0.1:<PORT>`，因为安装脚本本身还会再下载。**第 3 项完成前不要打开 Claude.app 或运行 `claude`**，否则可能直连，暴露本地 IP。
3. 配置下文第 2 步与第 3 步，建议同时开启 TUN（原因见第 3 步）。
4. 按「验证」逐项检查。

## 配置步骤

### 1. 服务端：3X-UI / Xray 路由（基本使用，必须先完成）

开始前需要具备：

- 一台已装好 3X-UI 的 VPS，以及一个客户端能连上的入站。从零搭建不在本 skill 范围。
- 一个固定出口 IP。VPS 自身 IP 就是期望出口时不用另买；否则由用户自行选购并付款。

选购出口 IP 时核对：地区等于 `<EXPECTED_LOC>`；静态且独享，住宅或机房均可，不要选轮换（rotating）住宅；支持 SOCKS5 和账号密码认证；流量与租期合适。候选平台（2026-12 查看其网站，非推荐，下单前以官网为准）：

| 平台 | 台湾静态 IP | 下单前需确认 |
|---|---|---|
| [IPRoyal](https://iproyal.com/proxies-by-location/asia/taiwan/) | 有 ISP（静态住宅），标明独享、支持 SOCKS5、不限流量 | 认证方式、退换条款；需过 KYC |
| [Geonix](https://geonix.com/isp/?country_id=3468292) | 有 ISP，标明独享固定、支持 SOCKS5、不限流量，租期 7 天起 | 退换条款 |

出站在「Outbounds」页添加，路由规则在「Routing → Routing Rules」页添加，或直接改「Xray Configs → Advanced」的 JSON。修改前先复制当前 Advanced JSON 备份。

截图取自 3X-UI v3.11.0，其他版本界面可能不同。图中 `in-443-tcp` 对应 `<INBOUND_TAG>`，`exit-tw` 对应 `<EXIT_TAG>`。讲解时把对应截图展示给用户。

**不要在「Routing → Basic Routing」页修改或保存 Claude 规则**，可能改写 UDP 阻断规则。下图是配置正确时该页的样子：**Block Domains** 里的 Claude 域名来自 UDP 阻断规则，不是整体封禁，TCP 仍走固定出口，不要删除：

![反例：不要在 Basic Routing 页修改 Block Domains](assets/3xui-basic-routing-do-not-edit.png)

1. 确认 `<INBOUND_TAG>` 入站开启 sniffing，`destOverride` 含 `http`、`tls`、`quic`，否则无法按域名匹配。同时确认 `outbounds` 中有 tag 为 `blocked` 的 `blackhole` 出站，UDP 阻断规则依赖它；没有则新增，名称不同则同步改规则里的 `outboundTag`。
2. 若没有固定出口，在 `outbounds` 新增。以 socks 上游为例（凭据由用户在面板里填写，不经对话传递）：
   ```json
   {"tag": "<EXIT_TAG>", "protocol": "socks",
    "settings": {"servers": [{"address": "<EXIT_HOST>", "port": <EXIT_PORT>, "users": [{"user": "<EXIT_USER>", "pass": "<EXIT_PASS>"}]}]}}
   ```
   若 VPS 自身 IP 就是期望出口，可省略本步，`<EXIT_TAG>` 用 `direct`。

   ![Outbounds 页：direct、blocked 和 socks 固定出口](assets/3xui-outbounds.png)
3. 在 `routing.rules` 中，排在 `geoip:private`、bittorrent 阻断规则之后、其他分流规则之前，加入 [references/xray-routing-rules.json](references/xray-routing-rules.json) 中的两条规则，替换占位符。UDP 阻断必须在 TCP 规则前面，用于阻止 QUIC/HTTP3 绕过。若有多个入站供客户端使用（如另有 CDN 节点），把它们的 tag 都写进 `inboundTag`。完成后应如第 4、5 行，UDP 在前、TCP 在后：

   ![Routing Rules 页：UDP 走 blocked，TCP 走固定出口](assets/3xui-routing-rules.png)
4. 保存。v3.11.0 上改出站名后实测保存即生效；若下一步仍是旧结果，再重启 Xray 或面板（会短暂断网）。以后改出站名时，保存前确认路由规则的 `outboundTag` 已同步（v3.11.0 会自动同步），否则 Claude 会断网。
5. 在「Routing → Route Tester」核对（只查询路由，不发流量）：域名填 `claude.ai`、端口 443、Inbound 选 `<INBOUND_TAG>`，TCP 应命中 `<EXIT_TAG>`，UDP 应命中 `blocked`。不选 Inbound 会显示 `No routing rule matched`，不代表规则有误。

   ![Route Tester：上为 TCP 命中固定出口，下为 UDP 命中 blocked](assets/3xui-route-tester.png)

域名列表的四个 IP 信誉站（scamalytics、ipinfo、ipqualityscore、abuseipdb）也走同一出口，让检测结果与 Claude 看到的 IP 一致。出现未覆盖的新 Anthropic 域名时，同时加入两条规则，保存后用 Route Tester 核对。

**列表外的域名不走固定出口。** Claude 还会访问一些第三方域名，例如 `storage.googleapis.com`、`github.com`、登录时的 `hcaptcha.com`，清单见[官方文档](https://code.claude.com/docs/en/network-config)。没有其他分流规则时，它们从 VPS IP 出去，能正常访问，也不会暴露本地 IP。其他网站也在用这些域名，默认不加入，是否加入由用户决定。

### 2. 客户端：让 Claude 显式走代理（进阶）

**Claude Desktop**：从访达或 Dock 打开的应用拿不到终端里的代理变量，系统代理又取决于代理客户端设置，所以用启动器显式传 `--proxy-server`。创建 `~/Applications/Claude (Proxy).app`：

```bash
mkdir -p ~/Applications
osacompile -o ~/Applications/"Claude (Proxy).app" \
  -e 'do shell script "open -a Claude --args --proxy-server=http://127.0.0.1:<PORT>"'
```

以后都用它打开 Claude Desktop。它在用户目录的 `~/Applications`，不是系统的 `/Applications`：

![Claude (Proxy) 启动器](assets/claude-proxy-launcher.png)

可选：换成上图带角标的图标，便于和原版区分。改动资源会使签名失效，需重新做 ad-hoc 签名：

```bash
cp ~/.claude/skills/claude-forced-proxy-egress/assets/icons/claude-proxy.icns ~/Applications/"Claude (Proxy).app"/Contents/Resources/applet.icns
codesign --force --deep -s - ~/Applications/"Claude (Proxy).app"
codesign --verify --deep ~/Applications/"Claude (Proxy).app"
```

**可选：状态栏图标。** 用 [Hammerspoon](https://www.hammerspoon.org/)（由用户自行安装）在菜单栏显示代理状态，每 5 秒检查一次端口。代理运行时，点击可启动或切换到经代理的 Claude Desktop，Option+点击检查更新，确认后把安装包下载到 `~/Downloads` 并打开；代理未运行时图标变淡，点击只提示、不启动：

![状态栏图标：左为代理运行中，右为代理未运行](assets/claude-proxy-menubar.png)

先确认 `~/.hammerspoon` 中没有同名文件，再安装 [scripts/claude-proxy.lua](scripts/claude-proxy.lua) 和图标：

```bash
S=~/.claude/skills/claude-forced-proxy-egress
mkdir -p ~/.hammerspoon/claude-proxy-icons
cp -n "$S/assets/icons/up.png" "$S/assets/icons/down.png" ~/.hammerspoon/claude-proxy-icons/
cp -n "$S/scripts/claude-proxy.lua" ~/.hammerspoon/
```

`<PORT>` 不是 10808 时，修改脚本开头的 `PROXY_PORT`。然后在 `~/.hammerspoon/init.lua` 末尾加一行 `require("claude-proxy")`，保留原有内容，再从 Hammerspoon 菜单选 Reload Config。

要点：
- 参数只在 Claude 未运行时生效。Claude 已开着时先完全退出（Cmd+Q）再打开；此时点启动器或状态栏图标都只会切换过去，不会补上参数。
- 可选，看用户习惯：把 Dock 和登录项里的 Claude 换成启动器。不换的话，直接点 Claude.app 时若系统代理未开启，会被 LuLu 拦成断网。
- 地址写 `127.0.0.1`，不要写 `localhost`，避免解析到 `::1` 而不匹配 LuLu 规则。

**Claude Code**：在 `~/.claude/settings.json` 的 `env` 中合并以下键，保留文件中已有内容：

```json
"HTTPS_PROXY": "http://127.0.0.1:<PORT>", "HTTP_PROXY": "http://127.0.0.1:<PORT>",
"https_proxy": "http://127.0.0.1:<PORT>", "http_proxy": "http://127.0.0.1:<PORT>",
"NO_PROXY": "localhost,127.0.0.1,::1", "no_proxy": "localhost,127.0.0.1,::1"
```

修改后需重开会话才生效。这只管终端里的 Claude Code；Desktop 内置的 Claude Code 会话使用 Desktop 传入的代理地址（实测不读该文件的代理变量），由上面的启动器保证。

### 3. 客户端：LuLu 门卫（进阶）

LuLu 的安装、系统扩展与网络过滤授权需要用户在“系统设置”里亲自批准，不要代为修改系统安全设置。

在 LuLu「规则 → 新增规则」为以下三个签名各建两条规则：先“允许 `127.0.0.1` 任意端口”，再“阻止 任意地址 任意端口”。

| 签名 ID（团队 Q6L2SF6YDW） | 新增规则时选择的程序 |
|---|---|
| `com.anthropic.claudefordesktop` | `/Applications/Claude.app` |
| `com.anthropic.claudefordesktop.helper` | `/Applications/Claude.app/Contents/Frameworks/Claude Helper.app`（GPU/Plugin/Renderer 等 helper 共用此签名，一组规则覆盖全部） |
| `com.anthropic.claude-code` | `~/.local/share/claude/versions/<当前版本>`（`readlink ~/.local/bin/claude` 可查）。Desktop 内置的 `~/Library/Application Support/Claude/claude-code/<版本>/<哈希>/claude.app` 也是这个签名，同一组规则即可覆盖 |

配置完成后，在规则窗口右上角过滤 `anthropic`，应看到三组规则（LuLu 4.5.7）。`2.1.327` 就是 Claude Code，LuLu 显示的是建规则时的版本文件名，升级后可能仍是旧版本号；其下的 `127.0.0.1:10808` 是多余的旧规则，不需要照建：

![LuLu 规则：三个 Anthropic 签名各自允许 127.0.0.1、阻止任意地址](assets/lulu-claude-rules.png)

已核实的行为：
- LuLu 规则的键是“签名 ID:签名者”，不是路径，所以 Claude 升级后规则仍有效，不用重建。
- 例外：Anthropic 更换签名，或新增签名不同的程序时，现有规则不会命中，可能直连。审计脚本不核对主程序的签名是否变化，大版本升级后用下面的命令核对，结果应与上表一致：
  ```bash
  for f in "$(readlink ~/.local/bin/claude)" /Applications/Claude.app "/Applications/Claude.app/Contents/Frameworks/Claude Helper.app"; do codesign -dv "$f" 2>&1 | grep -E '^(Identifier|TeamIdentifier)='; done
  ```
- 同一程序下，指定地址的规则优先于“任意地址”规则，因此回环放行、其余阻止。
- 手动建立的规则优先于 LuLu 的 `allowInstalled` 和 `passiveMode` 偏好，这两项开着时阻止规则照样生效。

**LuLu 管不到的部分**（向用户说明，是否另加规则由用户决定，不要擅自改成全局阻止）：
- Claude Code 通过 Bash 或 MCP 调起的子进程，签名不同，是否走代理取决于程序自己（实测）：
  - 读取代理变量的，如 `curl`、`git`（HTTPS）、Python `urllib`：走代理；代理挂了连接失败，不会直连。
  - 不读取代理变量的，如 `node` 的 `fetch`（v24 默认如此，设 `NODE_USE_ENV_PROXY=1` 后会读取）：没开 TUN 时一直直连。`ssh` 同样不使用这些变量（未实测）。
- Claude.app 内的辅助程序，如 `Contents/Helpers/` 下的程序、内置的 `github-mcp-server`、自动更新组件 `ShipIt`。审计脚本会列出没有规则的程序；没有规则不等于会联网。
- LuLu 的 `allowApple` 偏好为真时，Apple 签名的进程自动放行；`passiveMode` 为真时，没有规则的程序静默放行。用 `plutil -p /Library/Objective-See/LuLu/preferences.plist` 查看。

**建议同时开启 TUN**：代理客户端运行时，TUN 会接管上述程序的流量，不依赖代理变量。它不能代替 LuLu：客户端一停 TUN 就失效，不读代理变量的程序会恢复直连。

## 日常维护

### 开机与日常使用

重启后先启动代理客户端并确认端口在监听，再打开 Claude。LuLu 必须开机启动，否则拦不住直连。代理客户端和 Hammerspoon（用状态栏图标时）是否开机启动看用户习惯；代理客户端没启动时 Claude 会断网。

### 更换代理软件或端口

以下步骤按现有配置整理，未完整执行过。切换期间 Claude 会断网，先向用户说明。

1. 在新软件中导入节点，按“确定 `<PORT>`”找到新端口，放行检查通过后再继续。旧软件开着 TUN 或系统代理的，关掉并改由新软件接管，再按“基本使用”第 3 项确认。只做基本使用、也没设过 `env` 代理变量的，到这里就完成了。
2. 把以下位置的旧端口改成新端口：
   - 启动器：用新端口重新执行「配置步骤」第 2 步中的 `osacompile` 命令。换过的图标会保留，但签名会失效，需重新执行 `codesign --force --deep -s -`（实测）。
   - `~/.claude/settings.json` 的 `env`：`HTTPS_PROXY`、`HTTP_PROXY` 及其小写形式，共四个。
   - 状态栏图标：`~/.hammerspoon/claude-proxy.lua` 开头的 `PROXY_PORT`，改完 Reload Config。
3. 完全退出 Claude 后用启动器重开，终端里的 Claude Code 重开会话，再用新端口运行审计脚本。

LuLu 规则允许的是 `127.0.0.1` 任意端口，不用改。

### 更换固定出口

以下步骤按现有配置整理，未实际执行过，每步确认结果后再继续。

1. 在「Outbounds」页编辑 `<EXIT_TAG>`，只改地址、端口和账号密码（由用户填写），tag 不变，路由规则就不用动。
2. 保存（Claude 可能短暂断网），选 HTTP 模式点 Check，确认 Country 是期望地区。
3. 重做放行检查，确认 `ip` 已变成新出口。出口国家变了的话，`<EXPECTED_LOC>` 也随之更新。

### 退回基本使用

以下步骤按现有配置整理，未实际执行过，每步确认结果后再继续。

退回后代理挂了会直连，先向用户说明并取得同意。先确认 TUN 或系统代理已开启，再依次：

1. 用户在 LuLu 中删除三个 Anthropic 签名的规则。必须先做这一步：规则还在时去掉代理变量，Claude Code 会断网。LuLu 本身是否卸载由用户决定。
2. 删除 `~/.claude/settings.json` 的 `env` 中六个代理变量，保留其他内容。只用系统代理、不开 TUN 时保留这些变量，终端里的 Claude Code 需要它们。
3. 完全退出 Claude，把 `~/Applications/Claude (Proxy).app` 移到废纸篓；Dock 和登录项换过的，换回 `/Applications/Claude.app`。
4. 装过状态栏图标的，从 `~/.hammerspoon/init.lua` 删掉 `require("claude-proxy")` 一行，把 `claude-proxy.lua` 和 `claude-proxy-icons` 移到废纸篓，再 Reload Config。

服务端路由不用动。完成后按“基本使用”第 3 项确认流量已被接管；放行检查指定了代理端口，不能证明这一点。

## 验证

以下针对进阶配置。运行只读审计脚本（不修改任何配置）：

```bash
bash ~/.claude/skills/claude-forced-proxy-egress/scripts/check.sh <PORT> <EXPECTED_LOC>
```

skill 装在其他目录时，本文命令中的路径都要相应替换。

`[FAIL]` 需要处理；`[WARN]` 按其说明判断。脚本只比对出口国家，还要人工确认出口 IP 就是固定出口的 IP。

**不做断网测试**，退出代理客户端会切断当前 Claude 会话。“代理挂了不直连”由两点证明：应用只配置了回环代理，且 LuLu 在拦截 Claude 的非回环连接。Claude 平时就会尝试直连本地 DNS（如路由器 `:53`），被 LuLu 拦下后记入日志，审计脚本会列出最近一条。近期没有记录只说明没有触发，不是失败，可让 Claude 正常使用一段时间后再查。

不要用 `claude --settings` 覆盖 `HTTPS_PROXY` 来模拟代理宕机：实测请求仍然成功，很可能是因为小写的 `https_proxy` 优先（未复测）。

服务端核查：在已登录面板的浏览器标签页中执行 `fetch('<面板根路径>/panel/api/server/getConfigJson')`（v3.10.3、v3.11.0 实测可用），读取 `obj.inbounds[].sniffing`、`obj.routing.rules`、`obj.outbounds`，输出前脱敏 `address`、`user`、`pass`、`id`、`privateKey`。

## 排障

- 基本使用下 Claude 没走固定出口：确认代理客户端在运行，先做放行检查确认节点和分流正常，再按“基本使用”第 3 项确认流量已被接管。
- 进阶配置下 Claude Desktop 全部断网：先确认代理客户端已启动、端口在监听（刚开机时先查这个），再确认是从启动器打开的（`ps -axo args= | grep '^/Applications/Claude.app/Contents/MacOS/Claude'` 应含 `--proxy-server`）。断网是设计行为，不要通过放宽 LuLu 解决。
- 终端里的 Claude Code 断网但 Desktop 正常：检查 `~/.claude/settings.json` 的 `env`，以及 shell 中是否有覆盖它的 `HTTPS_PROXY` 或 `https_proxy`。
- Desktop 与 Claude Code 同时断网，但本机代理访问其他网站正常：多半是固定出口失效，检查是否到期、账号密码是否变更。在「Outbounds」页右上角选 **HTTP** 模式，再点该出站的 Check，正常时会显示出口地区和延迟。不要用默认的 TCP 模式，它通过也不足以证明账号密码有效。规则不会自动改走 VPS IP，续费或更换出口后恢复。

  ![HTTP 模式 Check 正常结果：Country 为 Taiwan，Latency 有延迟值](assets/3xui-outbound-check-http.png)
- 出口国家不对：检查服务端规则顺序、入站 sniffing、`<EXIT_TAG>` 上游是否可用，以及域名是否被更靠前的规则抢先匹配。
- 代理客户端是 v2rayN 时，排障另见 skill `macos-v2rayn-troubleshooting`（若已安装）。排查期间不要退出代理客户端，否则会切断当前 Claude 会话自己的网络。
