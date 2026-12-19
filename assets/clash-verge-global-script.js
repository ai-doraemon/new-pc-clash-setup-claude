// 新电脑clash规则一键配置-claude专用版：Clash Verge Rev「全局扩展脚本」
// 版本 v1.2（2026-12-18）。v1.1 的规则在 2026-11-30 于 Windows 上实测通过；v1.2 的新增项见下方说明，换电脑后要重新实测
// v1.1：STANDARD 里加了 requirements（客户端和内核的版本要求，给检测脚本用），规则本身没变
// v1.2：
//   - 订阅里 type 为 direct / dns 的「节点」不再放进「节点选择」（选中它等于直连）
//   - 「剩余流量」「到期时间」这类信息节点排到分组最后，新电脑默认不会选中它；proxy-providers 里的直接过滤掉
//   - 节点的 dialer-proxy 指向被删掉的分组时，去掉这个节点（否则内核加载失败，Clash Verge 会沿用旧配置）
//   - NTP（UDP 123）直连，避免系统对时失败导致 HTTPS 全部证书报错
//   - home.arpa / internal / localdomain 直连，并用系统 DNS 解析（路由器、NAS、内网）
//   - requirements 里加了国内名单最低条数、时钟误差上限、Claude 不服务的地区（给检测脚本用）
//
// 作用：不管导入的是机场订阅还是本地配置，每次加载都把下面这些强制改成标准状态——
//   1. 所有节点 udp:false；可用节点（含 proxy-providers）合并进唯一的 select 分组「节点选择」，订阅自带的其他分组删掉
//   2. dns / sniffer / rule-providers / rules 整块换成标准版（订阅自带的规则全部不要）
//   3. 最前面加 STUN/TURN 端口 REJECT（防 WebRTC 暴露真实 IP）
//   4. TUN 严格路由、关 IPv6、日志 info
// 出错时「宁可断网也不泄露」：规则只剩 MATCH,REJECT，检测脚本会报出来
//
// Windows 和 Mac 通用。只用 ES5 写法（Clash Verge 的脚本引擎对新语法支持不全）
// 下面 STANDARD 那一段是纯 JSON，检测脚本会直接读它做对比：改规则只改这里，别改格式标记

/*STANDARD-BEGIN*/
var STANDARD = {
  "version": "1.2",
  "requirements": {
    "mihomoMin": "1.18.10",
    "mihomoMinReason": "标准 DNS 里的 direct-nameserver 从 mihomo v1.18.10 才有，更老的内核会忽略它",
    "vergeTested": "2.5.10",
    "vergeRepo": "clash-verge-rev/clash-verge-rev",
    "mihomoRepo": "MetaCubeX/mihomo",
    "skillRepo": "ai-doraemon/new-pc-clash-setup-claude",
    "minRuleCount": { "direct": 50000, "cncidr": 5000 },
    "maxClockSkewSec": 120,
    "claudeUnsupported": ["CN", "HK", "MO", "RU", "BY", "IR", "KP", "SY", "CU"]
  },
  "group": "节点选择",
  "excludeProxyTypes": ["direct", "dns", "reject", "reject-drop", "pass", "compatible"],
  "infoNodePattern": "剩余流量|流量剩余|套餐到期|到期时间|过期时间|下次重置|重置日期|官网|官方网站|expire|traffic",
  "stunPorts": [3478, 3479, 5349, 19302, 19305, 19308, 19309],
  "top": {
    "mode": "rule",
    "ipv6": false,
    "log-level": "info",
    "allow-lan": false
  },
  "dns": {
    "enable": true,
    "ipv6": false,
    "enhanced-mode": "fake-ip",
    "fake-ip-range": "198.18.0.1/16",
    "fake-ip-filter": ["+.lan", "+.local", "+.home.arpa", "+.internal", "+.localdomain", "+.msftconnecttest.com", "+.msftncsi.com", "+.ntp.org", "time.*.com", "time.windows.com", "ntp.*.com"],
    "default-nameserver": ["223.5.5.5", "119.29.29.29"],
    "respect-rules": true,
    "nameserver": ["https://1.1.1.1/dns-query", "https://8.8.8.8/dns-query"],
    "proxy-server-nameserver": ["223.5.5.5", "119.29.29.29"],
    "direct-nameserver": ["223.5.5.5", "119.29.29.29"],
    "nameserver-policy": {
      "+.lan,+.local,+.home.arpa,+.internal,+.localdomain": ["system"],
      "geosite:geolocation-!cn": ["https://1.1.1.1/dns-query", "https://8.8.8.8/dns-query"],
      "geosite:cn,private": ["223.5.5.5", "119.29.29.29"],
      "+.msftconnecttest.com": ["223.5.5.5", "119.29.29.29"],
      "+.msftncsi.com": ["223.5.5.5", "119.29.29.29"]
    }
  },
  "sniffer": {
    "enable": true,
    "force-dns-mapping": true,
    "parse-pure-ip": true,
    "override-destination": false,
    "sniff": {
      "HTTP": { "ports": [80, "8080-8880"] },
      "TLS": { "ports": [443, 8443] },
      "QUIC": { "ports": [443, 8443] }
    },
    "skip-domain": ["+.push.apple.com"]
  },
  "rule-providers": {
    "direct": {
      "type": "http",
      "behavior": "domain",
      "format": "yaml",
      "interval": 86400,
      "proxy": "节点选择",
      "url": "https://raw.githubusercontent.com/Loyalsoldier/clash-rules/release/direct.txt",
      "path": "./ruleset/direct.yaml"
    },
    "cncidr": {
      "type": "http",
      "behavior": "ipcidr",
      "format": "yaml",
      "interval": 86400,
      "proxy": "节点选择",
      "url": "https://raw.githubusercontent.com/Loyalsoldier/clash-rules/release/cncidr.txt",
      "path": "./ruleset/cncidr.yaml"
    }
  },
  "rules": [
    "DOMAIN-SUFFIX,claude.ai,节点选择",
    "DOMAIN-SUFFIX,claude.com,节点选择",
    "DOMAIN-SUFFIX,anthropic.com,节点选择",
    "DOMAIN-SUFFIX,claudeusercontent.com,节点选择",
    "DOMAIN-SUFFIX,claudemcpclient.com,节点选择",
    "IP-CIDR,127.0.0.0/8,DIRECT,no-resolve",
    "IP-CIDR,10.0.0.0/8,DIRECT,no-resolve",
    "IP-CIDR,172.16.0.0/12,DIRECT,no-resolve",
    "IP-CIDR,192.168.0.0/16,DIRECT,no-resolve",
    "IP-CIDR,100.64.0.0/10,DIRECT,no-resolve",
    "IP-CIDR,169.254.0.0/16,DIRECT,no-resolve",
    "IP-CIDR,224.0.0.0/4,DIRECT,no-resolve",
    "DOMAIN-SUFFIX,local,DIRECT",
    "DOMAIN-SUFFIX,lan,DIRECT",
    "DOMAIN-SUFFIX,home.arpa,DIRECT",
    "DOMAIN-SUFFIX,internal,DIRECT",
    "DOMAIN-SUFFIX,localdomain,DIRECT",
    "AND,((DOMAIN-KEYWORD,mirrorakam),(DOMAIN-SUFFIX,akamaized.net)),DIRECT",
    "DOMAIN-SUFFIX,bilibili.com,DIRECT",
    "DOMAIN-SUFFIX,bilivideo.com,DIRECT",
    "DOMAIN-SUFFIX,bilivideo.cn,DIRECT",
    "DOMAIN-SUFFIX,hdslb.com,DIRECT",
    "DOMAIN-SUFFIX,biliapi.net,DIRECT",
    "DOMAIN-SUFFIX,biliapi.com,DIRECT",
    "DOMAIN-SUFFIX,acgvideo.com,DIRECT",
    "DOMAIN-SUFFIX,weixin.qq.com,DIRECT",
    "DOMAIN-SUFFIX,wechat.com,DIRECT",
    "DOMAIN-SUFFIX,weixin.com,DIRECT",
    "DOMAIN-SUFFIX,servicewechat.com,DIRECT",
    "AND,((NETWORK,UDP),(GEOSITE,cn)),DIRECT",
    "AND,((NETWORK,UDP),(RULE-SET,cncidr)),DIRECT",
    "AND,((NETWORK,UDP),(DST-PORT,123)),DIRECT",
    "NETWORK,UDP,REJECT",
    "GEOSITE,geolocation-!cn,节点选择",
    "RULE-SET,direct,DIRECT",
    "RULE-SET,cncidr,DIRECT,no-resolve",
    "MATCH,节点选择"
  ]
};
/*STANDARD-END*/

function copyOf(x) { return JSON.parse(JSON.stringify(x)); }

function inList(list, v) {
  for (var i = 0; i < list.length; i++) { if (list[i] === v) return true; }
  return false;
}

function applyStandard(config) {
  var c = config || {};
  var i;
  var badTypes = STANDARD.excludeProxyTypes;
  var infoRe = new RegExp(STANDARD.infoNodePattern, "i");

  // 1) 节点：全部关 UDP。UDP 只会被下面的规则直连国内或拒绝，永远不送进节点
  //    （mihomo 遇到不支持 UDP 的节点会跳过规则、最后静默直连，所以必须和「其余 UDP 全拒」配套）
  var proxies = [];
  var src = c.proxies || [];
  for (i = 0; i < src.length; i++) {
    if (!src[i] || !src[i].name) continue;
    src[i].udp = false;
    proxies.push(src[i]);
  }

  // dialer-proxy 只能指向现存的节点。原来指向订阅分组的，分组马上要被删掉，内核会加载失败、
  // Clash Verge 会继续用旧配置（可能是订阅自带的直连规则）。所以去掉这类节点；被去掉的节点又被别人引用时，连带去掉
  var changed = true;
  while (changed) {
    changed = false;
    var alive = {};
    for (i = 0; i < proxies.length; i++) alive[proxies[i].name] = true;
    var kept = [];
    for (i = 0; i < proxies.length; i++) {
      var dp = proxies[i]["dialer-proxy"];
      if (dp && !alive[dp]) { changed = true; continue; }
      kept.push(proxies[i]);
    }
    proxies = kept;
  }
  c.proxies = proxies;

  // 能放进分组的节点：排除 direct / dns 这类「假节点」（选中等于直连），信息节点排到最后（select 默认选第一个）
  var names = [];
  var tail = [];
  for (i = 0; i < proxies.length; i++) {
    var t = String(proxies[i].type || "").toLowerCase();
    if (inList(badTypes, t)) continue;
    if (infoRe.test(proxies[i].name)) tail.push(proxies[i].name);
    else names.push(proxies[i].name);
  }
  names = names.concat(tail);

  // 订阅用 proxy-providers 提供节点时：一并放进分组，要求关 UDP，并过滤掉假节点和信息节点
  var providerNames = [];
  var pp = c["proxy-providers"] || {};
  for (var k in pp) {
    if (!pp.hasOwnProperty(k) || !pp[k]) continue;
    providerNames.push(k);
    pp[k].override = pp[k].override || {};
    pp[k].override.udp = false;
    var et = "direct|dns";
    pp[k]["exclude-type"] = pp[k]["exclude-type"] ? pp[k]["exclude-type"] + "|" + et : et;
    var ef = "(?i)" + STANDARD.infoNodePattern;
    pp[k]["exclude-filter"] = pp[k]["exclude-filter"] ? pp[k]["exclude-filter"] + "`" + ef : ef;
  }

  // 2) 分组：只留一个「节点选择」，里面只有节点，没有 DIRECT。没有任何节点时放 REJECT（断网，不泄露）
  var group = { name: STANDARD.group, type: "select" };
  if (names.length) group.proxies = names;
  if (providerNames.length) group.use = providerNames;
  if (!names.length && !providerNames.length) group.proxies = ["REJECT"];
  c["proxy-groups"] = [group];

  // 3) DNS / 嗅探 / 规则集 / 规则：整块换成标准版
  c.dns = copyOf(STANDARD.dns);
  c.sniffer = copyOf(STANDARD.sniffer);
  c["rule-providers"] = copyOf(STANDARD["rule-providers"]);
  var rules = [];
  for (i = 0; i < STANDARD.stunPorts.length; i++) rules.push("DST-PORT," + STANDARD.stunPorts[i] + ",REJECT");
  c.rules = rules.concat(copyOf(STANDARD.rules));

  // 4) 其他：严格路由（挡住绕过 TUN 直发运营商 DNS）、关 IPv6、日志 info（检测脚本靠日志看路由）
  for (var tk in STANDARD.top) { if (STANDARD.top.hasOwnProperty(tk)) c[tk] = STANDARD.top[tk]; }
  c.tun = c.tun || {};
  c.tun["strict-route"] = true;
  return c;
}

function main(config, profileName) {
  try {
    return applyStandard(config);
  } catch (e) {
    // 宁可断网也不泄露：任何异常都只留一条 MATCH,REJECT
    try { config.rules = ["MATCH,REJECT"]; } catch (e2) {}
    return config;
  }
}
