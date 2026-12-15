#!/bin/bash
# tdd-guard를 프로젝트에 등록하거나(다시 등록하면 훅을 최신으로 바꾼다) 제거한다.
#   bash setup.sh <프로젝트 폴더> status | install | remove
SRC="$(cd "$(dirname "$0")" && pwd)/tdd-guard.sh"
cd "$1" || exit 1
HOOK=.claude/hooks/tdd-guard.sh
SET=.claude/settings.local.json           # 개인 설정. 저장소를 함께 쓰는 동료에게는 적용되지 않는다.
fail() { echo "tdd-guard: $1" >&2; exit 1; }
ours() { grep -q '^# tdd-guard 훅 (C/C++)' "$HOOK" 2>/dev/null; }

command -v jq >/dev/null || fail "jq가 필요합니다. 설치한 뒤 다시 시도해 주십시오. (macOS: brew install jq)"
case "$2" in
  status)
    if ours; then echo "이 프로젝트에는 tdd-guard가 등록되어 있습니다. ($PWD)"
    else echo "이 프로젝트에는 tdd-guard가 등록되어 있지 않습니다. ($PWD)"; fi
    exit 0 ;;
  install|remove) ;;
  *) fail "쓸 수 있는 값은 status, install, remove입니다." ;;
esac

WAS=; ours && WAS=1
[ ! -e "$HOOK" ] || ours || fail "$PWD/$HOOK 파일이 이미 있는데 이 스킬이 만든 것이 아닙니다. 덮어쓰지 않고 멈췄습니다."
OLD='{}'; [ ! -s "$SET" ] || OLD=$(jq . "$SET" 2>/dev/null) || fail "$PWD/$SET 파일의 형식이 잘못되어 읽을 수 없습니다. 고치지 않고 멈췄습니다."

# 먼저 우리가 등록한 것만 뺀다. 비게 된 칸도 지운다.
NEW=$(printf '%s' "$OLD" | jq --arg h "$HOOK" '
  if .hooks then
    .hooks |= (map_values(map(.hooks |= map(select((.command // "") | contains($h) | not))) | map(select(.hooks != []))) | with_entries(select(.value != [])))
    | if .hooks == {} then del(.hooks) else . end
  else . end') || fail "설정을 고치지 못했습니다. 바뀐 것은 없습니다."
EXCLUDE=$(git rev-parse --git-path info/exclude 2>/dev/null)
[ -f "$EXCLUDE" ] && sed -i.bak '/^# tdd-guard 시작$/,/^# tdd-guard 끝$/d' "$EXCLUDE" && rm -f "$EXCLUDE.bak"

if [ "$2" = remove ]; then
  rm -f "$HOOK"
  if [ "$NEW" = '{}' ]; then rm -f "$SET"; elif [ -e "$SET" ]; then printf '%s\n' "$NEW" > "$SET"; fi
  rmdir .claude/hooks .claude 2>/dev/null
  echo "tdd-guard를 제거했습니다. 다른 설정은 그대로입니다. ($PWD)"
  exit 0
fi

mkdir -p .claude/hooks && cp "$SRC" "$HOOK" || fail "$PWD/$HOOK 파일을 쓰지 못했습니다."
NEW=$(printf '%s' "$NEW" | jq --arg h "$HOOK" '
  def add($event; $matcher; $arg): .hooks[$event] += [{matcher: $matcher, hooks: [{type: "command", command: "bash \"$CLAUDE_PROJECT_DIR/\($h)\" \($arg)"}]}];
  add("SessionStart"; ""; "start") | add("PreToolUse"; "Edit|Write|Bash"; "pre") | add("PostToolUse"; "Edit|Write|Bash"; "post")
  | add("PostToolUseFailure"; "Bash"; "post") | add("Stop"; ""; "stop") | add("UserPromptSubmit"; ""; "prompt")') &&
  printf '%s\n' "$NEW" > "$SET" || fail "$PWD/$SET 파일을 쓰지 못했습니다."
# 실수로 커밋되어 동료에게 적용되지 않도록 이 컴퓨터의 git에서만 무시한다.
if [ -n "$EXCLUDE" ]; then
  mkdir -p "$(dirname "$EXCLUDE")"
  printf '%s\n' '# tdd-guard 시작' "**/$SET" "**/$HOOK" '# tdd-guard 끝' >> "$EXCLUDE"
fi
if [ -n "$WAS" ]; then echo "tdd-guard 훅을 최신으로 바꿨습니다. 지금부터 적용됩니다. ($PWD)"
else echo "tdd-guard를 등록했습니다. 지금부터 적용됩니다. ($PWD)"; fi
