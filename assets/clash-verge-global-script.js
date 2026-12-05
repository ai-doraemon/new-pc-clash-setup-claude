// 新电脑clash规则一键配置-claude专用版：Clash Verge Rev「全局扩展脚本」
// 版本 v1.1（2026-12-04）。规则和 2026-11-30 在 Windows 上实测通过的标准配置一致
// v1.1：STANDARD 里加了 requirements（客户端和内核的版本要求，给检测脚本用），规则本身没变
//
// 作用：不管导入的是机场订阅还是本地配置，每次加载都把下面这些强制改成标准状态——
//   1. 所有节点 udp:false；全部节点（含 proxy-providers）合并进唯一的 select 分组「节点选择」，订阅自带的其他分组删掉
//   2. dns / sniffer / rule-providers / rules 整块换成标准版（订阅自带的规则全部不要）
//   3. 最前面加 STUN/TURN 端口 REJECT（防 WebRTC 暴露真实 IP）
//   4. TUN 严格路由、关 IPv6、日志 info
// 出错时「宁可断网也不泄露」：规则只剩 MATCH,REJECT，检测脚本会报出来
//
// Windows 和 Mac 通用。只用 ES5 写法（Clash Verge 的脚本引擎对新语法支持不全）
// 下面 STANDARD 那一段是纯 JSON，检测脚本会直接读它做对比：改规则只改这里，别改格式标记

/*STANDARD-BEGIN*/
var STANDARD = {
  "version": "1.1",
  "requirements": {
    "mihomoMin": "1.18.10",
    "mihomoMinReason": "标准 DNS 里的 direct-nameserver 从 mihomo v1.18.10 才有，更老的内核会忽略它",
    "vergeTested": "2.5.10",
    "vergeRepo": "clash-verge-rev/clash-verge-rev",
    "mihomoRepo": "MetaCubeX/mihomo"
  },
  "group": "节点选择",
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
    "fake-ip-filter": ["*.lan", "*.local", "+.msftconnecttest.com", "+.msftncsi.com", "+.ntp.org", "time.*.com", "time.windows.com"],
    "default-nameserver": ["223.5.5.5", "119.29.29.29"],
    "respect-rules": true,
    "nameserver": ["https://1.1.1.1/dns-query", "https://8.8.8.8/dns-query"],
    "proxy-server-nameserver": ["223.5.5.5", "119.29.29.29"],
    "direct-nameserver": ["223.5.5.5", "119.29.29.29"],
    "nameserver-policy": {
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
    "NETWORK,UDP,REJECT",
    "GEOSITE,geolocation-!cn,节点选择",
    "RULE-SET,direct,DIRECT",
    "RULE-SET,cncidr,DIRECT,no-resolve",
    "MATCH,节点选择"
  ]
};
/*STANDARD-END*/

function copyOf(x) { return JSON.parse(JSON.stringify(x)); }

function applyStandard(config) {
  var c = config || {};
  var i;

  // 1) 节点：全部关 UDP。UDP 只会被下面的规则直连国内或拒绝，永远不送进节点
  //    （mihomo 遇到不支持 UDP 的节点会跳过规则、最后静默直连，所以必须和「其余 UDP 全拒」配套）
  var proxies = c.proxies || [];
  var names = [];
  for (i = 0; i < proxies.length; i++) {
    if (!proxies[i] || !proxies[i].name) continue;
    proxies[i].udp = false;
    names.push(proxies[i].name);
  }
  c.proxies = proxies;

  // 订阅用 proxy-providers 提供节点时：一并放进分组，并要求关 UDP
  var providerNames = [];
  var pp = c["proxy-providers"] || {};
  for (var k in pp) {
    if (!pp.hasOwnProperty(k) || !pp[k]) continue;
    providerNames.push(k);
    pp[k].override = pp[k].override || {};
    pp[k].override.udp = false;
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
  for (var t in STANDARD.top) { if (STANDARD.top.hasOwnProperty(t)) c[t] = STANDARD.top[t]; }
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
