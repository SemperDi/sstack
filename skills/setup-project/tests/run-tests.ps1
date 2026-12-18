# Windows PowerShell 5.1. 임시 저장소만 만든다.
$ErrorActionPreference = 'Stop'
$utf8 = New-Object Text.UTF8Encoding($false)
[Console]::OutputEncoding = $utf8
$setup = Join-Path $PSScriptRoot '..\setup-project.ps1'
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$token = 'sstack-project-'+[guid]::NewGuid().ToString('N')
$test = Join-Path $temp $token
$repo = Join-Path $test '한글 프로젝트'
$count = 0
function Write-TestFile([string]$file,[string]$body) {
    [IO.File]::WriteAllText((Join-Path $repo $file),$body,$utf8)
}
function Read-TestFile([string]$file) { [IO.File]::ReadAllText((Join-Path $repo $file),$utf8) }
function Invoke-FixtureGit {
    $result = & git -C $repo @args
    if ($LASTEXITCODE) { throw "git $args" }
    $result
}
function Assert-Case([string]$name,[bool]$ok) {
    if (-not $ok) { throw "실패 $name" }
    $script:count++
    Write-Output "ok $name"
}
function Test-Setup([string]$name,[int]$expected) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $setup -Root $repo @args 2>&1
    $ErrorActionPreference = $old
    $script:setupLog = $out -join ' '
    if ($LASTEXITCODE -ne $expected) { throw "$name $out" }
    Assert-Case $name $true
}
function Test-Hook([string]$name,[int]$expected,[string]$message) {
    # git hook run은 훅 출력을 stderr로 보낸다.
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = & git -C $repo hook run pre-commit 2>&1
    $actual = $LASTEXITCODE
    $ErrorActionPreference = $old
    if ($actual -ne $expected -or -not (($out -join ' ').Contains($message))) { throw "$name $actual $out" }
    Assert-Case $name $true
}
try {
    [void][IO.Directory]::CreateDirectory($repo)
    Invoke-FixtureGit init -q
    Test-Setup '조회' 0
    Assert-Case '훅과 설정을 예정으로 표시' ($setupLog.Contains('[훅 생성 예정]') -and $setupLog.Contains('[로컬 Git 설정 예정]') -and -not (Test-Path "$repo/.githooks/pre-commit"))
    Assert-Case '조회 시 생성 없음' (-not (Test-Path -LiteralPath "$repo/TASKS.md"))
    Test-Setup '첫 업무 누락' 1 -Apply
    Test-Setup '빈 저장소' 0 -FirstTask '입력 형식 결정' -Group '설계' -Areas 'research,review,plan' -Apply
    $original = Read-TestFile 'TASKS.md'
    $readme = Read-TestFile 'README.md'
    $glossary = Read-TestFile 'docs/glossary.md'
    Assert-Case '선택 폴더와 첫 업무' ((Test-Path "$repo/docs/review/README.md") -and $original.Contains('입력 형식 결정'))
    Assert-Case '자동 스테이징 없음' (-not (Invoke-FixtureGit ls-files))
    Invoke-FixtureGit add -A
    Test-Hook '첫 커밋 검사' 0 '문서 검사 통과'
    Test-Setup '재실행 시 유지' 0 -FirstTask '다른 업무' -Apply
    Test-Setup '기존 프로젝트 조회' 0
    Assert-Case '재실행 후 파일과 설정 보존' ((-not (Invoke-FixtureGit diff --name-only)) -and (Invoke-FixtureGit config core.hooksPath) -eq '.githooks')
    $sub = "`n### 검토`n`n| 업무 | 상태 | 관련 문서 | 비고 |`n|---|---|---|---|`n| 팀 리뷰 | 진행 | | |`n"
    Write-TestFile 'TASKS.md' ($original+$sub)
    Invoke-FixtureGit add TASKS.md
    Test-Hook '계층형 업무' 0 '상태 항목 2개'
    Write-TestFile 'TASKS.md' ($original+$sub.Replace('| 업무 | 상태 | 관련 문서 | 비고 |',''))
    Invoke-FixtureGit add TASKS.md
    Test-Hook '두 번째 표 머리글 누락' 1 '머리글'
    Write-TestFile 'TASKS.md' ($original.Replace('| 대기 |','| 미정 |'))
    Invoke-FixtureGit add TASKS.md
    Write-TestFile 'TASKS.md' $original
    Test-Hook '인덱스에만 잘못된 업무' 1 '미정'
    Invoke-FixtureGit add TASKS.md
    Write-TestFile 'README.md' ($readme+"`n[배포](report.pdf)`n")
    Write-TestFile 'report.pdf' 'fixture'
    Invoke-FixtureGit add README.md
    Test-Hook '작업 폴더에만 있는 링크 대상' 1 'report.pdf'
    Invoke-FixtureGit add report.pdf
    Write-TestFile 'README.md' ($readme+"`n[누락](not-staged.txt)`n")
    Test-Hook '미스테이징 수정 제외' 0 '문서 검사 통과'
    Write-TestFile 'README.md' $readme
    Write-TestFile 'docs/work/plan.md' '# 계획'
    Invoke-FixtureGit add docs/work/plan.md README.md
    Test-Hook '문서 목록 누락' 1 '목록에 연결하지 않은'
    Write-TestFile 'docs/work/README.md' ((Read-TestFile 'docs/work/README.md')+"`n[계획](plan.md)`n")
    Write-TestFile 'docs/glossary.md' ($glossary.TrimEnd()+"`n| 잘못된용어 | 권장어 |`n")
    Write-TestFile 'docs/work/plan.md' '잘못된용어'
    Invoke-FixtureGit add docs
    Test-Hook '용어' 1 '잘못된용어'
    Write-TestFile 'docs/work/plan.md' '결정일: 2026-12-01'
    Invoke-FixtureGit add docs
    Test-Hook '결정일 형식 미강제' 0 '문서 검사 통과'
    Write-TestFile 'docs/work/plan.md' "~~~`n[예시](missing.md)`n~~~`n"
    Invoke-FixtureGit add docs
    Test-Hook '예시 링크 제외' 0 '문서 검사 통과'
    Assert-Case '공통 지침과 선택 문서' ((Test-Path "$repo/AGENTS.md") -and (Test-Path "$repo/CLAUDE.md") -and (Test-Path "$repo/docs/plan.md") -and (Test-Path "$repo/docs/research/_template.md"))
    $numbered = $glossary.TrimEnd().Replace('## 쓰지 않는 말','## 7. 쓰지 않는 말')+"`n| 본인, 이전표현 | 다른 말 |`n| 회사 (조건부) | 조직 |`n"
    Write-TestFile 'docs/glossary.md' $numbered
    Write-TestFile 'docs/work/plan.md' '본인이'
    Invoke-FixtureGit add docs
    Test-Hook '번호와 조사' 1 '본인'
    Write-TestFile 'docs/work/plan.md' '기본인증 회사'
    Invoke-FixtureGit add docs
    Test-Hook '부분 일치와 조건부 제외' 0 '문서 검사 통과'
    Write-TestFile 'docs/work/plan.md' '이전표현'
    Invoke-FixtureGit add docs
    Test-Hook '쉼표로 나눈 용어' 1 '이전표현'
    Write-TestFile 'docs/work/plan.md' '확인'
    Write-TestFile 'docs/glossary.md' ($numbered.Replace('쓰지 않는 말','이름 변경'))
    Invoke-FixtureGit add docs
    Test-Hook '용어 표 소실 감지' 1 '쓰지 않는 말'
    Write-TestFile 'docs/glossary.md' $numbered
    $other = "`n| 참고 | 비용 |`n|---|---|`n| 자료 | 1 |`n"
    $extra = "`n| 담당 | 상태 | 업무 |`n|---|---|---|`n| 팀 | 진행 | 검토 |`n"
    Write-TestFile 'TASKS.md' ($original+$extra+$other)
    Invoke-FixtureGit add docs TASKS.md
    Test-Hook '열 추가와 순서 변경 및 참고 표' 0 '상태 항목 2개'
    Write-TestFile 'TASKS.md' ($original+$extra.Replace('상태','결과'))
    Invoke-FixtureGit add TASKS.md
    Test-Hook '상태 열 누락' 1 '머리글'
    Write-TestFile 'TASKS.md' $original
    Invoke-FixtureGit add TASKS.md
    $docCfg = Read-TestFile 'tools/doc-check.json'
    Write-TestFile 'tools/doc-check.json' ($docCfg.Replace('docs/decisions.md','docs/missing.md'))
    Invoke-FixtureGit add tools/doc-check.json
    Write-TestFile 'tools/doc-check.json' $docCfg
    Test-Hook '인덱스의 문서 설정 확인' 1 'docs/missing.md'
    Invoke-FixtureGit add tools/doc-check.json
    $repo = Join-Path $test 'existing'
    [void][IO.Directory]::CreateDirectory($repo)
    Invoke-FixtureGit init -q
    Write-TestFile '.git/hooks/pre-commit' '# existing'
    Test-Setup '기존 훅 보호' 2 -FirstTask '테스트' -Apply
    Assert-Case '기존 훅과 빈 폴더 유지' (((Read-TestFile '.git/hooks/pre-commit') -eq '# existing') -and -not (Test-Path "$repo/TASKS.md"))
    $repo = Join-Path $test 'minimal'
    [void][IO.Directory]::CreateDirectory($repo)
    Invoke-FixtureGit init -q
    Test-Setup '기본 구성' 0 -Apply -FirstTask '검토'
    Assert-Case '주제별 문서 기본 생성' ((Test-Path "$repo/docs/work/README.md") -and (Read-TestFile 'docs/README.md').Contains('(work/README.md)'))
    Assert-Case '선택 폴더 미생성' (-not (Test-Path "$repo/docs/design"))
    Invoke-FixtureGit add README.md TASKS.md docs tools
    Test-Hook '훅 누락' 1 '.githooks/pre-commit'
    Invoke-FixtureGit add -A
    Test-Hook '기본 구성 검사' 0 '문서 검사 통과'
    $repo = Join-Path $test 'starter'
    [void][IO.Directory]::CreateDirectory($repo)
    Invoke-FixtureGit init -q
    foreach ($name in 'README.md','LICENSE','.gitignore') { Write-TestFile $name '# original' }
    Invoke-FixtureGit add -A
    Test-Setup '기존 README와 기본 파일 허용' 0 -Apply -FirstTask '설계 검토'
    Assert-Case 'README 보존' ((Read-TestFile 'README.md') -eq '# original')
    foreach ($name in 'tools/check-task.ps1','tools/check-docs.ps1') {
        $before = [IO.File]::ReadAllBytes((Join-Path $repo $name))
        [IO.File]::AppendAllText((Join-Path $repo $name),"`n# local`n",$utf8)
        $log = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $setup -Root $repo -Apply
        Assert-Case "차이 표시 및 승인 전 보존 $name" ($LASTEXITCODE -eq 2 -and ($log -join ' ').Contains('# local') -and (Read-TestFile $name).Contains('# local'))
        $config = Read-TestFile 'tools/doc-check.json'
        Test-Setup "승인 후 갱신 $name" 0 -Apply -UpdateChecks
        Assert-Case "검사만 변경 $name" ((Read-TestFile 'tools/doc-check.json') -ceq $config -and [Convert]::ToBase64String($before) -ceq [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $repo $name))))
    }
    $repo = Join-Path $test 'hooks'
    [void][IO.Directory]::CreateDirectory($repo)
    Invoke-FixtureGit init -q
    foreach ($name in 'commit-msg','pre-push','pre-commit') {
        Write-TestFile ".git/hooks/$name" "#!/bin/sh`necho $name >> proof.txt`n"
    }
    Test-Setup '기존 훅에 연결' 0 -Apply -FirstTask '확인'
    $pre = Read-TestFile '.git/hooks/pre-commit'
    Assert-Case '기존 훅 내용 보존' ($pre.Contains('echo pre-commit >> proof.txt'))
    Test-Setup '기존 훅 재연결 방지' 0 -Apply
    Assert-Case '재실행 호출 중복 없음' ((Read-TestFile '.git/hooks/pre-commit') -ceq $pre)
    Invoke-FixtureGit add -A
    Invoke-FixtureGit hook run commit-msg
    Invoke-FixtureGit hook run pre-push
    Test-Hook '기존 pre-commit과 새 검사 실행' 0 '문서 검사 통과'
    Assert-Case '기존 훅 3개 실행 확인' (((Read-TestFile 'proof.txt') -replace '\r','').Trim() -ceq "commit-msg`npre-push`npre-commit")
    Write-TestFile '.git/hooks/pre-commit' ($pre.Replace('echo pre-commit >> proof.txt','exit 1'))
    Test-Hook '기존 훅의 실패 보존' 1 '문서 검사 통과'
    Write-TestFile '.git/hooks/pre-commit' "#!/bin/sh`nexit 0`n$($pre.Substring(10))"
    Test-Setup '종료 뒤 호출은 수동 검토' 2 -Apply
    $repo = Join-Path $test 'custom'
    [void][IO.Directory]::CreateDirectory($repo)
    Invoke-FixtureGit init -q
    Invoke-FixtureGit config core.hooksPath local-hooks
    Test-Setup '사용자 지정 훅 경로 차단' 2 -Apply -FirstTask '확인'
    Assert-Case '설정 보존' ((Invoke-FixtureGit config core.hooksPath) -eq 'local-hooks' -and -not (Test-Path "$repo/TASKS.md"))
    $repo = Join-Path $test 'rollback'
    [void][IO.Directory]::CreateDirectory($repo)
    Invoke-FixtureGit init -q
    Write-TestFile 'README.md' '[missing](no.md)'
    Test-Setup '기존 링크 오류' 1 -Apply -FirstTask '확인'
    Assert-Case '검사 실패 시 원상 복구' ((Read-TestFile 'README.md') -eq '[missing](no.md)' -and -not (Test-Path "$repo/TASKS.md") -and -not (Test-Path "$repo/.githooks/pre-commit"))
    $repo = Join-Path $test 'sources'
    [void][IO.Directory]::CreateDirectory("$repo/docs")
    Invoke-FixtureGit init -q
    Write-TestFile 'decisions.md' '# 결정'
    Write-TestFile 'terms.md' '# 용어'
    Write-TestFile 'docs/note.md' '이전 본문'
    Test-Setup '원본 후보를 표시하고 중지' 2 -Apply -FirstTask '확인'
    Assert-Case '경로 제시 및 중복 생성 방지' ($setupLog.Contains('terms.md') -and $setupLog.Contains('decisions.md') -and -not (Test-Path "$repo/docs/decisions.md") -and -not (Test-Path "$repo/tools"))
    Test-Setup '없는 원본 지정 차단' 2 -Glossary '../terms.md' -Decisions decisions.md -Apply
    $params = @('-Glossary','terms.md','-Decisions','decisions.md','-FirstTask','검토')
    Test-Setup '설치 전 목록과 용어 문서 점검' 1 @params
    Assert-Case '누락된 절과 연결 위치 동시 안내' ($setupLog.Contains('상태 값') -and $setupLog.Contains('쓰지 않는 말') -and $setupLog.Contains('docs/README.md') -and $setupLog.Contains('docs/note.md'))
    Test-Setup '수정 전 설치 차단' 1 -Apply @params
    Assert-Case '조회와 차단 후에도 원본 그대로' ((Read-TestFile 'terms.md') -ceq '# 용어' -and -not (Test-Path "$repo/docs/README.md") -and -not (Test-Path "$repo/TASKS.md"))
    Write-TestFile 'terms.md' $glossary
    Write-TestFile 'docs/README.md' '[기존](note.md) [주제](work/README.md)'
    Test-Setup '기존 문서 그대로 연결' 0 @params
    Test-Setup '두 설정과 링크에 원본 적용' 0 -Apply @params
    $task = Read-TestFile 'tools/task-check.json' | ConvertFrom-Json
    $doc = Read-TestFile 'tools/doc-check.json' | ConvertFrom-Json
    Assert-Case '용어 원본과 결정 기록 재사용' ($task.glossary -eq 'terms.md' -and $doc.glossary -eq 'terms.md' -and $doc.required -contains 'decisions.md' -and (Read-TestFile 'README.md').Contains('(decisions.md)') -and (Read-TestFile 'TASKS.md').Contains('(terms.md)') -and -not (Test-Path "$repo/docs/glossary.md") -and -not (Test-Path "$repo/docs/decisions.md"))
    Invoke-FixtureGit add -A
    Test-Hook '다른 위치의 원본으로 실제 훅 실행' 0 '문서 검사 통과'
    Test-Setup '경로 지정 없이 다시 실행' 0 -Apply
    Assert-Case '기존 설정 및 본문 유지' (-not (Invoke-FixtureGit diff --name-only))
    $repo = Join-Path $test 'catalog'
    [void][IO.Directory]::CreateDirectory("$repo/docs/old/child")
    Invoke-FixtureGit init -q
    Write-TestFile 'docs/old/README.md' '[본문](child/text.md) [결정](log.md)'
    Write-TestFile 'docs/old/child/text.md' '# 실험'
    Write-TestFile 'docs/old/log.md' '# 결정 기록'
    Write-TestFile '할 일.md' $original
    Test-Setup '제목으로 원본 후보 감지' 2
    Assert-Case '이름이 다른 후보 안내' ($setupLog.Contains('docs/old/log.md') -and $setupLog.Contains('할 일.md'))
    Test-Setup '기존 영역 목록으로 전환' 0 -Tasks '할 일.md' -Decisions docs/old/log.md -Indexes docs/old/README.md -IndexMode tree -Apply
    Assert-Case '기존 본문 유지 및 별도 폴더 없음' ((Read-TestFile 'docs/old/child/text.md') -ceq '# 실험' -and -not (Test-Path "$repo/docs/work") -and -not (Test-Path "$repo/TASKS.md"))
    Invoke-FixtureGit add -A
    Test-Hook '영역 단위 목록과 한글 원본 경로' 0 '문서 검사 통과'
    Write-TestFile 'docs/old/README.md' '[결정](log.md)'
    Invoke-FixtureGit add docs
    Test-Hook '기존 영역에서 연결 누락 감지' 1 'child/text.md'
    $repo = Join-Path $test 'todo'
    [void][IO.Directory]::CreateDirectory("$repo/docs")
    Invoke-FixtureGit init -q
    $todo = "# 첫 주제`n`n- [ ] 초안`n- [x] 검토`n"
    Write-TestFile 'TODO.md' $todo
    Write-TestFile 'docs/rules.md' '# 기존 관리 원칙'
    Test-Setup 'TODO 중복 생성 차단' 2 -Apply -FirstTask '추가'
    Assert-Case '기존 업무 파일 안내' ($setupLog.Contains('TODO.md') -and -not (Test-Path "$repo/TASKS.md"))
    Test-Setup '체크박스와 빠진 목록 확인' 1 -Tasks TODO.md
    Assert-Case '설치 전에 링크 초안과 문제 표시' ($setupLog.Contains('(../TODO.md)') -and $setupLog.Contains('docs/rules.md') -and $setupLog.Contains('0건') -and (Read-TestFile 'TODO.md') -ceq $todo -and -not (Test-Path "$repo/docs/README.md"))
    # 사용자가 상태를 정한 뒤 같은 파일에서 표로 전환하고 기존 원칙을 연결한 경우
    Write-TestFile 'TODO.md' "## 첫 주제`n`n| 업무 | 상태 |`n|---|---|`n| 초안 | 진행 |`n| 검토 | 완료 |"
    Write-TestFile 'docs/README.md' "# 문서 목록`n`n[업무](../TODO.md) [기존 원칙](rules.md) [용어](glossary.md) [결정](decisions.md) [본문](work/README.md)"
    Test-Setup '기존 목록과 업무 원본 재사용' 0 -Tasks TODO.md -Apply
    Assert-Case '기존 원칙 보존' ((Read-TestFile 'docs/README.md').Contains('(rules.md)') -and -not (Read-TestFile 'docs/README.md').Contains('미결정 사항') -and -not (Test-Path "$repo/TASKS.md"))
    Invoke-FixtureGit add -A
    Test-Hook '전환한 업무 두 건 집계' 0 '상태 항목 2개'
    Write-Output "$count cases passed"
}
finally {
    $actual = Get-Item -LiteralPath $test -Force
    if ($actual.Name -eq $token -and $actual.FullName -eq (Join-Path $temp $token) -and
        -not ($actual.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
        -not (Get-ChildItem -LiteralPath $actual.FullName -Recurse -Force -Attributes ReparsePoint)) {
        Remove-Item -LiteralPath $actual.FullName -Recurse -Force
    }
}
