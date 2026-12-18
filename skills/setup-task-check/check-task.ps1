# 업무 상태 검사. sstack의 setup-task-check 스킬이 프로젝트에 복사한다.
# 프로젝트마다 다른 내용은 같은 폴더의 task-check.json에 있다. 갱신할 때는 차이를 확인하고 승인한 뒤에만 교체한다.
# -Staged를 붙이면 작업 폴더의 파일이 아니라 스테이징한 내용을 검사한다. 커밋 훅에서는 -Staged를 붙인다.
# 이 파일은 UTF-8 (BOM 있음)으로 저장한다. Windows PowerShell 5.1은 BOM이 없으면 한글을 잘못 읽는다.
param([string]$Root, [string]$Config, [switch]$Staged, [hashtable]$Pending)

$ErrorActionPreference = 'Stop'
if ('가'.Length -ne 1) { Write-Host 'check-task.ps1 must be saved as UTF-8 with BOM.'; exit 2 }

$utf8 = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = $utf8

$statusHeader = '상태'
$docStatusPattern = '^\s*(?:[-*+]\s+)?(?:\|\s*)?\**문서 상태\**\s*[|:]\s*\**\s*([^.|*]+)'
$glossarySection = '상태 값'
$knownFormats = @('table', 'list', 'document')

function Find-GitRoot([string]$start) {
    $p = $start
    while ($p) {
        if (Test-Path -LiteralPath (Join-Path $p '.git')) { return $p }
        $parent = Split-Path -Path $p -Parent
        if (-not $parent -or $parent -eq $p) { break }
        $p = $parent
    }
    return $null
}

if (-not $Config) { $Config = Join-Path $PSScriptRoot 'task-check.json' }
if (-not $Root) {
    $Root = Find-GitRoot $PSScriptRoot
    if (-not $Root) { $Root = Join-Path $PSScriptRoot '..' }
}
$base = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\')

$problems = New-Object System.Collections.Generic.List[string]
function Add-Problem([string]$file, [int]$line, [string]$text) {
    $problems.Add(('[업무 상태] {0}:{1}  {2}' -f $file, $line, $text))
}
function Exit-WithResult([string]$summary) {
    if ($problems.Count -gt 0) {
        $problems | ForEach-Object { Write-Output $_ }
        Write-Output ('업무 상태 검사 실패: {0}건' -f $problems.Count)
        exit 1
    }
    Write-Output $summary
    exit 0
}

# 설정. -Staged이면 설정 파일도 스테이징한 내용만 읽는다.
$configName = Split-Path -Path $Config -Leaf
$inGit = [bool](Find-GitRoot $base) -and [bool](Get-Command git -ErrorAction SilentlyContinue)
$configText = $null
if ($Staged) {
    if (-not $inGit) { Write-Output '업무 상태 검사 실패: -Staged는 git 저장소에서만 쓴다'; exit 1 }
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Config)
    if ($full.StartsWith($base + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        $rel = $full.Substring($base.Length + 1) -replace '\\', '/'
        if (& git -C $base ls-files --cached -- $rel) { $configText = @(& git -C $base show (':./' + $rel)) -join "`n" }
    }
    if ($null -eq $configText) { Write-Output ('업무 상태 검사 실패: 스테이징한 설정 파일이 없음 ' + $Config); exit 1 }
}
elseif ($Pending -and $Pending.ContainsKey('tools/task-check.json')) {
    $configText = $utf8.GetString($Pending['tools/task-check.json'])
}
else {
    if (-not (Test-Path -LiteralPath $Config -PathType Leaf)) { Write-Output ('업무 상태 검사 실패: 설정 파일이 없음 ' + $Config); exit 1 }
    $configText = [System.IO.File]::ReadAllText($Config, $utf8)
}
$cfg = $configText.TrimStart([char]0xFEFF) | ConvertFrom-Json
$glossary = [string]$cfg.glossary
$patterns = @($cfg.documents | Where-Object { $_ })
$formats = @($cfg.formats | Where-Object { $_ })
$done = [string]$cfg.done
$notStarted = [string]$cfg.notStarted
$list = [string]$cfg.list

if (-not $glossary) { Add-Problem $configName 0 'glossary가 없음' }
if ($patterns.Count -eq 0) { Add-Problem $configName 0 'documents가 없음' }
if ($formats.Count -eq 0) { Add-Problem $configName 0 'formats가 없음' }
foreach ($f in $formats) {
    if ($knownFormats -notcontains $f) { Add-Problem $configName 0 ('formats에 쓸 수 없는 값: ' + $f) }
}
if ($done -and $formats -notcontains 'document') { Add-Problem $configName 0 'done은 formats에 document가 있을 때만 쓴다' }
if ($list -and $formats -notcontains 'document') { Add-Problem $configName 0 'list는 formats에 document가 있을 때만 쓴다' }
if ($problems.Count -gt 0) { Exit-WithResult '' }

# 대상 파일
#   -Staged: 스테이징한 파일
#   git 저장소: git이 추적하거나 새로 만든 파일 가운데 작업 폴더에 있는 것
#   그 밖: 폴더의 모든 파일
$all = @()
if ($Staged) {
    $all = @(& git -C $base -c core.quotepath=false ls-files --cached | Where-Object { $_ })
}
else {
    if ($inGit) {
        $all = @(& git -C $base -c core.quotepath=false ls-files --cached --others --exclude-standard)
        if ($LASTEXITCODE -ne 0) { $all = @() }
    }
    if (-not $Pending -and $all.Count -eq 0) {
        $all = @(Get-ChildItem -LiteralPath $base -Recurse -File | ForEach-Object { $_.FullName.Substring($base.Length + 1) -replace '\\', '/' })
    }
    $all = @($all | Where-Object { $_ -and (Test-Path -LiteralPath (Join-Path $base $_) -PathType Leaf) })
    if ($Pending) { $all += @($Pending.Keys | Where-Object { $all -cnotcontains $_ }) }
}

# 경로 형식(*, **, ?, [0-9])을 정규식으로 바꾼다.
function ConvertTo-PathRegex([string]$glob) {
    $g = $glob -replace '\\', '/'
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('^')
    $i = 0
    while ($i -lt $g.Length) {
        $c = $g[$i]
        if ($c -eq '*') {
            if ($i + 1 -lt $g.Length -and $g[$i + 1] -eq '*') {
                if ($i + 2 -lt $g.Length -and $g[$i + 2] -eq '/') { [void]$sb.Append('(?:.*/)?'); $i += 3 }
                else { [void]$sb.Append('.*'); $i += 2 }
            }
            else { [void]$sb.Append('[^/]*'); $i++ }
        }
        elseif ($c -eq '?') { [void]$sb.Append('[^/]'); $i++ }
        elseif ($c -eq '[') {
            $end = $g.IndexOf(']', $i + 1)
            if ($end -lt 0) { [void]$sb.Append('\['); $i++ }
            else { [void]$sb.Append($g.Substring($i, $end - $i + 1)); $i = $end + 1 }
        }
        else { [void]$sb.Append([regex]::Escape([string]$c)); $i++ }
    }
    [void]$sb.Append('$')
    return $sb.ToString()
}

# 폴더 경로가 경로 형식의 앞부분과 맞는지 본다.
function Test-FolderUnderPattern([string]$folder, [string]$glob) {
    $ps = $folder.Trim('/').Split('/')
    $gs = ($glob -replace '\\', '/').Split('/')
    for ($i = 0; $i -lt $ps.Count; $i++) {
        if ($i -ge $gs.Count) { return $false }
        if ($gs[$i] -eq '**') { return $true }
        if ($ps[$i] -notmatch (ConvertTo-PathRegex $gs[$i])) { return $false }
    }
    return ($ps.Count -lt $gs.Count)
}

# 파일의 줄을 돌려준다. 코드 블록(``` 또는 ~~~)의 줄은 빈 줄로 바꾼다. 줄 번호는 그대로다.
$textCache = @{}
function Get-TextLines([string]$rel) {
    if (-not $textCache.ContainsKey($rel)) {
        if ($Staged) { $raw = @(& git -C $base show (':./' + $rel)) }
        elseif ($Pending -and $Pending.ContainsKey($rel)) { $raw = $utf8.GetString($Pending[$rel]) -split "\r?\n" }
        else { $raw = [System.IO.File]::ReadAllLines((Join-Path $base ($rel -replace '/', '\')), $utf8) }
        $out = New-Object System.Collections.Generic.List[string]
        $fence = ''
        foreach ($line in $raw) {
            $text = ([string]$line).TrimStart([char]0xFEFF)
            if ($fence) {
                if ($text -match ('^\s*' + [regex]::Escape($fence.Substring(0, 1)) + '{' + $fence.Length + ',}\s*$')) { $fence = '' }
                $out.Add('')
            }
            elseif ($text -match '^\s*(`{3,}|~{3,})') { $fence = $Matches[1]; $out.Add('') }
            else { $out.Add($text) }
        }
        $textCache[$rel] = $out.ToArray()
    }
    return , $textCache[$rel]
}

function Split-Row([string]$line) {
    $mark = [string][char]1
    return @($line.Trim().Replace('\|', $mark).Split('|') | ForEach-Object { $_.Replace($mark, '|').Trim() })
}

# 표의 구분선(|---|---|)인지 본다.
function Test-Separator([string]$line) {
    return ($line -match '^\s*\|[\s:|-]*$' -and $line.Contains('-'))
}

# 값 뒤에 마침표를 찍고 설명을 붙일 수 있다. 굵은 글씨와 코드 표시는 뗀다.
function Get-Value([string]$text) {
    return $text.Trim().Trim('*', '`').Split('.')[0].Trim().Trim('*', '`').Trim()
}

# 표의 "상태" 칸. 줄이 |로 시작하는 표만 읽는다.
function Get-StatusCells([string]$file) {
    $col = -1
    $n = 0
    foreach ($line in (Get-TextLines $file)) {
        $n++
        if ($line -notmatch '^\s*\|') { $col = -1; continue }
        if (Test-Separator $line) { continue }
        $cells = Split-Row $line
        if ($col -eq -1) {
            $col = [array]::IndexOf($cells, $statusHeader)
            if ($col -lt 0) { $col = -2 }
            continue
        }
        if ($col -lt 0) { continue }
        $raw = if ($col -lt $cells.Count) { $cells[$col] } else { '' }
        [pscustomobject]@{ Line = $n; Raw = $raw; Text = $line }
    }
}

# 목록의 "- [값] 업무". 링크와 체크박스는 제외한다.
function Get-ListItems([string]$file) {
    $n = 0
    foreach ($line in (Get-TextLines $file)) {
        $n++
        if ($line -notmatch '^\s*(?:[-*+]|\d+[.)])\s+\[([^\]]*)\](?![(\[:])') { continue }
        $raw = $Matches[1]
        if ($raw -match '^[ xX]?$') { continue }
        [pscustomobject]@{ Line = $n; Raw = $raw }
    }
}

# 문서 상태 줄. 줄의 첫머리에 있는 것만 읽는다.
function Get-DocStatus([string]$file) {
    $n = 0
    foreach ($line in (Get-TextLines $file)) {
        $n++
        if ($line -match $docStatusPattern) { return [pscustomobject]@{ Line = $n; Raw = $Matches[1] } }
    }
    return $null
}

# 링크나 경로를 기준 폴더에서 시작하는 경로로 바꾼다.
function Resolve-Rel([string]$from, [string]$target) {
    $t = $target
    $cut = $t.IndexOfAny([char[]]'#?')
    if ($cut -ge 0) { $t = $t.Substring(0, $cut) }
    if ($t -eq '' -or $t -match '^[a-zA-Z][a-zA-Z0-9+.-]*:') { return $null }
    $t = [uri]::UnescapeDataString($t)
    $parts = New-Object System.Collections.Generic.List[string]
    if ($from.Contains('/')) {
        foreach ($p in $from.Substring(0, $from.LastIndexOf('/')).Split('/')) { $parts.Add($p) }
    }
    foreach ($p in ($t -replace '\\', '/').Split('/')) {
        if ($p -eq '' -or $p -eq '.') { continue }
        if ($p -eq '..') {
            if ($parts.Count -eq 0) { return $null }
            $parts.RemoveAt($parts.Count - 1)
            continue
        }
        $parts.Add($p)
    }
    return ($parts -join '/')
}

# 상태 값: 용어 문서의 "상태 값" 절에 있는 표의 첫 칸
$values = New-Object System.Collections.Generic.List[string]
if ($all -notcontains $glossary) { Add-Problem $configName 0 ('glossary 파일이 없음: ' + $glossary) }
else {
    $inSection = $false
    $row = 0
    foreach ($line in (Get-TextLines $glossary)) {
        if ($line -match '^#{1,6}\s') { $inSection = $line.Contains($glossarySection); $row = 0; continue }
        if (-not $inSection -or $line -notmatch '^\s*\|') { $row = 0; continue }
        if (Test-Separator $line) { continue }
        $row++
        if ($row -eq 1) { continue }
        $cells = Split-Row $line
        if ($cells.Count -gt 1) {
            $v = Get-Value $cells[1]
            if ($v -and -not $values.Contains($v)) { $values.Add($v) }
        }
    }
    if ($values.Count -lt 2) { Add-Problem $glossary 0 ('"' + $glossarySection + '" 표에서 값을 2개 이상 찾지 못함') }
}
if ($problems.Count -gt 0) { Exit-WithResult '' }
if ($done -and -not $values.Contains($done)) { Add-Problem $configName 0 ('done이 상태 값 표에 없음: ' + $done) }
if ($notStarted -and -not $values.Contains($notStarted)) { Add-Problem $configName 0 ('notStarted가 상태 값 표에 없음: ' + $notStarted) }

# 대상 문서
$docs = New-Object System.Collections.Generic.List[string]
foreach ($p in $patterns) {
    $rx = ConvertTo-PathRegex $p
    $hit = @($all | Where-Object { $_ -match $rx })
    if ($hit.Count -eq 0) { Add-Problem $configName 0 ('documents에 맞는 파일이 없음: ' + $p) }
    foreach ($h in $hit) { if (-not $docs.Contains($h)) { $docs.Add($h) } }
}

# 기본 검사: 값이 상태 값 표에 있는가, 표의 상태 칸이 비었는가
# 선택 검사 1 (done): 문서 상태가 끝난 값이면 그 문서의 업무도 모두 끝난 값이어야 한다.
$count = @{ table = 0; list = 0; document = 0 }
$docStatusOf = @{}
foreach ($f in $docs) {
    $tasks = New-Object System.Collections.Generic.List[object]
    if ($formats -contains 'table') {
        foreach ($c in @(Get-StatusCells $f)) {
            $count.table++
            if ($c.Raw -eq '') { Add-Problem $f $c.Line '상태 칸이 비어 있음'; continue }
            $v = Get-Value $c.Raw
            if (-not $values.Contains($v)) { Add-Problem $f $c.Line ('상태 칸에 쓸 수 없는 값: ' + $v); continue }
            $tasks.Add([pscustomobject]@{ Line = $c.Line; Value = $v })
        }
    }
    if ($formats -contains 'list') {
        foreach ($c in @(Get-ListItems $f)) {
            $count.list++
            $v = Get-Value $c.Raw
            if (-not $values.Contains($v)) { Add-Problem $f $c.Line ('목록에 쓸 수 없는 값: ' + $v); continue }
            $tasks.Add([pscustomobject]@{ Line = $c.Line; Value = $v })
        }
    }
    if ($formats -contains 'document') {
        $d = Get-DocStatus $f
        if ($null -eq $d) { Add-Problem $f 0 '문서 상태 줄이 없음'; continue }
        $count.document++
        $v = Get-Value $d.Raw
        if (-not $values.Contains($v)) { Add-Problem $f $d.Line ('문서 상태에 쓸 수 없는 값: ' + $v); continue }
        $docStatusOf[$f] = $v
        if ($done -and $v -eq $done) {
            foreach ($t in $tasks) {
                if ($t.Value -ne $done) { Add-Problem $f $t.Line ('문서 상태가 ' + $done + '인데 ' + $done + '가 아닌 업무가 있음: ' + $t.Value) }
            }
        }
    }
}
foreach ($f in $formats) {
    if ($count[$f] -eq 0) { Add-Problem $configName 0 ('검사한 상태 항목이 0건: ' + $f) }
}

# 선택 검사 2 (list): 문서 목록의 상태가 그 문서의 문서 상태와 같아야 한다.
# 선택 검사 3 (list와 notStarted): 목록에 있지만 아직 없는 문서의 상태는 시작하지 않은 값이어야 한다.
#   아직 없는 문서는 목록의 링크나 `경로`가 documents의 경로 형식에 맞는데 대상 파일에 없는 것이다.
$listRows = 0
if ($list) {
    if ($all -notcontains $list) { Add-Problem $configName 0 ('list 파일이 없음: ' + $list) }
    else {
        foreach ($c in @(Get-StatusCells $list)) {
            $expected = $null
            $missing = $false
            $targets = @([regex]::Matches($c.Text, '\]\(([^)\s]+)[^)]*\)') | ForEach-Object { $_.Groups[1].Value })
            foreach ($t in $targets) {
                $r = Resolve-Rel $list $t
                if ($r -and $docStatusOf.ContainsKey($r)) { $expected = $docStatusOf[$r]; break }
            }
            if ($null -eq $expected -and $notStarted) {
                $refs = $targets + @([regex]::Matches($c.Text, '`([^`]+)`') | ForEach-Object { $_.Groups[1].Value })
                foreach ($t in $refs) {
                    $r = Resolve-Rel $list $t
                    if (-not $r) { continue }
                    $isFolder = ($t -replace '\\', '/').EndsWith('/')
                    if ($isFolder) { $exists = @($docs | Where-Object { $_.StartsWith($r + '/') }).Count -gt 0 }
                    else { $exists = $all -contains $r }
                    if ($exists) { continue }
                    foreach ($p in $patterns) {
                        if (($isFolder -and (Test-FolderUnderPattern $r $p)) -or (-not $isFolder -and $r -match (ConvertTo-PathRegex $p))) {
                            $expected = $notStarted
                            $missing = $true
                            break
                        }
                    }
                    if ($missing) { break }
                }
            }
            if ($null -eq $expected) { continue }
            $listRows++
            $actual = Get-Value $c.Raw
            if ($actual -eq $expected) { continue }
            if ($missing) { Add-Problem $list $c.Line ('아직 없는 문서의 상태가 ' + $notStarted + '가 아님: ' + $actual) }
            else { Add-Problem $list $c.Line ('목록의 상태가 문서 상태와 다름: 목록 ' + $actual + ', 문서 ' + $expected) }
        }
        if ($listRows -eq 0) { Add-Problem $list 0 '대상 문서를 가리키는 행이 0건' }
    }
}

$total = $count.table + $count.list + $count.document
Exit-WithResult ('업무 상태 검사 통과: 문서 {0}개, 상태 항목 {1}개' -f $docs.Count, $total)
