# 规则为什么这么排

规则从上往下匹配，命中就停，所以顺序就是优先级。下面按顺序说明（全部写在 `assets/clash-verge-global-script.js` 的 STANDARD 里）。

## 0. STUN / TURN 端口 → 拒绝

端口 3478、3479、5349、19302、19305、19308、19309。

WebRTC 常常直接连 IP。如果对方 IP 在国内（比如 stun.miwifi.com），会被下面的国内 IP 名单放行直连，网页就能拿到本机真实公网 IP。所以要排在最前面直接拒绝。

## 1. Claude 自家域名 → 节点选择

claude.ai、claude.com、anthropic.com、claudeusercontent.com、claudemcpclient.com。放在最前面，不管后面的名单怎么变，Claude 一定走海外。

## 2. 局域网和保留地址 → 直连

127/8、10/8、172.16/12、192.168/16、100.64/10（运营商级 NAT 和 Tailscale 这类）、169.254/16、224/4，以及 .local、.lan、.home.arpa、.internal、.localdomain。

这几个内网后缀同时写进了 `fake-ip-filter`（返回真实 IP），并在 `nameserver-policy` 的最前面指定用 `system`（系统 DNS，也就是路由器或公司 DNS）解析。否则它们会被当成海外域名，发到 1.1.1.1 解析失败，路由器后台、NAS 打不开。公司自己的内网域名各不相同，按 SKILL.md「公司内网」一节自己加。

## 3. B 站和微信 → 直连

B 站海外视频 CDN 用 `AND,((DOMAIN-KEYWORD,mirrorakam),(DOMAIN-SUFFIX,akamaized.net))`，两个条件同时满足才直连。只按后缀会把整个 Akamai 都放直连，只按关键词又太宽。

## 4. UDP 白名单，其余 UDP 拒绝

`AND,((NETWORK,UDP),(GEOSITE,cn)),DIRECT`、`AND,((NETWORK,UDP),(RULE-SET,cncidr)),DIRECT`、`AND,((NETWORK,UDP),(DST-PORT,123)),DIRECT`，然后 `NETWORK,UDP,REJECT`。

第三条是 NTP 对时。time.windows.com、pool.ntp.org 这些时间服务器大多不在国内名单里，没有这一条时会被下面的 `NETWORK,UDP,REJECT` 拒掉（实测 Windows 报 `0x800705B4` 超时）。新电脑出厂时钟偏差大时，所有 HTTPS（包括 DoH）都会证书校验失败，表现为整体断网，很难排查。对时请求直连只会让时间服务器看到本机 IP，不涉及访问内容。

所有节点都设成 `udp: false`。节点不传 UDP 时，mihomo 会跳过指向它的规则继续往下找，最后可能落到 DIRECT（悄悄直连）。所以「节点关 UDP」必须和「其余 UDP 全部拒绝」配套，而且拒绝规则要排在海外规则前面。

代价：海外 QUIC 会退回 TCP（浏览器自动处理），海外语音视频通话和 UDP 游戏用不了；国内 UDP 照常。

## 5. GEOSITE,geolocation-!cn → 节点选择（必须排在国内名单前面）

Loyalsoldier 的 direct 名单里混着大约 700 条海外域名（googletagmanager、google-analytics、doubleclick、gstatic、苹果、微软……）。不先把它们拦走，Claude 网页调用这些统计或资源域名时就会用国内 IP 出去。

## 6. Loyalsoldier direct（域名）/ cncidr（IP，带 no-resolve）→ 直连

名单每天自动更新，经「节点选择」下载。`no-resolve` 的意思是：不为了匹配 IP 规则而在本地解析域名。

## 7. MATCH → 节点选择

兜底绝不能是 DIRECT，没认出来的流量一律走海外。

## 配套设置

- **DNS**：fake-ip；`respect-rules: true`，DNS 查询本身也走规则，所以 1.1.1.1 / 8.8.8.8 的加密 DNS 会经海外出口；`nameserver-policy` 里 `geosite:geolocation-!cn` 排在 `geosite:cn,private` 前面，两份名单里都有的域名按海外处理；节点自己的域名和直连域名用国内 DNS（223.5.5.5、119.29.29.29），节点挂了也不影响国内上网。
- **嗅探**：开着，`parse-pure-ip: true`，`override-destination: false`。程序自己查 DNS、拿 IP 直接连时，从 TLS、QUIC、HTTP 里认出域名再分流。认出的域名只用来判断走哪条规则，不改连接目标。
- **分组**：只有一个「节点选择」（select 类型），里面只有节点、没有 DIRECT。不另建「Claude 出口」之类的额外分组：分组越多，越容易出现某个分组误选 DIRECT 的情况。也不用自动测速（url-test）：从国内测，最快的往往是香港节点，而 Claude 不服务香港。代价是节点挂了不会自动切换，检测脚本的 `-Verify` 会列出还能用的节点。
- **节点过滤**：订阅里 `type: direct` / `dns` 的条目不放进分组（名字叫「🎯 直连」之类，选中就是直连）；「剩余流量」「到期时间」这类信息条目排到最后（select 默认选第一个）；`dialer-proxy` 指向订阅分组的节点去掉（分组被删后，这类节点会让内核加载失败，Clash Verge 会沿用旧配置，可能带直连兜底）。
- **IPv6**：Clash 的 IPv6 是关的，但系统网卡的 IPv6 不归 Clash 管。家里宽带有公网 IPv6 时，建议关掉网卡的 IPv6，检测脚本会检查并实测。
- **Clash Verge 的「DNS 覆写」必须关**：开着会用 Clash Verge 自己的 DNS 设置盖掉上面这套。
- **TUN + 严格路由**：让不认系统代理的程序也进 Clash，同时挡住绕过 TUN 直接发给运营商的 DNS。
