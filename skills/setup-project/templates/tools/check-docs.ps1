# 표준 구조의 문서 검사. 훅에서는 문서와 링크 대상 모두 Git 인덱스를 기준으로 한다.
param([switch]$Staged, [string]$PreviewRoot, [hashtable]$Pending)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = $utf8
$root = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '..')).FullName
if ($PreviewRoot) {
    if ($Staged -or $null -eq $Pending) { throw '설치 조회 인수를 확인하세요.' }
    $root = $PreviewRoot
} elseif ($Pending) { throw '조회용 루트가 필요합니다.' }
$opt = @('-C',$root,'-c','core.quotepath=false')
$flags = @('--cached')
if (-not $Staged) { $flags += @('--others','--exclude-standard') }
$paths = @(& git @opt ls-files @flags)
if ($LASTEXITCODE) { throw 'Git 파일 목록을 읽지 못했습니다.' }
if ($Pending) { $paths += @($Pending.Keys | Where-Object { $paths -cnotcontains $_ }) }
$known = New-Object 'System.Collections.Generic.HashSet[string]'
$pages = @{}
$links = @{}
$issues = New-Object 'System.Collections.Generic.List[string]'
function Report([string]$f,[int]$n,[string]$msg) { $issues.Add(('{0}:{1}  {2}' -f $f,$n,$msg)) }
function Resolve-Target([string]$from,[string]$to) {
    $name = [uri]::UnescapeDataString(($to -split '[#?]',2)[0]).Replace('\','/')
    if (-not $name) { return $from }
    $parts = New-Object 'System.Collections.Generic.List[string]'
    if ($from.Contains('/') -and -not $name.StartsWith('/')) {
        foreach ($d in $from.Substring(0,$from.LastIndexOf('/')).Split('/')) { $parts.Add($d) }
    }
    foreach ($part in $name.Split('/')) {
        if ($part -in @('','.')) { continue }
        if ($part -eq '..') {
            if (-not $parts.Count) { return $null }
            $parts.RemoveAt($parts.Count-1)
        } else { $parts.Add($part) }
    }
    return ($parts -join '/')
}

function Read-Lines([string]$file) {
    if ($Staged) {
        $raw = @(& git @opt show --no-textconv (':./'+$file))
        if ($LASTEXITCODE) { throw "스테이징한 파일 읽기 실패 $file" }
        return $raw
    }
    if ($Pending -and $Pending.ContainsKey($file)) { return ($utf8.GetString($Pending[$file]) -split "\r?\n") }
    return [IO.File]::ReadAllLines((Join-Path $root $file),$utf8)
}
$config = 'tools/doc-check.json'
if ($paths -cnotcontains $config) { throw "문서 검사 설정 누락 $config" }
$cfg = ((@(Read-Lines $config) -join "`n").TrimStart([char]0xFEFF)) | ConvertFrom-Json
$glossary = [string]$cfg.glossary
if (-not $glossary -or -not $cfg.taskTables -or -not $cfg.indexes -or $cfg.indexMode -notin 'folder','tree') {
    throw 'doc-check.json의 glossary, taskTables, indexes, indexMode를 확인하세요.'
}
foreach ($f in $paths) {
    $path = Join-Path $root $f
    if (-not $Staged -and -not [IO.File]::Exists($path) -and -not ($Pending -and $Pending.ContainsKey($f))) { continue }
    [void]$known.Add($f)
    $dir = $f
    while ($dir.Contains('/')) {
        $dir = $dir.Substring(0,$dir.LastIndexOf('/'))
        [void]$known.Add($dir)
    }
    if ($f -notmatch '\.md$') { continue }
    $lines = @(Read-Lines $f)
    $content = New-Object 'System.Collections.Generic.List[string]'
    $fence = ''
    foreach ($line in $lines) {
        $s = $line.TrimStart([char]0xFEFF)
        if ($fence) {
            if ($s -match ('^\s*'+[regex]::Escape($fence[0])+'{'+$fence.Length+',}\s*$')) { $fence = '' }
            $s = ''
        } elseif ($s -match '^\s*(`{3,}|~{3,})') { $fence = $Matches[1]; $s = '' }
        $content.Add(($s -replace '`[^`]*`',''))
    }
    $pages[$f] = $content.ToArray()
}
foreach ($f in @($glossary) + @($cfg.required) + @($cfg.indexes) + @($cfg.taskTables)) {
    if (-not $known.Contains($f)) { Report $f 0 '필수 파일 없음' }
}
$terms = @()
$inTerms = $false
$foundTerms = $false
foreach ($line in $pages[$glossary]) {
    if ($line -match '^#{1,6}\s') {
        $inTerms = $line -match '^#{1,6}\s+(?:\d+(?:\.\d+)*[.)]?\s+)?쓰지 않는 말\s*#*\s*$'
        continue
    }
    if (-not $inTerms -or $line -notmatch '^\s*\|\s*([^|]+)\|') { continue }
    $cell = $Matches[1].Trim()
    if ($cell -eq '쓰지 않는 말') { $foundTerms = $true; continue }
    if ($cell -match '^:?-+:?$|\(') { continue }
    foreach ($part in $cell.Split(',')) {
        $word = $part.Trim()
        if ($word) { $terms += $word }
    }
}
if (-not $foundTerms) { Report $glossary 0 '"쓰지 않는 말" 절과 표를 확인하세요.' }

function Test-Table([string]$file,[int]$row,[string]$header) {
    $columns = @($header.Trim().Trim('|').Split('|') | ForEach-Object { $_.Trim() })
    $separator = $row -lt $pages[$file].Count -and $pages[$file][$row] -match '^\s*\|(\s*:?-+:?\s*\|)+\s*$'
    if (-not $separator) { Report $file $row '표 머리글 또는 구분선 확인'; return }
    if ($columns -notcontains '업무' -and $columns -notcontains '상태') { return }
    foreach ($key in '업무','상태') {
        if (@($columns -eq $key).Count -ne 1) { Report $file $row "업무 표 머리글 확인: $key" }
    }
}
$total = 0
foreach ($f in $pages.Keys) {
    $links[$f] = New-Object 'System.Collections.Generic.HashSet[string]'
    $n = 0
    $skip = $f -eq $glossary
    foreach ($prefix in $cfg.skipTerms) {
        if ($prefix -and $f.StartsWith($prefix)) { $skip = $true }
    }
    $inside = $false
    foreach ($line in $pages[$f]) {
        $n++
        foreach ($match in [regex]::Matches($line,'\]\(\s*(?:<([^>]+)>|((?:[^()\s]|\([^()]*\))+))(?:\s+"[^"]*")?\s*\)')) {
            $url = $match.Groups[1].Value + $match.Groups[2].Value
            if ($url -match '^(?:[a-z][a-z0-9+.-]*:|//|#)') { continue }
            $target = Resolve-Target $f $url
            $total++
            if ($null -eq $target -or ($target -ne '' -and -not $known.Contains($target))) {
                Report $f $n "없는 링크 대상 $url"
            } else { [void]$links[$f].Add($target) }
        }
        if ($cfg.taskTables -contains $f) {
            if ($line -notmatch '^\s*\|') { $inside = $false }
            elseif (-not $inside) {
                $inside = $true
                Test-Table $f $n $line
            }
        }
        if ($skip) { continue }
        foreach ($word in $terms) {
            if ($line -cmatch ('(?<![\p{L}\p{N}])'+[regex]::Escape($word))) {
                Report $f $n "쓰지 않는 말 $word"
            }
        }
    }
}
foreach ($catalog in $cfg.indexes) {
    $prefix = $catalog.Substring(0,$catalog.LastIndexOf('/')+1)
    foreach ($f in $pages.Keys) {
        if (-not $f.StartsWith($prefix) -or $f -eq $catalog) { continue }
        $dir = $f.Substring(0,$f.LastIndexOf('/')+1)
        $index = $catalog
        if ($cfg.indexMode -eq 'folder' -and $dir -ne $prefix) {
            $index = $dir+'README.md'
            if ($f -eq $index) {
                $parent = $dir.TrimEnd('/')
                $up = $parent.Substring(0,$parent.LastIndexOf('/')+1)
                $index = if ($up -eq $prefix) { $catalog } else { $up+'README.md' }
            }
        }
        if (-not $links.ContainsKey($index) -or
            (-not $links[$index].Contains($f) -and -not ($f -eq ($dir+'README.md') -and $links[$index].Contains($dir.TrimEnd('/'))))) {
            Report $index 0 "목록에 연결하지 않은 문서 $f"
        }
    }
}
if ($issues.Count) { $issues | Sort-Object | Write-Output; exit 1 }
Write-Output ('문서 검사 통과: 문서 {0}개, 링크 {1}개' -f $pages.Count,$total)
