# 新电脑clash规则一键配置-claude专用版：Windows 检测脚本（只读，不改任何设置）。Windows PowerShell 5.1 / PowerShell 7 都能跑
# 标准来源：assets\clash-verge-global-script.js 里 /*STANDARD-BEGIN*/ 和 /*STANDARD-END*/ 之间的 JSON
# 和 Mac 版 scripts/mac/clash-check.pl 是同一套检测逻辑：改一边记得同步另一边
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File clash-check.ps1            只读体检
#   powershell -NoProfile -ExecutionPolicy Bypass -File clash-check.ps1 -Verify    体检 + 实测（会真的发几个请求，看出口国家和每个请求命中的规则）
#   -ClashDir <目录>   自动找不到 Clash Verge 配置目录时指定
#   -Offline           不联网查最新版本（默认会访问 api.github.com 查询 Clash Verge Rev 和 mihomo 的最新版本号）
# 输出：每项一行 √（通过）/ !（提醒）/ ×（不一致）；最后是结论行 ##CLASH|ok/warn/bad/error|摘要
#       确定会让流量用本机 IP 直连出去的问题，另外输出 ##CLASHLEAK|yes|原因（优先告诉用户）
#       客户端软件和内核版本另外输出 ##VERSION|客户端/内核|ok/warn/bad|已装版本|最新版本|说明
#       -Verify 时多输出 ##EGRESS|代理端口/TUN/IPv6|...、##CLOCK|ok/warn/bad|...、##NODE|ok/bad|...、##ROUTE|名称|ok/bad|实际走向、##VERIFY|ok/bad|摘要
param([switch]$Verify, [string]$ClashDir = '', [switch]$Offline, [switch]$ForcePipe)   # -ForcePipe：只用命名管道连内核（测试用）
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$SkillDir = Split-Path (Split-Path $Here)
$ScriptAsset = Join-Path $SkillDir 'assets\clash-verge-global-script.js'
# Windows 10 1803 之前的版本和部分 LTSC 没有自带 curl.exe：版本查询和实测都靠它
$HasCurl = [bool](Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue)

# ---------- 工具函数（PS 5.1 里 R、curl 等是内置别名，函数名一律「动词-名词」）----------
function Read-Utf8([string]$p) { [IO.File]::ReadAllText($p, (New-Object Text.UTF8Encoding($false))) }
function ConvertFrom-Scalar([string]$s) {
    $s = $s.Trim()
    if ($s -match '^"(.*)"$' -or $s -match "^'(.*)'$") { return $Matches[1] }
    $s
}
function Get-TopBlock([string[]]$lines, [string]$key) {   # 顶层块：从「key:」到下一个顶格行
    $pat = '^' + [regex]::Escape($key) + ':(\s|$)'
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match $pat) {
            $j = $i + 1
            while ($j -lt $lines.Count -and ($lines[$j] -eq '' -or $lines[$j] -match '^[ \t]')) { $j++ }
            while ($j -gt $i + 1 -and $lines[$j - 1].Trim() -eq '') { $j-- }
            return ($lines[$i..($j - 1)] -join "`n")
        }
    }
    $null
}
# YAML 块摊平成「路径=值」（只支持 Clash Verge 运行配置里会出现的写法）
function ConvertTo-FlatYaml([string]$text) {
    $out = New-Object Collections.Generic.List[string]
    $stack = New-Object Collections.Generic.List[object]
    $count = @{}; $order = @{}
    foreach ($raw in ($text -split "`r?`n")) {
        if ($raw.Trim() -eq '' -or $raw.TrimStart().StartsWith('#')) { continue }
        $ind = $raw.Length - $raw.TrimStart(' ').Length
        $s = $raw.Trim()
        if ($s -notmatch '^["'']' -and $s -match '^(.*?)\s+#.*$') { $s = $Matches[1] }
        if ($s.StartsWith('- ') -or $s -eq '-') {
            while ($stack.Count -and $stack[$stack.Count - 1].Indent -gt $ind) { $stack.RemoveAt($stack.Count - 1) }
            $parent = if ($stack.Count) { $stack[$stack.Count - 1].Path } else { '' }
            $n = [int]$count[$parent]; $count[$parent] = $n + 1
            $out.Add(("{0}[{1}]={2}" -f $parent, $n, (ConvertFrom-Scalar $s.Substring(1))))
            continue
        }
        while ($stack.Count -and $stack[$stack.Count - 1].Indent -ge $ind) { $stack.RemoveAt($stack.Count - 1) }
        $parent = if ($stack.Count) { $stack[$stack.Count - 1].Path } else { '' }
        if ($s.EndsWith(':')) { $k = ConvertFrom-Scalar $s.Substring(0, $s.Length - 1); $v = $null }
        else {
            $i = $s.IndexOf(': ')
            if ($i -lt 0) { $out.Add("$parent=$s"); continue }
            $k = ConvertFrom-Scalar $s.Substring(0, $i); $v = $s.Substring($i + 2).Trim()
        }
        $path = if ($parent) { "$parent.$k" } else { $k }
        $order[$parent] = @($order[$parent]) + $k
        if ($null -eq $v -or $v -eq '') { $stack.Add([pscustomobject]@{ Indent = $ind; Path = $path }) }
        elseif ($v -match '^\[(.*)\]$') { $n = 0; foreach ($x in ($Matches[1] -split ',')) { if ($x.Trim()) { $out.Add(("{0}[{1}]={2}" -f $path, $n, (ConvertFrom-Scalar $x))); $n++ } } }
        elseif ($v -eq '{}' -or $v -eq '[]') { }
        else { $out.Add("$path=$(ConvertFrom-Scalar $v)") }
    }
    foreach ($p in @($order.Keys)) { if ($p -like '*nameserver-policy') { $out.Add("$p#顺序=" + (@($order[$p] | Where-Object { $_ }) -join ' → ')) } }
    , $out.ToArray()
}
# 标准版 JSON 对象摊平成同样的「路径=值」
function Format-JsonScalar($v) { if ($v -is [bool]) { if ($v) { 'true' } else { 'false' } } else { [string]$v } }
function ConvertTo-FlatJson($obj, [string]$path, $out) {
    if ($obj -is [Management.Automation.PSCustomObject]) {
        $keys = @($obj.PSObject.Properties | ForEach-Object { $_.Name })
        foreach ($k in $keys) { ConvertTo-FlatJson $obj.$k "$path.$k" $out }
        if ($path -like '*nameserver-policy') { $out.Add("$path#顺序=" + ($keys -join ' → ')) }
    } elseif ($obj -is [Array]) {
        for ($i = 0; $i -lt $obj.Count; $i++) {
            if ($obj[$i] -is [Management.Automation.PSCustomObject]) { ConvertTo-FlatJson $obj[$i] "$path[$i]" $out } else { $out.Add("$path[$i]=$(Format-JsonScalar $obj[$i])") }
        }
    } else { $out.Add("$path=$(Format-JsonScalar $obj)") }
}
function Compare-Flat([string]$what, [string[]]$want, [string[]]$have) {
    $miss = @($want | Where-Object { $_ -notin $have }); $more = @($have | Where-Object { $_ -notin $want })
    $d = @(); $mk = @{}
    foreach ($x in $miss) { $mk[($x -split '=', 2)[0]] = ($x -split '=', 2)[1] }
    foreach ($x in $more) {
        $k = ($x -split '=', 2)[0]; $v = ($x -split '=', 2)[1]
        if ($mk.ContainsKey($k)) { $d += "$k 应为「$($mk[$k])」，现在是「$v」"; $mk.Remove($k) } else { $d += "多了 $k=$v" }
    }
    foreach ($k in $mk.Keys) { $d += "少了 $k=$($mk[$k])" }
    @($d | ForEach-Object { "$what：$_" })
}
# 规则统一换成「类型|内容|出口」的规范写法再比较，不依赖 mihomo /rules 接口的具体输出格式：
#   类型去掉连字符、转小写（DOMAIN-SUFFIX 和 DomainSuffix 都变成 domainsuffix），
#   AND/OR/NOT 只提取里面的 (类型,值) 子条件，不管接口写成 ((A,B),(C,D)) 还是 (A,B) && (C,D)
$TypeAlias = @{}   # 接口和配置写法对不上的类型放这里（目前实测都能直接对上：PROCESS-NAME ↔ ProcessName）
function ConvertTo-CanonType([string]$t) { $x = ($t.Trim() -replace '-', '').ToLower(); if ($TypeAlias.ContainsKey($x)) { $TypeAlias[$x] } else { $x } }
function ConvertTo-CanonLogic([string]$op, [string]$payload, [string]$target) {
    $parts = @([regex]::Matches($payload, '\(\s*([A-Za-z][\w-]*)\s*,\s*([^(),]+?)\s*(?:,\s*no-resolve\s*)?\)') | ForEach-Object { "($(ConvertTo-CanonType $_.Groups[1].Value),$($_.Groups[2].Value.Trim().ToLower()))" })
    "$($op.ToLower())|$($parts -join '')|$($target.Trim().ToLower())"
}
function ConvertTo-CanonRule([string]$rule) {   # 配置写法 → 规范写法
    if ($rule -match '^(AND|OR|NOT),(\(.*\)),([^,()]+)$') { return ConvertTo-CanonLogic $Matches[1] $Matches[2] $Matches[3] }
    $f = @($rule -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne 'no-resolve' })
    $t = ConvertTo-CanonType $f[0]
    if ($t -eq 'match') { return "match||$($f[1].ToLower())" }
    "$t|$($f[1].ToLower())|$($f[2].ToLower())"
}
function ConvertTo-CanonApiRule($r) {   # 控制接口 /rules 的一条 → 规范写法
    $t = ConvertTo-CanonType ([string]$r.type)
    if ($t -in 'and', 'or', 'not') { return ConvertTo-CanonLogic $t ([string]$r.payload) ([string]$r.proxy) }
    $p = ([string]$r.payload -replace ',\s*no-resolve$', '').Trim().ToLower()
    "$t|$p|$(([string]$r.proxy).Trim().ToLower())"
}
function Format-Rule([string]$r) { if ($Disp -and $Disp.ContainsKey($r)) { return $Disp[$r] }; $f = $r -split '\|'; if ($f[1]) { "$($f[0]),$($f[1]) → $($f[2])" } else { "$($f[0]) → $($f[2])" } }

# 控制接口：优先 HTTP（external-controller），连不上再走命名管道（external-controller-pipe，新版 Clash Verge 默认只开这个）
# 原始 HTTP 响应（字节）→ 正文字符串。分块传输按字节长度逐块拆，块边界落在一行 JSON 中间也不会弄坏它
function ConvertFrom-HttpBytes([byte[]]$b) {
    $sp = -1
    for ($i = 0; $i + 3 -lt $b.Length; $i++) { if ($b[$i] -eq 13 -and $b[$i + 1] -eq 10 -and $b[$i + 2] -eq 13 -and $b[$i + 3] -eq 10) { $sp = $i; break } }
    if ($sp -lt 0) { throw '控制接口没有返回' }
    $head = [Text.Encoding]::ASCII.GetString($b, 0, $sp); $pos = $sp + 4
    if ($head -notmatch '(?im)^Transfer-Encoding:\s*chunked') { return [Text.Encoding]::UTF8.GetString($b, $pos, $b.Length - $pos) }
    $ms = New-Object IO.MemoryStream
    while ($pos -lt $b.Length) {
        $e = $pos; while ($e + 1 -lt $b.Length -and -not ($b[$e] -eq 13 -and $b[$e + 1] -eq 10)) { $e++ }
        if ($e + 1 -ge $b.Length) { break }
        $sizeText = ([Text.Encoding]::ASCII.GetString($b, $pos, $e - $pos) -split ';')[0].Trim()
        $size = 0; if (-not [int]::TryParse($sizeText, [Globalization.NumberStyles]::HexNumber, $null, [ref]$size)) { break }
        if ($size -eq 0) { break }
        $pos = $e + 2; $n = [Math]::Min($size, $b.Length - $pos)
        $ms.Write($b, $pos, $n); $pos += $n + 2
    }
    [Text.Encoding]::UTF8.GetString($ms.ToArray())
}
# $outFile：边收边写原始字节（流式接口用，主进程可以随时停掉它）；$readyFile：连上内核、发出请求后建这个文件，告诉主进程可以开始发测试请求了
function Invoke-PipeRaw([string]$path, [int]$streamMs = 0, [string]$outFile = '', [string]$readyFile = '') {
    $name = $script:Pipe -replace '^\\\\\.\\pipe\\', ''
    $c = New-Object IO.Pipes.NamedPipeClientStream('.', $name, [IO.Pipes.PipeDirection]::InOut)
    $fs = $null
    try {
        $c.Connect(3000)
        $auth = if ($script:Secret) { "Authorization: Bearer $($script:Secret)`r`n" } else { '' }
        $req = [Text.Encoding]::ASCII.GetBytes("GET $path HTTP/1.1`r`nHost: localhost`r`n$auth" + "Connection: close`r`n`r`n")
        $c.Write($req, 0, $req.Length); $c.Flush()
        if ($outFile) { $fs = New-Object IO.FileStream($outFile, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite) }
        if ($readyFile) { [IO.File]::WriteAllText($readyFile, 'ready') }
        $ms = New-Object IO.MemoryStream; $buf = New-Object byte[] 65536
        $deadline = (Get-Date).AddMilliseconds($(if ($streamMs) { $streamMs } else { 8000 }))
        while ((Get-Date) -lt $deadline) {
            $t = $c.ReadAsync($buf, 0, $buf.Length)
            $left = [int](($deadline - (Get-Date)).TotalMilliseconds); if ($left -lt 1) { break }
            if (-not $t.Wait($left)) { break }
            if ($t.Result -le 0) { break }
            if ($fs) { $fs.Write($buf, 0, $t.Result); $fs.Flush() } else { $ms.Write($buf, 0, $t.Result) }
        }
    } finally { if ($fs) { $fs.Dispose() }; $c.Dispose() }
    if ($outFile) { return }
    ConvertFrom-HttpBytes $ms.ToArray()
}
function Invoke-ClashApi([string]$path) {
    if ($script:UseHttp) {
        $wc = New-Object Net.WebClient; $wc.Proxy = $null; $wc.Encoding = [Text.Encoding]::UTF8
        if ($script:Secret) { $wc.Headers.Add('Authorization', "Bearer $($script:Secret)") }
        try { return ($wc.DownloadString($script:Base + $path) | ConvertFrom-Json) } finally { $wc.Dispose() }
    }
    (Invoke-PipeRaw $path) | ConvertFrom-Json
}

$script:Items = New-Object Collections.Generic.List[object]
function Add-Item([string]$state, [string]$msg, [switch]$Leak) {
    $script:Items.Add([pscustomobject]@{ State = $state; Msg = $msg; Leak = [bool]$Leak })
    $mark = switch ($state) { 'ok' { '√' } 'warn' { '!' } default { '×' } }
    Write-Output "  $mark $msg"
}
function Exit-Check([string]$state, [string]$msg) { Write-Output "##CLASH|$state|$msg"; exit $(if ($state -in 'ok', 'warn') { 0 } else { 1 }) }

# ---------- 读标准版 ----------
Write-Output '【Clash 体检】和标准配置（全局扩展脚本里的 STANDARD）逐项对比'
if (-not (Test-Path -LiteralPath $ScriptAsset)) { Add-Item 'bad' "找不到 $ScriptAsset"; Exit-Check 'error' 'skill 文件不完整' }
$assetText = Read-Utf8 $ScriptAsset
$m = [regex]::Match($assetText, '/\*STANDARD-BEGIN\*/\s*var STANDARD\s*=\s*(\{.*\})\s*;\s*/\*STANDARD-END\*/', 'Singleline')
if (-not $m.Success) { Add-Item 'bad' '全局扩展脚本里找不到 STANDARD 段'; Exit-Check 'error' 'skill 文件不完整' }
$Std = $m.Groups[1].Value | ConvertFrom-Json
$Group = $Std.group
$wantRaw = @(@($Std.stunPorts | ForEach-Object { "DST-PORT,$_,REJECT" }) + @($Std.rules))
$want = @($wantRaw | ForEach-Object { ConvertTo-CanonRule $_ })
$Disp = @{}   # 规范写法 → 给人看的原始写法
for ($i = 0; $i -lt $want.Count; $i++) { $Disp[$want[$i]] = $wantRaw[$i] }

# ---------- 找 Clash Verge ----------
$cands = @($ClashDir, (Join-Path $env:APPDATA 'io.github.clash-verge-rev.clash-verge-rev'), (Join-Path $env:APPDATA 'clash-verge'), (Join-Path $env:LOCALAPPDATA 'io.github.clash-verge-rev.clash-verge-rev'))
# 目录里有运行配置 clash-verge.yaml 最好；Clash Verge 以后改了文件名时，退一步认 verge.yaml / profiles.yaml，并明确提醒
$dir = $cands | Where-Object { $_ -and (Test-Path (Join-Path $_ 'clash-verge.yaml')) } | Select-Object -First 1
if (-not $dir) { $dir = $cands | Where-Object { $_ -and ((Test-Path (Join-Path $_ 'verge.yaml')) -or (Test-Path (Join-Path $_ 'profiles.yaml'))) } | Select-Object -First 1 }
if (-not $dir) { Add-Item 'bad' '找不到 Clash Verge Rev 的配置目录（没装，或者装了还没启动过一次）'; Exit-Check 'error' '找不到 Clash Verge Rev' }
$rtPath = Join-Path $dir 'clash-verge.yaml'
$rt = if (Test-Path $rtPath) { Read-Utf8 $rtPath } else { '' }; $rtLines = $rt -split "`r?`n"
$script:RtMissing = -not $rt
$ctl = if ($rt -match '(?m)^external-controller:\s*(\S+)') { ConvertFrom-Scalar $Matches[1] } else { '' }
if ($ctl -match '^:(\d+)$') { $ctl = "127.0.0.1:$($Matches[1])" }
$script:Base = 'http://' + ($ctl -replace '^0\.0\.0\.0', '127.0.0.1')
$script:Secret = if ($rt -match '(?m)^secret:\s*(.*?)\s*$') { ConvertFrom-Scalar $Matches[1] } else { '' }
$script:Pipe = if ($rt -match '(?m)^external-controller-pipe:\s*(\S+)') { ConvertFrom-Scalar $Matches[1] } else { '' }
# 服务模式下实际的管道名和运行配置里写的不一样（sidecar ↔ production），以系统里真实存在的为准
$livePipes = @(try { [IO.Directory]::GetFiles('\\.\pipe\') | Where-Object { $_ -match '\\verge-mihomo' } } catch { })
if ($livePipes.Count -and ($script:Pipe -notin $livePipes)) { $script:Pipe = $livePipes[0] }
$mixed = if ($rt -match '(?m)^mixed-port:\s*(\d+)') { [int]$Matches[1] } else { 7897 }
$script:UseHttp = $false
if ($ctl -and -not $ForcePipe) { try { $script:UseHttp = $true; [void](Invoke-ClashApi '/version') } catch { $script:UseHttp = $false } }

# ---------- 客户端软件：装的是不是 Clash Verge Rev、版本新不新 ----------
function ConvertTo-VerNums([string]$v) { $m = [regex]::Match([string]$v, '(\d+)\.(\d+)(?:\.(\d+))?'); if (-not $m.Success) { return $null }; @([int]$m.Groups[1].Value, [int]$m.Groups[2].Value, [int]('0' + $m.Groups[3].Value)) }
function Compare-Ver([string]$a, [string]$b) {   # a<b 返回 -1，相等 0，a>b 返回 1；读不出版本号返回 $null
    $x = ConvertTo-VerNums $a; $y = ConvertTo-VerNums $b
    if (-not $x -or -not $y) { return $null }
    for ($i = 0; $i -lt 3; $i++) { if ($x[$i] -lt $y[$i]) { return -1 }; if ($x[$i] -gt $y[$i]) { return 1 } }
    0
}
function Get-LatestTag([string]$repo) {   # GitHub 上最新正式版的版本号；先经 Clash 代理，不通再直连
    if ($Offline -or -not $HasCurl) { return '' }
    foreach ($via in @(@('-x', "http://127.0.0.1:$mixed"), @('--noproxy', '*'))) {
        $j = (& curl.exe @via -s --max-time 8 -H 'Accept: application/vnd.github+json' "https://api.github.com/repos/$repo/releases/latest" 2>$null) -join "`n"
        if ($j -match '"tag_name"\s*:\s*"([^"]+)"') { return $Matches[1] }
    }
    ''
}
$Req = $Std.requirements
Write-Output '【本 skill】'
# skill 的来源：仓库改过用户名，旧地址靠 GitHub 跳转，旧用户名一旦被别人注册，git pull 拉到的就是别人的内容
$gitCfg = Join-Path $SkillDir '.git\config'
if ($Req.skillRepo -and (Test-Path $gitCfg)) {
    $gc = Read-Utf8 $gitCfg
    $origin = if ($gc -match '(?ms)^\[remote "origin"\][^\[]*?^\s*url\s*=\s*(\S+)') { $Matches[1] } else { '' }
    if ($origin -and $origin -notmatch ('[:/]' + [regex]::Escape($Req.skillRepo) + '(\.git)?/?$')) {
        Add-Item 'warn' ("skill 的 git 远程地址是 {0}，不是 {1}（可能是改名前的旧地址）。更新前先改：git -C `"{2}`" remote set-url origin https://github.com/{1}.git" -f $origin, $Req.skillRepo, $SkillDir)
    } elseif ($origin) { Add-Item 'ok' "skill 来源：github.com/$($Req.skillRepo)" }
}
# 同一个 skills 目录里有别的 Clash 检测 skill 时，两套标准会互相报不一致，Agent 也可能被另一个 skill 接走
$siblings = @(Get-ChildItem -LiteralPath (Split-Path $SkillDir) -Directory -ErrorAction SilentlyContinue | Where-Object {
    $_.FullName -ne $SkillDir -and (Test-Path (Join-Path $_.FullName 'SKILL.md')) -and ((Read-Utf8 (Join-Path $_.FullName 'SKILL.md')) -match 'Clash Verge') } | ForEach-Object { $_.Name })
if ($siblings.Count) { Add-Item 'warn' ("同一个 skills 目录里还有别的 Clash skill：{0}。两套标准不一样，会互相报不一致，建议只留一个" -f ($siblings -join '、')) }
if (-not $HasCurl) { Add-Item 'warn' '系统里没有 curl.exe（Windows 10 1803 之前的版本或部分精简版）：查不了最新版本，也做不了 -Verify 实测。请升级系统，或者装一个 curl 并放进 PATH' }
Write-Output '【客户端软件】'
if ((Split-Path $dir -Leaf) -eq 'clash-verge') { Add-Item 'bad' '装的是已停止维护的旧版 Clash Verge（不是 Clash Verge Rev）。请卸载后安装 Clash Verge Rev' }
$vergeVer = ''
$vproc = Get-Process -Name 'clash-verge', 'Clash Verge' -ErrorAction SilentlyContinue | Where-Object { $_.Path } | Select-Object -First 1
if ($vproc) { $vergeVer = (Get-Item -LiteralPath $vproc.Path).VersionInfo.ProductVersion }
if (-not $vergeVer) {
    foreach ($k in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*') {
        $e = Get-ItemProperty $k -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like 'Clash Verge*' } | Select-Object -First 1
        if ($e -and $e.DisplayVersion) { $vergeVer = $e.DisplayVersion; break }
    }
}
$vergeLatest = Get-LatestTag $Req.vergeRepo
if (-not $vergeVer) { Add-Item 'warn' '读不到 Clash Verge Rev 的版本号（便携版？）'; Write-Output "##VERSION|客户端|warn||$vergeLatest|读不到已装版本" }
else {
    $c = Compare-Ver $vergeVer $vergeLatest
    if ($Offline) { Add-Item 'ok' "Clash Verge Rev $vergeVer（离线模式，没查最新版本）"; Write-Output "##VERSION|客户端|ok|$vergeVer||离线模式" }
    elseif (-not $vergeLatest) { Add-Item 'warn' "Clash Verge Rev $vergeVer（查不到最新版本号：没联网或 GitHub 访问受限）"; Write-Output "##VERSION|客户端|warn|$vergeVer||查不到最新版本" }
    elseif ($c -lt 0) { Add-Item 'warn' "Clash Verge Rev $vergeVer，不是最新版（最新 $vergeLatest）。建议到官方发布页更新"; Write-Output "##VERSION|客户端|warn|$vergeVer|$vergeLatest|有新版本" }
    else { Add-Item 'ok' "Clash Verge Rev $vergeVer（已是最新）"; Write-Output "##VERSION|客户端|ok|$vergeVer|$vergeLatest|已是最新" }
    if ((Compare-Ver $vergeVer '2.0.0') -lt 0) { Add-Item 'warn' "Clash Verge Rev $vergeVer 太旧，本 skill 只在 $($Req.vergeTested) 上实测过，建议更新" }
}

$vp = Join-Path $dir 'verge.yaml'
$vg = if (Test-Path $vp) { Read-Utf8 $vp } else { '' }
if ($vg -match '(?m)^clash_core:\s*(\S+)' -and $Matches[1] -like '*alpha*') { Add-Item 'warn' '用的是 Alpha（测试版）内核。建议到 设置 → 内核 切回正式版 verge-mihomo' }

# ---------- 问正在运行的内核 ----------
try { $ver = Invoke-ClashApi '/version'; $cfg = Invoke-ClashApi '/configs'; $rules = (Invoke-ClashApi '/rules').rules; $px = (Invoke-ClashApi '/proxies').proxies }
catch { Add-Item 'bad' '连不上 Clash 内核：Clash Verge 没开，或者内核没在运行'; Exit-Check 'error' '连不上 Clash 内核' }

# 内核：必须是 mihomo（Clash Meta），版本不能低于标准要求
$kver = [string]$ver.version
$kLatest = Get-LatestTag $Req.mihomoRepo
if (-not $ver.meta) { Add-Item 'bad' "内核不是 mihomo（$kver）：标准里的 GEOSITE、RULE-SET、嗅探、respect-rules 都用不了。到 设置 → 内核 选 verge-mihomo"; Write-Output "##VERSION|内核|bad|$kver|$kLatest|不是 mihomo 内核" }
elseif ((Compare-Ver $kver $Req.mihomoMin) -lt 0) { Add-Item 'bad' "mihomo 内核 $kver 太旧，最低要 v$($Req.mihomoMin)：$($Req.mihomoMinReason)。请更新 Clash Verge Rev（内核随客户端更新）"; Write-Output "##VERSION|内核|bad|$kver|$kLatest|低于最低要求 v$($Req.mihomoMin)" }
elseif ($kLatest -and (Compare-Ver $kver $kLatest) -lt 0) { Add-Item 'ok' "mihomo 内核 $kver（满足最低要求 v$($Req.mihomoMin)；上游最新 $kLatest，会随 Clash Verge Rev 更新）"; Write-Output "##VERSION|内核|ok|$kver|$kLatest|满足要求，上游有新版" }
else { Add-Item 'ok' "mihomo 内核 $kver（满足最低要求 v$($Req.mihomoMin)$(if ($kLatest) { '，已是最新' })）"; Write-Output "##VERSION|内核|ok|$kver|$kLatest|满足要求" }
Write-Output '【分流配置】'
# Clash Verge 自己的设置（verge.yaml，界面上的开关）
# 读不到开关时不能当成「关着」：Clash Verge 改了字段名或文件位置，这一项就会悄悄显示通过
if (-not $vg) { Add-Item 'warn' '读不到 verge.yaml（Clash Verge 的界面设置）：没法确认「DNS 覆写」是关的，请到 设置 里亲眼确认' }
elseif ($vg -match '(?m)^enable_dns_settings:\s*true') { Add-Item 'bad' 'Clash Verge 的「DNS 覆写」开着：它会用自己的 DNS 设置盖掉标准 DNS（国内 DoH、不走规则 → DNS 泄露）。到 设置 → DNS 覆写 关掉' -Leak }
elseif ($vg -match '(?m)^enable_dns_settings:\s*false') { Add-Item 'ok' '「DNS 覆写」关着（标准 DNS 生效）' }
else { Add-Item 'warn' 'verge.yaml 里找不到「DNS 覆写」开关（enable_dns_settings，可能是新版改了名字）：请到 设置 里亲眼确认它是关的；下面的 dns 比对不一致时，多半就是它开着' }
if ($script:RtMissing) { Add-Item 'warn' '配置目录里没有运行配置 clash-verge.yaml（Clash Verge 可能改了文件名）：dns、嗅探、规则集这几项没法逐项比对' }

if ($cfg.mode -eq 'rule') { Add-Item 'ok' '规则模式' }
else {
    $gNow = $px.GLOBAL.now
    $isLeak = ($cfg.mode -eq 'direct') -or ($cfg.mode -eq 'global' -and $gNow -in 'DIRECT', $null, '')
    Add-Item 'bad' ("Clash 是「{0}」模式，规则全部被跳过。到 Clash Verge 首页切回「规则」" -f $cfg.mode) -Leak:$isLeak
}
if ($px.GLOBAL -and $px.GLOBAL.now -eq 'DIRECT') { Add-Item 'warn' 'GLOBAL 分组选的是 DIRECT（万一切到全局模式会全部直连）' }
if (-not $cfg.tun.enable) { Add-Item 'bad' 'TUN（虚拟网卡模式）没开：不认系统代理的程序会绕过 Clash 直连（没有管理员权限开不了 TUN 时，看 README「没有管理员权限怎么办」）' }
elseif (-not $cfg.tun.'strict-route') { Add-Item 'bad' 'TUN 开了但严格路由没开（DNS 可能绕过 TUN 直接发给运营商）' }
else { Add-Item 'ok' 'TUN 和严格路由都开着' }
if ($cfg.sniffing) { Add-Item 'ok' '嗅探在工作' } else { Add-Item 'bad' '嗅探没开' }
if ($cfg.ipv6) { Add-Item 'warn' 'Clash 开着 IPv6（标准是关的）' }

# 规则逐条比（含最前面的 STUN 端口规则）
$run = @($rules | ForEach-Object { $cr = ConvertTo-CanonApiRule $_; if (-not $Disp.ContainsKey($cr)) { $Disp[$cr] = ("{0},{1},{2}" -f $_.type, $_.payload, $_.proxy) -replace ',,', ',' }; $cr })
if (($want -join "`n") -eq ($run -join "`n")) { Add-Item 'ok' ("{0} 条规则和标准完全一致（顺序也一样，含 {1} 条 STUN 拒绝）" -f $want.Count, @($Std.stunPorts).Count) }
else {
    $miss = @($want | Where-Object { $_ -notin $run }); $more = @($run | Where-Object { $_ -notin $want })
    if ($miss.Count) { Add-Item 'bad' ("少了 {0} 条规则：{1}" -f $miss.Count, (($miss | Select-Object -First 6 | ForEach-Object { Format-Rule $_ }) -join '；')) }
    if ($more.Count) { Add-Item 'bad' ("多了 {0} 条规则：{1}" -f $more.Count, (($more | Select-Object -First 6 | ForEach-Object { Format-Rule $_ }) -join '；')) }
    if (-not $miss.Count -and -not $more.Count) {
        $k = 0; while ($k -lt $want.Count -and $want[$k] -eq $run[$k]) { $k++ }
        Add-Item 'bad' ("规则顺序变了：第 {0} 条应为「{1}」，现在是「{2}」" -f ($k + 1), (Format-Rule $want[$k]), (Format-Rule $run[$k]))
    }
}
$lastRule = if ($run.Count) { $run[$run.Count - 1] } else { '' }
if ($lastRule -like 'match|*|direct') { Add-Item 'bad' '兜底规则是 DIRECT：没认出来的流量全部用本机 IP 直连（常见原因：脚本改出来的配置内核加载失败，Clash Verge 沿用了订阅原来的规则）' -Leak }
if ($lastRule -eq 'match||reject' -and $run.Count -lt 10) { Add-Item 'bad' '规则只剩 MATCH,REJECT：全局扩展脚本运行出错了（它在出错时故意断网防泄露）' }

# 分组：只有一个「节点选择」，里面没有 DIRECT
$gt = 'Selector', 'URLTest', 'Fallback', 'LoadBalance', 'Relay'
$groups = @($px.PSObject.Properties | Where-Object { $_.Value.type -in $gt -and $_.Name -ne 'GLOBAL' })
$g = $groups | Where-Object { $_.Name -eq $Group } | Select-Object -First 1
# 「假节点」按类型认，不只认名字：订阅里 type: direct 的「🎯 直连」名字不叫 DIRECT，选中它一样是直连
$badTypes = @($Std.excludeProxyTypes | ForEach-Object { ($_ -replace '-', '').ToLower() })
function Get-ProxyType([string]$n) { if ($px.$n) { ([string]$px.$n.type -replace '-', '').ToLower() } else { '' } }
$infoRe = '(?i)' + $Std.infoNodePattern
$gNow = if ($g) { [string]$g.Value.now } else { '' }
$fakeIn = @(if ($g) { @($g.Value.all) | Where-Object { $_ -ne 'REJECT' -and (Get-ProxyType $_) -in $badTypes } })
if (-not $g) { Add-Item 'bad' "没有「$Group」分组" }
elseif ($gNow -eq 'DIRECT' -or (Get-ProxyType $gNow) -eq 'direct') { Add-Item 'bad' "「$Group」当前选的是「$gNow」，它是直连（不是代理节点）" -Leak }
elseif ($fakeIn.Count) { Add-Item 'bad' ("「{0}」里有直连 / DNS 类型的假节点：{1}（全局扩展脚本是旧版？）" -f $Group, ($fakeIn -join '、')) }
elseif ($gNow -eq 'REJECT') { Add-Item 'bad' "「$Group」当前是 REJECT（没有可用节点：先导入订阅或节点）" }
elseif ($gNow -match $infoRe) { Add-Item 'bad' "「$Group」当前选的是「$gNow」，这是订阅的信息条目，不是真节点。到「代理」页换一个" }
else { Add-Item 'ok' ("「{0}」出口：{1}（共 {2} 个节点，没有直连）" -f $Group, $gNow, @($g.Value.all).Count) }
$others = @($groups | Where-Object { $_.Name -ne $Group })
if ($others.Count) { Add-Item 'bad' ("多出分组：{0}（全局扩展脚本没生效？）" -f (($others | ForEach-Object { $_.Name }) -join '、')) -Leak:([bool]@($others | Where-Object { $_.Value.now -eq 'DIRECT' }).Count) }
$ptypes = 'Vless', 'Vmess', 'Shadowsocks', 'ShadowsocksR', 'Trojan', 'Hysteria', 'Hysteria2', 'Tuic', 'WireGuard', 'Socks5', 'Http', 'Snell', 'Ssh', 'AnyTLS', 'Mieru'
$udpOn = @($px.PSObject.Properties | Where-Object { $_.Value.type -in $ptypes -and $_.Value.udp -eq $true } | ForEach-Object { $_.Name })
if ($udpOn.Count) { Add-Item 'warn' ("{0} 个节点开着 UDP（标准是全部关闭）：{1}" -f $udpOn.Count, (($udpOn | Select-Object -First 4) -join '、')) }
else { Add-Item 'ok' '所有节点都关了 UDP' }

# DNS / 嗅探 / 规则集：运行配置和标准逐项比
foreach ($s in 'dns', 'sniffer', 'rule-providers') {
    if ($script:RtMissing) { break }
    $rb = Get-TopBlock $rtLines $s
    if (-not $rb) { Add-Item 'bad' "运行配置里没有 $s"; continue }
    $wl = New-Object Collections.Generic.List[string]; ConvertTo-FlatJson $Std.$s $s $wl
    $d = @(Compare-Flat $s $wl.ToArray() (ConvertTo-FlatYaml $rb))
    if ($d.Count) { Add-Item 'bad' (($d | Select-Object -First 4) -join '；') } else { Add-Item 'ok' "$s 设置和标准一致" }
}
$minDirect = if ($Req.minRuleCount.direct) { [int]$Req.minRuleCount.direct } else { 50000 }
$minCidr = if ($Req.minRuleCount.cncidr) { [int]$Req.minRuleCount.cncidr } else { 5000 }
try {
    $prov = (Invoke-ClashApi '/providers/rules').providers
    foreach ($pp in @(@('direct', $minDirect), @('cncidr', $minCidr))) {
        $p = $prov.($pp[0])
        if (-not $p) { Add-Item 'bad' "国内名单 $($pp[0]) 没加载"; continue }
        $age = ((Get-Date) - [datetime]$p.updatedAt).TotalHours
        if ($p.ruleCount -lt $pp[1]) { Add-Item 'bad' ("国内名单 {0} 只有 {1} 条（下载失败：节点不通？到「规则」页手动更新）" -f $pp[0], $p.ruleCount) }
        elseif ($age -gt 72) { Add-Item 'warn' ("国内名单 {0} 已经 {1:N0} 小时没更新" -f $pp[0], $age) }
        else { Add-Item 'ok' ("国内名单 {0}：{1} 条" -f $pp[0], $p.ruleCount) }
    }
} catch { Add-Item 'warn' '读不到国内名单的状态' }
$geo = Join-Path $dir 'geosite.dat'
if (-not (Test-Path $geo)) { Add-Item 'warn' '配置目录里没有 geosite.dat：GEOSITE 规则和 DNS 分流可能没生效（节点通了以后到 设置 →「更新 GeoData」）' }
elseif (((Get-Date) - (Get-Item $geo).LastWriteTime).TotalDays -gt 45) { Add-Item 'warn' 'geosite.dat 超过 45 天没更新（设置里「更新 GeoData」）' }

# 系统的公网 IPv6：标准只关了 Clash 的 IPv6，系统网卡的 IPv6 还在。国内宽带普遍有公网 IPv6，走 IPv6 的流量可能不进 Clash
$v6 = @(try { Get-NetIPAddress -AddressFamily IPv6 -AddressState Preferred -ErrorAction Stop | Where-Object { $_.IPAddress -match '^[23][0-9a-f]{3}:' -and $_.IPAddress -notmatch '^2001:0{0,4}:' -and $_.IPAddress -notmatch '^2002:' -and $_.InterfaceAlias -notmatch 'Meta|Mihomo|Clash|Verge|tun|wintun|Teredo|isatap|Loopback' } | ForEach-Object { $_.IPAddress } } catch { })
$script:LocalV6 = $v6
if ($v6.Count) { Add-Item 'warn' ("系统网卡有公网 IPv6 地址（{0}）：Clash 只接管 IPv4，走 IPv6 的流量和 WebRTC 可能绕过它。建议在网卡属性里取消勾选 IPv6，或在路由器里关掉；加 -Verify 会实测" -f $v6[0]) }

# 内网 DNS 后缀（加入公司域、路由器下发的搜索域）：没写进标准时，内网域名会被发到海外 DNS，解析失败还会泄露内网域名
$covered = 'lan', 'local', 'home.arpa', 'internal', 'localdomain'
$suffixes = New-Object Collections.Generic.List[string]
try { $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop; if ($cs.PartOfDomain -and $cs.Domain) { $suffixes.Add($cs.Domain) } } catch { }
try { foreach ($s in @((Get-DnsClientGlobalSetting -ErrorAction Stop).SuffixSearchList)) { if ($s) { $suffixes.Add($s) } } } catch { }
try { foreach ($s in @(Get-DnsClient -ErrorAction Stop | Where-Object { $_.InterfaceAlias -notmatch 'Meta|Mihomo|Clash|Verge|tun|wintun' } | ForEach-Object { $_.ConnectionSpecificSuffix })) { if ($s) { $suffixes.Add($s) } } } catch { }
$uncovered = @($suffixes | ForEach-Object { $_.Trim('.').ToLower() } | Sort-Object -Unique | Where-Object {
    $sfx = $_; -not ($covered | Where-Object { $sfx -eq $_ -or $sfx.EndsWith(".$_") }) -and -not ($rt -match ('(?m)' + [regex]::Escape($sfx))) })
if ($uncovered.Count) { Add-Item 'warn' ("这台电脑有内网 DNS 后缀：{0}（公司域或路由器下发）。标准里没有它，这些内网域名会被发到海外 DNS、打不开。按 SKILL.md「公司内网」一节把它加进标准" -f ($uncovered -join '、')) }

# 全局扩展脚本 和 当前配置自己的扩展
$prof = Join-Path $dir 'profiles.yaml'
if (Test-Path $prof) {
    $pt = Read-Utf8 $prof
    $gm = [regex]::Match($pt, '(?ms)^- uid: Script\s*\r?\n(.*?)(?=^- uid: |\z)')
    if (-not $gm.Success) { Add-Item 'warn' 'profiles.yaml 里找不到全局扩展脚本的记录（uid: Script，Clash Verge 可能改了格式）：下面按默认文件名 Script.js 找' }
    $gfile = if ($gm.Success -and $gm.Groups[1].Value -match '(?m)^\s+file:\s*(\S+)') { $Matches[1] } else { 'Script.js' }
    $gpath = Join-Path (Join-Path $dir 'profiles') $gfile
    $gtext = if (Test-Path $gpath) { Read-Utf8 $gpath } else { '' }
    if (-not (Test-Path $gpath)) { Add-Item 'warn' "找不到全局扩展脚本文件 $gpath（还没在界面里保存过全局扩展脚本，或者 Clash Verge 改了存放位置）" }
    $norm = { param($x) ($x -replace "`r`n", "`n").Trim() }
    if ((& $norm $gtext) -eq (& $norm $assetText)) { Add-Item 'ok' "全局扩展脚本是本 skill 的 v$($Std.version)" }
    elseif ($gtext -match 'STANDARD-BEGIN') { Add-Item 'warn' '全局扩展脚本是本 skill 的，但和 skill 里的版本不完全一样（改过或旧版）' }
    else { Add-Item 'warn' '全局扩展脚本不是本 skill 的（如果其他项都通过，说明规则是用别的方式配的，状态仍然一致）' }
    if ($pt -match '(?m)^current:\s*(\S+)') {
        $cm = [regex]::Match($pt, '(?ms)^- uid: ' + [regex]::Escape($Matches[1]) + '\s*\n(.*?)(?=^- uid: |\z)')
        foreach ($kind in 'merge', 'script', 'rules', 'groups') {
            if ($cm.Success -and $cm.Groups[1].Value -match "(?m)^\s+${kind}:\s*(\S+)") {
                $uid = $Matches[1]
                $fm = [regex]::Match($pt, '(?ms)^- uid: ' + [regex]::Escape($uid) + '\s*\n(.*?)(?=^- uid: |\z)')
                if ($fm.Success -and $fm.Groups[1].Value -match '(?m)^\s+file:\s*(\S+)') {
                    $fp = Join-Path (Join-Path $dir 'profiles') $Matches[1]
                    if (Test-Path $fp) {
                        $body = ((Read-Utf8 $fp) -split "`r?`n" | Where-Object { $_.Trim() -and $_ -notmatch '^\s*(#|//)' -and $_ -notmatch '^\s*(prepend|append|delete):\s*\[\]\s*$' -and $_ -notmatch '^\s*(function main\(config, profileName\) \{|return config;|\})\s*$' }) -join ''
                        if ($body) { Add-Item 'warn' "当前配置自己的「$kind」扩展里有内容（可能和全局扩展脚本打架，建议清空）" }
                    }
                }
            }
        }
    }
}

# ---------- 体检结论 ----------
$bad = @($script:Items | Where-Object State -eq 'bad'); $warn = @($script:Items | Where-Object State -eq 'warn')
$leak = @($script:Items | Where-Object Leak)
if ($leak.Count) { Write-Output ('##CLASHLEAK|yes|' + (($leak | ForEach-Object { $_.Msg }) -join '；')) }
$finalState = if ($bad.Count) { 'bad' } elseif ($warn.Count) { 'warn' } else { 'ok' }
$finalMsg = if ($bad.Count) { "$($bad.Count) 处不一致：" + $bad[0].Msg } elseif ($warn.Count) { '一致，但' + (($warn | ForEach-Object { $_.Msg }) -join '；') } else { "和标准一致（{0} 条规则，mihomo {1}）" -f $want.Count, $ver.version }
if (-not $Verify) { Exit-Check $finalState $finalMsg }
Write-Output "##CLASH|$finalState|$finalMsg"

# ---------- 实测 ----------
Write-Output ''
Write-Output '【实测】真的发请求，看出口国家和每个请求命中的规则（百度、B 站 CDN、NTP 对时是直连，对方能看到本机 IP，属正常）'
if (-not $HasCurl) { Write-Output '##VERIFY|bad|系统里没有 curl.exe，做不了实测'; exit 1 }
$vfails = 0
$proxy = "http://127.0.0.1:$mixed"
$unsupported = @($Req.claudeUnsupported)
$maxSkew = if ($Req.maxClockSkewSec) { [double]$Req.maxClockSkewSec } else { 120 }
function Get-Trace([string[]]$curlArgs, [string]$url = 'https://claude.ai/cdn-cgi/trace') {
    $t = (& curl.exe @curlArgs -s --max-time 12 $url 2>$null) -join "`n"
    [pscustomobject]@{
        Loc = if ($t -match '(?m)^loc=(\w+)') { $Matches[1] } else { '' }
        Ip  = if ($t -match '(?m)^ip=(\S+)') { $Matches[1] } else { '' }
        Ts  = if ($t -match '(?m)^ts=([\d.]+)') { [double]$Matches[1] } else { 0 }
    }
}
function Write-Egress([string]$label, $r) {
    if (-not $r.Loc) { $script:vfails++; "##EGRESS|$label|bad|访问 claude.ai 失败（节点不通？）" }
    elseif ($r.Loc -eq 'CN') { $script:vfails++; "##EGRESS|$label|bad|claude.ai 看到的出口在中国（$($r.Ip)）" }
    elseif ($r.Loc -in $unsupported) { $script:vfails++; "##EGRESS|$label|bad|claude.ai 看到的出口在 $($r.Loc)（$($r.Ip)），Claude 不在这个地区提供服务，换一个别的地区的节点" }
    else { "##EGRESS|$label|ok|claude.ai 看到的出口：$($r.Loc) $($r.Ip)" }
}
$e1 = Get-Trace @('-x', $proxy); Write-Egress '代理端口' $e1
$e2 = $null
if ($cfg.tun.enable) { $e2 = Get-Trace @('--noproxy', '*'); Write-Egress 'TUN' $e2 }

# IPv6：Clash 只接管 IPv4。能不经 Clash 用本机 IPv6 连出去，就是泄露
$v6r = Get-Trace @('-6', '--noproxy', '*') 'https://[2606:4700:4700::1111]/cdn-cgi/trace'
if (-not $v6r.Loc) { '##EGRESS|IPv6|ok|IPv6 连不出去（不会绕过 Clash）' }
elseif ($v6r.Ip -in $script:LocalV6 -or $v6r.Loc -eq 'CN') {
    $vfails++
    "##EGRESS|IPv6|bad|IPv6 流量绕过了 Clash，对方看到的是本机 IPv6（$($v6r.Ip)，$($v6r.Loc)）。在网卡属性里取消勾选「Internet 协议版本 6」，或在路由器里关掉 IPv6"
    "##CLASHLEAK|yes|IPv6 流量绕过 Clash，用本机 IPv6（$($v6r.Ip)）直连"
} else { "##EGRESS|IPv6|ok|IPv6 经节点出去：$($v6r.Loc) $($v6r.Ip)" }

# 系统时间：新电脑出厂时间偏差大时，所有 HTTPS（包括 DoH）都会证书报错。用 claude.ai 返回的服务器时间比对
$ts = @($e1.Ts, $(if ($e2) { $e2.Ts } else { 0 })) | Where-Object { $_ -gt 0 } | Select-Object -First 1
if ($ts) {
    $skew = [Math]::Abs(([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000.0) - $ts)
    if ($skew -gt $maxSkew) { $vfails++; "##CLOCK|bad|系统时间和服务器差了 {0:N0} 秒：HTTPS 可能证书报错。到 设置 → 时间和语言 → 立即同步" -f $skew }
    else { "##CLOCK|ok|系统时间准确（误差 {0:N1} 秒）" -f $skew }
} else { '##CLOCK|warn|拿不到服务器时间，没法比对系统时间' }
# NTP 对时走 UDP 123，标准里专门放了直连；这里真的对一次
# w32tm 按系统代码页（中文系统是 GBK）输出，临时换掉输出编码，不然读回来是乱码
$oe = [Console]::OutputEncoding
try { [Console]::OutputEncoding = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage) } catch { }
$w = (& w32tm /stripchart /computer:time.windows.com /samples:1 /dataonly 2>&1) -join ' '
try { [Console]::OutputEncoding = $oe } catch { }
if ($w -match '\d{1,2}:\d{2}:\d{2},\s*[+-]\d') { '##CLOCK|ok|NTP 对时（UDP 123）能通' }
else {
    $code = if ($w -match '0x[0-9A-Fa-f]{8}') { $Matches[0] } else { '' }
    $why = if ($code -eq '0x800705B4') { '超时，UDP 123 多半被拦了：确认全局扩展脚本是 v1.2 以上（有 NTP 直连规则）' } elseif ($code) { "错误 $code" } else { '没有返回' }
    "##CLOCK|warn|向 time.windows.com 对时失败（$why）。系统时间不准时 HTTPS 会证书报错"
}

# 节点：只有一个手动选择的分组，节点挂了不会自动切换。测一遍组里所有节点，当前的不通时列出能用的
$dl = $null
try { $dl = Invoke-ClashApi ('/group/' + [Uri]::EscapeDataString($Group) + '/delay?url=' + [Uri]::EscapeDataString('https://www.gstatic.com/generate_204') + '&timeout=5000') } catch { }
if (-not $dl) { '##NODE|warn|测不了节点延迟' }
else {
    $alive = @($dl.PSObject.Properties | Where-Object { [int]$_.Value -gt 0 } | Sort-Object { [int]$_.Value })
    $cur = $alive | Where-Object { $_.Name -eq $gNow } | Select-Object -First 1
    $alt = (@($alive | Where-Object { $_.Name -ne $gNow } | Select-Object -First 3 | ForEach-Object { "$($_.Name)（$($_.Value)ms）" }) -join '、')
    if ($cur) { "##NODE|ok|当前节点 $gNow 延迟 $($cur.Value)ms；组里另有 $(@($alive).Count - 1) 个节点能用" }
    else { $vfails++; "##NODE|bad|当前节点 $gNow 测不通。能用的：$(if ($alt) { $alt } else { '一个都没有（订阅过期或网络有问题）' })。到「代理」页换一个，别选香港节点（Claude 不服务香港）" }
}

# 收内核日志（日志级别必须是 info）。等日志连接真的建立好再发测试请求，测试发完再停，不用固定的等待时间
function Read-SharedBytes([string]$p) {
    $fs = New-Object IO.FileStream($p, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try { $ms = New-Object IO.MemoryStream; $fs.CopyTo($ms); $ms.ToArray() } finally { $fs.Dispose() }
}
$tmp = Join-Path $env:TEMP ("clash-setup-log-{0}.txt" -f $PID); $ready = "$tmp.ready"
Remove-Item $tmp, $ready -ErrorAction SilentlyContinue
$job = $null; $lp = $null; $rawPipe = $false
if ($script:UseHttp) {
    $auth = if ($script:Secret) { "-H `"Authorization: Bearer $($script:Secret)`"" } else { '' }
    $lp = Start-Process curl.exe -WindowStyle Hidden -PassThru -ArgumentList "-s -N --noproxy * $auth `"$($script:Base)/logs?level=info`" -o `"$tmp`" --max-time 120"
    Start-Sleep -Seconds 2
} else {
    $rawPipe = $true
    $fn = ${function:Invoke-PipeRaw}.ToString()
    $job = Start-Job -ScriptBlock { param($fn, $pipe, $sec, $out, $rdy) $script:Pipe = $pipe; $script:Secret = $sec; Set-Item function:Invoke-PipeRaw ([scriptblock]::Create($fn)); Invoke-PipeRaw '/logs?level=info' 120000 $out $rdy } -ArgumentList $fn, $script:Pipe, $script:Secret, $tmp, $ready
    $until = (Get-Date).AddSeconds(40)   # 新电脑第一次起 PowerShell 后台进程、杀毒软件扫描，可能要十几秒
    while (-not (Test-Path $ready) -and (Get-Date) -lt $until -and $job.State -eq 'Running') { Start-Sleep -Milliseconds 200 }
    Start-Sleep -Milliseconds 800
}
$tests = @(
    @{ Name = 'claude.ai';         Url = 'https://claude.ai/';                        Host = 'claude.ai';                        Rule = 'DomainSuffix(claude.ai)';     Out = $Group }
    @{ Name = 'api.anthropic.com'; Url = 'https://api.anthropic.com/';                Host = 'api.anthropic.com';                Rule = 'DomainSuffix(anthropic.com)'; Out = $Group }
    @{ Name = 'googletagmanager';  Url = 'https://www.googletagmanager.com/gtm.js';   Host = 'www.googletagmanager.com';         Rule = 'GeoSite(geolocation-!cn)';    Out = $Group }
    @{ Name = 'doubleclick';       Url = 'https://stats.g.doubleclick.net/';          Host = 'stats.g.doubleclick.net';          Rule = 'GeoSite(geolocation-!cn)';    Out = $Group }
    @{ Name = '百度（国内名单）';  Url = 'https://www.baidu.com/';                    Host = 'www.baidu.com';                    Rule = 'RuleSet(direct)';             Out = 'DIRECT' }
    @{ Name = 'B站海外CDN';        Url = 'https://upos-hz-mirrorakam.akamaized.net/'; Host = 'upos-hz-mirrorakam.akamaized.net'; Rule = 'AND(';                        Out = 'DIRECT' }
)
foreach ($t in $tests) { & curl.exe -x $proxy -s -o NUL --max-time 10 $t.Url 2>$null | Out-Null }
if ($cfg.tun.enable) {
    # 嗅探：目标是国内 IP 223.5.5.5，但 TLS 里的域名是 googletagmanager，嗅探生效时应该按域名走海外出口
    & curl.exe --noproxy '*' -k -s -o NUL --max-time 8 --resolve 'www.googletagmanager.com:443:223.5.5.5' 'https://www.googletagmanager.com/' 2>$null | Out-Null
    & curl.exe --noproxy '*' -k -s -o NUL --max-time 8 'https://223.5.5.5/' 2>$null | Out-Null
}
Start-Sleep -Seconds 2   # 让最后几条日志写进文件
if ($lp) { if (-not $lp.HasExited) { try { $lp.Kill() } catch {} }; [void]$lp.WaitForExit(5000) }
if ($job) { Stop-Job $job -ErrorAction SilentlyContinue; Remove-Job $job -Force -ErrorAction SilentlyContinue }
$logs = @()
if (Test-Path $tmp) {
    $text = ''
    try { $bytes = Read-SharedBytes $tmp; $text = if ($rawPipe) { ConvertFrom-HttpBytes $bytes } else { [Text.Encoding]::UTF8.GetString($bytes) } } catch { }
    foreach ($l in ($text -split "`r?`n")) { if ($l.Trim()) { try { $logs += ($l | ConvertFrom-Json).payload } catch {} } }
}
Remove-Item $tmp, $ready -ErrorAction SilentlyContinue
if (-not $logs.Count) { Write-Output '##ROUTE|日志|bad|没收到内核日志（Clash Verge 设置里把日志级别改成 info）'; Write-Output '##VERIFY|bad|收不到日志，没法看路由'; exit 1 }
function Test-Route([string]$name, [string]$hostPat, [string]$rule, [string]$out) {
    $hit = @($script:logs | Where-Object { $_ -match ('--> ' + [regex]::Escape($hostPat) + ':\d+ match ') })
    if (-not $hit.Count) { $script:vfails++; return "##ROUTE|$name|bad|日志里没看到这个请求" }
    $good = @($hit | Where-Object { $_ -match ('match ' + [regex]::Escape($rule)) -and $_ -match ('using ' + [regex]::Escape($out) + '(\[|$)') })
    $mm = [regex]::Match($hit[0], 'match (.+?) using (.+)$')
    if ($good.Count) { $gg = [regex]::Match($good[0], 'match (.+?) using (.+)$'); return "##ROUTE|$name|ok|$($gg.Groups[1].Value) → $($gg.Groups[2].Value)" }
    $script:vfails++; "##ROUTE|$name|bad|实际：$($mm.Groups[1].Value) → $($mm.Groups[2].Value)；应该：$rule → $out"
}
foreach ($t in $tests) { Test-Route $t.Name $t.Host $t.Rule $t.Out }
if ($cfg.tun.enable) {
    $ip = @($logs | Where-Object { $_ -match '--> 223\.5\.5\.5:443 match ' })
    $sn = @($ip | Where-Object { $_ -match 'match GeoSite\(geolocation-!cn\)' -and $_ -match ('using ' + [regex]::Escape($Group)) })
    $pl = @($ip | Where-Object { $_ -match 'match RuleSet\(cncidr\) using DIRECT' })
    if ($sn.Count) { "##ROUTE|嗅探（国内IP+海外域名）|ok|认出域名，GeoSite(geolocation-!cn) → $Group" } else { $vfails++; '##ROUTE|嗅探（国内IP+海外域名）|bad|没按域名走海外出口：' + (($ip | Select-Object -First 2) -join ' / ') }
    if ($pl.Count) { '##ROUTE|纯国内IP|ok|RuleSet(cncidr) → DIRECT' } else { $vfails++; '##ROUTE|纯国内IP|bad|' + (($ip | Select-Object -First 2) -join ' / ') }
} else { '##ROUTE|嗅探|bad|TUN 没开，没法测嗅探'; $vfails++ }
if ($vfails) { Write-Output "##VERIFY|bad|$vfails 项实测不对"; exit 1 }
Write-Output '##VERIFY|ok|出口和路由全部按预期'
if ($finalState -eq 'bad') { exit 1 } else { exit 0 }
