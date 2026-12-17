# work-kit

같은 방식으로 일하고 기록하기 위한 Claude Code 플러그인입니다. 새로 들어온 분이나 새 작업을 시작하는 분이 바로 쓸 수 있도록 네 가지를 담았습니다.

- **레포 준비:** 개발하기 전에 `CLAUDE.md`로 각 부분과 변경 흐름을 이어 둡니다. 어디를 고치든 Claude가 다음에 고칠 곳과 확인 방법을 따라갑니다.
- **SDD(설계 먼저 개발하기):** 만들 것을 글로 먼저 정하고, 그 글을 기준으로 계획·구현·리뷰를 합니다.
- **테스트 먼저 개발하기(C/C++):** 테스트 없이 구현하거나 테스트를 돌리지 않고 끝내는 것을 막고, 요청한 동작마다 결과를 보고합니다.
- **개인 위키:** 업무 기록을 원본 그대로 모으고, 나중에 근거와 함께 찾습니다. (Second Brain)

| 스킬 | 하는 일 | 이렇게 말해도 됩니다 |
|---|---|---|
| [`/work-kit:repo-check`](plugins/work-kit/skills/repo-check/README.md) | 레포의 **AI Workflow Setup**(에이전트가 일할 기반)을 100점으로 재서 대시보드로 보여 주고, `CLAUDE.md`를 준비하고, 개발 뒤 어긋난 곳을 맞춤 | "AI Workflow Setup 점수 보여줘", "레포 준비해줘", "개발 끝났으니 CLAUDE.md 맞춰줘" |
| [`/work-kit:sdd-design`](plugins/work-kit/skills/sdd-design/README.md) | SDD 1단계. 무엇을 왜 만들지 묻고 설계 문서로 정리 | "SDD로 시작하자" |
| [`/work-kit:sdd-plan`](plugins/work-kit/skills/sdd-plan/README.md) | SDD 2단계. 설계를 확인 가능한 단계로 나눔 | "SDD 계획 세워줘" |
| [`/work-kit:sdd-implement`](plugins/work-kit/skills/sdd-implement/README.md) | SDD 3단계. 계획대로 구현하고 단계마다 확인 후 커밋 | "plan.md대로 구현해줘" |
| [`/work-kit:sdd-review`](plugins/work-kit/skills/sdd-review/README.md) | SDD 4단계. 설계와 비교해 점검하고 교정 지시를 기록 | "설계대로 구현됐는지 봐줘" |
| [`/work-kit:sdd-reflect`](plugins/work-kit/skills/sdd-reflect/README.md) | SDD 5단계. 실패와 교정에서 배운 것을 규칙으로 남김 | "SDD 환류하자" |
| [`/work-kit:tdd-guard`](plugins/work-kit/skills/tdd-guard/README.md) | C/C++ 프로젝트에 등록해 테스트를 먼저 쓰게 하고, 요청한 동작마다 PASS/FAIL로 보고 | "이 프로젝트에 tdd-guard 등록해줘" |
| [`/work-kit:wiki-ingest`](plugins/work-kit/skills/wiki-ingest/README.md) | `raw/`에 넣은 원본을 읽어 위키에 반영 | "새로 넣은 raw 정리해줘" |
| [`/work-kit:wiki-query`](plugins/work-kit/skills/wiki-query/README.md) | 위키를 근거로 답하고 출처 링크를 표시 | "예전에 이거 어떻게 결정했더라, 위키에서 찾아줘" |
| [`/work-kit:wiki-lint`](plugins/work-kit/skills/wiki-lint/README.md) | 끊어진 링크, 빠진 근거, 반영 안 된 원본 점검 | "위키 점검해줘" |

## 설치

**준비물:** Claude Code, git(`user.name`과 `user.email` 설정). macOS에서 시험했습니다. Linux와 Windows에서는 시험하지 않았습니다.

Claude Code에서 차례로 입력합니다.

```
/plugin marketplace add MinHae-Lee/work-kit
/plugin install work-kit@work-kit
```

### 각자 정하는 값: 위키 폴더

설치 중에 **위키 폴더**를 한 번 묻습니다. 사람마다 다른 값이라 각자 자기 컴퓨터의 경로를 적습니다(예: `~/my-wiki`). 이 값은 내 컴퓨터의 Claude Code 설정에만 저장되고, 저장소나 다른 사람에게는 영향이 없습니다.

- 아직 없는 폴더여도 됩니다. 처음 `/work-kit:wiki-ingest`를 실행할 때 확인을 받고 만듭니다.
- 위키만 두는 독립된 폴더로 정합니다. 프로젝트 저장소나 그 안의 폴더를 지정하면 위키 기록이 그 저장소에 섞이므로 진행하지 않고 알려 줍니다.
- 지금은 위키를 쓰지 않으려는 경우에도 정해야 설치됩니다. 실제 폴더는 위키를 시작할 때까지 만들지 않습니다.
- 경로는 각자 정합니다. 어느 폴더에서 실행해도 여기서 정한 위키만 읽고 씁니다.

**확인하거나 바꾸려면** `/plugin configure work-kit@work-kit`을 실행하고 Claude Code를 다시 시작합니다. 잘못 적었거나 다른 폴더로 옮길 때도 이 명령으로 정합니다. 위키 스킬을 실행했는데 위키 폴더가 정해지지 않았다고 나오면 이 단계를 하면 됩니다.

## 빠른 시작

설치를 마쳤다면 차례로 해 봅니다. 스킬마다 자세한 사용법은 위 표의 이름을 누르면 나옵니다.

0. **위키 폴더 확인:** 설치할 때 정한 위키 폴더가 맞는지 확인합니다. 바꾸려면 `/plugin configure work-kit@work-kit`으로 정하고 다시 시작합니다. → [각자 정하는 값: 위키 폴더](#각자-정하는-값-위키-폴더)
1. **레포 준비:** 맡은 레포 폴더에서 `/work-kit:repo-check`를 실행합니다. Claude가 AI Workflow Setup 점수를 대시보드로 보여 주고, `CLAUDE.md`를 둘 곳과 변경 흐름을 지도로 보여 주며 질문합니다. 승인하기 전에는 어떤 파일도 바뀌지 않습니다. → [repo-check 사용법](plugins/work-kit/skills/repo-check/README.md)
2. **위키에 기록 남기기:** 먼저 `/work-kit:wiki-ingest`를 실행해 설치할 때 정한 위키 폴더에 기본 구조를 만듭니다. 그다음 위키 폴더의 `raw/`에 업무 기록 md 파일 하나를 넣고 `/work-kit:wiki-ingest`를 다시 실행합니다. → [wiki-ingest 사용법](plugins/work-kit/skills/wiki-ingest/README.md)
3. **위키에서 찾기:** `/work-kit:wiki-query <궁금한 점>`으로 방금 넣은 기록을 근거와 함께 찾아봅니다. → [wiki-query 사용법](plugins/work-kit/skills/wiki-query/README.md)

새 기능을 설계부터 만들려면 [SDD 전체 흐름](plugins/work-kit/skills/sdd-design/README.md#sdd-전체-흐름)을, C/C++ 프로젝트라면 [tdd-guard 사용법](plugins/work-kit/skills/tdd-guard/README.md)을 봅니다.

## 일하는 흐름

1. **새 레포를 맡으면:** [`repo-check`](plugins/work-kit/skills/repo-check/README.md)로 `CLAUDE.md`를 준비합니다.
2. **작업 전:** 비슷한 일이나 결정이 있었는지 [`wiki-query`](plugins/work-kit/skills/wiki-query/README.md)로 찾습니다.
3. **새로 만들 때:** [`sdd-design`](plugins/work-kit/skills/sdd-design/README.md)부터 다섯 단계로 진행합니다.
4. **C/C++ 개발 중:** [`tdd-guard`](plugins/work-kit/skills/tdd-guard/README.md)를 등록해 두면 테스트를 먼저 쓰고 결과를 PASS/FAIL로 받습니다.
5. **작업 후:** [`repo-check`](plugins/work-kit/skills/repo-check/README.md)로 `CLAUDE.md`를 맞춥니다. 기록(문제, 판단 근거, 결과)은 `raw/`에 넣고 [`wiki-ingest`](plugins/work-kit/skills/wiki-ingest/README.md)로 반영합니다.
6. **가끔:** [`wiki-lint`](plugins/work-kit/skills/wiki-lint/README.md)로 끊어진 링크와 반영하지 않은 원본을 점검합니다.

`CLAUDE.md`에는 지금 어디를 어떻게 고치는지를, 위키에는 왜 그렇게 정했는지를 남깁니다.

위키를 쓸 때 알아 둘 규칙은 [위키 규칙](plugins/work-kit/skills/wiki-ingest/README.md#위키-규칙)에 있습니다.

## 업데이트

터미널에서 실행하고 Claude Code를 다시 시작합니다.

```
claude plugin marketplace update work-kit
claude plugin update work-kit@work-kit
```

배포하는 사람은 `plugins/work-kit/.claude-plugin/plugin.json`의 `version`을 올려야 사용자에게 전달됩니다.

## 참고

- `repo-check`의 분류(길 찾기, 문서 품질, 숨은 규칙, 의존 관계, 검증, 최신 유지)와 "점수 + 대시보드 + 우선순위 할 일" 구성은 [jha0313/agentic-eng-plugin](https://github.com/jha0313/agentic-eng-plugin)의 `ai-readiness-cartography`를 참고해 "준비" 목적에 맞게 다시 만들었습니다. 배점, 문장, 코드, 템플릿은 새로 썼습니다.
- `repo-check`가 모듈마다 짧은 안내를 두고 적힌 경로를 검증하는 방식은 Meta의 글 [How Meta used AI to map tribal knowledge in large-scale data pipelines](https://engineering.fb.com/2026/04/06/developer-tools/how-meta-used-ai-to-map-tribal-knowledge-in-large-scale-data-pipelines/)를 참고했습니다.

## 함께 쓰면 좋은 스킬

`repo-check`는 AI Workflow Setup, 곧 "준비" 목적의 점수입니다. 에이전트 작업 성과(G)까지 포함한 평가 점수가 필요하면 원본 `ai-readiness-cartography`를 씁니다. 다른 분이 만든 스킬이라 이 플러그인에는 넣지 않았습니다. 원본 저장소 [jha0313/agentic-eng-plugin](https://github.com/jha0313/agentic-eng-plugin)에서 설치합니다.
