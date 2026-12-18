# 기본 실행은 읽기 전용이다. -Apply로 설치하고, 확인한 검사 차이만 -UpdateChecks로 적용한다.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Root,
    [string]$Group = '첫 단계', [string]$FirstTask,
    [string]$Glossary, [string]$Decisions, [string]$Tasks,
    [string]$Indexes, [ValidateSet('folder','tree')][string]$IndexMode = 'folder',
    [string]$Areas = '', [switch]$Apply, [switch]$UpdateChecks
)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = $utf8
$base = (Get-Item -LiteralPath $Root -Force).FullName
if (-not (Test-Path -LiteralPath (Join-Path $base '.git'))) { throw 'Git 저장소의 루트를 지정하세요.' }
$prefix = & git -C $base rev-parse --show-prefix
if ($LASTEXITCODE -or $prefix) { throw '저장소 루트를 확인할 수 없습니다.' }

. (Join-Path $PSScriptRoot 'hooks.ps1')
. (Join-Path $PSScriptRoot 'sources.ps1')
$tpl = Join-Path $PSScriptRoot 'templates'
$hook = '.githooks/pre-commit'
$checks = @{
    'tools/check-task.ps1' = Join-Path $PSScriptRoot '../setup-task-check/check-task.ps1'
    'tools/check-docs.ps1' = Join-Path $tpl 'tools/check-docs.ps1'
}
$settings = @('tools/task-check.json','tools/doc-check.json')
$defaults = @{ Glossary='docs/glossary.md'; Decisions='docs/decisions.md'; Tasks='TASKS.md' }
$sources = @{ Glossary=$Glossary; Decisions=$Decisions; Tasks=$Tasks }
$files = @('README.md','AGENTS.md','CLAUDE.md','docs/README.md','.gitattributes') + $settings + @($checks.Keys)
$names = @{research='조사'; review='리뷰'; plan='계획'}
$links = @()
$catalogs = @('docs/README.md')
if ($Indexes) {
    $catalogs = @($Indexes.Split(',') | ForEach-Object { $_.Trim() } | Select-Object -Unique)
} else {
    $files += 'docs/work/README.md'
    $links += '- [주제별 문서](work/README.md)'
}
foreach ($dir in @($Areas.Split(',') | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ } | Select-Object -Unique)) {
    if (-not $names.ContainsKey($dir)) { throw "지원하지 않는 선택 영역: $dir" }
    $page = if ($dir -eq 'plan') { 'plan.md' } else { "$dir/README.md" }
    $files += "docs/$page"
    $links += "- [$($names[$dir])]($page)"
    if ($dir -eq 'research') { $files += 'docs/research/_template.md' }
}

$inventory = @(& git -C $base -c core.quotepath=false ls-files --cached --others --exclude-standard)
if ($LASTEXITCODE) { throw '기존 파일 목록 조회 실패' }
$installed = Test-Path -LiteralPath (Join-Path $base $settings[1]) -PathType Leaf
if ($installed) {
    # 갱신은 검사와 훅에 한정한다. 누락된 설정도 템플릿으로 재생성하지 않는다.
    foreach ($file in $settings) {
        if (-not (Test-Path -LiteralPath (Join-Path $base $file) -PathType Leaf)) { throw "설정을 먼저 복구하세요. $file" }
    }
    $files = @($checks.Keys)
    Write-Output '[갱신] 문서와 설정 유지'
}
else {
    if (-not (Resolve-Sources)) { Write-Output '설치 중지. 원본을 확인한 뒤 다시 조회하세요.'; exit 2 }
    foreach ($key in 'Glossary','Decisions','Tasks') {
        if ($sources[$key] -ceq $defaults[$key]) { $files += $defaults[$key] }
        else { Write-Output "[원본 유지] $key = $($sources[$key])" }
    }
    if ($Indexes) {
        foreach ($index in $catalogs) {
            if ($index -ne 'docs/README.md') { $links += "- [$index]($(Get-DocLink 'docs/README.md' $index))" }
        }
    }
}
$changes = @{}
$review = $false
$title = Split-Path -Path $base -Leaf
foreach ($file in $files) {
    $path = Join-Path $base $file
    $src = if ($checks.ContainsKey($file)) { $checks[$file] } else { Join-Path $tpl $file }
    $part = $path
    while ($part.TrimEnd('\') -ne $base.TrimEnd('\')) {
        if ((Test-Path -LiteralPath $part) -and ((Get-Item -Force -LiteralPath $part).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "연결된 경로는 직접 확인하세요. $part"
        }
        $part = Split-Path -Parent $part
        if (-not $part) { throw "프로젝트 경로 확인 실패 $file" }
    }
    if (Test-Path -LiteralPath $path) {
        if (-not [IO.File]::Exists($path)) { throw "파일과 폴더 충돌 $file" }
        if ($checks.ContainsKey($file)) {
            $diff = @(& git --no-pager -c core.autocrlf=false diff --no-index --no-ext-diff --no-textconv --ignore-cr-at-eol -- $path $src)
            if ($LASTEXITCODE -gt 1) { throw "비교 실패 $file" }
            if ($LASTEXITCODE -eq 1) {
                Write-Output "[차이 확인 필요] $file"
                $diff
                $review = $true
                $changes[$file] = [IO.File]::ReadAllBytes($src)
                continue
            }
        }
        Write-Output "[유지] $file"
        continue
    }
    if ($inventory -contains $file) { throw "삭제 또는 경로 충돌 확인 필요 $file" }
    $leaf = Split-Path -Leaf $file
    if ($leaf -ne 'README.md' -and -not $installed) {
        $candidates = @($inventory | Where-Object { ($_ -split '/')[-1] -eq $leaf })
        if ($candidates.Count) { Write-Output "[기존 원본 후보] $file <- $($candidates -join ', ')" }
    }
    Write-Output "[추가 예정] $file"
    if ($checks.ContainsKey($file)) { $changes[$file] = [IO.File]::ReadAllBytes($src); continue }
    $body = [IO.File]::ReadAllText($src,$utf8).Replace("`r`n","`n")
    $body = Format-Template $file $body
    $body = $body.Replace('{{project}}',$title).Replace('{{group}}',$Group.Trim()).Replace('{{task}}',$FirstTask.Trim())
    $changes[$file] = $utf8.GetBytes($body)
}
if (-not $installed) {
    # 설치할 파일을 메모리에서 합쳐 본다. 기존 문서와 설정에는 쓰지 않는다.
    $pending = $changes.Clone()
    if (-not (Test-Path -LiteralPath (Join-Path $base $hook))) { $pending[$hook] = [byte[]]@() }
    if (-not $Apply -and $pending.ContainsKey('docs/README.md') -and ($inventory -match '\.md$')) {
        Write-Output '[docs/README.md 링크 초안]'
        $utf8.GetString($pending['docs/README.md']).Split([char]10) | Where-Object { $_ -match '^- \[' }
    }
    Write-Output '[설치 전 검사]'
    $taskResult = & $checks['tools/check-task.ps1'] -Root $base -Config (Join-Path $base $settings[0]) -Pending $pending
    $failed = $LASTEXITCODE -ne 0
    if ($failed -or $FirstTask -or -not $changes.ContainsKey('TASKS.md')) { $taskResult }
    else { Write-Output '[첫 업무 필요] 설치할 때 -FirstTask에 실제 업무를 지정하세요.' }
    & $checks['tools/check-docs.ps1'] -PreviewRoot $base -Pending $pending
    if ($failed -or $LASTEXITCODE) {
        Write-Output '설치 전 수정 필요. 표시된 원본과 목록을 확인한 뒤 다시 조회하세요. 변경 없음.'
        exit 1
    }
}
try { $plan = Get-HookPlan $base (Join-Path $tpl $hook) }
catch { Write-Output "[중지] $_"; exit 2 }
if ($plan.Connect) { Write-Output '[로컬 Git 설정 예정] core.hooksPath = .githooks' }
if (-not $Apply) { Write-Output '조회 완료. 변경 없음.'; exit 0 }
if ($review -and -not $UpdateChecks) { Write-Output '차이를 확인한 뒤 승인한 경우에만 -Apply -UpdateChecks로 재실행하세요.'; exit 2 }
if ($changes.ContainsKey('TASKS.md')) {
    foreach ($value in @($title,$Group,$FirstTask)) {
        if ([string]::IsNullOrWhiteSpace($value) -or $value -match '[\r\n|]|\{\{|\]\(') {
            throw '프로젝트 이름, 상위 업무와 첫 업무에 빈 값, 표 구분자, 줄바꿈, 링크를 쓸 수 없습니다.'
        }
    }
}
if ($inventory -contains $hook -and -not (Test-Path -LiteralPath (Join-Path $base $hook))) {
    throw '삭제한 훅을 먼저 확인하세요.'
}
$targets = @($changes.Keys) + @($hook)
$ignored = @(& git -C $base check-ignore -- @targets)
if ($LASTEXITCODE -gt 1 -or $ignored.Count) { throw "Git 제외 경로 확인 필요 $ignored" }
if (-not $changes.Count -and -not $plan.Changes.Count -and -not $plan.Connect) {
    Write-Output '이미 최신 상태입니다. 변경 없음.'
    exit 0
}

# 확인한 변경만 적용하고 검사 실패 시 이번 실행에서 쓴 파일을 되돌린다.
$backup = @{}
$createdDirs = @()
$writes = @{}
foreach ($item in $changes.GetEnumerator()) { $writes[(Join-Path $base $item.Key)] = $item.Value }
foreach ($item in $plan.Changes.GetEnumerator()) { $writes[$item.Key] = $item.Value }
try {
    foreach ($path in $writes.Keys) {
        $dir = Split-Path -Parent $path
        while (-not [IO.Directory]::Exists($dir)) {
            $createdDirs += $dir
            $dir = Split-Path -Parent $dir
        }
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $path))
        if ([IO.File]::Exists($path)) {
            if (-not $plan.Changes.ContainsKey($path) -and -not ($UpdateChecks -and $path -match '[\\/]tools[\\/]check-(docs|task)\.ps1$')) {
                throw "기존 파일 충돌 $path"
            }
            $backup[$path] = [IO.File]::ReadAllBytes($path)
        } else { $backup[$path] = $null }
        [IO.File]::WriteAllBytes($path,$writes[$path])
    }
    foreach ($check in 'check-task.ps1','check-docs.ps1') {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $base "tools/$check")
        if ($LASTEXITCODE) { throw "설치 검증 실패 $check" }
    }
    if ($plan.Connect) {
        & git -C $base config --local core.hooksPath .githooks
        if ($LASTEXITCODE) { throw '훅 설정 실패' }
    }
} catch {
    foreach ($path in $backup.Keys) {
        if ($null -eq $backup[$path]) { [IO.File]::Delete($path) }
        else { [IO.File]::WriteAllBytes($path,$backup[$path]) }
    }
    foreach ($dir in ($createdDirs | Sort-Object Length -Descending)) {
        if (-not [IO.Directory]::GetFileSystemEntries($dir).Count) { [IO.Directory]::Delete($dir) }
    }
    throw
}
Write-Output '설치 확인 완료. 스테이징과 커밋은 하지 않았습니다.'
