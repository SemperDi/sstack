---
name: all
description: doc-mode, project-mode, task-mode의 규칙을 함께 적용한다. 사용자가 /sstack:all 을 입력했을 때만 적용한다.
disable-model-invocation: true
---

# 전체 모드

이 명령은 `/sstack:doc-mode`, `/sstack:project-mode`, `/sstack:task-mode`를 함께 입력한 것과 같다.

다른 작업을 하기 전에 아래 세 파일을 읽고, 세 파일의 규칙을 모두 적용한다.

- `${CLAUDE_PLUGIN_ROOT}/skills/doc-mode/SKILL.md`
- `${CLAUDE_PLUGIN_ROOT}/skills/project-mode/SKILL.md`
- `${CLAUDE_PLUGIN_ROOT}/skills/task-mode/SKILL.md`

세 파일에 적힌 `CLAUDE_PLUGIN_ROOT`는 `${CLAUDE_PLUGIN_ROOT}`로 읽는다. `CLAUDE_SKILL_DIR`는 그 파일이 있는 폴더로 읽는다.

파일을 읽지 못하면 사용자에게 알린다. 읽지 못한 파일의 규칙은 적용했다고 말하지 않는다.
