#!/usr/bin/perl
# 新电脑clash规则一键配置-claude专用版：Mac 检测脚本（只读，不改任何设置）
# 只用 macOS 自带的 perl 核心模块（JSON::PP）和 curl，不需要装任何东西
# 标准来源：assets/clash-verge-global-script.js 里 /*STANDARD-BEGIN*/ 和 /*STANDARD-END*/ 之间的 JSON
# 和 Windows 版 scripts/windows/clash-check.ps1 是同一套检测逻辑：改一边记得同步另一边
#
# 用法：
#   perl clash-check.pl              只读体检
#   perl clash-check.pl --verify     体检 + 实测（真的发几个请求，看出口国家和每个请求命中的规则）
#   --dir <目录>                      自动找不到 Clash Verge 配置目录时指定
#   --offline                         不联网查最新版本（默认会访问 api.github.com 查询 Clash Verge Rev 和 mihomo 的最新版本号）
# 输出格式和 Windows 版相同：√ / ! / × 开头的说明行，##CLASH|…、##CLASHLEAK|…、##VERSION|…、##EGRESS|…、##ROUTE|…、##VERIFY|…
use strict;
use warnings;
use JSON::PP;
use File::Basename qw(dirname);
use File::Spec;

my ($VERIFY, $DIR, $OFFLINE) = (0, '', 0);
for (my $i = 0; $i < @ARGV; $i++) {
    if ($ARGV[$i] eq '--verify') { $VERIFY = 1 }
    elsif ($ARGV[$i] eq '--offline') { $OFFLINE = 1 }
    elsif ($ARGV[$i] eq '--dir') { $DIR = $ARGV[++$i] // '' }
}
my $here = dirname(File::Spec->rel2abs($0));
my $skill = dirname(dirname($here));
my $asset = "$skill/assets/clash-verge-global-script.js";

sub slurp { my $f = shift; open(my $fh, '<:raw', $f) or return undef; local $/; my $t = <$fh>; close $fh; return $t; }
sub unq { my $s = shift // ''; $s =~ s/^\s+|\s+$//g; return $1 if $s =~ /^"(.*)"$/ || $s =~ /^'(.*)'$/; return $s; }

my @ITEMS;
sub item {
    my ($state, $msg, $leak) = @_;
    push @ITEMS, { state => $state, msg => $msg, leak => $leak ? 1 : 0 };
    my $mark = $state eq 'ok' ? '√' : $state eq 'warn' ? '!' : '×';
    print "  $mark $msg\n";
}
sub finish { my ($s, $m) = @_; print "##CLASH|$s|$m\n"; exit(($s eq 'ok' || $s eq 'warn') ? 0 : 1); }

sub top_block {   # 顶层块：从「key:」到下一个顶格行
    my ($lines, $key) = @_;
    for (my $i = 0; $i < @$lines; $i++) {
        next unless $lines->[$i] =~ /^\Q$key\E:(\s|$)/;
        my $j = $i + 1;
        $j++ while $j < @$lines && ($lines->[$j] eq '' || $lines->[$j] =~ /^[ \t]/);
        $j-- while $j > $i + 1 && $lines->[$j - 1] =~ /^\s*$/;
        return join("\n", @$lines[$i .. $j - 1]);
    }
    return undef;
}
sub flat_yaml {   # YAML 块 → 「路径=值」列表（只支持运行配置里会出现的写法）
    my $text = shift;
    my (@out, @stack, %count, %order);
    for my $raw (split /\r?\n/, $text) {
        next if $raw =~ /^\s*$/ || $raw =~ /^\s*#/;
        my ($sp) = $raw =~ /^( *)/; my $ind = length $sp;
        (my $s = $raw) =~ s/^\s+|\s+$//g;
        $s = $1 if $s !~ /^["']/ && $s =~ /^(.*?)\s+#.*$/;
        if ($s =~ /^-(\s|$)/) {
            pop @stack while @stack && $stack[-1][0] > $ind;
            my $parent = @stack ? $stack[-1][1] : '';
            my $n = $count{$parent}++ // 0;
            push @out, sprintf('%s[%d]=%s', $parent, $n, unq(substr($s, 1)));
            next;
        }
        pop @stack while @stack && $stack[-1][0] >= $ind;
        my $parent = @stack ? $stack[-1][1] : '';
        my ($k, $v);
        if ($s =~ /:$/) { $k = unq(substr($s, 0, -1)); }
        else {
            my $i = index($s, ': ');
            if ($i < 0) { push @out, "$parent=$s"; next; }
            $k = unq(substr($s, 0, $i)); $v = substr($s, $i + 2); $v =~ s/^\s+|\s+$//g;
        }
        my $path = $parent ne '' ? "$parent.$k" : $k;
        push @{ $order{$parent} }, $k;
        if (!defined $v || $v eq '') { push @stack, [$ind, $path]; }
        elsif ($v =~ /^\[(.*)\]$/) { my $n = 0; for my $x (split /,/, $1) { next unless $x =~ /\S/; push @out, sprintf('%s[%d]=%s', $path, $n++, unq($x)); } }
        elsif ($v eq '{}' || $v eq '[]') { }
        else { push @out, "$path=" . unq($v); }
    }
    for my $p (keys %order) { push @out, "$p#顺序=" . join(' → ', @{ $order{$p} }) if $p =~ /nameserver-policy$/; }
    return @out;
}
sub jscalar { my $v = shift; return JSON::PP::is_bool($v) ? ($v ? 'true' : 'false') : "$v"; }
sub flat_json {   # 标准版 JSON → 同样的「路径=值」
    my ($o, $path, $out) = @_;
    if (ref $o eq 'HASH') { flat_json($o->{$_}, "$path.$_", $out) for sort keys %$o; }
    elsif (ref $o eq 'ARRAY') { for my $i (0 .. $#$o) { if (ref $o->[$i] eq 'HASH') { flat_json($o->[$i], "$path\[$i\]", $out) } else { push @$out, "$path\[$i\]=" . jscalar($o->[$i]) } } }
    else { push @$out, "$path=" . jscalar($o); }
}
sub compare_flat {
    my ($what, $want, $have) = @_;
    my %h = map { $_ => 1 } @$have; my %w = map { $_ => 1 } @$want;
    my @miss = grep { !$h{$_} } @$want; my @more = grep { !$w{$_} } @$have;
    my (%mk, @d);
    for (@miss) { my ($k, $v) = split /=/, $_, 2; $mk{$k} = $v; }
    for (@more) {
        my ($k, $v) = split /=/, $_, 2;
        if (exists $mk{$k}) { push @d, "$k 应为「$mk{$k}」，现在是「$v」"; delete $mk{$k}; } else { push @d, "多了 $k=$v"; }
    }
    push @d, "少了 $_=$mk{$_}" for sort keys %mk;
    return map { "$what：$_" } @d;
}
my %TYPE = ('DOMAIN' => 'Domain', 'DOMAIN-SUFFIX' => 'DomainSuffix', 'DOMAIN-KEYWORD' => 'DomainKeyword', 'DOMAIN-REGEX' => 'DomainRegex', 'IP-CIDR' => 'IPCIDR', 'IP-CIDR6' => 'IPCIDR',
    'SRC-IP-CIDR' => 'SrcIPCIDR', 'DST-PORT' => 'DstPort', 'SRC-PORT' => 'SrcPort', 'GEOSITE' => 'GeoSite', 'GEOIP' => 'GeoIP', 'RULE-SET' => 'RuleSet', 'MATCH' => 'Match', 'NETWORK' => 'Network',
    'PROCESS-NAME' => 'Process', 'PROCESS-PATH' => 'ProcessPath');
sub api_rule {   # 配置写法 → 控制接口 /rules 的写法
    my $r = shift;
    if ($r =~ /^(AND|OR|NOT),\((.*)\),([^,()]+)$/) {
        my ($op, $inner, $tg) = ($1, $2, $3);
        $inner =~ s/^\(+|\)+$//g;
        my @parts = map { my ($k, $v) = split /,/, $_, 2; $k =~ s/^\s+|\s+$//g; $v =~ s/^\s+|\s+$//g; '(' . ($TYPE{uc $k} // $k) . ",$v)" } split /\),\s*\(/, $inner;
        my $sep = $op eq 'AND' ? ' && ' : $op eq 'OR' ? ' || ' : ' ';
        return "$op|(" . join($sep, @parts) . ")|$tg";
    }
    my @f = grep { $_ ne 'no-resolve' } map { s/^\s+|\s+$//gr } split /,/, $r;
    my $t = $TYPE{uc $f[0]} // $f[0];
    return "Match||$f[1]" if $t eq 'Match';
    return "$t|$f[1]|$f[2]";
}
sub fmt_rule { my @f = split /\|/, shift, -1; return $f[1] ne '' ? "$f[0],$f[1] → $f[2]" : "$f[0] → $f[2]"; }

# ---------- 读标准版 ----------
print "【Clash 体检】和标准配置（全局扩展脚本里的 STANDARD）逐项对比\n";
my $assetText = slurp($asset);
if (!defined $assetText) { item('bad', "找不到 $asset"); finish('error', 'skill 文件不完整'); }
my ($stdJson) = $assetText =~ m{/\*STANDARD-BEGIN\*/\s*var STANDARD\s*=\s*(\{.*\})\s*;\s*/\*STANDARD-END\*/}s;
if (!$stdJson) { item('bad', '全局扩展脚本里找不到 STANDARD 段'); finish('error', 'skill 文件不完整'); }
my $STD = JSON::PP->new->decode($stdJson);   # 不解码 UTF-8：中文一律按原始字节比较，和读进来的文件、curl 输出一致
my ($nspBlock) = $stdJson =~ /"nameserver-policy"\s*:\s*\{(.*?)\}\s*\}/s;   # 映射的键顺序只对 nameserver-policy 有意义，JSON::PP 不保序，单独从原文取
my @nspOrder = defined $nspBlock ? ($nspBlock =~ /"([^"]+)"\s*:\s*\[/g) : ();
my $GROUP = $STD->{group};
my @want = ((map { "DstPort|$_|REJECT" } @{ $STD->{stunPorts} }), (map { api_rule($_) } @{ $STD->{rules} }));

# ---------- 找 Clash Verge ----------
my @cands = grep { $_ ne '' } ($DIR, "$ENV{HOME}/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev", "$ENV{HOME}/.config/io.github.clash-verge-rev.clash-verge-rev", "$ENV{HOME}/.local/share/io.github.clash-verge-rev.clash-verge-rev");
my ($dir) = grep { -f "$_/clash-verge.yaml" } @cands;
if (!$dir) { item('bad', '找不到 Clash Verge Rev 的配置目录（没装，或者装了还没启动过一次）'); finish('error', '找不到 Clash Verge Rev'); }
my $rt = slurp("$dir/clash-verge.yaml") // '';
my @rtLines = split /\r?\n/, $rt;
my ($unix) = $rt =~ /^external-controller-unix:\s*(\S+)/m; $unix = unq($unix) if defined $unix;
my ($ctl) = $rt =~ /^external-controller:\s*(\S+)/m; $ctl = unq($ctl // '');
$ctl = "127.0.0.1:$1" if $ctl =~ /^:(\d+)$/; $ctl =~ s/^0\.0\.0\.0/127.0.0.1/;
my ($secret) = $rt =~ /^secret:\s*(.*?)\s*$/m; $secret = unq($secret // '');
my ($mixed) = $rt =~ /^mixed-port:\s*(\d+)/m; $mixed //= 7897;
if (!(defined $unix && -S $unix)) {   # 运行配置里写的 socket 不在时，找系统里真实存在的
    my @socks = grep { -S $_ } (glob('/tmp/verge/*.sock'), glob('/tmp/verge-mihomo*.sock'), glob('/var/tmp/verge/*.sock'));
    $unix = $socks[0] if @socks;
}
sub curl_api {
    my ($path, %o) = @_;
    my @cmd = ('curl', '-s', '--max-time', ($o{max} // 5), '--noproxy', '*');
    push @cmd, ('-H', "Authorization: Bearer $secret") if $secret ne '';
    push @cmd, ('-N', '-o', $o{out}) if $o{out};
    if ($ctl ne '' && !$o{sock}) { push @cmd, "http://$ctl$path"; }
    elsif (defined $unix && -S $unix) { push @cmd, ('--unix-socket', $unix, "http://localhost$path"); }
    else { return undef; }
    return \@cmd;
}
my $USE_SOCK = 0;
sub api {
    my $path = shift;
    my $cmd = curl_api($path, sock => $USE_SOCK) or die "no controller\n";
    open(my $fh, '-|', @$cmd) or die "curl\n";
    local $/; my $t = <$fh>; close $fh;
    die "empty\n" unless defined $t && $t ne '';
    return JSON::PP->new->decode($t);
}
my $okHttp = eval { $ctl ne '' && api('/version') && 1 };
$USE_SOCK = 1 unless $okHttp;

# ---------- 客户端软件：装的是不是 Clash Verge Rev、版本新不新 ----------
sub ver_nums { my $v = shift // ''; return $v =~ /(\d+)\.(\d+)(?:\.(\d+))?/ ? ($1, $2, $3 // 0) : (); }
sub cmp_ver {   # a<b 返回 -1，相等 0，a>b 返回 1；读不出版本号返回 undef
    my @x = ver_nums(shift); my @y = ver_nums(shift);
    return undef unless @x && @y;
    for my $i (0 .. 2) { return -1 if $x[$i] < $y[$i]; return 1 if $x[$i] > $y[$i]; }
    return 0;
}
sub latest_tag {   # GitHub 上最新正式版的版本号；先经 Clash 代理，不通再直连
    my $repo = shift;
    return '' if $OFFLINE;
    for my $via (['-x', "http://127.0.0.1:$mixed"], ['--noproxy', '*']) {
        open(my $fh, '-|', 'curl', @$via, '-s', '--max-time', '8', '-H', 'Accept: application/vnd.github+json', "https://api.github.com/repos/$repo/releases/latest") or next;
        local $/; my $j = <$fh> // ''; close $fh;
        return $1 if $j =~ /"tag_name"\s*:\s*"([^"]+)"/;
    }
    return '';
}
my $REQ = $STD->{requirements} || {};
print "【客户端软件】\n";
item('bad', '装的是已停止维护的旧版 Clash Verge（不是 Clash Verge Rev）。请卸载后安装 Clash Verge Rev') if $dir =~ m{/clash-verge/?$};
my $vergeVer = '';
{   # 先找正在运行的 App，再找常见安装位置，读 Info.plist 里的版本号
    my @apps;
    if (open(my $ps, '-|', 'ps -axo comm= 2>/dev/null')) { while (<$ps>) { push @apps, $1 if m{^(.*?\.app)/Contents/MacOS/}i && /verge/i; } close $ps; }
    push @apps, '/Applications/Clash Verge.app', "$ENV{HOME}/Applications/Clash Verge.app";
    for my $app (@apps) {
        my $pl = slurp("$app/Contents/Info.plist") // next;
        if ($pl =~ m{<key>CFBundleShortVersionString</key>\s*<string>([^<]+)</string>}) { $vergeVer = $1; last; }
        if (open(my $d, '-|', 'defaults', 'read', "$app/Contents/Info", 'CFBundleShortVersionString')) { my $v = <$d> // ''; close $d; chomp $v; if ($v ne '') { $vergeVer = $v; last; } }
    }
}
my $vergeLatest = latest_tag($REQ->{vergeRepo} // 'clash-verge-rev/clash-verge-rev');
if ($vergeVer eq '') { item('warn', '读不到 Clash Verge Rev 的版本号（装在别的位置？）'); print "##VERSION|客户端|warn||$vergeLatest|读不到已装版本\n"; }
else {
    my $c = cmp_ver($vergeVer, $vergeLatest);
    if ($OFFLINE) { item('ok', "Clash Verge Rev $vergeVer（离线模式，没查最新版本）"); print "##VERSION|客户端|ok|$vergeVer||离线模式\n"; }
    elsif ($vergeLatest eq '') { item('warn', "Clash Verge Rev $vergeVer（查不到最新版本号：没联网或 GitHub 访问受限）"); print "##VERSION|客户端|warn|$vergeVer||查不到最新版本\n"; }
    elsif (defined $c && $c < 0) { item('warn', "Clash Verge Rev $vergeVer，不是最新版（最新 $vergeLatest）。建议到官方发布页更新"); print "##VERSION|客户端|warn|$vergeVer|$vergeLatest|有新版本\n"; }
    else { item('ok', "Clash Verge Rev $vergeVer（已是最新）"); print "##VERSION|客户端|ok|$vergeVer|$vergeLatest|已是最新\n"; }
    my $old = cmp_ver($vergeVer, '2.0.0');
    item('warn', "Clash Verge Rev $vergeVer 太旧，本 skill 只在 " . ($REQ->{vergeTested} // '2.5') . ' 上实测过，建议更新') if defined $old && $old < 0;
}
my $vg = slurp("$dir/verge.yaml") // '';
item('warn', '用的是 Alpha（测试版）内核。建议到 设置 → 内核 切回正式版 verge-mihomo') if $vg =~ /^clash_core:\s*\S*alpha/m;

# ---------- 问正在运行的内核 ----------
my ($ver, $cfg, $rules, $px);
eval { $ver = api('/version'); $cfg = api('/configs'); $rules = api('/rules')->{rules}; $px = api('/proxies')->{proxies}; 1 }
    or do { item('bad', '连不上 Clash 内核：Clash Verge 没开，或者内核没在运行'); finish('error', '连不上 Clash 内核'); };

# 内核：必须是 mihomo（Clash Meta），版本不能低于标准要求
my $kver = $ver->{version} // '';
my $kmin = $REQ->{mihomoMin} // '1.18.10';
my $kLatest = latest_tag($REQ->{mihomoRepo} // 'MetaCubeX/mihomo');
my $kc = cmp_ver($kver, $kmin);
if (!$ver->{meta}) { item('bad', "内核不是 mihomo（$kver）：标准里的 GEOSITE、RULE-SET、嗅探、respect-rules 都用不了。到 设置 → 内核 选 verge-mihomo"); print "##VERSION|内核|bad|$kver|$kLatest|不是 mihomo 内核\n"; }
elsif (defined $kc && $kc < 0) { item('bad', "mihomo 内核 $kver 太旧，最低要 v$kmin：" . ($REQ->{mihomoMinReason} // '') . '。请更新 Clash Verge Rev（内核随客户端更新）'); print "##VERSION|内核|bad|$kver|$kLatest|低于最低要求 v$kmin\n"; }
elsif ($kLatest ne '' && (cmp_ver($kver, $kLatest) // 0) < 0) { item('ok', "mihomo 内核 $kver（满足最低要求 v$kmin；上游最新 $kLatest，会随 Clash Verge Rev 更新）"); print "##VERSION|内核|ok|$kver|$kLatest|满足要求，上游有新版\n"; }
else { item('ok', "mihomo 内核 $kver（满足最低要求 v$kmin" . ($kLatest ne '' ? '，已是最新' : '') . '）'); print "##VERSION|内核|ok|$kver|$kLatest|满足要求\n"; }

print "【分流配置】\n";
# Clash Verge 自己的设置（verge.yaml，界面上的开关）
if ($vg ne '') {
    if ($vg =~ /^enable_dns_settings:\s*true/m) { item('bad', 'Clash Verge 的「DNS 覆写」开着：它会用自己的 DNS 设置盖掉标准 DNS（国内 DoH、不走规则 → DNS 泄露）。到 设置 → DNS 覆写 关掉', 1); }
    else { item('ok', '「DNS 覆写」关着（标准 DNS 生效）'); }
}

my $gnow = $px->{GLOBAL} ? ($px->{GLOBAL}{now} // '') : '';
if (($cfg->{mode} // '') eq 'rule') { item('ok', '规则模式'); }
else {
    my $leak = $cfg->{mode} eq 'direct' || ($cfg->{mode} eq 'global' && ($gnow eq 'DIRECT' || $gnow eq ''));
    item('bad', "Clash 是「$cfg->{mode}」模式，规则全部被跳过。到 Clash Verge 首页切回「规则」", $leak);
}
item('warn', 'GLOBAL 分组选的是 DIRECT（万一切到全局模式会全部直连）') if $gnow eq 'DIRECT';
my $tun = $cfg->{tun} || {};
if (!$tun->{enable}) { item('bad', 'TUN（虚拟网卡模式）没开：不认系统代理的程序会绕过 Clash 直连'); }
elsif (!$tun->{'strict-route'}) { item('bad', 'TUN 开了但严格路由没开（DNS 可能绕过 TUN 直接发给运营商）'); }
else { item('ok', 'TUN 和严格路由都开着'); }
if ($cfg->{sniffing}) { item('ok', '嗅探在工作') } else { item('bad', '嗅探没开') }
item('warn', 'Clash 开着 IPv6（标准是关的）') if $cfg->{ipv6};

# 控制接口返回的写法大小写不固定（比如 NETWORK,UDP 会变成 Network,udp），比较时一律转小写（Windows 版的 -eq 本来就不分大小写）
@want = map { lc } @want;
my @run = map { lc "$_->{type}|$_->{payload}|$_->{proxy}" } @$rules;
if (join("\n", @want) eq join("\n", @run)) { item('ok', sprintf('%d 条规则和标准完全一致（顺序也一样，含 %d 条 STUN 拒绝）', scalar @want, scalar @{ $STD->{stunPorts} })); }
else {
    my %r = map { $_ => 1 } @run; my %w = map { $_ => 1 } @want;
    my @miss = grep { !$r{$_} } @want; my @more = grep { !$w{$_} } @run;
    item('bad', sprintf('少了 %d 条规则：%s', scalar @miss, join('；', map { fmt_rule($_) } @miss[0 .. ($#miss < 5 ? $#miss : 5)]))) if @miss;
    item('bad', sprintf('多了 %d 条规则：%s', scalar @more, join('；', map { fmt_rule($_) } @more[0 .. ($#more < 5 ? $#more : 5)]))) if @more;
    if (!@miss && !@more) {
        my $k = 0; $k++ while $k < @want && $want[$k] eq $run[$k];
        item('bad', sprintf('规则顺序变了：第 %d 条应为「%s」，现在是「%s」', $k + 1, fmt_rule($want[$k]), fmt_rule($run[$k])));
    }
}
my $last = @run ? $run[-1] : '';
item('bad', '兜底规则是 DIRECT：没认出来的流量全部用本机 IP 直连', 1) if $last =~ /^match\|.*\|direct$/;
item('bad', '规则只剩 MATCH,REJECT：全局扩展脚本运行出错了（它在出错时故意断网防泄露）') if $last eq q{match||reject} && @run < 10;

my %GT = map { $_ => 1 } qw(Selector URLTest Fallback LoadBalance Relay);
my @groups = grep { $GT{ $px->{$_}{type} // '' } && $_ ne 'GLOBAL' } keys %$px;
my $g = $px->{$GROUP};
if (!$g || !$GT{ $g->{type} // '' }) { item('bad', "没有「$GROUP」分组"); }
elsif (($g->{now} // '') eq 'DIRECT') { item('bad', "「$GROUP」当前选的是 DIRECT", 1); }
elsif (grep { $_ eq 'DIRECT' } @{ $g->{all} || [] }) { item('bad', "「$GROUP」里有 DIRECT 选项"); }
elsif (($g->{now} // '') eq 'REJECT') { item('bad', "「$GROUP」当前是 REJECT（没有可用节点：先导入订阅或节点）"); }
else { item('ok', sprintf('「%s」出口：%s（共 %d 个节点，没有 DIRECT）', $GROUP, $g->{now}, scalar @{ $g->{all} || [] })); }
my @others = grep { $_ ne $GROUP } @groups;
if (@others) { item('bad', '多出分组：' . join('、', sort @others) . '（全局扩展脚本没生效？）', scalar(grep { ($px->{$_}{now} // '') eq 'DIRECT' } @others)); }
my %PT = map { $_ => 1 } qw(Vless Vmess Shadowsocks ShadowsocksR Trojan Hysteria Hysteria2 Tuic WireGuard Socks5 Http Snell Ssh AnyTLS Mieru);
my @udpOn = sort grep { $PT{ $px->{$_}{type} // '' } && $px->{$_}{udp} } keys %$px;
if (@udpOn) { item('warn', sprintf('%d 个节点开着 UDP（标准是全部关闭）：%s', scalar @udpOn, join('、', @udpOn[0 .. ($#udpOn < 3 ? $#udpOn : 3)]))); }
else { item('ok', '所有节点都关了 UDP'); }

for my $s ('dns', 'sniffer', 'rule-providers') {
    my $rb = top_block(\@rtLines, $s);
    if (!defined $rb) { item('bad', "运行配置里没有 $s"); next; }
    my @wl; flat_json($STD->{$s}, $s, \@wl);
    push @wl, "dns.nameserver-policy#顺序=" . join(' → ', @nspOrder) if $s eq 'dns' && @nspOrder;
    my @d = compare_flat($s, \@wl, [flat_yaml($rb)]);
    if (@d) { item('bad', join('；', @d[0 .. ($#d < 3 ? $#d : 3)])); } else { item('ok', "$s 设置和标准一致"); }
}
eval {
    my $prov = api('/providers/rules')->{providers};
    for my $pp (['direct', 50000], ['cncidr', 5000]) {
        my $p = $prov->{ $pp->[0] };
        if (!$p) { item('bad', "国内名单 $pp->[0] 没加载"); next; }
        if (($p->{ruleCount} // 0) < $pp->[1]) { item('bad', "国内名单 $pp->[0] 只有 $p->{ruleCount} 条（下载失败：节点不通？到「规则」页手动更新）"); }
        else { item('ok', "国内名单 $pp->[0]：$p->{ruleCount} 条"); }
    }
    1;
} or item('warn', '读不到国内名单的状态');
my $geo = "$dir/geosite.dat";
item('warn', 'geosite.dat 超过 45 天没更新（设置里「更新 GeoData」）') if -f $geo && -M $geo > 45;

# 全局扩展脚本 和 当前配置自己的扩展
if (my $pt = slurp("$dir/profiles.yaml")) {
    my ($gb) = $pt =~ /^- uid: Script\s*\n(.*?)(?=^- uid: |\z)/ms;
    my ($gfile) = defined $gb ? $gb =~ /^\s+file:\s*(\S+)/m : ();
    my $gtext = slurp("$dir/profiles/" . ($gfile // 'Script.js')) // '';
    my $norm = sub { my $x = shift; $x =~ s/\r\n/\n/g; $x =~ s/^\s+|\s+$//g; $x };
    if ($norm->($gtext) eq $norm->($assetText)) { item('ok', "全局扩展脚本是本 skill 的 v$STD->{version}"); }
    elsif ($gtext =~ /STANDARD-BEGIN/) { item('warn', '全局扩展脚本是本 skill 的，但和 skill 里的版本不完全一样（改过或旧版）'); }
    else { item('warn', '全局扩展脚本不是本 skill 的（如果其他项都通过，说明规则是用别的方式配的，状态仍然一致）'); }
    if ($pt =~ /^current:\s*(\S+)/m) {
        my $cur = $1;
        my ($cb) = $pt =~ /^- uid: \Q$cur\E\s*\n(.*?)(?=^- uid: |\z)/ms;
        for my $kind (qw(merge script rules groups)) {
            next unless defined $cb && $cb =~ /^\s+\Q$kind\E:\s*(\S+)/m;
            my $uid = $1;
            my ($fb) = $pt =~ /^- uid: \Q$uid\E\s*\n(.*?)(?=^- uid: |\z)/ms;
            next unless defined $fb && $fb =~ /^\s+file:\s*(\S+)/m;
            my $body = slurp("$dir/profiles/$1") // next;
            my $rest = join '', grep { /\S/ && !/^\s*(#|\/\/)/ && !/^\s*(prepend|append|delete):\s*\[\]\s*$/ && !/^\s*(function main\(config, profileName\) \{|return config;|\})\s*$/ } split /\r?\n/, $body;
            item('warn', "当前配置自己的「$kind」扩展里有内容（可能和全局扩展脚本打架，建议清空）") if $rest ne '';
        }
    }
}

# ---------- 体检结论 ----------
my @bad = grep { $_->{state} eq 'bad' } @ITEMS; my @warn = grep { $_->{state} eq 'warn' } @ITEMS; my @leak = grep { $_->{leak} } @ITEMS;
print '##CLASHLEAK|yes|' . join('；', map { $_->{msg} } @leak) . "\n" if @leak;
my $fs = @bad ? 'bad' : @warn ? 'warn' : 'ok';
my $fm = @bad ? scalar(@bad) . ' 处不一致：' . $bad[0]{msg} : @warn ? '一致，但' . join('；', map { $_->{msg} } @warn) : sprintf('和标准一致（%d 条规则，mihomo %s）', scalar @want, $ver->{version});
finish($fs, $fm) unless $VERIFY;
print "##CLASH|$fs|$fm\n";

# ---------- 实测 ----------
print "\n【实测】真的发请求，看出口国家和每个请求命中的规则（百度、B 站 CDN 是直连，对方能看到本机 IP，属正常）\n";
my $vf = 0;
my $proxy = "http://127.0.0.1:$mixed";
sub trace { my @a = @_; open(my $fh, '-|', 'curl', '-s', '--max-time', '12', @a, 'https://claude.ai/cdn-cgi/trace') or return ''; local $/; my $t = <$fh> // ''; close $fh; return $t; }
for my $case (['代理端口', ['-x', $proxy]], ($tun->{enable} ? (['TUN', ['--noproxy', '*']]) : ())) {
    my $t = trace(@{ $case->[1] });
    my ($loc) = $t =~ /^loc=(\w+)/m; my ($ip) = $t =~ /^ip=(\S+)/m;
    if (!$loc) { $vf++; print "##EGRESS|$case->[0]|bad|访问 claude.ai 失败（节点不通？）\n"; }
    elsif ($loc eq 'CN') { $vf++; print "##EGRESS|$case->[0]|bad|claude.ai 看到的出口在中国（$ip）\n"; }
    else { print "##EGRESS|$case->[0]|ok|claude.ai 看到的出口：$loc $ip\n"; }
}
my $tmp = "/tmp/clash-setup-log-$$.txt";
unlink $tmp;
my $lc = curl_api('/logs?level=info', sock => $USE_SOCK, out => $tmp, max => 25);
my $pid = fork();
if (defined $pid && $pid == 0) { open(STDOUT, '>', '/dev/null'); open(STDERR, '>', '/dev/null'); exec(@$lc); exit 1; }
sleep 3;
my @tests = (
    ['claude.ai', 'https://claude.ai/', 'claude.ai', 'DomainSuffix(claude.ai)', $GROUP],
    ['api.anthropic.com', 'https://api.anthropic.com/', 'api.anthropic.com', 'DomainSuffix(anthropic.com)', $GROUP],
    ['googletagmanager', 'https://www.googletagmanager.com/gtm.js', 'www.googletagmanager.com', 'GeoSite(geolocation-!cn)', $GROUP],
    ['doubleclick', 'https://stats.g.doubleclick.net/', 'stats.g.doubleclick.net', 'GeoSite(geolocation-!cn)', $GROUP],
    ['百度（国内名单）', 'https://www.baidu.com/', 'www.baidu.com', 'RuleSet(direct)', 'DIRECT'],
    ['B站海外CDN', 'https://upos-hz-mirrorakam.akamaized.net/', 'upos-hz-mirrorakam.akamaized.net', 'AND(', 'DIRECT'],
);
system('curl', '-x', $proxy, '-s', '-o', '/dev/null', '--max-time', '10', $_->[1]) for @tests;
if ($tun->{enable}) {
    system('curl', '--noproxy', '*', '-k', '-s', '-o', '/dev/null', '--max-time', '8', '--resolve', 'www.googletagmanager.com:443:223.5.5.5', 'https://www.googletagmanager.com/');
    system('curl', '--noproxy', '*', '-k', '-s', '-o', '/dev/null', '--max-time', '8', 'https://223.5.5.5/');
}
waitpid($pid, 0) if defined $pid && $pid > 0;
my @logs;
if (open(my $fh, '<:raw', $tmp)) { while (my $l = <$fh>) { my $o = eval { JSON::PP->new->decode($l) }; push @logs, $o->{payload} if $o && $o->{payload}; } close $fh; unlink $tmp; }
if (!@logs) { print "##ROUTE|日志|bad|没收到内核日志（Clash Verge 设置里把日志级别改成 info）\n##VERIFY|bad|收不到日志，没法看路由\n"; exit 1; }
for my $t (@tests) {
    my ($name, undef, $host, $rule, $out) = @$t;
    my @hit = grep { /--> \Q$host\E:\d+ match / } @logs;
    if (!@hit) { $vf++; print "##ROUTE|$name|bad|日志里没看到这个请求\n"; next; }
    my @good = grep { /match \Q$rule\E/ && /using \Q$out\E(\[|$)/ } @hit;
    if (@good) { my ($a, $b) = $good[0] =~ /match (.+?) using (.+)$/; print "##ROUTE|$name|ok|$a → $b\n"; }
    else { $vf++; my ($a, $b) = $hit[0] =~ /match (.+?) using (.+)$/; print "##ROUTE|$name|bad|实际：$a → $b；应该：$rule → $out\n"; }
}
if ($tun->{enable}) {
    my @ip = grep { /--> 223\.5\.5\.5:443 match / } @logs;
    if (grep { /match GeoSite\(geolocation-!cn\)/ && /using \Q$GROUP\E/ } @ip) { print "##ROUTE|嗅探（国内IP+海外域名）|ok|认出域名，GeoSite(geolocation-!cn) → $GROUP\n"; }
    else { $vf++; print '##ROUTE|嗅探（国内IP+海外域名）|bad|没按域名走海外出口：' . join(' / ', @ip[0 .. ($#ip < 1 ? $#ip : 1)]) . "\n"; }
    if (grep { /match RuleSet\(cncidr\) using DIRECT/ } @ip) { print "##ROUTE|纯国内IP|ok|RuleSet(cncidr) → DIRECT\n"; }
    else { $vf++; print '##ROUTE|纯国内IP|bad|' . join(' / ', @ip[0 .. ($#ip < 1 ? $#ip : 1)]) . "\n"; }
} else { $vf++; print "##ROUTE|嗅探|bad|TUN 没开，没法测嗅探\n"; }
if ($vf) { print "##VERIFY|bad|$vf 项实测不对\n"; exit 1; }
print "##VERIFY|ok|出口和路由全部按预期\n";
exit($fs eq 'bad' ? 1 : 0);
