# 新电脑 Clash 规则一键配置（Claude 专用版）

> **适用设备**：Windows 10 / 11 电脑（x64 和 ARM 都支持）；macOS 电脑（Apple 芯片和 Intel 芯片都支持）
> **适用软件**：Clash Verge Rev（mihomo 内核）
> **使用方式**：先手动做几步，再交给 AI Agent（AI 助手）检测和收尾，推荐；也可以完全手动配置

「Claude 专用版」指的是这套规则专门针对 **Claude 服务的访问**做了优化，不是说只能用 Claude 来配置。Claude Code、Codex、豆包、DeepSeek 等能读文件、能执行命令的 AI Agent 都可以用。

## 简介

这个项目用来在**新的 Windows 或 Mac 电脑**上，把代理软件 Clash Verge Rev 配置成一套统一、经过实测的分流规则。目标是在正常使用 Claude 的同时，避免出现以下问题：

- 访问 Claude 时用国内 IP 出去
- 网页里的统计、广告请求（例如 Google Analytics）暴露国内 IP
- 通过 DNS 查询或 WebRTC 泄露本机的真实 IP

配置完成后的效果：

| 访问对象 | 走向 |
|---|---|
| Claude（claude.ai、anthropic.com 等） | 海外节点 |
| 其他海外网站，以及混在国内名单里的海外域名 | 海外节点 |
| 国内网站、B 站、微信、局域网、路由器和 NAS | 直连 |
| 系统对时（NTP） | 直连 |
| 没有被识别出来的流量 | 海外节点（不会默认直连） |
| WebRTC 的 STUN 请求、不需要的 UDP 流量 | 直接拒绝 |

**本项目不包含任何节点、订阅链接或密码。** 节点需要你在每台电脑上自己导入。

---

## 先看这一段：顺序很重要

新电脑上最容易出问题的是**先后顺序**：

1. **配置做完之前，不要打开 Claude（包括 Claude Code、Claude 桌面版和网页）。** Claude Code 这类命令行工具不认 Windows / Mac 的「系统代理」，只认 `HTTPS_PROXY` 环境变量。TUN（虚拟网卡模式）没开时，它会用国内 IP 直接连 Anthropic，这正是这个项目要避免的。
2. **新电脑还没有代理时，GitHub 经常打不开或下载很慢**，而安装 Clash Verge Rev、安装 Git、下载本项目都要访问 GitHub。两个办法：
   - 用另一台已经配好的电脑，下载 Clash Verge Rev 安装包和本项目的 zip（项目页 → Code → Download ZIP），用 U 盘拷过来；
   - 或者先装好 Clash Verge Rev、导入订阅、打开「系统代理」，用订阅自带的规则临时上网，下载完再继续。这期间同样不要打开 Claude。

所以推荐的流程是：**手动做完「导入节点 → 粘贴规则脚本 → 打开 TUN」，再打开 AI Agent，让它检测和收尾。**

如果一定要在 TUN 打开之前用 Claude Code，先在同一个终端里设置代理环境变量（端口以 Clash Verge 首页显示的为准，默认 7897）：

```powershell
$env:HTTPS_PROXY = "http://127.0.0.1:7897"; $env:HTTP_PROXY = "http://127.0.0.1:7897"
```

Mac：`export HTTPS_PROXY=http://127.0.0.1:7897 HTTP_PROXY=http://127.0.0.1:7897`

---

## 使用前的准备

不管用哪种系统，都需要先准备好：

1. **一个可用的节点**：机场订阅链接，或者你自己的节点信息。注意 Claude 不服务中国大陆和香港等地区，要准备美国、日本、新加坡这类地区的节点。
2. **Clash Verge Rev**：到官方发布页 [github.com/clash-verge-rev/clash-verge-rev/releases](https://github.com/clash-verge-rev/clash-verge-rev/releases) 下载最新正式版。注意必须是 **Clash Verge Rev**，不是已停止维护的旧版 Clash Verge，也不是 Clash for Windows。
3. **一个 AI Agent**（推荐）：能读取本地文件、执行终端命令的 AI 助手都可以，例如 Claude Code、Codex 等。它会帮你逐项检测并修好不对的地方。没有也可以，按下文「手动配置」操作。
4. **管理员权限**：打开 TUN 需要安装系统服务。公司电脑没有管理员权限的，先看下文「没有管理员权限怎么办」。

---

## Windows 电脑怎么用

### 第一步：安装 Clash Verge Rev

1. 先确认电脑是哪种芯片：设置 → 系统 → 系统信息 →「系统类型」。
   - 写着「基于 x64 的处理器」：下载文件名以 `x64-setup.exe` 结尾的安装包
   - 写着「基于 ARM 的处理器」（骁龙 X 等芯片的笔记本）：下载文件名以 `arm64-setup.exe` 结尾的安装包
2. 双击安装。如果弹出「Windows 已保护你的电脑」，点「更多信息」→「仍要运行」。
3. 360、火绒、电脑管家这类安全软件可能会拦截 Clash Verge 的服务或虚拟网卡驱动，弹窗时选择允许；如果被静默拦截，到安全软件里把 Clash Verge 加入信任。
4. 安装完成后打开一次 Clash Verge。

### 第二步：安装 Git

到 [git-scm.com](https://git-scm.com/) 下载 Windows 版，安装时一路点「Next」，保持默认选项即可。

### 第三步：下载本项目

按 `Win` 键，搜索并打开 **PowerShell**，粘贴下面这行命令后按回车：

```powershell
git clone https://github.com/ai-doraemon/new-pc-clash-setup-claude.git "$env:USERPROFILE\.claude\skills\new-pc-clash-setup-claude"
```

看到 `done` 之类的字样，就是下载完成了。GitHub 打不开的话，看上面「顺序很重要」第 2 点。

> 这里默认放在 Claude Code 的 skill 目录，方便它自动识别。用其他 AI Agent 的话，可以换成任何你喜欢的位置，记住路径就行。

### 第四步：打开 AI Agent 之前，先手动做三件事

1. **导入节点**：在 Clash Verge 的「订阅」页导入订阅链接，或者新建一份本地配置、粘贴自己的节点，然后点击选中它。
2. **安装规则脚本**：用记事本打开本项目里的 `assets\clash-verge-global-script.js`，全选复制；在「订阅」页打开「**全局扩展脚本**」，全选、粘贴、保存，再点一下当前配置。
3. **打开 TUN**：设置 → 虚拟网卡模式（TUN）打开（会提示安装服务，点确认），同时确认「DNS 覆写」是**关**的、首页代理模式是「规则」。

做完后用浏览器打开 [claude.ai/cdn-cgi/trace](https://claude.ai/cdn-cgi/trace)，`loc=` 后面不是 `CN`、也不是 `HK`，就可以放心打开 Claude 了。

### 第五步：让 AI Agent 检测和收尾

打开你常用的 AI Agent，对它说（路径换成你实际下载的位置）：

> 请阅读 `C:\Users\你的用户名\.claude\skills\new-pc-clash-setup-claude\SKILL.md`，按里面的步骤帮我检查这台电脑的 Clash 配置，有问题帮我修好。

如果用的是 Claude Code，因为项目已经放在它的 skill 目录里，直接说「帮我检查这台新电脑的 Clash 配置」就行。

AI Agent 会跑检测脚本，逐项核对规则、DNS、各项开关，实测出口 IP、系统时间、IPv6 和每条规则，然后告诉你哪里不对、怎么改。需要你动手的地方（比如粘贴脚本、输入管理员密码），它会告诉你具体点哪里。

---

## Mac 电脑怎么用

### 第一步：安装 Clash Verge Rev

1. 先确认芯片类型：点屏幕左上角苹果图标 →「关于本机」。
   - 显示 **Apple M1 / M2 / M3 / M4** 等：下载文件名以 `aarch64.dmg` 结尾的安装包
   - 显示 **Intel**：下载文件名以 `x64.dmg` 结尾的安装包
2. 打开 dmg，把 Clash Verge 拖进「应用程序」文件夹。
3. 第一次打开如果提示「无法验证开发者」：到「系统设置 → 隐私与安全性」，在页面下方点「仍要打开」。
4. 如果提示「Clash Verge 已损坏，无法打开」：这是 macOS 给下载的文件加了隔离标记，不是文件真的坏了。打开「终端」，执行下面的命令（会要求输入开机密码），再重新打开：

   ```bash
   sudo xattr -r -d com.apple.quarantine "/Applications/Clash Verge.app"
   ```

### 第二步：安装 Git

打开「终端」（在「启动台」或「聚焦搜索」里搜索「终端」），输入下面的命令后按回车：

```bash
git --version
```

如果弹出窗口提示安装「命令行开发者工具」，点「安装」并等待完成。已经装过的话，会直接显示版本号。

### 第三步：下载本项目

在终端里粘贴下面这行命令后按回车：

```bash
git clone https://github.com/ai-doraemon/new-pc-clash-setup-claude.git ~/.claude/skills/new-pc-clash-setup-claude
```

> 和 Windows 一样，用其他 AI Agent 的话，可以换成任何位置。

### 第四步：打开 AI Agent 之前，先手动做三件事

和 Windows 的第四步一样：导入节点、在「全局扩展脚本」里粘贴 `assets/clash-verge-global-script.js`、打开 TUN（会要求输入开机密码）并确认「DNS 覆写」关着。然后用浏览器打开 [claude.ai/cdn-cgi/trace](https://claude.ai/cdn-cgi/trace) 确认 `loc=` 不是 `CN` 或 `HK`。

### 第五步：让 AI Agent 检测和收尾

打开你常用的 AI Agent，对它说：

> 请阅读 `~/.claude/skills/new-pc-clash-setup-claude/SKILL.md`，按里面的步骤帮我检查这台 Mac 的 Clash 配置，有问题帮我修好。

用 Claude Code 的话，直接说「帮我检查这台 Mac 的 Clash 配置」即可。

---

## 不用 AI Agent，手动配置

Windows 和 Mac 步骤相同：

1. **导入节点**：在 Clash Verge 的「订阅」页导入订阅链接，或者新建一份本地配置、粘贴自己的节点，然后点击选中它。
2. **安装规则脚本**：用记事本（Mac 用「文本编辑」）打开本项目里的 `assets/clash-verge-global-script.js`，全选并复制；然后在「订阅」页打开「**全局扩展脚本**」，全选、粘贴、保存，最后再点一下当前配置。
3. **检查设置**：

   | 设置项 | 应设为 |
   |---|---|
   | 首页 → 代理模式 | 规则 |
   | 设置 → 虚拟网卡模式（TUN） | 开启（Windows 会提示安装服务，Mac 会要求输入密码） |
   | TUN 的严格路由 | 开启 |
   | 设置 → DNS 覆写 | **关闭** |
   | 日志级别 | info |
   | IPv6 | 关闭 |
   | 系统网卡的 IPv6（家里宽带有公网 IPv6 时） | 建议关闭，见下文「IPv6」 |

4. **选择节点**：在「代理」页的「节点选择」分组里，选一个可用的节点。「剩余流量」「到期时间」这类条目不是真节点，脚本会把它们排到最后，不要选。

更详细的说明见 [新电脑配置说明.md](新电脑配置说明.md)。

---

## 怎么确认配置成功

**最简单的方法**：用浏览器打开 [claude.ai/cdn-cgi/trace](https://claude.ai/cdn-cgi/trace)，找到 `loc=` 这一行。后面**不是 `CN`**（也不是 `HK` 这类 Claude 不服务的地区），说明访问 Claude 走的是海外出口。

**完整检测**会分三部分检查（命令里的路径按你的实际下载位置修改）：

- **本 skill**：下载来源是不是官方仓库，同一个目录里有没有别的 Clash skill 会互相打架
- **客户端软件**：装的是不是 Clash Verge Rev、是不是最新版；内核是不是 mihomo、版本够不够新（最低 v1.18.10）
- **分流配置**：逐项核对规则、DNS 和各项开关，检查系统 IPv6 和内网域名，并实测出口、系统时间、节点可用性和路由

Windows（PowerShell）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude\skills\new-pc-clash-setup-claude\scripts\windows\clash-check.ps1" -Verify
```

Mac（终端）：

```bash
perl ~/.claude/skills/new-pc-clash-setup-claude/scripts/mac/clash-check.pl --verify
```

结果中每一项以 `√` 开头、最后一行是 `##VERIFY|ok`，就说明配置和标准完全一致。出现 `×` 或 `##CLASHLEAK` 的话，可以把结果发给你的 AI Agent，让它对照 `SKILL.md` 里的「检测出问题怎么修」帮你排查。

> Windows 的检测脚本需要系统自带的 `curl.exe`（Windows 10 1803 及以后都有）。Mac 的检测脚本用系统自带的 perl；如果以后的 macOS 提示找不到 perl，装一下「命令行开发者工具」（`xcode-select --install`）。

---

## 没有管理员权限怎么办

公司电脑常常装不了 Clash Verge 的系统服务，也就开不了 TUN。这时只能用「系统代理」，防泄露能力会打折扣：

1. 打开 Clash Verge 的「系统代理」开关。浏览器、Claude 桌面版这类认系统代理的程序会走 Clash。
2. 命令行工具（Claude Code、git、npm 等）不认系统代理，要设置用户级环境变量。Windows 在 PowerShell 里执行一次（之后新开的终端都会生效）：

   ```powershell
   [Environment]::SetEnvironmentVariable('HTTPS_PROXY', 'http://127.0.0.1:7897', 'User'); [Environment]::SetEnvironmentVariable('HTTP_PROXY', 'http://127.0.0.1:7897', 'User')
   ```

   Mac 把 `export HTTPS_PROXY=http://127.0.0.1:7897 HTTP_PROXY=http://127.0.0.1:7897` 加进 `~/.zshrc`。
3. 不认代理设置的程序，以及浏览器里的 WebRTC，仍然可能直连。检测脚本会一直报「TUN 没开」，这是如实提醒，不是配置错了。能拿到管理员权限时，还是建议打开 TUN。

---

## 常见问题

**规则脚本会不会被订阅更新冲掉？**
不会。全局扩展脚本每次加载配置都会重新生效，订阅自动更新后规则依然是标准规则。

**为什么海外的语音、视频通话或 UDP 游戏用不了？**
这是有意为之：为了防止 UDP 流量绕过节点直连、暴露真实 IP，海外 UDP 被统一拒绝。国内的 UDP 和系统对时（NTP）不受影响，浏览器会自动从 QUIC 切换回 TCP，正常上网不受影响。

**订阅里原来的「自动选择」「香港节点」等分组去哪了？**
脚本会把所有节点合并到唯一的「节点选择」分组里，其他分组会被移除，在这个分组里手动选节点即可。另外：
- 订阅里类型是「直连」的条目（比如「🎯 直连」）不会放进分组，因为选中它就等于直连；
- 「剩余流量」「到期时间」这类信息条目会排到分组最后；
- 依赖订阅分组做中转的节点（`dialer-proxy` 指向分组的）会被去掉，否则配置加载失败，Clash Verge 会继续用订阅原来的规则。

**节点挂了为什么不自动切换？**
有意只放一个手动选择的分组：自动测速选节点时，最快的往往是香港节点，而 Claude 不服务香港。节点挂了时，海外网站、海外 DNS 和国内名单的更新会同时失效。跑一次带 `-Verify` / `--verify` 的检测，`##NODE` 那一行会列出当前还能用的节点，到「代理」页换一个即可。

**关掉 Clash 以后上不了网？**
TUN 模式用的是「假 IP」（198.18.x.x），Clash 退出或崩溃后，系统 DNS 缓存里可能还留着这些假地址。清一下缓存就好：
- Windows（PowerShell）：`ipconfig /flushdns`
- Mac（终端）：`sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder`

**IPv6 要不要关？**
Clash 这边的 IPv6 是关的，但系统网卡的 IPv6 还在。家里宽带有公网 IPv6 时，走 IPv6 的流量（包括 WebRTC）可能不经过 Clash，对方看到的就是你的真实 IPv6。检测脚本会检查系统有没有公网 IPv6，`-Verify` 时还会实测 IPv6 会不会绕过 Clash。报出问题时：
- Windows：控制面板 → 网络和共享中心 → 更改适配器设置 → 右键当前网卡 → 属性，取消勾选「Internet 协议版本 6 (TCP/IPv6)」
- Mac：系统设置 → 网络 → 当前网络 → 详细信息 → TCP/IP，把「配置 IPv6」改成「仅本地链接」
- 或者直接在路由器里关掉 IPv6

**公司电脑上内网打不开？**
标准只认识 `.lan`、`.local`、`.home.arpa`、`.internal`、`.localdomain` 这几个通用的内网后缀。公司自己的内网域名（比如 `corp.example.com`）会被当成海外域名，发到海外 DNS 解析，结果打不开。检测脚本发现这台电脑有这类后缀时会提醒，按 `SKILL.md` 里「公司内网」一节把它加进标准即可。

**国内网站打开慢或打不开？**
先确认选中的节点可用。规则里的国内名单需要通过节点下载，第一次配置可能要等一两分钟；也可以在「规则」页手动更新。

**一定要用 Claude Code 吗？**
不用。`SKILL.md` 是一份普通的 Markdown 操作说明，任何能读文件、执行命令的 AI Agent 都能照着做；不用 AI 也可以手动配置。放在 `~/.claude/skills/` 目录只是为了让 Claude Code 能自动识别。如果这个目录里还有别的 Clash 检测 skill，建议只留一个，不然两套标准会互相报不一致。

---

## 更新

本项目会让 AI Agent 执行仓库里的脚本，所以更新前先确认来源、看一下改了什么。

**1. 确认下载地址是官方仓库**（项目改过一次用户名，早期下载的地址可能是旧的）：

Windows（PowerShell）：

```powershell
git -C "$env:USERPROFILE\.claude\skills\new-pc-clash-setup-claude" remote get-url origin
```

Mac：`git -C ~/.claude/skills/new-pc-clash-setup-claude remote get-url origin`

显示的不是 `https://github.com/ai-doraemon/new-pc-clash-setup-claude.git` 的话，先改过来：

```powershell
git -C "$env:USERPROFILE\.claude\skills\new-pc-clash-setup-claude" remote set-url origin https://github.com/ai-doraemon/new-pc-clash-setup-claude.git
```

Mac：`git -C ~/.claude/skills/new-pc-clash-setup-claude remote set-url origin https://github.com/ai-doraemon/new-pc-clash-setup-claude.git`

**2. 先看改动，再更新**：

```powershell
git -C "$env:USERPROFILE\.claude\skills\new-pc-clash-setup-claude" fetch
```

```powershell
git -C "$env:USERPROFILE\.claude\skills\new-pc-clash-setup-claude" log -p HEAD..origin/main
```

```powershell
git -C "$env:USERPROFILE\.claude\skills\new-pc-clash-setup-claude" pull
```

Mac 把路径换成 `~/.claude/skills/new-pc-clash-setup-claude`。看不懂改动的话，可以让 AI Agent 帮你读一遍再决定。

如果更新内容涉及规则脚本，需要在 Clash Verge 里重新粘贴一次全局扩展脚本。

---

## 项目结构

```
new-pc-clash-setup-claude/
├── SKILL.md                          给 AI Agent 看的操作说明
├── README.md                         本说明
├── LICENSE                           开源协议（MIT）
├── 新电脑配置说明.md                  手动配置的详细步骤
├── assets/
│   └── clash-verge-global-script.js  全局扩展脚本（整套规则都在这里）
├── scripts/
│   ├── windows/clash-check.ps1       Windows 检测脚本（只读）
│   └── mac/clash-check.pl            Mac 检测脚本（只读）
├── evals/
│   └── evals.json                    测试用例：检验 AI Agent 能否按 SKILL.md 正确配置
└── references/
    └── why-rules.md                  每条规则为什么这样设置
```

## 安全说明

- 本项目不包含任何节点、订阅链接、密码或个人信息。
- 检测脚本只读取配置，不会修改 Clash 或系统的任何设置。默认会访问 `api.github.com` 查询最新版本号（加 `-Offline` / `--offline` 可跳过）；加上 `-Verify` / `--verify` 时还会访问几个公开网站来测试路由，向 `time.windows.com` / `time.apple.com` 发一次对时查询（只查询，不改系统时间），并测一遍分组里所有节点的延迟。
- 规则脚本只在 Clash Verge Rev 内部运行，不会上传任何数据。

## 开源协议

本项目以 [MIT 协议](LICENSE) 开源。简单说：

- 任何人都可以免费使用、复制、修改、再发布本项目，包括用于商业用途；
- 唯一的要求是保留原来的版权声明和协议全文（也就是 `LICENSE` 文件里的内容）；
- 本项目「按原样提供」，作者不对使用它造成的任何问题负责。配置代理、修改网络设置前，请自己确认后果。

具体条款以 [LICENSE](LICENSE) 原文（英文）为准。
