# {{project}}

[업무 현황](TASKS.md) · [문서 목록](docs/README.md) · [용어](docs/glossary.md) · [결정 기록](docs/decisions.md)

업무별 진행 상태와 관련 문서는 업무 현황에서 확인한다.

## 커밋 검사

저장소를 복제한 뒤 기존 Git 훅과 별도 훅 경로가 모두 없으면 다음 명령을 한 번 실행한다.

```sh
git config --local core.hooksPath .githooks
```

기존 훅이 있다면 Claude Code에서 `/sstack:setup-project`로 연결 방법을 먼저 확인한다.

### 수동 검사

저장소 루트에서 실행한다.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/check-task.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/check-docs.ps1
```

커밋할 내용만 확인하려면 두 명령 끝에 각각 `-Staged`를 붙인다.
