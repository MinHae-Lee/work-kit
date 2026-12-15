# work-kit

Claude Code 플러그인 저장소다. 공개 저장소이므로 회사 이름, 개인 경로·이메일, 실제 티켓·고객·레포 이름을 넣지 않는다.

## 구조
- `.claude-plugin/marketplace.json`: 마켓플레이스. 플러그인 하나(`plugins/work-kit`)를 가리킨다
- `plugins/work-kit/.claude-plugin/plugin.json`: 이름, version, 설명, `userConfig.wiki_path`
- `plugins/work-kit/skills/<이름>/SKILL.md`: 스킬을 실행할 때 Claude가 읽는 지시문
- `plugins/work-kit/skills/<이름>/README.md`: 사람용 사용 가이드. Claude Code가 읽지 않는다
- `plugins/work-kit/rules/`: 여러 스킬이 함께 쓰는 규칙(`sdd-rules.md`, `wiki-rules.md`)
- `docs/`: 설계·계획 문서. `.git/info/exclude`로 로컬에만 두고 커밋하지 않는다

## 확인 명령
```bash
claude plugin validate . && claude plugin validate plugins/work-kit
bash plugins/work-kit/scripts/wiki_root_test.sh
bash plugins/work-kit/skills/repo-check/scripts/check_paths_test.sh
bash plugins/work-kit/skills/wiki-lint/scripts/check_test.sh
bash plugins/work-kit/skills/tdd-guard/scripts/tdd-guard_test.sh
```
스크립트는 macOS 기본 bash 3.2에서 돌아야 한다.

## 변경 흐름
- 스킬 동작을 바꿀 때: `SKILL.md` → 같은 폴더의 `README.md`(사실이 SKILL.md와 맞아야 한다) → 루트 `README.md`의 스킬 표 → 그 스킬의 `*_test.sh` 실행
- 스킬을 더하거나 뺄 때: 위의 흐름 + `plugin.json`과 `marketplace.json`의 `description` + 루트 README의 "일하는 흐름"
- 배포할 때: `plugin.json`의 `version`을 올린다. 올리지 않으면 설치한 사용자에게 업데이트가 가지 않는다

## 지킬 것
- 사람용 설명은 `README.md`에 쓰고 `SKILL.md`에 넣지 않는다(실행할 때마다 토큰이 든다)
- 스킬 안의 경로는 `${CLAUDE_PLUGIN_ROOT}`, `${CLAUDE_SKILL_DIR}`, 위키 경로는 `${user_config.wiki_path}`로 쓴다
- 문서는 한국어 합니다체(README)와 평서체(SKILL.md, rules)를 따른다
- 기능마다 `main`에서 브랜치를 따로 만들고 PR로 올린다. 머지는 사용자가 한다
