# sstack 관리자 안내

[기본 설치와 프로젝트 구조](../README.md) · [사용 설명서](guide.md)

## 시험

검사 스크립트를 고치면 [업무 상태 시험](../skills/setup-task-check/tests/run-tests.ps1), [스테이징 시험](../skills/setup-task-check/tests/run-staged-test.ps1), [프로젝트 설치·갱신 시험](../skills/setup-project/tests/run-tests.ps1)을 실행한다.

## 지적 기록

`doc-mode`와 `project-mode`는 프로젝트 루트에 `sstack-feedback.md`를 만들고, 사용자가 쓰는 방식이나 관리 방식을 지적할 때마다 한 건씩 적는다. 적는 기준과 전달 방법은 [양식 파일](../skills/doc-mode/feedback-template.md)에 있다.

## 규칙을 고치는 기준

| 기준 | 내용 |
|---|---|
| 규칙 한 줄에 동작 하나 | 여러 조건을 한 줄에 엮지 않는다 |
| 번호 고정 | 번호는 sstack 전체에서 하나로 쓴다. 규칙을 지우거나 다른 스킬로 옮겨도 번호를 당기지 않는다 |
| 이유는 커밋 메시지에 | 규칙을 넣거나 고친 이유는 그 커밋의 메시지에 적는다. 스킬에는 규칙 문장만 둔다 |
| 추가 조건 | 같은 지적이 두 번 나왔고 검사로 만들 수 없을 때만 추가한다. 새 스킬을 만들 때의 첫 규칙에는 적용하지 않는다 |
| 검사로 옮긴 규칙 | 스킬에서 지운다 |
| 프로젝트 내용 | 특정 프로젝트, 회사, 제품, 사람의 이름과 내용을 넣지 않는다 |
| 스킬 하나에 용도 하나 | 다른 용도의 규칙은 스킬을 새로 만든다 |
| 배포 | 규칙을 고치면 `.claude-plugin/plugin.json`의 `version`을 올린다. 올리기 전에는 설치한 쪽에 반영되지 않는다 |

## 참고

규칙의 일부는 pstack(`cursor/plugins` 저장소의 플러그인)의 원칙을 참고해 한국어 문서 작업에 맞게 다시 썼다.
