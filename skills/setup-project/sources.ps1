# 기존 원본만 다른 위치로 연결한다. 새 파일을 만들 때는 표준 위치를 쓴다.
function Resolve-Sources {
    $patterns = @{
        Glossary = '(^|/)(glossary|terms|용어|용어집)\.md$'
        Decisions = '(^|/)(decisions?|decision-log|결정[-_ ]?기록)\.md$'
        Tasks = '(^|/)(tasks?|todo|업무)\.md$'
    }
    $titles = @{
        Glossary = '^(용어(집| 정의)?|glossary|terms)$'
        Decisions = '^(결정 기록(과 미결정 사항)?|decisions?|decision log)$'
        Tasks = '^(업무( 목록| 현황)?|tasks?|todo)$'
    }
    $found = @{Glossary=@();Decisions=@();Tasks=@()}
    foreach ($file in $inventory) {
        if ($file -notmatch '\.md$') { continue }
        $path = Join-Path $base $file
        if (-not [IO.File]::Exists($path)) { continue }
        if ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "연결된 문서는 직접 확인하세요. $file" }
        $heading = ''
        foreach ($line in [IO.File]::ReadLines($path,$utf8)) {
            if ($line -match '^#\s+(.+)$') { $heading = $Matches[1].Trim(); break }
            if ($line -match '^\s*(?:~~~|```)') { break }
        }
        foreach ($key in $patterns.Keys) {
            if ($file -match $patterns[$key] -or $heading -match $titles[$key]) { $found[$key] += $file }
        }
    }
    $blocked = $false
    foreach ($key in 'Glossary','Decisions','Tasks') {
        $default = $defaults[$key]
        $path = $sources[$key]
        if (-not $path) {
            $sources[$key] = $default
            if (@($found[$key] | Where-Object { $_ -cne $default }).Count) {
                Write-Host "[원본 확인] -$key 지정 필요. 후보: $($found[$key] -join ', ')"
                $blocked = $true
            }
        } elseif ($path -cne $default -and ($inventory -cnotcontains $path -or -not $path.EndsWith('.md',[StringComparison]::OrdinalIgnoreCase) -or
            -not [IO.File]::Exists((Join-Path $base $path)))) {
            Write-Host "[원본 확인] -$key 경로에 기존 문서가 없습니다. $path"
            $blocked = $true
        }
    }
    if ($catalogs.Count -and $Indexes) {
        foreach ($name in $catalogs) {
            if ($inventory -cnotcontains $name -or $name -notmatch '\.md$' -or -not [IO.File]::Exists((Join-Path $base $name))) {
                Write-Host "[목록 확인] 기존 목록이 없습니다. $name"
                $blocked = $true
            }
        }
    }
    if ($blocked) { return $false }
    if ((@($sources.Values | Sort-Object -Unique)).Count -ne 3) { throw '용어, 결정, 업무의 원본 경로가 겹칩니다.' }
    if ($inventory -contains $settings[0]) {
        $current = [IO.File]::ReadAllText((Join-Path $base $settings[0]),$utf8) | ConvertFrom-Json
        if ($current.glossary -cne $sources.Glossary -or $current.documents -cnotcontains $sources.Tasks -or $current.formats -notcontains 'table') {
            Write-Host "[설정 확인] 기존 $($settings[0])의 glossary, documents, formats와 원본을 먼저 맞추세요."
            return $false
        }
    }
    return $true
}

function Get-DocLink([string]$from,[string]$to) {
    $source = [uri](Join-Path $base $from)
    $target = [uri](Join-Path $base $to)
    return $source.MakeRelativeUri($target).ToString().Replace(' ','%20').Replace('(','%28').Replace(')','%29')
}

function Format-Template([string]$file,[string]$body) {
    if ($file -in $settings) {
        if (-not $Indexes -and $IndexMode -eq 'folder' -and
            -not @($defaults.Keys | Where-Object { $defaults[$_] -cne $sources[$_] }).Count) { return $body }
        $cfg = $body | ConvertFrom-Json
        $cfg.glossary = $sources.Glossary
        if ($file -eq $settings[0]) { $cfg.documents = @($sources.Tasks) }
        else {
            $cfg.taskTables = @($sources.Tasks)
            $cfg.required = @(foreach ($item in $cfg.required) {
                if ($item -eq $defaults.Decisions) { $sources.Decisions }
                elseif (-not $Indexes -or $item -ne 'docs/work/README.md') { $item }
            })
            $cfg.indexes = $catalogs
            $cfg.indexMode = $IndexMode
        }
        return (($cfg | ConvertTo-Json -Depth 4).Replace("`r`n","`n") + "`n")
    }
    if ($file -notmatch '\.md$') { return $body }
    foreach ($key in $defaults.Keys) {
        if ($sources[$key] -ceq $defaults[$key]) { continue }
        $old = Get-DocLink $file $defaults[$key]
        $new = Get-DocLink $file $sources[$key]
        $body = $body.Replace("]($old)","]($new)")
    }
    if ($IndexMode -eq 'tree' -and $file -eq 'docs/README.md') {
        $body = $body.Replace('새 문서는 같은 폴더의 README.md에 연결한다. 하위 폴더의 README.md는 상위 목록에 연결한다.', '새 문서는 해당 영역의 목록에 직접 연결한다.')
    }
    return $body.Replace('{{areas}}',($links -join "`n"))
}
