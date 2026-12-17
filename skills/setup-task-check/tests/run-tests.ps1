# Runs check-task.ps1 on every folder under cases.
# pass-*: exit code 0. fail-*: exit code 1 and every line of expect.txt appears in the output.
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = $utf8
$script = Join-Path $PSScriptRoot '..\check-task.ps1'
$bad = 0
$cases = @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'cases') -Directory | Sort-Object Name)
foreach ($case in $cases) {
    $out = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -Root $case.FullName -Config (Join-Path $case.FullName 'task-check.json'))
    $code = $LASTEXITCODE
    $text = $out -join "`n"
    if ($case.Name -like 'pass-*') { $ok = ($code -eq 0) }
    else {
        $ok = ($code -eq 1)
        foreach ($line in [System.IO.File]::ReadAllLines((Join-Path $case.FullName 'expect.txt'), $utf8)) {
            if ($line.Trim() -and -not $text.Contains($line.Trim())) { $ok = $false }
        }
    }
    if ($ok) { Write-Output ('ok      {0}' -f $case.Name) }
    else {
        $bad++
        Write-Output ('WRONG   {0} (exit {1})' -f $case.Name, $code)
        $out | ForEach-Object { Write-Output ('        ' + $_) }
    }
}
Write-Output ('{0} cases, {1} wrong' -f $cases.Count, $bad)
if ($bad -gt 0) { exit 1 }
exit 0
