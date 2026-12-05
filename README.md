# 新电脑clash规则一键配置-claude专用版

一个 Claude Code skill：在新的 Windows 或 Mac 电脑上，把 Clash Verge Rev 配成同一套「Claude 走海外、国内直连、不泄露真实 IP」的分流规则，并实测验证。

- `assets/clash-verge-global-script.js`：Clash Verge Rev 全局扩展脚本，整套规则都在这里（不含任何节点）
- `scripts/windows/clash-check.ps1`、`scripts/mac/clash-check.pl`：只读检测和实测
- `新电脑配置说明.md`：不用 Claude Code、手动配置的步骤

## 安装到新电脑

Windows（PowerShell）：

```powershell
git clone https://github.com/stcd99783-cyber/new-pc-clash-setup-claude.git "$env:USERPROFILE\.claude\skills\new-pc-clash-setup-claude"
```

Mac（终端）：

```bash
git clone https://github.com/stcd99783-cyber/new-pc-clash-setup-claude.git ~/.claude/skills/new-pc-clash-setup-claude
```

装好后对 Claude Code 说「帮我在这台新电脑上配 Clash」。

以后更新：在上面的目录里运行 `git pull`。
