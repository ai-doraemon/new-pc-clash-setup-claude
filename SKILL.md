---
name: new-pc-clash-setup-claude
description: 新电脑clash规则一键配置-claude专用版。在 Windows 或 Mac 电脑上，把 Clash Verge Rev（mihomo 内核）配成一套统一、经过实测的分流和防泄露标准：Claude 域名走海外节点，海外域名分类排在国内名单前面，兜底不直连，DNS 用 respect-rules 加海外 DoH，嗅探开着，STUN 拒绝，UDP 不进节点，只保留一个「节点选择」分组。做法是安装一个全局扩展脚本，导入什么订阅都会自动套用标准规则，然后用检测脚本实测出口国家和每条路由。用户说下面这些话时都要用这个 skill：新电脑配 Clash、Mac 上配 Clash、换电脑或重装系统后恢复 Clash 规则、把几台电脑的 Clash 配成一样、新买的电脑要用 Claude、Claude 用国内 IP 出去了、检查 Clash 分流对不对、给 Clash 装全局扩展脚本。用户没提「skill」或「规则」也要用，只要是在配置、检查 Clash Verge 的分流或防泄露就算。v2rayN、sing-box、Surge、ClashX 这类别的代理软件不归它管。
---

# 新电脑clash规则一键配置-claude专用版

目标：让任何一台 Windows 或 Mac 达到同一套标准状态。不只是规则文本一样，而是**实测出口国家、每条路由、DNS、防泄露都和标准一致**。

整套标准只存在一个地方：`assets/clash-verge-global-script.js`。它是 Clash Verge Rev 的「全局扩展脚本」，每次加载配置（包括订阅自动更新以后）都会把规则强制改回标准。里面 `/*STANDARD-BEGIN*/ … /*STANDARD-END*/` 之间是纯 JSON，检测脚本直接读它做对比，所以「安装」和「检查」永远用的是同一份标准。

**skill 里没有任何节点和密码。** 节点由用户在每台电脑上自己导入（订阅链接或手动粘贴）。不要往 skill 里写节点，也不要在对话里复述节点的 server、密码、uuid 这类信息：skill 可能被公开分享，节点信息一旦写进去就等于泄露。

## 路径约定

本 skill 可能被放在任何位置：Claude Code 的 skill 目录、别的 AI Agent 的目录，或者用户随手 clone 的文件夹。下文用 **`<SKILL_DIR>`** 表示本 SKILL.md 所在的文件夹。开始前先确定它的实际路径，之后所有命令都把 `<SKILL_DIR>` 换成这个路径；路径里有空格或中文时，记得加引号。

检测脚本会根据自己所在的位置找到 `assets/`，不依赖 skill 放在哪里。

## 先判断是哪种情况

| 用户的情况 | 怎么做 |
|---|---|
| 新电脑从零开始配 | 按下面「配置流程」第 1～6 步 |
| 已经配过，想查一下对不对 | 直接跑第 6 步的检测 |
| 想改规则（加一条直连之类） | 看最后「改规则」一节 |
| 规则是用别的方式配的（没装本 skill 的脚本） | 检测会报一条提醒「全局扩展脚本不是本 skill 的」。只要其他项都通过，状态就是一致的，不用强行替换 |

先确定系统和终端：
- **Windows**：用 PowerShell 执行命令。如果你的终端是 Git Bash 这类 POSIX shell，中文输出可能乱码，用 `powershell.exe -NoProfile -Command "..."` 调用会更稳。
- **Mac**：用系统终端（zsh / bash）。再用 `uname -m` 看芯片：`arm64` 是 Apple 芯片，`x86_64` 是 Intel。

## 配置流程

每一步都先说清楚要做什么。下载安装包、装软件、输密码、改系统设置这类操作，让用户自己动手，你负责指路和验证。

### 1. 装 Clash Verge Rev

先看装没装。下面是默认的配置目录，里面有 `clash-verge.yaml` 就说明装好了，而且至少启动过一次：
- Windows：`%APPDATA%\io.github.clash-verge-rev.clash-verge-rev\`
- Mac：`~/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/`

便携版或者自定义安装的位置可能不同。检测脚本找不到时，请用户告诉你配置目录在哪，再用 `-ClashDir`（Windows）或 `--dir`（Mac）指定。

没装的话，请用户到官方发布页 `https://github.com/clash-verge-rev/clash-verge-rev/releases` 下载最新正式版，不要替用户下载安装包：
- Windows 选 `x64-setup.exe`（ARM 设备选 `arm64-setup.exe`）。
- Mac：Apple 芯片选 `aarch64.dmg`，Intel 芯片选 `x64.dmg`。第一次打开如果提示「无法验证开发者」，到 系统设置 → 隐私与安全性 里点「仍要打开」。

**版本要求**（写在 STANDARD 的 `requirements` 里，检测脚本自动检查）：
- 客户端必须是 **Clash Verge Rev**。旧的 Clash Verge（已停止维护）、Clash for Windows 这类客户端不支持，要换装。
- 内核必须是 **mihomo**，并且不低于 **v1.18.10**。原因是标准 DNS 里的 `direct-nameserver` 从这个版本才有，更老的内核会忽略它。内核随 Clash Verge Rev 一起更新，不用单独装。
- 建议客户端用最新正式版。标准在 Clash Verge Rev 2.5.10（mihomo v1.19.34）上实测过；低于 2.0 的版本没测过。
- 设置里的内核建议选正式版 `verge-mihomo`，不要用 Alpha 测试版。

装好以后，先跑一次检测（第 6 步的命令，不加 `-Verify`），看「客户端软件」部分有没有问题，再继续往下配。界面文字和按钮位置可能因版本而不同，找不到时让用户截图给你看。

### 2. 导入节点（用户自己做）

两种方式选一种：
- **机场订阅**：「订阅」页粘贴订阅链接，导入后点一下选中它。
- **自己的节点**：「订阅」页新建一份**本地配置**，在这份配置的「节点」扩展里粘贴节点；也可以直接编辑这份配置的 `proxies:` 部分。

订阅自带的分组和规则不用管，第 3 步的脚本会把所有节点合并进唯一的「节点选择」分组，并把订阅自带的分组和规则全部替换掉。

### 3. 装全局扩展脚本

先把脚本复制到剪贴板，方便用户粘贴：

Windows（PowerShell）：
```powershell
Get-Content "<SKILL_DIR>\assets\clash-verge-global-script.js" -Raw -Encoding UTF8 | Set-Clipboard
```
Mac：
```bash
pbcopy < "<SKILL_DIR>/assets/clash-verge-global-script.js"
```
复制不了的话，让用户用记事本或「文本编辑」打开这个文件，全选复制。

然后请用户在 Clash Verge「订阅」页打开**全局扩展脚本**（对所有配置都生效的那一个，不是某份订阅自己的「扩展脚本」），全选、粘贴、保存。保存后 Clash Verge 会自动重新生成配置；保险起见，再点一下当前那份配置。

为什么让用户在界面里粘贴，而不是由你直接写文件：
- 有些 AI Agent 运行在沙盒里，写 `AppData` 或 `Application Support` 时可能被重定向到别处。看起来写成功了，Clash 却读不到。
- 直接改文件不会触发 Clash Verge 重新加载。

在界面里保存就没有这两个问题，Windows 和 Mac 的步骤也一样。

如果原来的全局扩展脚本里已经有别的逻辑（不是默认的 `return config` 模板），先问用户。这个脚本会整块替换 dns、sniffer、rule-providers、rules 和分组，大部分旧逻辑都会变得多余。用户想保留的话，把旧的 `main` 改名为 `mainLegacy`，在新的 `main` 里先跑它，再跑 `applyStandard`。

**当前配置自己的扩展**（每份订阅或配置都有自己的覆写、脚本、规则、分组扩展）要保持空模板，否则可能和全局脚本冲突。检测脚本发现里面有内容时会提醒。「节点」扩展例外，里面放节点是正常的。

### 4. 界面上的开关（用户自己点）

这些是 Clash Verge 自己的设置，脚本管不到，或者会被界面设置覆盖：

| 设置 | 标准 | 不对的后果 |
|---|---|---|
| 首页 代理模式 | 规则 | 全局或直连模式下规则全部失效 |
| 设置 → 虚拟网卡模式（TUN） | 开 | 不认系统代理的程序（命令行、部分 App）会绕过 Clash 直连 |
| TUN 的严格路由 | 开（脚本也会强制打开） | DNS 可能绕过 TUN，直接发给运营商 |
| 设置 → DNS 覆写 | **关** | Clash Verge 自己的 DNS 设置会覆盖标准 DNS，造成 DNS 泄露 |
| 日志级别 | info | 检测脚本靠日志看每个请求走了哪条规则 |
| IPv6 | 关 | 标准是关的 |
| 系统代理 | 可选（标准做法是只用 TUN） | 开着不影响防泄露 |
| TUN 协议栈等其他 TUN 参数 | 保持 Clash Verge 默认 | — |

开 TUN 时，Windows 会要求安装「服务模式」，Mac 会要管理员密码。这一步让用户自己确认和输入。

### 5. 选节点

在「代理」页的「节点选择」里选一个能用的节点，选哪个由用户决定。选好之后，国内名单（direct、cncidr）会经这个节点下载，第一次可能要等一两分钟。

### 6. 检测 + 实测，直到全部通过

Windows：
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\windows\clash-check.ps1" -Verify
```
Mac：
```bash
perl "<SKILL_DIR>/scripts/mac/clash-check.pl" --verify
```

检测分两部分：「客户端软件」（客户端是不是 Clash Verge Rev、是不是最新版、内核是不是 mihomo 且满足最低版本）和「分流配置」。

不加 `-Verify` / `--verify` 是只读体检，不改任何设置，只会访问 `api.github.com` 查询最新版本号；连这个也不想访问时，加 `-Offline` / `--offline`。加了 `-Verify` 会真的访问 claude.ai、api.anthropic.com、googletagmanager、doubleclick（应该走节点），以及百度、B 站海外 CDN（应该直连，对方看到本机 IP 是正常的）。

Mac 自带 perl 和 curl，不用另外安装。Windows 的检测脚本 Windows PowerShell 5.1 和 PowerShell 7 都能跑。

输出怎么读：
- `√` 通过、`!` 提醒、`×` 不一致；`##CLASH|ok/warn/bad/error|摘要` 是体检结论。
- `##CLASHLEAK|yes|原因`：**确定会用本机 IP 直连出去**的问题（不是规则模式、兜底规则是 DIRECT、分组选了 DIRECT、DNS 覆写开着）。最先告诉用户。
- `##VERSION|客户端/内核|ok/warn/bad|已装版本|最新版本|说明`：软件版本。客户端不是最新只算提醒；内核不是 mihomo，或者低于最低版本，算不一致。
- `##EGRESS|代理端口/TUN|ok/bad|...`：claude.ai 看到的出口国家和 IP，两条路径都不能是 CN。
- `##ROUTE|名称|ok/bad|实际命中规则 → 出口`，`##VERIFY|ok/bad|摘要`。

向用户汇报时用一张表：哪项通过、哪项不对、**不对会造成什么后果**、怎么修。不要只贴原始输出。全部通过后，告诉用户这台电脑已经达到标准状态。

## 检测出问题怎么修

| 检测结果 | 原因和修法 |
|---|---|
| Clash Verge Rev 不是最新版 | 请用户到官方发布页下载最新版覆盖安装（配置会保留）。不影响防泄露，但旧版可能有已修复的问题 |
| 内核不是 mihomo / 低于最低版本 | 先更新 Clash Verge Rev，再到 设置 → 内核 选 `verge-mihomo` |
| 装的是旧版 Clash Verge | 卸载后安装 Clash Verge Rev，节点重新导入 |
| 读不到客户端版本号 | 便携版或装在非默认位置，不影响其他检测；可以让用户在 Clash Verge 的「设置 → 关于」里看版本号 |
| 查不到最新版本号 | 没联网或 GitHub 访问受限。先把节点配通再检测，或者让用户自己去发布页看 |
| 多出分组 / 规则对不上 / dns、sniffer 不一致 | 全局扩展脚本没生效：确认粘贴在「全局扩展脚本」而不是某份订阅的扩展里；保存后点一下当前配置 |
| 规则只剩 MATCH,REJECT | 脚本运行出错，按设计故意断网防泄露。把配置里异常的部分（比如节点的 `dialer-proxy` 引用了已删掉的分组）告诉用户，必要时换一份配置试 |
| 「节点选择」是 REJECT | 当前配置里没有节点，回到第 2 步 |
| DNS 覆写开着 | 设置里关掉 |
| TUN 没开 / 严格路由没开 | 第 4 步 |
| 当前配置自己的扩展里有内容 | 问用户是谁加的，确认后清空成模板 |
| 国内名单条数太少 | 节点不通导致下载失败。先换节点，再到「规则」页手动更新规则集 |
| 出口是 CN | 先看有没有 CLASHLEAK 行；再看节点本身是不是国内中转落地 |
| 收不到内核日志 | 日志级别改成 info |
| 连不上内核 | Clash Verge 没开。脚本会依次尝试 HTTP 控制接口、Windows 命名管道、Mac 本机 socket |
| 找不到配置目录 | 便携版或自定义位置：问用户目录在哪，用 `-ClashDir` / `--dir` 指定 |

## 规则为什么这么排

向用户解释、判断问题时看 `references/why-rules.md`：每一条规则的作用、为什么必须排在这个位置、DNS 和嗅探各个设置的原因，以及已知代价（海外 QUIC、语音视频通话和 UDP 游戏用不了）。

## 改规则

用户想加规则或改规则时：
1. 只改 `assets/clash-verge-global-script.js` 里 STANDARD 的 JSON（检测脚本也读这里，不用改别的）。改完把 `version` 加一，文件开头的版本说明也一起更新。
2. 改之前先备份旧文件（复制一份或者打成 zip，按用户习惯来）。
3. 确认脚本没有语法错误：有 node 的话用 node 加载一次，或者直接在 Clash Verge 里保存看是否报错。每台电脑都要重新粘贴一次全局扩展脚本，再跑检测。
4. skill 是用 git 管理的话，问用户要不要提交并推送，方便其他电脑 `git pull` 更新。

注意：如果这台电脑上还有别的 Clash 检测工具，对比的是「配置文件里写的规则」，在用本 skill 的电脑上它可能会误报不一致。因为本 skill 的规则来自全局扩展脚本，配置文件本身可以是任何样子。以本 skill 的检测结果为准。

## 踩过的坑

- PowerShell 5.1：含中文的 .ps1 必须是 UTF-8 带 BOM；`curl` 是 Invoke-WebRequest 的别名，调用真正的 curl 要写 `curl.exe`；自己写函数时不要用 `R` 这类和内置别名同名的名字。
- Windows 服务模式下，内核实际的命名管道（`verge-mihomo-production-…`）可能和运行配置里写的（`…-sidecar-…`）不一样，检测脚本以系统里真实存在的为准。
- mihomo 控制接口返回的规则大小写不固定（`NETWORK,UDP` 会变成 `Network,udp`），比较时不区分大小写。
- Clash Verge 生成运行配置时会把 AND 子规则里的 `no-resolve` 去掉，所以标准里 `AND,((NETWORK,UDP),(RULE-SET,cncidr))` 不写 `no-resolve`。影响很小：海外域名的 UDP 被拒绝前会多查一次 DNS，这次查询按 respect-rules 走海外 DoH，不会泄露。
- 不要用控制接口的 `PUT /configs` 强行加载配置：会跳过全局扩展脚本。
