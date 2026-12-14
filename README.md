# work-kit

같은 방식으로 일하고 기록하기 위한 Claude Code 플러그인입니다. 새로 들어온 분이나 새 작업을 시작하는 분이 바로 쓸 수 있도록 두 가지를 담았습니다.

- **레포 준비:** 개발하기 전에 `CLAUDE.md`로 각 부분과 변경 흐름을 이어 둡니다. 어디를 고치든 Claude가 다음에 고칠 곳과 확인 방법을 따라갑니다.
- **개인 위키:** 업무 기록을 원본 그대로 모으고, 나중에 근거와 함께 찾습니다.

| 스킬 | 하는 일 | 이렇게 말해도 됩니다 |
|---|---|---|
| `/work-kit:repo-check` | 레포 구조를 파악해 `CLAUDE.md`를 준비하고, 개발 뒤 어긋난 곳을 맞춤 | "레포 준비해줘", "개발 끝났으니 CLAUDE.md 맞춰줘" |
| `/work-kit:wiki-ingest` | `raw/`에 넣은 원본을 읽어 위키에 반영 | "새로 넣은 raw 정리해줘" |
| `/work-kit:wiki-query` | 위키를 근거로 답하고 출처 링크를 표시 | "예전에 이거 어떻게 결정했더라, 위키에서 찾아줘" |
| `/work-kit:wiki-lint` | 끊어진 링크, 빠진 근거, 반영 안 된 원본 점검 | "위키 점검해줘" |

## 설치

**준비물:** Claude Code, git(`user.name`과 `user.email` 설정). macOS에서 시험했습니다. Linux와 Windows에서는 시험하지 않았습니다.

Claude Code에서 차례로 입력합니다.

```
/plugin marketplace add MinHae-Lee/work-kit
/plugin install work-kit@work-kit
```

설치 중에 **위키 폴더**를 묻습니다. 위키를 둘 폴더의 절대 경로를 적습니다(예: `~/my-wiki`).

- 아직 없는 폴더여도 됩니다. 처음 `/work-kit:wiki-ingest`를 실행할 때 확인을 받고 만듭니다.
- 위키만 두는 독립된 폴더로 정합니다. 프로젝트 저장소나 그 안의 폴더를 지정하면 위키 기록이 그 저장소에 섞이므로 진행하지 않고 알려 줍니다.
- 지금은 `repo-check`만 쓰려는 경우에도 정해야 설치됩니다. 실제 폴더는 위키를 시작할 때까지 만들지 않습니다.
- 경로는 각자 정합니다. 어느 폴더에서 실행해도 여기서 정한 위키만 읽고 씁니다.

나중에 바꾸려면 `/plugin configure work-kit@work-kit`을 실행하고 Claude Code를 다시 시작합니다.

## 레포 준비하기

맡은 레포 폴더에서 `/work-kit:repo-check`를 실행합니다.

처음에는 준비부터 시작합니다. `CLAUDE.md`가 이미 있어도 변경 흐름이 적혀 있지 않으면 마찬가지입니다.

1. **지도:** 어디에 `CLAUDE.md`를 둘지, 무엇을 고칠 때 어디까지 이어지는지 보여 주고 코드로 알 수 없는 것을 묻습니다.
2. **초안:** 답을 반영한 내용을 보여 줍니다. 승인해야 파일을 씁니다.

개발이 끝난 뒤 다시 실행하면 **갱신**으로, 어긋난 곳을 찾아 이렇게 나눕니다. 번호로 승인한 것만 고칩니다.

- 적힌 사실이 코드와 다르면 문서 수정을 제안합니다.
- 흐름에 있는데 고치지 않은 곳은 코드에서 빠뜨린 것인지 확인을 요청합니다.
- 사람이 정한 규칙과 코드가 다르면 문서를 그대로 두고 묻습니다.

실행할 때마다 준비가 얼마나 되었는지 지표로 보여 줍니다(숫자는 예시입니다). 상태만 보고 싶으면 여기서 멈추면 됩니다.

```
준비 지표        전              후
  관절         3/4 (75%)    →  4/4 (100%)    CLAUDE.md가 필요한 곳 중 있는 곳
  흐름         1/2 (50%)    →  2/2 (100%)    고칠 곳이 빠짐없이 적힌 변경 흐름
  확인 방법    1/2 (50%)    →  1/2 (50%)     명령으로 끝까지 확인되는 변경 흐름
  사실 일치   28/30 (93%)   →  30/30 (100%)  적힌 경로 중 없는 것을 뺀 수
```

- 코드는 고치지 않고, 커밋도 하지 않습니다. 빌드와 테스트는 승인받았을 때만 실행합니다.
- 찾지 못한 흐름은 지표에 나타나지 않습니다. 100%가 문서가 완벽하다는 뜻은 아닙니다.
- 자동으로 실행되지 않습니다. 개발이 끝나면 직접 실행합니다.

## 위키 처음 시작하기

1. `/work-kit:wiki-ingest`를 실행해 위키의 기본 구조를 만듭니다.
2. 위키 폴더의 `raw/`에 업무 기록 md 파일을 하나 넣습니다. `raw/PROJ-12/`처럼 티켓이나 주제별로 나누면 좋습니다.
3. `/work-kit:wiki-ingest`를 실행하고 방금 넣은 파일을 고릅니다. `/work-kit:wiki-ingest raw/PROJ-12`처럼 파일이나 폴더를 바로 적어도 됩니다. 무엇을 만들지 먼저 보여 주고, 확인을 받은 뒤 반영합니다.
4. `/work-kit:wiki-query <궁금한 점>`으로 찾아봅니다.

## 일하는 흐름

1. **새 레포를 맡으면:** `repo-check`로 `CLAUDE.md`를 준비합니다.
2. **작업 전:** 비슷한 일이나 결정이 있었는지 `wiki-query`로 찾습니다.
3. **작업 후:** `repo-check`로 `CLAUDE.md`를 맞춥니다. 기록(문제, 판단 근거, 결과)은 `raw/`에 넣고 `wiki-ingest`로 반영합니다.
4. **가끔:** `wiki-lint`로 끊어진 링크와 반영하지 않은 원본을 점검합니다.

`CLAUDE.md`에는 지금 어디를 어떻게 고치는지를, 위키에는 왜 그렇게 정했는지를 남깁니다.

위키에서 알아 둘 규칙은 세 가지입니다.

- `raw/`는 사용자가 넣고 Claude는 읽기만 합니다. `wiki/`는 Claude가 씁니다.
- 위키의 모든 서술에는 근거가 된 원본 링크가 붙습니다. 근거가 없으면 쓰지 않습니다.
- 위키는 내 컴퓨터에만 커밋합니다. 원격 저장소에 올리지 않습니다.

전체 규칙은 [`wiki-rules.md`](plugins/work-kit/rules/wiki-rules.md)에 있습니다.

## 내 규칙 더하기

위키 폴더에 `CLAUDE.md`를 만들어 적습니다. 공통 규칙과 다르면 `CLAUDE.md`를 따릅니다. 바꾸고 싶은 것만 적는 편이 좋습니다. 공통 규칙을 그대로 복사해 두면 플러그인이 업데이트되어도 복사한 내용이 계속 우선합니다.

## 업데이트

터미널에서 실행하고 Claude Code를 다시 시작합니다.

```
claude plugin marketplace update work-kit
claude plugin update work-kit@work-kit
```

배포하는 사람은 `plugins/work-kit/.claude-plugin/plugin.json`의 `version`을 올려야 사용자에게 전달됩니다.

## 참고

- `repo-check`가 모듈마다 짧은 안내를 두고 적힌 경로를 검증하는 방식은 Meta의 글 [How Meta used AI to map tribal knowledge in large-scale data pipelines](https://engineering.fb.com/2026/04/06/developer-tools/how-meta-used-ai-to-map-tribal-knowledge-in-large-scale-data-pipelines/)를 참고했습니다.
- 위키 폴더 밖에서 실행하면 파일을 읽거나 저장할 때 권한 확인이 뜰 수 있습니다. `/add-dir <위키 폴더>`를 먼저 실행하면 줄어듭니다.

## 함께 쓰면 좋은 스킬

`repo-check`는 총점이나 등급을 매기지 않습니다. 레포가 AI 도구로 작업하기 좋은 상태인지 점수로 확인하려면 `ai-readiness-cartography`를 씁니다. 다른 분이 만든 스킬이라 이 플러그인에는 넣지 않았습니다. 원본 저장소 [jha0313/agentic-eng-plugin](https://github.com/jha0313/agentic-eng-plugin)에서 설치합니다.
