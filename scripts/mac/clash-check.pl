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
# 输出格式和 Windows 版相同：√ / ! / × 开头的说明行，##CLASH|…、##CLASHLEAK|…、##VERSION|…、##EGRESS|…、##CLOCK|…、##NODE|…、##ROUTE|…、##VERIFY|…
use strict;
use warnings;
use JSON::PP;
use File::Basename qw(dirname);
use File::Spec;
use POSIX qw(WNOHANG);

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
# 规则统一换成「类型|内容|出口」的规范写法再比较，不依赖 mihomo /rules 接口的具体输出格式：
#   类型去掉连字符、转小写（DOMAIN-SUFFIX 和 DomainSuffix 都变成 domainsuffix），
#   AND/OR/NOT 只提取里面的 (类型,值) 子条件，不管接口写成 ((A,B),(C,D)) 还是 (A,B) && (C,D)
my %TYPE_ALIAS = ();   # 接口和配置写法对不上的类型放这里（目前实测都能直接对上：PROCESS-NAME ↔ ProcessName）
sub canon_type { my $x = lc(shift // ''); $x =~ s/-//g; $x =~ s/^\s+|\s+$//g; return $TYPE_ALIAS{$x} // $x; }
sub canon_logic {
    my ($op, $payload, $target) = @_;
    my @parts;
    while ($payload =~ /\(\s*([A-Za-z][\w-]*)\s*,\s*([^(),]+?)\s*(?:,\s*no-resolve\s*)?\)/g) { push @parts, '(' . canon_type($1) . ',' . lc($2) . ')'; }
    (my $t = lc($target // '')) =~ s/^\s+|\s+$//g;
    return lc($op) . '|' . join('', @parts) . "|$t";
}
sub canon_rule {   # 配置写法 → 规范写法
    my $r = shift;
    return canon_logic($1, $2, $3) if $r =~ /^(AND|OR|NOT),(\(.*\)),([^,()]+)$/;
    my @f = grep { $_ ne 'no-resolve' } map { s/^\s+|\s+$//gr } split /,/, $r;
    my $t = canon_type($f[0]);
    return 'match||' . lc($f[1]) if $t eq 'match';
    return "$t|" . lc($f[1]) . '|' . lc($f[2]);
}
sub canon_api_rule {   # 控制接口 /rules 的一条 → 规范写法
    my $r = shift;
    my $t = canon_type($r->{type});
    return canon_logic($t, $r->{payload} // '', $r->{proxy} // '') if $t =~ /^(and|or|not)$/;
    (my $p = lc($r->{payload} // '')) =~ s/,\s*no-resolve$//; $p =~ s/^\s+|\s+$//g;
    (my $x = lc($r->{proxy} // '')) =~ s/^\s+|\s+$//g;
    return "$t|$p|$x";
}
my %DISP;   # 规范写法 → 给人看的原始写法
sub fmt_rule { my $r = shift; return $DISP{$r} if exists $DISP{$r}; my @f = split /\|/, $r, -1; return $f[1] ne '' ? "$f[0],$f[1] → $f[2]" : "$f[0] → $f[2]"; }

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
my @wantRaw = ((map { "DST-PORT,$_,REJECT" } @{ $STD->{stunPorts} }), @{ $STD->{rules} });
my @want = map { canon_rule($_) } @wantRaw;
$DISP{ $want[$_] } = $wantRaw[$_] for 0 .. $#want;

# ---------- 找 Clash Verge ----------
my @cands = grep { $_ ne '' } ($DIR, "$ENV{HOME}/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev", "$ENV{HOME}/.config/io.github.clash-verge-rev.clash-verge-rev", "$ENV{HOME}/.local/share/io.github.clash-verge-rev.clash-verge-rev");
# 目录里有运行配置 clash-verge.yaml 最好；Clash Verge 以后改了文件名时，退一步认 verge.yaml / profiles.yaml，并明确提醒
my ($dir) = grep { -f "$_/clash-verge.yaml" } @cands;
($dir) = grep { -f "$_/verge.yaml" || -f "$_/profiles.yaml" } @cands unless $dir;
if (!$dir) { item('bad', '找不到 Clash Verge Rev 的配置目录（没装，或者装了还没启动过一次）'); finish('error', '找不到 Clash Verge Rev'); }
my $rt = slurp("$dir/clash-verge.yaml") // '';
my $RT_MISSING = $rt eq '';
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
    my ($path, $max) = @_;
    my $cmd = curl_api($path, sock => $USE_SOCK, ($max ? (max => $max) : ())) or die "no controller\n";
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
print "【本 skill】\n";
# skill 的来源：仓库改过用户名，旧地址靠 GitHub 跳转，旧用户名一旦被别人注册，git pull 拉到的就是别人的内容
if (my $gc = slurp("$skill/.git/config")) {
    my ($origin) = $gc =~ /^\[remote "origin"\][^\[]*?^\s*url\s*=\s*(\S+)/ms;
    my $repo = $REQ->{skillRepo} // '';
    if ($repo ne '' && defined $origin && $origin !~ m{[:/]\Q$repo\E(\.git)?/?$}) { item('warn', "skill 的 git 远程地址是 $origin，不是 $repo（可能是改名前的旧地址）。更新前先改：git -C \"$skill\" remote set-url origin https://github.com/$repo.git"); }
    elsif ($repo ne '' && defined $origin) { item('ok', "skill 来源：github.com/$repo"); }
}
# 同一个 skills 目录里有别的 Clash 检测 skill 时，两套标准会互相报不一致，Agent 也可能被另一个 skill 接走
{
    my $parent = dirname($skill);
    my @sib;
    if (opendir(my $dh, $parent)) {
        for my $d (sort readdir $dh) {
            next if $d =~ /^\./ || "$parent/$d" eq $skill || !-d "$parent/$d";
            my $md = slurp("$parent/$d/SKILL.md") // next;
            push @sib, $d if $md =~ /Clash Verge/;
        }
        closedir $dh;
    }
    item('warn', '同一个 skills 目录里还有别的 Clash skill：' . join('、', @sib) . '。两套标准不一样，会互相报不一致，建议只留一个') if @sib;
}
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
# 读不到开关时不能当成「关着」：Clash Verge 改了字段名或文件位置，这一项就会悄悄显示通过
if ($vg eq '') { item('warn', '读不到 verge.yaml（Clash Verge 的界面设置）：没法确认「DNS 覆写」是关的，请到 设置 里亲眼确认'); }
elsif ($vg =~ /^enable_dns_settings:\s*true/m) { item('bad', 'Clash Verge 的「DNS 覆写」开着：它会用自己的 DNS 设置盖掉标准 DNS（国内 DoH、不走规则 → DNS 泄露）。到 设置 → DNS 覆写 关掉', 1); }
elsif ($vg =~ /^enable_dns_settings:\s*false/m) { item('ok', '「DNS 覆写」关着（标准 DNS 生效）'); }
else { item('warn', 'verge.yaml 里找不到「DNS 覆写」开关（enable_dns_settings，可能是新版改了名字）：请到 设置 里亲眼确认它是关的；下面的 dns 比对不一致时，多半就是它开着'); }
item('warn', '配置目录里没有运行配置 clash-verge.yaml（Clash Verge 可能改了文件名）：dns、嗅探、规则集这几项没法逐项比对') if $RT_MISSING;

my $gnow = $px->{GLOBAL} ? ($px->{GLOBAL}{now} // '') : '';
if (($cfg->{mode} // '') eq 'rule') { item('ok', '规则模式'); }
else {
    my $leak = $cfg->{mode} eq 'direct' || ($cfg->{mode} eq 'global' && ($gnow eq 'DIRECT' || $gnow eq ''));
    item('bad', "Clash 是「$cfg->{mode}」模式，规则全部被跳过。到 Clash Verge 首页切回「规则」", $leak);
}
item('warn', 'GLOBAL 分组选的是 DIRECT（万一切到全局模式会全部直连）') if $gnow eq 'DIRECT';
my $tun = $cfg->{tun} || {};
if (!$tun->{enable}) { item('bad', 'TUN（虚拟网卡模式）没开：不认系统代理的程序会绕过 Clash 直连（没有管理员权限开不了 TUN 时，看 README「没有管理员权限怎么办」）'); }
elsif (!$tun->{'strict-route'}) { item('bad', 'TUN 开了但严格路由没开（DNS 可能绕过 TUN 直接发给运营商）'); }
else { item('ok', 'TUN 和严格路由都开着'); }
if ($cfg->{sniffing}) { item('ok', '嗅探在工作') } else { item('bad', '嗅探没开') }
item('warn', 'Clash 开着 IPv6（标准是关的）') if $cfg->{ipv6};

# 控制接口返回的写法大小写、格式都不固定（比如 NETWORK,UDP 会变成 Network,udp），两边都转成规范写法再比
my @run = map { my $c = canon_api_rule($_); $DISP{$c} //= join(',', grep { defined && $_ ne '' } $_->{type}, $_->{payload}, $_->{proxy}); $c } @$rules;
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
item('bad', '兜底规则是 DIRECT：没认出来的流量全部用本机 IP 直连（常见原因：脚本改出来的配置内核加载失败，Clash Verge 沿用了订阅原来的规则）', 1) if $last =~ /^match\|.*\|direct$/;
item('bad', '规则只剩 MATCH,REJECT：全局扩展脚本运行出错了（它在出错时故意断网防泄露）') if $last eq q{match||reject} && @run < 10;

my %GT = map { $_ => 1 } qw(Selector URLTest Fallback LoadBalance Relay);
my @groups = grep { $GT{ $px->{$_}{type} // '' } && $_ ne 'GLOBAL' } keys %$px;
# 「假节点」按类型认，不只认名字：订阅里 type: direct 的「🎯 直连」名字不叫 DIRECT，选中它一样是直连
my %BADT = map { (my $x = lc $_) =~ s/-//g; $x => 1 } @{ $STD->{excludeProxyTypes} || [] };
sub ptype { my $n = shift // ''; my $t = $px->{$n} ? lc($px->{$n}{type} // '') : ''; $t =~ s/-//g; return $t; }
my $infoRe = $STD->{infoNodePattern} // '^$';
my $g = $px->{$GROUP};
my $gNow = $g ? ($g->{now} // '') : '';
my @fakeIn = $g ? grep { $_ ne 'REJECT' && $BADT{ ptype($_) } } @{ $g->{all} || [] } : ();
if (!$g || !$GT{ $g->{type} // '' }) { item('bad', "没有「$GROUP」分组"); }
elsif ($gNow eq 'DIRECT' || ptype($gNow) eq 'direct') { item('bad', "「$GROUP」当前选的是「$gNow」，它是直连（不是代理节点）", 1); }
elsif (@fakeIn) { item('bad', "「$GROUP」里有直连 / DNS 类型的假节点：" . join('、', @fakeIn) . '（全局扩展脚本是旧版？）'); }
elsif ($gNow eq 'REJECT') { item('bad', "「$GROUP」当前是 REJECT（没有可用节点：先导入订阅或节点）"); }
elsif ($gNow =~ /$infoRe/i) { item('bad', "「$GROUP」当前选的是「$gNow」，这是订阅的信息条目，不是真节点。到「代理」页换一个"); }
else { item('ok', sprintf('「%s」出口：%s（共 %d 个节点，没有直连）', $GROUP, $gNow, scalar @{ $g->{all} || [] })); }
my @others = grep { $_ ne $GROUP } @groups;
if (@others) { item('bad', '多出分组：' . join('、', sort @others) . '（全局扩展脚本没生效？）', scalar(grep { ($px->{$_}{now} // '') eq 'DIRECT' } @others)); }
my %PT = map { $_ => 1 } qw(Vless Vmess Shadowsocks ShadowsocksR Trojan Hysteria Hysteria2 Tuic WireGuard Socks5 Http Snell Ssh AnyTLS Mieru);
my @udpOn = sort grep { $PT{ $px->{$_}{type} // '' } && $px->{$_}{udp} } keys %$px;
if (@udpOn) { item('warn', sprintf('%d 个节点开着 UDP（标准是全部关闭）：%s', scalar @udpOn, join('、', @udpOn[0 .. ($#udpOn < 3 ? $#udpOn : 3)]))); }
else { item('ok', '所有节点都关了 UDP'); }

for my $s ('dns', 'sniffer', 'rule-providers') {
    last if $RT_MISSING;
    my $rb = top_block(\@rtLines, $s);
    if (!defined $rb) { item('bad', "运行配置里没有 $s"); next; }
    my @wl; flat_json($STD->{$s}, $s, \@wl);
    push @wl, "dns.nameserver-policy#顺序=" . join(' → ', @nspOrder) if $s eq 'dns' && @nspOrder;
    my @d = compare_flat($s, \@wl, [flat_yaml($rb)]);
    if (@d) { item('bad', join('；', @d[0 .. ($#d < 3 ? $#d : 3)])); } else { item('ok', "$s 设置和标准一致"); }
}
eval {
    my $prov = api('/providers/rules')->{providers};
    my $mrc = $REQ->{minRuleCount} || {};
    for my $pp (['direct', $mrc->{direct} // 50000], ['cncidr', $mrc->{cncidr} // 5000]) {
        my $p = $prov->{ $pp->[0] };
        if (!$p) { item('bad', "国内名单 $pp->[0] 没加载"); next; }
        if (($p->{ruleCount} // 0) < $pp->[1]) { item('bad', "国内名单 $pp->[0] 只有 $p->{ruleCount} 条（下载失败：节点不通？到「规则」页手动更新）"); }
        else { item('ok', "国内名单 $pp->[0]：$p->{ruleCount} 条"); }
    }
    1;
} or item('warn', '读不到国内名单的状态');
my $geo = "$dir/geosite.dat";
if (!-f $geo) { item('warn', '配置目录里没有 geosite.dat：GEOSITE 规则和 DNS 分流可能没生效（节点通了以后到 设置 →「更新 GeoData」）'); }
elsif (-M $geo > 45) { item('warn', 'geosite.dat 超过 45 天没更新（设置里「更新 GeoData」）'); }

# 系统的公网 IPv6：标准只关了 Clash 的 IPv6，系统网卡的 IPv6 还在。国内宽带普遍有公网 IPv6，走 IPv6 的流量可能不进 Clash
my @localV6;
if (open(my $ifc, '-|', 'ifconfig 2>/dev/null')) {
    my $if = '';
    while (<$ifc>) {
        $if = $1 if /^(\S+?):\s/;
        next if $if =~ /^(utun|lo|gif|stf|awdl|llw|bridge)/;
        push @localV6, $1 if /^\s+inet6\s+([23][0-9a-f]{3}:[0-9a-f:]+)/i && $1 !~ /^2001:0{0,4}:/i && $1 !~ /^2002:/i;
    }
    close $ifc;
}
item('warn', "系统网卡有公网 IPv6 地址（$localV6[0]）：Clash 只接管 IPv4，走 IPv6 的流量和 WebRTC 可能绕过它。建议在 系统设置 → 网络 → 详细信息 → TCP/IP 里把「配置 IPv6」改成「仅本地链接」，或在路由器里关掉；加 --verify 会实测") if @localV6;

# 内网 DNS 后缀（公司网络、路由器下发的搜索域）：没写进标准时，内网域名会被发到海外 DNS，解析失败还会泄露内网域名
{
    my %seen; my @sfx;
    if (open(my $sc, '-|', 'scutil --dns 2>/dev/null')) { while (<$sc>) { push @sfx, lc $1 if /search domain\[\d+\]\s*:\s*(\S+)/ && !$seen{ lc $1 }++; } close $sc; }
    my @covered = qw(lan local home.arpa internal localdomain);
    my @unc = grep { my $x = $_; $x =~ s/^\.|\.$//g; !(grep { $x eq $_ || $x =~ /\.\Q$_\E$/ } @covered) && index($rt, $x) < 0 } @sfx;
    item('warn', '这台电脑有内网 DNS 后缀：' . join('、', @unc) . '（公司网络或路由器下发）。标准里没有它，这些内网域名会被发到海外 DNS、打不开。按 SKILL.md「公司内网」一节把它加进标准') if @unc;
}

# 全局扩展脚本 和 当前配置自己的扩展
if (my $pt = slurp("$dir/profiles.yaml")) {
    my ($gb) = $pt =~ /^- uid: Script\s*\r?\n(.*?)(?=^- uid: |\z)/ms;
    item('warn', 'profiles.yaml 里找不到全局扩展脚本的记录（uid: Script，Clash Verge 可能改了格式）：下面按默认文件名 Script.js 找') unless defined $gb;
    my ($gfile) = defined $gb ? $gb =~ /^\s+file:\s*(\S+)/m : ();
    my $gpath = "$dir/profiles/" . ($gfile // 'Script.js');
    item('warn', "找不到全局扩展脚本文件 $gpath（还没在界面里保存过全局扩展脚本，或者 Clash Verge 改了存放位置）") unless -f $gpath;
    my $gtext = slurp($gpath) // '';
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
print "\n【实测】真的发请求，看出口国家和每个请求命中的规则（百度、B 站 CDN、NTP 对时是直连，对方能看到本机 IP，属正常）\n";
my $vf = 0;
my $proxy = "http://127.0.0.1:$mixed";
my %UNSUP = map { $_ => 1 } @{ $REQ->{claudeUnsupported} || [] };
my $maxSkew = $REQ->{maxClockSkewSec} // 120;
sub trace {
    my ($url, @a) = @_;
    open(my $fh, '-|', 'curl', '-s', '--max-time', '12', @a, $url) or return {};
    local $/; my $t = <$fh> // ''; close $fh;
    my ($loc) = $t =~ /^loc=(\w+)/m; my ($ip) = $t =~ /^ip=(\S+)/m; my ($ts) = $t =~ /^ts=([\d.]+)/m;
    return { loc => $loc // '', ip => $ip // '', ts => $ts // 0 };
}
my @ts;
for my $case (['代理端口', ['-x', $proxy]], ($tun->{enable} ? (['TUN', ['--noproxy', '*']]) : ())) {
    my $r = trace('https://claude.ai/cdn-cgi/trace', @{ $case->[1] });
    push @ts, $r->{ts} if $r->{ts};
    if ($r->{loc} eq '') { $vf++; print "##EGRESS|$case->[0]|bad|访问 claude.ai 失败（节点不通？）\n"; }
    elsif ($r->{loc} eq 'CN') { $vf++; print "##EGRESS|$case->[0]|bad|claude.ai 看到的出口在中国（$r->{ip}）\n"; }
    elsif ($UNSUP{ $r->{loc} }) { $vf++; print "##EGRESS|$case->[0]|bad|claude.ai 看到的出口在 $r->{loc}（$r->{ip}），Claude 不在这个地区提供服务，换一个别的地区的节点\n"; }
    else { print "##EGRESS|$case->[0]|ok|claude.ai 看到的出口：$r->{loc} $r->{ip}\n"; }
}

# IPv6：Clash 只接管 IPv4。能不经 Clash 用本机 IPv6 连出去，就是泄露
{
    my $r = trace('https://[2606:4700:4700::1111]/cdn-cgi/trace', '-6', '--noproxy', '*');
    if ($r->{loc} eq '') { print "##EGRESS|IPv6|ok|IPv6 连不出去（不会绕过 Clash）\n"; }
    elsif ((grep { $_ eq $r->{ip} } @localV6) || $r->{loc} eq 'CN') {
        $vf++;
        print "##EGRESS|IPv6|bad|IPv6 流量绕过了 Clash，对方看到的是本机 IPv6（$r->{ip}，$r->{loc}）。到 系统设置 → 网络 → 详细信息 → TCP/IP 把「配置 IPv6」改成「仅本地链接」，或在路由器里关掉 IPv6\n";
        print "##CLASHLEAK|yes|IPv6 流量绕过 Clash，用本机 IPv6（$r->{ip}）直连\n";
    }
    else { print "##EGRESS|IPv6|ok|IPv6 经节点出去：$r->{loc} $r->{ip}\n"; }
}

# 系统时间：新电脑出厂时间偏差大时，所有 HTTPS（包括 DoH）都会证书报错。用 claude.ai 返回的服务器时间比对
if (@ts) {
    my $skew = abs(time() - $ts[0]);
    if ($skew > $maxSkew) { $vf++; printf "##CLOCK|bad|系统时间和服务器差了 %.0f 秒：HTTPS 可能证书报错。到 系统设置 → 通用 → 日期与时间 打开自动设置\n", $skew; }
    else { printf "##CLOCK|ok|系统时间准确（误差 %.1f 秒）\n", $skew; }
} else { print "##CLOCK|warn|拿不到服务器时间，没法比对系统时间\n"; }
# NTP 对时走 UDP 123，标准里专门放了直连；这里真的对一次（sntp 只查询，不改系统时间）
{
    my $out = '';
    if (open(my $fh, '-|', 'sntp -t 5 time.apple.com 2>&1')) { local $/; $out = <$fh> // ''; close $fh; }
    if ($out =~ /[+-]\d+(\.\d+)?\s+\+\/-/) { print "##CLOCK|ok|NTP 对时（UDP 123）能通\n"; }
    else { (my $o = $out) =~ s/\s+/ /g; $o =~ s/^\s+|\s+$//g; print "##CLOCK|warn|向 time.apple.com 对时失败（UDP 123 被拦？确认全局扩展脚本是 v1.2 以上）：$o\n"; }
}

# 节点：只有一个手动选择的分组，节点挂了不会自动切换。测一遍组里所有节点，当前的不通时列出能用的
{
    (my $enc = $GROUP) =~ s/([^A-Za-z0-9\-._~])/sprintf('%%%02X', ord($1))/ge;
    my $dl = eval { api("/group/$enc/delay?url=https%3A%2F%2Fwww.gstatic.com%2Fgenerate_204&timeout=5000", 15) };
    if (!$dl || ref $dl ne 'HASH') { print "##NODE|warn|测不了节点延迟\n"; }
    else {
        my @alive = sort { $dl->{$a} <=> $dl->{$b} } grep { ($dl->{$_} // 0) > 0 } keys %$dl;
        my @alt = grep { $_ ne $gNow } @alive;
        if (exists $dl->{$gNow} && ($dl->{$gNow} // 0) > 0) { printf "##NODE|ok|当前节点 %s 延迟 %dms；组里另有 %d 个节点能用\n", $gNow, $dl->{$gNow}, scalar @alt; }
        else {
            $vf++;
            my $list = @alt ? join('、', map { "$_（$dl->{$_}ms）" } @alt[0 .. ($#alt < 2 ? $#alt : 2)]) : '一个都没有（订阅过期或网络有问题）';
            print "##NODE|bad|当前节点 $gNow 测不通。能用的：$list。到「代理」页换一个，别选香港节点（Claude 不服务香港）\n";
        }
    }
}

# 收内核日志（日志级别必须是 info）。测试请求发完再停，不用固定的时间窗口（-N 让 curl 边收边写文件）
my $tmp = "/tmp/clash-setup-log-$$.txt";
unlink $tmp;
my $lc = curl_api('/logs?level=info', sock => $USE_SOCK, out => $tmp, max => 120);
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
sleep 2;   # 让最后几条日志写进文件
if (defined $pid && $pid > 0) {   # 先礼后兵：INT 让 curl 正常退出，3 秒内没退就强制结束（-N 已经边收边写，不丢日志）
    kill 'INT', $pid;
    for (1 .. 30) { last if waitpid($pid, WNOHANG) != 0; select(undef, undef, undef, 0.1); }
    if (waitpid($pid, WNOHANG) == 0) { kill 'KILL', $pid; waitpid($pid, 0); }
}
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
