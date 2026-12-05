---
name: new-pc-clash-setup-claude
description: 新电脑clash规则一键配置-claude专用版。把一台新的 Windows 或 Mac 电脑上的 Clash Verge Rev（mihomo 内核）配成和原电脑完全一样的分流和防泄露状态：Claude 域名走海外节点，海外域名分类排在国内名单前面，兜底不直连，DNS 用 respect-rules 加海外 DoH，嗅探开着，STUN 拒绝，UDP 不进节点，只保留一个「节点选择」分组。做法是安装一个全局扩展脚本，导入什么订阅都会自动套用标准规则，然后用检测脚本实测出口国家和每条路由。用户说下面这些话时都要用这个 skill：新电脑配 Clash、Mac 上配 Clash、换电脑/重装系统后恢复 Clash 规则、把 Clash 配成和原来一样、新买的 MacBook 要用 Claude、新电脑上 Claude 用国内 IP 出去了、检查新电脑的 Clash 对不对、给 Clash 装全局扩展脚本。用户没提「skill」或「规则」也要用，只要是在新电脑或 Mac 上配置、检查 Clash 分流或防泄露就算。v2rayN、sing-box、Surge、ClashX 这类别的代理软件不归它管。
---

# 新电脑clash规则一键配置-claude专用版

目标：任何一台新的 Windows 或 Mac，最终状态都和原电脑一样——不只是规则文本一样，而是**实测出口国家、每条路由、DNS、防泄露都一样**。

整套标准只存在一个地方：`assets/clash-verge-global-script.js`。它是 Clash Verge Rev 的「全局扩展脚本」，每次加载配置（包括订阅自动更新以后）都会把规则强制改回标准；里面 `/*STANDARD-BEGIN*/ … /*STANDARD-END*/` 之间是纯 JSON，检测脚本直接读它做对比。所以「装上」和「检查」永远用的是同一份标准。

**skill 里没有任何节点和密码。** 节点由用户在新电脑上自己导入（订阅链接或手动粘贴）。这是用户定的规矩，别往 skill 里写节点，也别在对话里复述节点的 server、密码、uuid。

## 先判断是哪种情况

| 用户的情况 | 怎么做 |
|---|---|
| 新电脑从零开始配 | 按下面「新电脑配置流程」第 1～6 步 |
| 已经配过，想查一下对不对 | 直接跑第 6 步的检测 |
| 想改规则（加一条直连之类） | 看最后「改规则」一节 |
| 原来那台电脑（规则是用别的办法配的） | 检测会对它报一条提醒「全局扩展脚本不是本 skill 的」，规则都对的话就不用管 |

先确定系统：Windows 用 PowerShell 工具跑命令（Bash 里跑中文会乱码）；Mac 用 Bash 工具。Mac 再用 `uname -m` 看芯片：`arm64` 是 Apple 芯片，`x86_64` 是 Intel。

## 新电脑配置流程

每一步都是先说清楚要做什么，涉及下载、装软件、输密码、改系统设置的，让用户自己动手，你负责指路和验证。

### 1. 装 Clash Verge Rev

先看装没装：Windows 检查 `%APPDATA%\io.github.clash-verge-rev.clash-verge-rev\clash-verge.yaml`，Mac 检查 `~/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/clash-verge.yaml`。这个文件在，说明装好了而且至少启动过一次。

没装：请用户到官方发布页 `https://github.com/clash-verge-rev/clash-verge-rev/releases` 下载最新正式版。别替用户下载安装包。
- Windows 选 `x64-setup.exe`。
- Mac：Apple 芯片选 `aarch64.dmg`，Intel 芯片选 `x64.dmg`。第一次打开时如果提示「无法验证开发者」，到 系统设置 → 隐私与安全性 里点「仍要打开」。

原电脑用的是 Clash Verge Rev 2.5.10，内核 mihomo v1.19.34。版本更新问题不大，检测脚本会以实际运行的内核为准。

### 2. 导入节点（用户自己做）

两种方式选一种：
- **机场订阅**：「订阅」页粘贴订阅链接，导入后点一下选中它。
- **自己的节点**（原电脑就是这样）：「订阅」页新建一份**本地配置**，在这份配置的「节点」扩展里粘贴节点；也可以直接编辑这份配置的 `proxies:` 部分。

订阅里自带的分组和规则不用管，第 3 步的脚本会把所有节点合并进唯一的「节点选择」分组，并把订阅自带的分组和规则全部换掉。

### 3. 装全局扩展脚本

先把脚本复制到剪贴板：

Windows（PowerShell 工具）：
```powershell
Get-Content "$env:USERPROFILE\.claude\skills\new-pc-clash-setup-claude\assets\clash-verge-global-script.js" -Raw -Encoding UTF8 | Set-Clipboard
```
Mac（Bash 工具）：
```bash
pbcopy < ~/.claude/skills/new-pc-clash-setup-claude/assets/clash-verge-global-script.js
```

然后请用户在 Clash Verge「订阅」页打开**全局扩展脚本**（对所有配置生效的那一个，不是某份订阅右键菜单里它自己的「扩展脚本」；不同版本的位置略有不同，找不到就让用户截图给你看），全选、粘贴、保存。保存后 Clash Verge 会自动重新生成配置；保险起见再点一下当前那份配置。

为什么让用户在界面里粘贴，而不是直接写文件：Windows 上 Claude 桌面版写 `AppData` 可能被沙盒重定向到别处，文件看着写成功了，Clash 却读不到；另外直接改文件不会触发重新加载。在界面里保存这两个问题都不存在，Windows 和 Mac 的步骤也一样。

如果原来的全局扩展脚本里已经有别人写的逻辑（不是默认的 `return config` 模板），先问用户。这个脚本会整块替换 dns、sniffer、rule-providers、rules 和分组，大部分旧逻辑都会变得多余；用户想保留的话，把旧的 `main` 改名为 `mainLegacy`，在新 `main` 里先跑它，再跑 `applyStandard`。

**当前配置自己的扩展**（每份订阅或配置都有自己的覆写、脚本、规则、分组扩展）要保持空模板，否则可能和全局脚本打架。检测脚本发现有内容时会提醒。「节点」扩展例外，里面放节点是正常的。

### 4. 界面上的开关（用户自己点）

这些是 Clash Verge 自己的设置，脚本管不到（或者会被界面设置盖掉），要和原电脑一致：

| 设置 | 应该是 | 不对的后果 |
|---|---|---|
| 首页 代理模式 | 规则 | 全局或直连模式下规则全部失效 |
| 设置 → 虚拟网卡模式（TUN） | 开 | 不认系统代理的程序（命令行、部分 App）会绕过 Clash 直连 |
| TUN 的严格路由 | 开（脚本也会强制打开） | DNS 可能绕过 TUN，直接发给运营商 |
| 设置 → DNS 覆写 | **关** | Clash Verge 自己那套 DNS（国内 DoH、respect-rules 关）会盖掉标准 DNS，造成 DNS 泄露 |
| 日志级别 | info | 检测脚本靠日志看每个请求走了哪条规则 |
| IPv6 | 关 | 标准是关的 |
| 系统代理 | 关（原电脑只用 TUN） | 开着问题不大，但和原电脑不一样 |

开 TUN 时，Windows 会要求安装「服务模式」，Mac 会要管理员密码。这一步让用户自己确认和输入密码。

### 5. 选节点

在「代理」页的「节点选择」里选一个能用的节点。原电脑选的是自建或住宅节点，具体选哪个由用户决定。选好之后国内名单（direct、cncidr）会经这个节点下载，第一次可能要等一两分钟。

### 6. 检测 + 实测，直到全部通过

Windows：
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude\skills\new-pc-clash-setup-claude\scripts\windows\clash-check.ps1" -Verify
```
Mac：
```bash
perl ~/.claude/skills/new-pc-clash-setup-claude/scripts/mac/clash-check.pl --verify
```

不加 `-Verify` / `--verify` 是只读体检，不发任何请求。加了会真的访问 claude.ai、api.anthropic.com、googletagmanager、doubleclick（应该走节点），以及百度、B 站海外 CDN（应该直连，对方看到本机 IP 是正常的）。

输出怎么读：
- `√` 通过、`!` 提醒、`×` 不一致；`##CLASH|ok/warn/bad/error|摘要` 是体检结论。
- `##CLASHLEAK|yes|原因`：**确定会用本机 IP 直连出去**的问题（不是规则模式、兜底规则是 DIRECT、分组选了 DIRECT、DNS 覆写开着）。最先告诉用户。
- `##EGRESS|代理端口/TUN|ok/bad|...`：claude.ai 看到的出口国家和 IP，两条路径都不能是 CN。
- `##ROUTE|名称|ok/bad|实际命中规则 → 出口`，`##VERIFY|ok/bad|摘要`。

向用户汇报时用一张表：哪项通过、哪项不对、**不对会造成什么后果**、怎么修。不要只贴原始输出。全部通过后，告诉用户这台电脑现在和原电脑一致。

## 检测出问题怎么修

| 检测结果 | 原因和修法 |
|---|---|
| 多出分组 / 规则对不上 / dns、sniffer 不一致 | 全局扩展脚本没生效：确认粘贴在「全局扩展脚本」而不是某份订阅的扩展里；保存后点一下当前配置 |
| 规则只剩 MATCH,REJECT | 脚本运行出错，按设计故意断网防泄露。把配置里异常的部分（比如节点引用了已删掉的分组 `dialer-proxy`）告诉用户，必要时换一份配置试 |
| 「节点选择」是 REJECT | 当前配置里没有节点，回到第 2 步 |
| DNS 覆写开着 | 设置里关掉 |
| TUN 没开 / 严格路由没开 | 第 4 步 |
| 当前配置自己的扩展里有内容 | 问用户是谁加的，确认后清空成模板 |
| 国内名单条数太少 | 节点不通导致下载失败。先换节点，再到「规则」页手动更新规则集 |
| 出口是 CN | 先看有没有 CLASHLEAK 行；再看节点本身是不是国内中转落地 |
| 收不到内核日志 | 日志级别改成 info |
| 连不上内核 | Clash Verge 没开。脚本会自动尝试 HTTP 控制接口、Windows 命名管道、Mac 本机 socket 三种方式 |

## 规则为什么这么排

向用户解释、判断问题时看 `references/why-rules.md`：每一条规则的作用、为什么必须排在这个位置、DNS 和嗅探各个设置的原因，以及已知代价（海外 QUIC、语音视频通话和 UDP 游戏用不了）。

## 改规则

用户想加规则或改规则时：
1. 只改 `assets/clash-verge-global-script.js` 里 STANDARD 的 JSON（检测脚本也读这里，不用改别的）。改完把 `version` 加一，文件开头的版本说明也一起更新。
2. 先把旧文件打成 zip 备份（用户的习惯：所有备份一律用 zip）。
3. 用 node 或在 Clash Verge 里保存一下，确认脚本没有语法错误；每台电脑都要重新粘贴一次全局扩展脚本，再跑检测。
4. 问用户要不要重新打包一份带新版本号的 zip，放进 `C:\ClaudeGuard`，方便拷到别的电脑。

旧 skill `clash-rules-guard`（只支持 Windows）的标准内容和这里一致，但它对比的是「配置文件里写的规则」。用本 skill 装的电脑，规则来自全局脚本，配置文件本身可以是任何样子，所以在这些电脑上用本 skill 的检测，不要用旧 skill。改规则时提醒用户两边要不要同步。

## 踩过的坑

- PowerShell 5.1：含中文的 .ps1 必须是 UTF-8 带 BOM；`curl` 是 Invoke-WebRequest 的别名，调用时写 `curl.exe`；自己写函数时不要用 `R` 这类和内置别名同名的名字。
- Windows 服务模式下，内核实际的命名管道（`verge-mihomo-production-…`）和运行配置里写的（`…-sidecar-…`）不一样，检测脚本以系统里真实存在的为准。
- mihomo 控制接口返回的规则大小写不固定（`NETWORK,UDP` 会变成 `Network,udp`），比较时不区分大小写。
- Clash Verge 生成运行配置时会把 AND 子规则里的 `no-resolve` 去掉，所以标准里 `AND,((NETWORK,UDP),(RULE-SET,cncidr))` 不写 `no-resolve`。影响很小：海外域名的 UDP 被拒绝前会多查一次 DNS，这次查询按 respect-rules 走海外 DoH，不会泄露。
- 不要用控制接口的 `PUT /configs` 强行加载配置：会跳过全局扩展脚本。
- 原电脑运行配置里的 TUN 协议栈写的是 `stack: mips`（常见取值是 system / gvisor / mixed，`mips` 看起来是误设）。新电脑保持 Clash Verge 默认即可，不要照抄。
