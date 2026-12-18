# 훅을 변경하기 전에 전체 계획을 계산한다. 외부 경로와 다른 인터프리터는 수동 검토한다.
function Get-HookPlan([string]$base,[string]$template) {
    $setting = & git -C $base config --get core.hooksPath
    if ($LASTEXITCODE -gt 1) { throw '훅 설정 조회 실패' }
    $configured = $LASTEXITCODE -eq 0
    if ($configured -and $setting -cnotin '.githooks','./.githooks','.githooks/') {
        throw "기존 core.hooksPath 유지: $setting. 자동 연결 중지"
    }
    $shared = Join-Path $base '.githooks/pre-commit'
    $targets = @($shared)
    $connect = -not $configured
    if ($connect) {
        $dir = & git -C $base rev-parse --git-path hooks
        if ($LASTEXITCODE) { throw '기존 훅 경로 조회 실패' }
        if (-not [IO.Path]::IsPathRooted($dir)) { $dir = Join-Path $base $dir }
        if (Test-Path -LiteralPath $dir) {
            $active = @(Get-ChildItem -LiteralPath $dir -Force | Where-Object { $_.Name -notlike '*.sample' })
            if ($active.Count) {
                $connect = $false
                $targets += (Join-Path $dir 'pre-commit')
                Write-Host "[기존 훅 유지] $($active.Name -join ', '). core.hooksPath를 바꾸지 않습니다."
            }
        }
    }
    $calls = @([IO.File]::ReadAllLines($template) | Select-Object -Skip 1)
    $changes = @{}
    foreach ($path in $targets) {
        $folder = Split-Path -Parent $path
        foreach ($part in $folder,$path) {
            if ((Test-Path -LiteralPath $part) -and ((Get-Item -Force -LiteralPath $part).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw "연결 경로의 훅은 직접 확인하세요. $part"
            }
        }
        if (-not (Test-Path -LiteralPath $path)) {
            $changes[$path] = [Text.Encoding]::UTF8.GetBytes("#!/bin/sh`n"+($calls -join "`n")+"`n")
            Write-Host "[훅 생성 예정] $path"
            continue
        }
        $bytes = [IO.File]::ReadAllBytes($path)
        $original = (New-Object Text.UTF8Encoding($false,$true)).GetString($bytes)
        if ($original -notmatch '\A#!(?:/bin/(?:ba)?sh|/usr/bin/env (?:ba)?sh)\r?\n') {
            throw "기존 훅을 자동으로 변경할 수 없습니다. $path"
        }
        $offset = $Matches[0].Length
        $add = @()
        $seen = @()
        foreach ($call in $calls) {
            $scriptName = [regex]::Match($call,'check-(?:docs|task)\.ps1').Value
            $hits = @($original.Split("`n") | Where-Object { $_ -notmatch '^\s*#' -and $_.Contains($scriptName) })
            if (-not $hits.Count) { $add += $call; continue }
            if ($hits.Count -ne 1 -or $hits[0].Trim() -cne $call) {
                throw "다른 호출 방식이 있습니다. 기존 훅을 유지합니다. $path / $scriptName"
            }
            $seen += $call
        }
        $body = $original.Substring($offset).Replace("`r`n","`n").Trim()
        for ($i = 0; $i -lt $seen.Count; $i++) {
            $first = ($body -split "`n",2)[0].Trim()
            if ($seen -cnotcontains $first) { throw "기존 검사 실행 순서를 확인하세요. $path" }
            $body = $body.Substring($first.Length).TrimStart()
        }
        if ($add.Count) {
            $changes[$path] = [Text.Encoding]::UTF8.GetBytes($original.Insert($offset,($add -join "`n")+"`n"))
            Write-Host "[훅 호출 추가 예정] $path"
        } else { Write-Host "[훅 유지] $path" }
    }
    return @{ Changes=$changes; Connect=$connect }
}
