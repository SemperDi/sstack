# sstack

AI와 프로젝트를 진행하다 보면 문서는 계속 늘어나고,
이미 정한 내용을 다시 설명하거나 지난 대화에서 무엇을 했는지
찾아야 할 때가 많았다.

대화가 바뀌어도, 사용하는 AI가 달라져도
프로젝트는 그대로 이어갈 수 있었으면 했다.

그래서 sstack을 만들었다.

직접 프로젝트를 진행하며 사용한 문서 작성 방식과
업무 관리 원칙, 검사 도구를 모은 Claude Code 플러그인이다.

## 관리 원칙

- 같은 내용은 한 곳에만 적고 다른 문서에서는 링크한다.
- 업무를 나누면 최하위 업무에만 상태를 적는다.
- 업무 상태와 문서 링크는 커밋할 때 자동으로 검사한다.

## 설치

Claude Code에서 실행한다.

```
/plugin marketplace add SemperDi/sstack
/plugin install sstack@sstack
```

프로젝트 설정과 커밋 검사에는 Git과 Windows PowerShell이 필요하다.

| 시점 | 명령 | 역할 |
|---|---|---|
| 프로젝트를 처음 설정할 때 | `/sstack:setup-project` | 문서 구조와 커밋 검사 설정 |
| 새 대화에서 작업을 시작할 때 | `/sstack:all` | 문서 작성, 프로젝트 관리, 업무 관리 규칙 적용 |

## 기본 구조

| 위치 | 용도 |
|---|---|
| [`TASKS.md`](skills/setup-project/templates/TASKS.md) | 업무와 진행 상태 |
| [`docs/work/`](skills/setup-project/templates/docs/work/README.md) | 주제별 본문과 실험 결과 |
| [`docs/decisions.md`](skills/setup-project/templates/docs/decisions.md) | 결정 내용과 근거 |
| [`docs/glossary.md`](skills/setup-project/templates/docs/glossary.md) | 용어와 상태 값 |
| [`docs/README.md`](skills/setup-project/templates/docs/README.md) | 문서 목록과 관리 원칙 |

[사용 설명서](docs/guide.md) · [관리자 안내](docs/maintenance.md)
