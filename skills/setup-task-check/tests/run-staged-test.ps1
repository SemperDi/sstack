# Checks the -Staged option in a temporary git repository.
# Good tree: cases/pass-table. Bad file: cases/fail-invalid-value-table/tasks.md.
#   1. bad value staged, working file good  -> -Staged must exit 1
#   2. bad value in working file only       -> -Staged must exit 0
#   3. bad value in working file only       -> without -Staged must exit 1
#   4. bad config staged, working config good (cases/fail-no-files/task-check.json) -> -Staged must exit 1
#   5. config staged, deleted from working folder -> -Staged must exit 0
#   6. config removed from index, present in working folder -> -Staged must exit 1
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = $utf8
$script = Join-Path $PSScriptRoot '..\check-task.ps1'
$good = Join-Path $PSScriptRoot 'cases\pass-table'
$badFile = Join-Path $PSScriptRoot 'cases\fail-invalid-value-table\tasks.md'
$badConfig = Join-Path $PSScriptRoot 'cases\fail-no-files\task-check.json'
$repo = Join-Path ([System.IO.Path]::GetTempPath()) ('task-check-staged-' + [guid]::NewGuid().ToString('N'))

function Invoke-Check([switch]$Staged) {
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script, '-Root', $repo, '-Config', (Join-Path $repo 'task-check.json'))
    if ($Staged) { $a += '-Staged' }
    $null = & powershell.exe @a
    return $LASTEXITCODE
}

$bad = 0
function Report([string]$name, [int]$actual, [int]$expected) {
    if ($actual -eq $expected) { Write-Output ('ok      {0}' -f $name) }
    else { $script:bad++; Write-Output ('WRONG   {0} (exit {1}, expected {2})' -f $name, $actual, $expected) }
}

try {
    Copy-Item -LiteralPath $good -Destination $repo -Recurse
    $git = @('-C', $repo, '-c', 'user.name=test', '-c', 'user.email=test@example.com', '-c', 'core.autocrlf=false')
    & git @git init -q
    & git @git add -A
    & git @git commit -q -m init

    Copy-Item -LiteralPath $badFile -Destination (Join-Path $repo 'tasks.md') -Force
    & git @git add tasks.md
    Copy-Item -LiteralPath (Join-Path $good 'tasks.md') -Destination (Join-Path $repo 'tasks.md') -Force
    Report 'staged bad, working good, -Staged' (Invoke-Check -Staged) 1

    & git @git reset -q --hard
    Copy-Item -LiteralPath $badFile -Destination (Join-Path $repo 'tasks.md') -Force
    Report 'working bad only, -Staged' (Invoke-Check -Staged) 0
    Report 'working bad only, no option' (Invoke-Check) 1

    & git @git reset -q --hard
    Copy-Item -LiteralPath $badConfig -Destination (Join-Path $repo 'task-check.json') -Force
    & git @git add task-check.json
    Copy-Item -LiteralPath (Join-Path $good 'task-check.json') -Destination (Join-Path $repo 'task-check.json') -Force
    Report 'staged config bad, working config good, -Staged' (Invoke-Check -Staged) 1

    & git @git reset -q --hard
    Remove-Item -LiteralPath (Join-Path $repo 'task-check.json')
    Report 'config staged, missing in working folder, -Staged' (Invoke-Check -Staged) 0

    & git @git reset -q --hard
    & git @git rm -q --cached task-check.json
    Report 'config not staged, present in working folder, -Staged' (Invoke-Check -Staged) 1
}
finally {
    if (Test-Path -LiteralPath $repo) { Remove-Item -LiteralPath $repo -Recurse -Force }
}
Write-Output ('6 checks, {0} wrong' -f $bad)
if ($bad -gt 0) { exit 1 }
exit 0
