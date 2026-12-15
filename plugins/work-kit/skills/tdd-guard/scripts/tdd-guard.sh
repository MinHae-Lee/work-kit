#!/bin/bash
# tdd-guard 훅 (C/C++). setup.sh가 프로젝트의 .claude/hooks에 복사하고 등록한다. 첫 인자로 시점을 받는다.
#   start  대화를 시작할 때     등록되어 있다고 알린다
#   pre    파일을 쓰기 전       순서가 맞지 않으면 막는다
#   post   쓰거나 실행한 뒤     수정, 테스트 실행, 실패를 기록한다
#   stop   끝내기 전           고친 뒤 테스트를 돌리지 않았으면 한 번 막는다
#   prompt 사용자가 입력할 때   "tdd-guard off" / "on"
# 종료 코드 2 = 막는다. 1 = 훅 자체의 오류이며 작업은 계속된다.

# 테스트가 없거나, 테스트가 실패하는 것을 보기 전에는 새 구현 파일을 만들지 못한다.

IN=$(cat)
get() { printf '%s' "$IN" | jq -r "$1"; }
SID=$(get '.session_id // "none"') || { echo "tdd-guard: 훅 입력을 읽지 못해 이번에는 확인하지 않았습니다. jq가 설치되어 있는지 확인해 주십시오." >&2; exit 1; }
# 대화별 기록. off: 꺼짐, dirty: 고친 뒤 테스트를 안 돌림, fail: 실패를 봤고 아직 통과하지 않음
STATE="${TMPDIR:-/tmp}/tdd-guard/$SID"
mark() { mkdir -p "$STATE" && touch "$STATE/$1"; }

if [ "$1" = prompt ]; then
  case "$(get '.prompt // ""' | sed -E 's#^/([^ /]*:)?##')" in
    'tdd-guard off') mark off
      echo "사용자가 tdd-guard를 껐습니다. 이 대화에서는 tdd-guard 스킬의 지침을 따르지 않아도 됩니다." ;;
    'tdd-guard on') rm -f "$STATE/off"
      echo "사용자가 tdd-guard를 켰습니다. tdd-guard 스킬의 지침을 따르십시오." ;;
  esac
  exit 0
fi
[ -e "$STATE/off" ] && exit 0

# 파일이 속한 프로젝트를 찾아 ROOT와 REL(프로젝트 안 경로)을 정한다. 프로젝트 밖이나 빌드 폴더면 실패를 돌려준다.
locate() {
  local dir rest; dir=$(dirname "$1"); rest=$(basename "$1")
  while [ ! -d "$dir" ]; do rest="$(basename "$dir")/$rest"; dir=$(dirname "$dir"); done   # 아직 없는 폴더 이름은 rest에 남긴다
  dir=$(cd "$dir" && pwd -P)
  ROOT=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || ROOT=$(cd "${CLAUDE_PROJECT_DIR:-.}" && pwd -P)
  case "$dir/" in "$ROOT"/*) REL="${dir#"$ROOT"}/$rest" ;; *) return 1 ;; esac
  case "$REL" in */build/*|*/build[-_]*/*|*/cmake-build-*/*) return 1 ;; esac
}
is_test() {
  case "/$1" in
    */test/*|*/tests/*|*/test.*|*/tests.*|*/test_*|*_test.*|*_tests.*|*_unittest.*|*Test.*|*Tests.*) return 0 ;;
  esac
  return 1
}
# $ROOT에서 $1.h를 #include하는 테스트 파일을 한 줄에 하나씩 낸다.
find_tests() {
  local esc hit; esc=$(printf '%s' "$1" | sed 's/[][\.*^$+?(){}|]/\\&/g')
  while IFS= read -r hit; do
    is_test "${hit#"$ROOT"/}" && printf '%s\n' "$hit"
  done < <(grep -rlE --include='*.c' --include='*.cc' --include='*.cpp' --include='*.cxx' \
      --exclude-dir=.git --exclude-dir=build --exclude-dir='build[-_]*' --exclude-dir='cmake-build-*' --exclude-dir=_deps --exclude-dir=third_party --exclude-dir=external --exclude-dir=vendor \
      "^[[:space:]]*#[[:space:]]*include[[:space:]]*[<\"]([^>\"]*/)?$esc\.(h|hh|hpp|hxx)[>\"]" "$ROOT" 2>/dev/null)
}
# 테스트에 확인하는 내용이 있다는 표시: TEST(, ASSERT_EQ(, CHECK(, assert( 같은 호출이나 ==, != 비교
CHECKS='(TEST|SCENARIO|ASSERT|EXPECT|CHECK|REQUIRE|VERIFY|assert)[A-Za-z_]*[[:space:]]*\(|[!=]='
block() { printf '잠깐 멈췄습니다: %s\n이유: %s\n다음: %s\n' "$1" "$2" "$3" >&2; exit 2; }

# 실행할 명령에서 <<EOF 같은 파일 본문을 뺀다. 본문 속 코드의 ">"를 파일 쓰기로 오해하지 않기 위해서다.
command_text() {
  get '.tool_input.command // ""' | awk '
    end != "" { line = $0; sub(/^\t+/, "", line); if (line == end) end = ""; next }
    { print; t = $0; gsub(/<<</, "", t)
      if (match(t, /<<-?[ ]*["\047\\]?[A-Za-z_][A-Za-z0-9_]*/)) { end = substr(t, RSTART, RLENGTH); gsub(/^<<-?[ ]*["\047\\]?/, "", end) } }'
}
# 쓰려는(쓴) C/C++ 파일의 전체 경로를 한 줄에 하나씩 낸다. 셸 명령은 "> 파일", "tee 파일", "sed -i 파일", "perl -i 파일"을 찾는다.
written_files() {
  if [ "$TOOL" != Bash ]; then get '.tool_input.file_path // ""'; else
    local text base cd_to path word; text=$(command_text); base=$(get '.cwd // ""')
    cd_to=$(printf '%s\n' "$text" | grep -oE "(^|[;&|(])[[:space:]]*cd +(\"[^\"]+\"|'[^']+'|[^][:space:];&|()\"']+)" | head -1 | sed -E "s/^.*cd +//; s/^[\"']//; s/[\"']\$//")
    case "$cd_to" in '') ;; /*) base=$cd_to ;; *) base="$base/$cd_to" ;; esac
    { printf '%s\n' "$text" | grep -oE "(>|tee( -a)?)[[:space:]]*(\"[^\"]+\"|'[^']+'|[^][:space:];&|<>()\"']+)|\"[^\"]*\"|'[^']*'" | grep -E '^(>|tee)' | sed -E "s/^(>|tee( -a)?)[[:space:]]*//; s/^[\"']//; s/[\"']\$//"
      word="(\"([^\"\\]|\\\\.)*\"|'[^']*'|[^[:space:];&|\"'])+"   # 따옴표로 묶인 부분까지 포함한 단어 하나. sed와 perl 자신의 옵션만 보기 위해서다
      printf '%s\n' "$text" | grep -E "(^|[;&|[:space:]])(sed|perl)([[:space:]]+$word)*[[:space:]]+(-[A-Za-z0-9]*i|--in-place)" | grep -oE "[^[:space:];&|<>()\"']+"; } |
    while IFS= read -r path; do
      case "$path" in /*) ;; *) path="$base/$path" ;; esac
      case "$path" in *'$'*) ;; *) printf '%s\n' "$path" ;; esac   # 변수가 든 경로는 알 수 없으므로 보지 않는다
    done
  fi | grep -E '\.(c|cc|cpp|cxx|h|hh|hpp|hxx)$' | sort -u
}

# 빌드가 깨진 출력인지, 그중 "아직 만들지 않아서" 깨진 것인지 본다.
BUILD_ERR=':[0-9]+: (fatal )?error:|undefined reference|Undefined symbols|CMake Error|No rule to make target'
MISSING='undefined reference|Undefined symbols|undeclared|not declared|no member named|has no member|no matching function|file not found|error: .*No such file|Cannot find source file|No rule to make target'
TEST_FAIL='(^|[ ,])[1-9][0-9]* (tests? )?failed|\*\*\*(Failed|Exception|Timeout)|\[  FAILED  \]|: Failure$|^[[:space:]]*FAIL(ED)?([^A-Za-z]|$)|Assertion .*failed|Segmentation fault'
NOT_RUN='No tests were found|^(\(eval\)|[^ :]*sh):.*([Nn]o such file or directory|command not found)'
# 테스트가 아닌 코드에서 난 오류가 있는지 본다. 이때는 고쳐야 하므로 막지 않는다.
code_broken() {
  local path
  while IFS= read -r path; do
    is_test "${path#"$CLAUDE_PROJECT_DIR"/}" || return 0
  done < <(printf '%s\n' "$OUT" | sed -nE 's/^([^:]+):[0-9]+(:[0-9]+)?: (fatal )?error:.*/\1/p')
  return 1
}

# 파일 하나를 써도 되는지 본다.
check() {
  local FILE="$1" NAME STEM EXT TESTS; NAME=$(basename "$FILE"); STEM="${NAME%.*}"; EXT="${NAME##*.}"
  case "$NAME" in main.*) return ;; *.c|*.cc|*.cpp|*.cxx) ;; *) return ;; esac
  locate "$FILE" && ! is_test "$REL" && [ ! -e "$FILE" ] || return
  TESTS=$(find_tests "$STEM")
  [ -n "$TESTS" ] ||
    block "${NAME}를 확인할 테스트가 아직 없습니다." \
      "맞는 동작을 먼저 적어 두어야 제대로 만들었는지 알 수 있습니다." \
      "${STEM}.h를 #include하는 테스트(예: ${STEM}_test.${EXT})에 기대하는 동작을 적고, 실행해서 실패하는 것을 본 뒤 다시 시도하십시오. 테스트와 구현은 한 명령에 넣지 말고 따로 만드십시오."
  printf '%s\n' "$TESTS" | tr '\n' '\0' | xargs -0 grep -qE "$CHECKS" ||
    block "${NAME}의 테스트 파일은 있지만, 확인하는 내용이 없습니다." \
      "아무것도 확인하지 않는 테스트는 코드가 틀려도 언제나 통과합니다." \
      "테스트(예: ${STEM}_test.${EXT})에 assert(...)처럼 기대하는 결과를 확인하는 줄을 적고, 실행해서 실패하는 것을 본 뒤 다시 시도하십시오."
  [ -e "$STATE/fail" ] ||
    block "${NAME}를 만들기 전에, 테스트가 실패하는 것을 아직 보지 못했습니다." \
      "처음부터 실패하지 않는 테스트는 아무것도 확인하지 못하는 테스트일 수 있습니다." \
      "출력을 자르지 말고 테스트를 빌드하고 돌려서 실패를 확인한 뒤 다시 시도하십시오. 구현이 없어 빌드가 깨지는 것도 실패입니다."
}

TOOL=$(get '.tool_name // ""')
case "$1" in
start)
  echo "[tdd-guard] 이 프로젝트는 tdd-guard가 등록되어 있습니다. C/C++ 코드를 새로 쓰거나 고치는 요청을 받으면, 코드를 쓰기 전에 tdd-guard 스킬(work-kit:tdd-guard)을 불러 지침과 보고 형식을 따르십시오." ;;

pre)
  while IFS= read -r f; do check "$f"; done < <(written_files) ;;

post)
  while IFS= read -r f; do
    locate "$f" || continue
    mark dirty
    is_test "$REL" && rm -f "$STATE/fail"   # 테스트를 고쳤으면 실패를 다시 봐야 한다
  done < <(written_files)
  [ "$TOOL" = Bash ] || exit 0
  # 명령을 ; & | 로 나눈 뒤, 각 명령의 맨 앞이 빌드나 테스트 실행인지 본다.
  CMDS=$(command_text | tr ';&|()' '\n' |
    sed -E 's/^[[:space:]]+//; s/^([A-Za-z_][A-Za-z0-9_]*=[^ ]* +)+//; s/^(time|timeout( -[^ ]+)* [0-9.]+[smh]?) +//')
  OUT=$(get '[.tool_response.stdout?, .tool_response.stderr?, .error?] | map(strings) | join("\n")')
  runs() { printf '%s\n' "$CMDS" | grep -qE "$1"; }
  says() { printf '%s\n' "$OUT" | grep -qE "$1"; }
  TEST='^([^ ]*/)?ctest( |$)|^(bazel|bazelisk|meson) (.* )?test( |$)|^(make|gmake|ninja|cmake --build) ?(.* )?(test|tests|check)( |$)|^([^ ]*/)[^ /]*[Tt]est[^ /]*( |$)|^(ba|z)?sh [^ ]*[Tt]est[^ ]*( |$)'
  BUILD='^([^ ]*/)?(cmake|make|gmake|ninja|bazel|bazelisk|meson|cc|c\+\+|gcc|g\+\+|clang|clang\+\+)(-[0-9]+)?( |$)'
  runs "$TEST|$BUILD" || exit 0
  if says "$BUILD_ERR"; then                # 빌드가 깨졌으면 테스트는 돌지 않은 것이다
    { says "$MISSING" || code_broken; } && mark fail
    exit 0
  fi
  runs "$TEST" && ! says "$NOT_RUN" || exit 0
  rm -f "$STATE/dirty"
  if [ "$(get '.hook_event_name')" = PostToolUseFailure ] || says "$TEST_FAIL"; then mark fail; else rm -f "$STATE/fail"; fi ;;

stop)
  [ -e "$STATE/dirty" ] || exit 0
  rm -f "$STATE/dirty"                      # 한 번만 막는다. 다시 고치면 다시 확인한다.
  block "코드를 고친 뒤 테스트를 아직 돌리지 않았습니다." \
    "돌려 보지 않으면 \"PASS\"라고 말할 수 없습니다." \
    "테스트를 돌리고 그 결과로 보고하십시오. 돌릴 수 없으면 돌리지 못한 이유를 보고에 적으십시오." ;;
esac
exit 0
