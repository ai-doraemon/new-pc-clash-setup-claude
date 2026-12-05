# 新电脑 Clash 规则一键配置（Claude 专用版）

> **适用设备**：Windows 10 / 11（64 位）电脑；macOS 电脑（Apple 芯片和 Intel 芯片都支持）
> **适用软件**：Clash Verge Rev（mihomo 内核）
> **使用方式**：交给 AI Agent（AI 助手）自动配置并检测，推荐；也可以完全手动配置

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
| 国内网站、B 站、微信、局域网 | 直连 |
| 没有被识别出来的流量 | 海外节点（不会默认直连） |
| WebRTC 的 STUN 请求、不需要的 UDP 流量 | 直接拒绝 |

**本项目不包含任何节点、订阅链接或密码。** 节点需要你在每台电脑上自己导入。

---

## 使用前的准备

不管用哪种系统，都需要先准备好：

1. **一个可用的节点**：机场订阅链接，或者你自己的节点信息。
2. **Clash Verge Rev**：到官方发布页 [github.com/clash-verge-rev/clash-verge-rev/releases](https://github.com/clash-verge-rev/clash-verge-rev/releases) 下载最新正式版。注意必须是 **Clash Verge Rev**，不是已停止维护的旧版 Clash Verge，也不是 Clash for Windows。
3. **一个 AI Agent**（推荐）：能读取本地文件、执行终端命令的 AI 助手都可以，例如 Claude Code、Codex 等。有了它，它会带你一步步配置并自动检测。没有也可以，按下文「手动配置」操作。

---

## Windows 电脑怎么用

### 第一步：安装 Clash Verge Rev

1. 在发布页下载文件名以 `x64-setup.exe` 结尾的安装包，双击安装。
2. 安装完成后打开一次 Clash Verge。

### 第二步：安装 Git

到 [git-scm.com](https://git-scm.com/) 下载 Windows 版，安装时一路点「Next」，保持默认选项即可。

### 第三步：下载本项目

按 `Win` 键，搜索并打开 **PowerShell**，粘贴下面这行命令后按回车：

```powershell
git clone https://github.com/stcd99783-cyber/new-pc-clash-setup-claude.git "$env:USERPROFILE\.claude\skills\new-pc-clash-setup-claude"
```

看到 `done` 之类的字样，就是下载完成了。

> 这里默认放在 Claude Code 的 skill 目录，方便它自动识别。用其他 AI Agent 的话，可以换成任何你喜欢的位置，记住路径就行。

### 第四步：让 AI Agent 帮你配置

打开你常用的 AI Agent，对它说（路径换成你实际下载的位置）：

> 请阅读 `C:\Users\你的用户名\.claude\skills\new-pc-clash-setup-claude\SKILL.md`，按里面的步骤帮我在这台电脑上配置 Clash。

如果用的是 Claude Code，因为项目已经放在它的 skill 目录里，直接说「帮我在这台新电脑上配 Clash」就行。

AI Agent 会按顺序带你完成这些事：导入节点、安装规则脚本、打开必要的开关，最后实测你的出口 IP 和每条规则是否正确。中间需要你动手的地方（比如粘贴脚本、输入管理员密码），它会告诉你具体点哪里。

---

## Mac 电脑怎么用

### 第一步：安装 Clash Verge Rev

1. 先确认芯片类型：点屏幕左上角苹果图标 →「关于本机」。
   - 显示 **Apple M1 / M2 / M3 / M4** 等：下载文件名以 `aarch64.dmg` 结尾的安装包
   - 显示 **Intel**：下载文件名以 `x64.dmg` 结尾的安装包
2. 打开 dmg，把 Clash Verge 拖进「应用程序」文件夹。
3. 第一次打开如果提示「无法验证开发者」：到「系统设置 → 隐私与安全性」，在页面下方点「仍要打开」。

### 第二步：安装 Git

打开「终端」（在「启动台」或「聚焦搜索」里搜索「终端」），输入下面的命令后按回车：

```bash
git --version
```

如果弹出窗口提示安装「命令行开发者工具」，点「安装」并等待完成。已经装过的话，会直接显示版本号。

### 第三步：下载本项目

在终端里粘贴下面这行命令后按回车：

```bash
git clone https://github.com/stcd99783-cyber/new-pc-clash-setup-claude.git ~/.claude/skills/new-pc-clash-setup-claude
```

> 和 Windows 一样，用其他 AI Agent 的话，可以换成任何位置。

### 第四步：让 AI Agent 帮你配置

打开你常用的 AI Agent，对它说：

> 请阅读 `~/.claude/skills/new-pc-clash-setup-claude/SKILL.md`，按里面的步骤帮我在这台 Mac 上配置 Clash。

用 Claude Code 的话，直接说「帮我在这台 Mac 上配 Clash」即可。

后续流程和 Windows 一样。Mac 上打开「虚拟网卡模式（TUN）」时会要求输入开机密码，这一步需要你自己输入。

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

4. **选择节点**：在「代理」页的「节点选择」分组里，选一个可用的节点。

更详细的说明见 [新电脑配置说明.md](新电脑配置说明.md)。

---

## 怎么确认配置成功

**最简单的方法**：用浏览器打开 [claude.ai/cdn-cgi/trace](https://claude.ai/cdn-cgi/trace)，找到 `loc=` 这一行。后面**不是 `CN`**，说明访问 Claude 走的是海外出口。

**完整检测**会分两部分检查（命令里的路径按你的实际下载位置修改）：

- **客户端软件**：装的是不是 Clash Verge Rev、是不是最新版；内核是不是 mihomo、版本够不够新（最低 v1.18.10）
- **分流配置**：逐项核对规则、DNS 和各项开关，并实测出口和路由

Windows（PowerShell）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude\skills\new-pc-clash-setup-claude\scripts\windows\clash-check.ps1" -Verify
```

Mac（终端）：

```bash
perl ~/.claude/skills/new-pc-clash-setup-claude/scripts/mac/clash-check.pl --verify
```

结果中每一项以 `√` 开头、最后一行是 `##VERIFY|ok`，就说明配置和标准完全一致。出现 `×` 或 `##CLASHLEAK` 的话，可以把结果发给你的 AI Agent，让它对照 `SKILL.md` 里的「检测出问题怎么修」帮你排查。

---

## 常见问题

**规则脚本会不会被订阅更新冲掉？**
不会。全局扩展脚本每次加载配置都会重新生效，订阅自动更新后规则依然是标准规则。

**为什么海外的语音、视频通话或 UDP 游戏用不了？**
这是有意为之：为了防止 UDP 流量绕过节点直连、暴露真实 IP，海外 UDP 被统一拒绝。国内的 UDP 不受影响，浏览器会自动从 QUIC 切换回 TCP，正常上网不受影响。

**订阅里原来的「自动选择」「香港节点」等分组去哪了？**
脚本会把所有节点合并到唯一的「节点选择」分组里，其他分组会被移除，在这个分组里手动选节点即可。

**国内网站打开慢或打不开？**
先确认选中的节点可用。规则里的国内名单需要通过节点下载，第一次配置可能要等一两分钟；也可以在「规则」页手动更新。

**一定要用 Claude Code 吗？**
不用。`SKILL.md` 是一份普通的 Markdown 操作说明，任何能读文件、执行命令的 AI Agent 都能照着做；不用 AI 也可以手动配置。放在 `~/.claude/skills/` 目录只是为了让 Claude Code 能自动识别。

---

## 更新

本项目更新后，在下载目录里执行 `git pull` 就能获取最新版本（路径按实际位置修改）：

Windows（PowerShell）：

```powershell
git -C "$env:USERPROFILE\.claude\skills\new-pc-clash-setup-claude" pull
```

Mac（终端）：

```bash
git -C ~/.claude/skills/new-pc-clash-setup-claude pull
```

如果更新内容涉及规则脚本，需要在 Clash Verge 里重新粘贴一次全局扩展脚本。

---

## 项目结构

```
new-pc-clash-setup-claude/
├── SKILL.md                          给 AI Agent 看的操作说明
├── README.md                         本说明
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
- 检测脚本只读取配置，不会修改 Clash 的任何设置。默认会访问 `api.github.com` 查询最新版本号（加 `-Offline` / `--offline` 可跳过）；加上 `-Verify` / `--verify` 时还会访问几个公开网站来测试路由。
- 规则脚本只在 Clash Verge Rev 内部运行，不会上传任何数据。
