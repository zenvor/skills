# Windows：仅供参考的方案

**本文件未经实践，不保证可行。** 这里只有按 macOS 做法推出的思路和候选工具；用哪个、怎么配置，由 Windows 设备上的 agent 根据实际环境决定并逐项核查。任何一项不通过，就如实告诉用户这条路走不通，不要为了“完成”而放宽要求。

服务端（3X-UI 路由）与平台无关，先照 SKILL.md 第 1 步完成并通过放行检查。

只做基本使用时，在代理客户端开启 TUN 或系统代理，再用下一节的命令检查即可；其余各节针对进阶配置（代理挂了也不直连）。

## 检查命令的 Windows 写法

以下为 PowerShell 写法，没有在 Windows 上运行过。`<PORT>` 同样按实际代理软件确定，不要照抄 10808。

- 查看监听端口：`Get-NetTCPConnection -State Listen | Select-Object LocalAddress, LocalPort, OwningProcess`
- 放行检查：`curl.exe -s -m 15 -x http://127.0.0.1:<PORT> https://claude.ai/cdn-cgi/trace`，看 `ip` 和 `loc` 两行。要写 `curl.exe`，旧版 PowerShell 中 `curl` 是另一个命令的别名。
- 确认 TUN 已接管：先运行 `Find-NetRoute -RemoteIPAddress 1.1.1.1 | Select-Object InterfaceAlias`，结果应是代理软件的虚拟网卡；不是就停下，否则下一条会直连。再运行 `curl.exe --noproxy "*" -s -m 15 https://claude.ai/cdn-cgi/trace`，结果应与放行检查相同。
- 查看系统代理：`Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' | Select-Object ProxyEnable, ProxyServer, AutoConfigURL`
- 安装 Claude Code 前让当前窗口走代理：`$env:HTTPS_PROXY = $env:HTTP_PROXY = 'http://127.0.0.1:<PORT>'`

## 进阶配置的顺序

1. 服务端和放行检查通过。
2. 安装 Claude Desktop 和 Claude Code，先不要打开。
3. 配好代理变量、Desktop 的代理和门卫。
4. 按“验收标准”逐项检查，再正常使用。

第 3 项完成前打开 Claude，可能直连，暴露本地 IP。

## 要达到的效果

| 层 | 要达到的效果 |
|---|---|
| Claude Desktop 走代理 | Desktop 的全部请求经 `127.0.0.1:<PORT>` 发出 |
| Claude Code 走代理 | 在 `%USERPROFILE%\.claude\settings.json` 设置与 SKILL.md 第 2 步相同的六个代理变量，对终端里的 Claude Code 生效；Desktop 内置的 Code 用的是 Desktop 传入的代理地址，需单独确认 |
| 门卫 | 系统层面阻止所有 Claude 进程连接回环以外的地址（含直连 DNS），只放行本机代理 |
| 子进程 | 建议同时开 TUN，接管 `node`、`ssh` 等不读代理变量的程序；没开时它们一直直连 |

## 门卫：LuLu 的替代

LuLu 没有 Windows 版。以下候选**我们一个都没有用过**，特性来自其文档或第三方介绍，需要实测确认：

| 候选 | 公开资料中的相关特性 | 除下面三点外还要核查 |
|---|---|---|
| Windows Defender 防火墙 + App Control AppId 标签（系统自带） | 据微软文档，[AppId 标签策略](https://learn.microsoft.com/en-us/windows/security/application-security/application-control/app-control-for-business/appidtagging/design-create-appid-tagging-policies)可按发布者证书识别程序，[防火墙规则](https://learn.microsoft.com/en-us/windows/security/operating-system-security/network-security/windows-firewall/rules)再用 `New-NetFirewallRule -PolicyAppId` 引用标签。识别方式最接近 LuLu，升级换路径后可能仍命中 | 当前 Windows 版本是否支持；标签策略是否只打标签、不影响其他程序运行；配置较复杂，部署前先备好撤销办法 |
| Portmaster（开源） | 按应用设规则；可按网络范围（localhost、局域网、互联网等）放行或阻止；识别应用默认按路径，另有其他“指纹”方式 | 它自带的 DNS 处理是否与代理客户端冲突 |
| Fort Firewall（开源） | 基于 Windows 过滤平台；有应用分组和 IP 区域；文档中有“通配符路径”一节 | 通配符路径能否覆盖带版本号的安装目录 |
| simplewall（开源） | 基于 Windows 过滤平台，规则方式与系统防火墙类似 | 能否对单个程序限定远程地址 |
| Windows Defender 防火墙（系统自带） | 按程序路径设出站规则；微软文档说明阻止规则优先于允许规则；程序规则不支持通配符路径 | 阻止优先，所以“允许回环 + 阻止全部”不成立，可改为只阻止回环以外的地址范围；文档没有说明回环流量是否受规则约束，需实测 |

选择时最重要的三点：

1. **升级后规则是否还命中。** LuLu 按代码签名识别，升级后照样拦截；按路径识别的工具，升级后新路径没有规则，结果是**直连暴露本地 IP**，而不是断网。必须查清所选工具的行为，并有办法发现缺口。
2. **允许与阻止的优先级。** 要确认“只放行回环”在该工具里能正确表达，回环到代理不能被误封。
3. **覆盖全部 Claude 进程。** 弄清 Claude Desktop 及其子进程、Claude Code、Desktop 内置 Code 在该设备上各是哪些可执行文件、装在哪里。

查找 Claude 程序的线索（来自官方文档，2026-12 查看）：

- Claude Code：[卸载说明](https://code.claude.com/docs/en/setup)中的程序是 `%USERPROFILE%\.local\bin\claude.exe`，版本文件在 `%USERPROFILE%\.local\share\claude`，后台自动更新。Windows 程序的签名者是 “Anthropic, PBC”，可用 `Get-AuthenticodeSignature` 核对。更新是否改变实际运行的路径，文档没有说明。
- Claude Desktop：有 `ClaudeSetup.exe` 和 MSIX 两种[安装方式](https://support.claude.com/en/articles/12622703-deploy-claude-desktop-for-windows)，默认约每 4 小时检查并自动更新。MSIX 可用 `Get-AppxPackage -Name Claude` 查看，安装位置看结果中的 `InstallLocation`。
- WSL 里的 Claude Code 属于 Linux，不在本方案范围。WSL2 默认网络模式下，从 WSL 访问 Windows 上的代理[要用主机 IP](https://learn.microsoft.com/en-us/windows/wsl/networking)，不能照用 `127.0.0.1`；Windows 门卫能否管到它也未知。用户在 WSL 中使用 Claude Code 时，要说明这一点。

## Claude Desktop 走代理的思路

有两条路，都需要实测：

- **系统代理**：[官方文档](https://code.claude.com/docs/en/network-config)写明 Desktop 默认读取操作系统的代理设置，并把代理地址传给内置的 Code 会话。由代理客户端设置系统代理即可，不用改启动方式；但客户端退出时可能清除系统代理，此时必须靠门卫拦住直连。
- **启动参数 `--proxy-server`**：以 MSIX 安装时未必方便带参数启动。

## 验收标准

由 Windows 侧 agent 自行设计检查方法，至少证明以下各项，并且全程不靠退出代理来测试：

- [ ] 每个当前存在的 Claude 程序都受门卫约束，规则是“只允许回环”，并说明升级后这一点如何继续成立。
- [ ] 门卫在实际拦截：能找到 Claude 进程连接非回环地址被阻止的记录（Windows 的 DNS 查询常由系统的 DNS Client 服务代发，不一定有 macOS 上那种直连 `:53` 被拦的记录，要找其他证据）。
- [ ] Claude Desktop 与 Claude Code 正常使用时都能工作，证明回环到代理没有被误封。
- [ ] 经代理访问 `https://claude.ai/cdn-cgi/trace`，`loc` 等于 `<EXPECTED_LOC>`，`ip` 为固定出口 IP。
- [ ] 开了 TUN 时，不指定代理的请求出口也是固定出口 IP。
- [ ] 列出门卫管不到的例外（尤其是 Claude Code 调起的、不读取代理变量的子进程，如 node、ssh），告知用户。

安装第三方防火墙、修改系统防火墙或系统代理，都属于系统安全设置，由用户批准并亲自执行。

## 回填

实践成功后，把验证过的工具、配置和核查方法补进本文件，注明日期、系统版本和工具版本；失败的路线也记下原因。
