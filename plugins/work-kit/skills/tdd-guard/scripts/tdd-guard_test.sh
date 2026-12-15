#!/bin/bash
# tdd-guard.sh, setup.sh 검사. 실행: bash scripts/tdd-guard_test.sh
HERE="$(cd "$(dirname "$0")" && pwd)"; GUARD="$HERE/tdd-guard.sh"
TMP=$(cd "$(mktemp -d)" && pwd -P); trap 'rm -rf "$TMP"' EXIT
export TMPDIR="$TMP/state"; mkdir -p "$TMPDIR"
P="$TMP/my tests/proj"          # 상위 폴더 이름에 공백과 tests가 있어도 동작해야 한다
export P CLAUDE_PROJECT_DIR="$P"
PASS=0; FAIL=0; SID=0

new()  { SID=$((SID+1)); rm -rf "$P"; mkdir -p "$P/src" "$P/tests" "$P/include"; git init -q "$P"; }   # 새 세션, 새 프로젝트
send() { ERR=$(printf '%s' "$2" | bash "$GUARD" "$1" 2>&1 >"$TMP/out"); CODE=$?; }
pre()  { send pre  "$(jq -n --arg s "$SID" --arg f "$1" '{session_id:$s,tool_name:"Write",tool_input:{file_path:$f}}')"; }
edit() { send post "$(jq -n --arg s "$SID" --arg f "$1" '{session_id:$s,hook_event_name:"PostToolUse",tool_name:"Edit",tool_input:{file_path:$f}}')"; }
ran()  { send post "$(jq -n --arg s "$SID" --arg c "$1" --arg o "$2" '{session_id:$s,cwd:$ENV.P,hook_event_name:"PostToolUse",tool_name:"Bash",tool_input:{command:$c},tool_response:{stdout:$o,stderr:""}}')"; }
bad()  { send post "$(jq -n --arg s "$SID" --arg c "$1" --arg o "$2" '{session_id:$s,cwd:$ENV.P,hook_event_name:"PostToolUseFailure",tool_name:"Bash",tool_input:{command:$c},error:$o}')"; }
shpre() { send pre "$(jq -n --arg s "$SID" --arg c "$1" '{session_id:$s,cwd:$ENV.P,tool_name:"Bash",tool_input:{command:$c}}')"; }
stop() { send stop "$(jq -n --arg s "$SID" '{session_id:$s,hook_event_name:"Stop"}')"; }
start(){ OUT=$(jq -n --arg s "$SID" '{session_id:$s,hook_event_name:"SessionStart"}' | bash "$GUARD" start); }
tfile() { printf '%s\nint main() { assert(calc(1) == 1); }\n' "$2" > "$1"; }   # 확인하는 내용이 있는 테스트 파일
say()  { send prompt "$(jq -n --arg s "$SID" --arg p "$1" '{session_id:$s,prompt:$p}')"; }
is()   { if [ "$CODE" = "$2" ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); echo "실패: $1 (기대 $2, 실제 $CODE) $ERR"; fi; }
has()  { if printf '%s' "$ERR" | grep -qE "$2"; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); echo "실패: $1 — 문구: $ERR"; fi; }
failed() { bad 'ctest --test-dir build' "$CTFAIL"; }                    # 테스트가 실패하는 것을 봤다
hasnt(){ if printf '%s' "$ERR" | grep -qE "$2"; then FAIL=$((FAIL+1)); echo "실패: $1 — 문구: $ERR"; else PASS=$((PASS+1)); fi; }

LINK='Undefined symbols for architecture arm64:
  "calc(int)", referenced from: _main in calc_test.o'
NOHDR="$P/tests/calc_test.cpp:1:10: fatal error: 'calc.h' file not found"
TYPO="$P/tests/calc_test.cpp:5:9: error: expected ';' after expression"
BROKEN="$P/src/calc.cpp:5:9: error: expected ';' after expression"
NOSRC='CMake Error at CMakeLists.txt:5 (add_library):
  Cannot find source file: src/calc.cpp'
CTFAIL='50% tests passed, 1 tests failed out of 2'
CTPASS='100% tests passed, 0 tests failed out of 2'

# --- 1. 테스트 없이 새 구현 파일 만들기 ---
new; pre "$P/src/calc.cpp";                                             is "테스트 없는 새 파일은 막는다" 2
has "막을 때 이유와 다음 할 일을 알린다" '이유:'; has "다음 할 일" '다음:.*calc_test\.cpp'
hasnt "어려운 용어를 쓰지 않는다" 'RED|GREEN|\b[TAB][0-9]\b'
new; pre "$P/src/새기능.c";                                              is "한글 이름도 막는다" 2
new; tfile "$P/tests/calc_test.cpp" '#include "calc.h"'; failed; pre "$P/src/calc.cpp"; is "테스트가 있고 실패를 봤으면 통과" 0
new; tfile "$P/src/test_all.cc" '#include <lib/calc.hpp>'; failed; pre "$P/src/calc.cc"; is "이름과 위치가 달라도 include하면 통과" 0
new; tfile "$P/tests/a_test.cpp" '#include "mycalc.h"'; failed; pre "$P/src/calc.cpp"; is "비슷한 이름의 헤더는 인정하지 않는다" 2
new; tfile "$P/src/other.cpp" '#include "calc.h"'; failed; pre "$P/src/calc.cpp"; is "테스트가 아닌 파일의 include는 인정하지 않는다" 2
new; tfile "$P/tests/a_test.cpp" '// #include "calc.h"'; failed; pre "$P/src/calc.cpp"; is "주석 처리된 include는 인정하지 않는다" 2
new; mkdir -p "$P/build"; tfile "$P/build/calc_test.cpp" '#include "calc.h"'; failed; pre "$P/src/calc.cpp"; is "build 폴더는 보지 않는다" 2
new; echo x > "$P/src/calc.cpp"; pre "$P/src/calc.cpp";                 is "이미 있는 파일은 막지 않는다" 0
for f in tests/calc_test.cpp src/calc_test.cc src/CalcTest.cpp include/calc.h src/calc.hpp src/main.cpp README.md tools/a.py; do
  new; pre "$P/$f";                                                     is "$f 는 막지 않는다" 0; done
new; pre "$P/src/latest.cpp";                                           is "latest는 테스트 파일이 아니다" 2
for f in build/tmp.cpp build-asan/a/tmp.cpp cmake-build-debug/tmp.cpp; do new; pre "$P/$f"; is "$f 는 막지 않는다" 0; done
new; pre "$P/newmod/tests/helper.cpp";                                  is "아직 없는 tests 폴더의 파일도 테스트로 본다" 0
new; pre "$P/builder/calc.cpp";                                         is "builder 폴더는 build 폴더가 아니다" 2
new; pre "$P/new/deep/dir/calc.cpp";                                    is "없는 폴더에 만드는 파일도 확인한다" 2
new; mkdir -p "$TMP/else"; pre "$TMP/else/tmp.cpp";                     is "프로젝트 밖 파일은 막지 않는다" 0
new; rm -rf "$P/.git"; pre "$P/src/calc.cpp";                           is "git이 아니어도 막는다" 2

# --- 2. 테스트를 돌리지 않고 끝내기 ---
new; stop;                                                              is "고친 것이 없으면 끝낼 수 있다" 0
new; edit "$P/README.md"; stop;                                         is "문서만 고치면 끝낼 수 있다" 0
new; edit "$TMP/else/tmp.cpp"; stop;                                    is "프로젝트 밖 파일은 세지 않는다" 0
new; edit "$P/src/calc.cpp"; stop;                                      is "돌리지 않고 끝내면 막는다" 2
has "끝낼 때도 다음 할 일을 알린다" '다음:'; stop;                          is "두 번째는 통과한다" 0
edit "$P/src/calc.cpp"; stop;                                           is "다시 고치면 다시 확인한다" 2
new; edit "$P/include/calc.h"; stop;                                    is "헤더를 고쳐도 확인한다" 2
for c in 'ctest --test-dir build' 'cd build && ctest --output-on-failure' 'cmake --build build 2>&1 | tail -3; ctest --test-dir build | tail' \
         'make test' 'make -C build check' 'ninja -C build test' 'cmake --build build --target test' 'bazel test //...' 'meson test -C build' \
         './build/calc_test' 'GTEST_COLOR=1 timeout 60 ./build/unit_tests --gtest_filter=A.*' './run_tests.sh' 'bash tests/run.sh'; do
  new; edit "$P/src/calc.cpp"; ran "$c" 'ok'; stop;                     is "실행으로 인정: $c" 0; done
for c in 'cat tests/calc_test.cpp' 'ls build/calc_test' 'cmake --build build' 'cmake --build build --target calc_test' 'git add tests/calc_test.cpp' 'grep ctest CMakeLists.txt' 'make' 'mkdir -p build/test'; do
  new; edit "$P/src/calc.cpp"; ran "$c" 'ok'; stop;                     is "실행으로 인정하지 않음: $c" 2; done
new; edit "$P/src/calc.cpp"; bad 'ctest --test-dir build' 'Exit code 8
50% tests passed, 1 tests failed out of 2'; stop;                       is "테스트가 실패했어도 돌렸으면 끝낼 수 있다" 0
new; edit "$P/src/calc.cpp"; bad 'cmake --build build && ctest --test-dir build' "Exit code 2
$P/src/calc.cpp:3:5: error: use of undeclared identifier 'x'"; stop;    is "빌드가 깨져 테스트가 돌지 않았으면 막는다" 2
new; edit "$P/src/calc.cpp"; ran 'ctest --test-dir build' 'No tests were found!!!'; stop; is "테스트가 0개면 돌린 것이 아니다" 2
new; ran 'ctest' 'ok'; edit "$P/src/calc.cpp"; stop;                    is "돌린 뒤에 고치면 막는다" 2

# --- 3. 끄고 켜기 ---
new; say 'tdd-guard off'; pre "$P/src/calc.cpp";                        is "끄면 새 파일을 막지 않는다" 0
edit "$P/src/calc.cpp"; stop;                                           is "끄면 끝낼 때도 막지 않는다" 0
say '/tdd-guard on'; pre "$P/src/calc.cpp";                             is "켜면 다시 막는다" 2
new; say 'tdd-guard off 는 무슨 뜻인가요?'; pre "$P/src/calc.cpp";          is "질문만으로는 꺼지지 않는다" 2
new; say '/work-kit:tdd-guard off'; pre "$P/src/calc.cpp";              is "플러그인 이름을 붙여도 끌 수 있다" 0
new; say 'tdd-guard refactor'; [ -z "$(cat "$TMP/out")" ]; CODE=$?;        is "refactor는 받지 않는다" 0
new; say 'tdd-guard off'; new; pre "$P/src/calc.cpp";                   is "다른 세션에는 영향이 없다" 2

# --- 4. 훅 오류 ---
new; send pre 'not json'; [ "$CODE" != 0 ] && [ "$CODE" != 2 ]; CODE=$?; is "입력이 깨져도 작업을 막지 않고 알린다" 0

# --- 5. 빌드 오류와 테스트 실패의 구분에 쓰는 출력 ---
withtest() { new; tfile "$P/tests/calc_test.cpp" '#include "calc.h"'; edit "$P/tests/calc_test.cpp"; }
existing() { withtest; echo x > "$P/src/calc.cpp"; }

# --- 6-1. 확인하는 내용이 없는 빈 테스트는 테스트로 보지 않는다 ---
empty() { new; printf '#include "calc.h"\n%s\n' "$1" > "$P/tests/calc_test.cpp"; edit "$P/tests/calc_test.cpp"; }
empty ''; bad 'cmake --build build' "$NOHDR"; pre "$P/src/calc.cpp";    is "include만 있는 테스트는 막는다" 2
has "비어 있다고 알린다" '확인하는 내용이 없습니다'; has "비었을 때 다음 할 일" '다음:.*calc_test\.cpp.*assert'
empty 'int main() { return 0; }'; bad 'cmake --build build' "$NOHDR"; pre "$P/src/calc.cpp"; is "빈 main만 있는 테스트는 막는다" 2
for t in 'TEST(Calc, Adds) { EXPECT_EQ(calc(1), 1); }' 'TEST_CASE("adds") { REQUIRE(calc(1) == 1); }' 'int main() { assert(calc(1)); }' 'int main() { return calc(1) == 1 ? 0 : 1; }'; do
  empty "$t"; bad 'cmake --build build' "$NOHDR"; pre "$P/src/calc.cpp"; is "내용이 있으면 통과: $t" 0; done
empty ''; tfile "$P/tests/b_test.cpp" '#include "calc.h"'; failed; pre "$P/src/calc.cpp"; is "빈 테스트가 섞여 있어도 하나에 내용이 있으면 통과" 0

# --- 7. 실패를 보기 전에는 새 파일을 만들지 못한다 ---
new; pre "$P/src/calc.cpp";                                             is "테스트가 없으면 막는다" 2
has "테스트가 없다는 안내" '테스트가 아직 없습니다'
withtest; pre "$P/src/calc.cpp";                                        is "실패를 보기 전이면 막는다" 2
has "실패를 보라는 안내" '실패하는 것을 아직'; has "다음 할 일" '다음:'
withtest; bad 'cmake --build build' "$LINK"; pre "$P/src/calc.cpp";      is "구현이 없어 빌드가 깨진 것도 실패" 0
withtest; ran 'cmake --build build 2>&1 | tail -15' "$LINK"; pre "$P/src/calc.cpp"; is "출력을 잘라 종료 코드가 0이어도 알아본다" 0
withtest; bad 'cmake --build build' "$NOHDR"; pre "$P/src/calc.cpp";     is "헤더가 없어 깨진 것도 실패" 0
withtest; bad 'cmake -S . -B build' "$NOSRC"; pre "$P/src/calc.cpp";     is "구현 파일이 없다는 CMake 오류도 실패" 0
withtest; bad 'ctest --test-dir build' "$CTFAIL"; pre "$P/src/calc.cpp"; is "테스트 실패" 0
withtest; ran 'ctest --test-dir build | tail -5' "$CTFAIL"; pre "$P/src/calc.cpp"; is "잘린 출력의 테스트 실패" 0
withtest; ran './build/calc_test; true' '[  FAILED  ] Calc.Adds (0 ms)'; pre "$P/src/calc.cpp"; is "gtest 실패 출력" 0
withtest; bad 'cmake --build build' "$TYPO"; pre "$P/src/calc.cpp";      is "테스트의 오타로 깨진 빌드는 인정하지 않는다" 2
withtest; bad 'cmake --build build' "$BROKEN"; pre "$P/src/calc.cpp";    is "구현 코드가 깨진 빌드는 실패로 본다" 0
withtest; ran 'ctest --test-dir build' "$CTPASS"; pre "$P/src/calc.cpp"; is "통과는 실패가 아니다" 2
withtest; ran 'cat build.log' "$LINK"; pre "$P/src/calc.cpp";            is "빌드 명령이 아니면 보지 않는다" 2
withtest; bad './build/calc_test' '(eval):1: no such file or directory: ./build/calc_test'; pre "$P/src/calc.cpp"; is "실행 파일이 없는 것은 테스트 실패가 아니다" 2
withtest; bad 'ctest' "$CTFAIL"; edit "$P/tests/calc_test.cpp"; pre "$P/src/calc.cpp"; is "실패를 본 뒤 테스트를 고치면 다시 봐야 한다" 2
withtest; bad 'ctest' "$CTFAIL"; ran 'ctest' "$CTPASS"; pre "$P/src/calc.cpp"; is "그 뒤 통과하면 새 실패가 필요하다" 2
existing; pre "$P/src/calc.cpp";                                        is "기존 파일은 막지 않는다" 0
new; edit "$P/src/calc.cpp"; stop;                                      is "돌리지 않고 끝내면 막는다" 2
new; edit "$P/src/calc.cpp"; bad './build/calc_test' 'bash: ./build/calc_test: No such file or directory'; stop; is "실행 파일이 없으면 돌린 것이 아니다" 2

# --- 8-1. 셸 명령으로 파일을 쓰는 경우 ---
IMPL="cat > src/calc.cpp <<'EOF'
#include \"calc.h\"
int calc(int a) { return a > 3 ? a : 3; }
EOF"
new; shpre "$IMPL";                                                     is "셸: 테스트 없이 새 파일을 쓰면 막는다" 2
has "셸: 따로 만들라고 알린다" '따로'
withtest; failed; shpre "$IMPL";                                        is "셸: 테스트가 있고 실패를 봤으면 통과" 0
for c in 'printf "int b;" > src/calc.cpp' 'echo x >> "src/calc.cpp"' 'echo x | tee src/calc.cpp' 'echo x | tee -a src/calc.cpp >/dev/null' \
         "cd src && echo x > calc.cpp" "ls; cd 'src' && echo x > calc.cpp" "echo x > '$P/src/calc.cpp'" 'mkdir -p src; echo x >src/calc.cpp'; do
  new; shpre "$c";                                                      is "셸: 막는다: $c" 2; done
for c in 'cmake --build build 2>&1 | tail' 'cat src/calc.cpp' 'g++ src/calc.cpp -o calc > build.log' 'echo x > src/main.cpp' 'echo x > include/calc.h' 'echo x > tests/calc_test.cpp' 'grep -rn "a > b.c" src' 'echo x > "$OUT/calc.cpp"' 'D=$(mktemp -d) && cd "$D" && echo x > m.cpp' 'cat <<< "x" > notes.md'; do
  new; shpre "$c";                                                      is "셸: 막지 않는다: $c" 0; done
new; echo x > "$P/src/calc.cpp"; shpre 'cd src && echo y > calc.cpp';     is "셸: cd 뒤의 상대 경로도 이미 있는 파일로 알아본다" 0
new; shpre "cat > include/calc.h <<'EOF'
inline bool f(P p, Q q) { return p.n > q.c; }
// cat > src/fake.cpp
EOF";                                                                   is "셸: 파일 본문에 있는 >는 보지 않는다" 0
new; shpre "cat > include/calc.h <<'EOF'
int calc(int);
EOF
$IMPL";                                                                 is "셸: 본문 뒤에 이어지는 쓰기는 본다" 2
new; ran "$IMPL" ''; stop;                                              is "셸: 쓰고 돌리지 않으면 막는다" 2
new; ran "sed -i '' 's/a/b/' src/calc.cpp" ''; stop;                    is "셸: sed로 고치고 돌리지 않으면 막는다" 2
new; ran "perl -pi -e 's|a|b|;' include/calc.h" ''; stop;               is "셸: perl로 고치고 돌리지 않으면 막는다" 2
new; ran "sed -n 1,5p src/calc.cpp" ''; stop;                           is "셸: 읽기만 하면 막지 않는다" 0
for c in "ls src | sed 's#src/##'; find . -iname 'makefile' -o -name 'calc.cpp'" 'sed -n 1p src/calc.cpp | grep -i int' 'sed -n 1p src/calc.cpp; grep -in int src/calc.cpp' "sed -E 's/a -i b/c/' src/calc.cpp"; do
  new; ran "$c" ''; stop;                                               is "셸: 다른 명령의 -i는 고치기로 보지 않는다: $c" 0; done
for c in "sed -E -i '' 's|a;b|c|' src/calc.cpp" "sed -e 's/a/b/' -i.bak src/calc.cpp" 'sed -i "s/\"a\"/b/" src/calc.cpp' "sed --in-place 's/a/b/' src/calc.cpp" "grep -l x src/calc.cpp | xargs sed -i 's/a/b/'" "ls | sed 's/a/b/'; sed -i '' 's/a/b/' src/calc.cpp" "perl -0pi -e 's/a/b/' src/calc.cpp"; do
  new; ran "$c" ''; stop;                                               is "셸: 실제로 고치는 명령은 고친 것으로 본다: $c" 2; done
new; ran "$IMPL
cmake --build build && ctest --test-dir build" "$CTPASS"; stop;         is "셸: 쓰고 이어서 돌렸으면 끝낼 수 있다" 0
new; ran "cat > tests/calc_test.cpp <<'EOF'
#include \"calc.h\"
EOF
cmake --build build; ctest" "$LINK"; tfile "$P/tests/calc_test.cpp" '#include "calc.h"'; shpre "$IMPL"; is "셸: 테스트를 쓰고 이어서 실패를 봤으면 통과" 0
withtest; shpre "$IMPL";                                                is "셸: 실패를 보기 전이면 막는다" 2
withtest; bad ctest "$CTFAIL"; ran "sed -i 's/1/2/' tests/calc_test.cpp" ''; shpre "$IMPL"; is "셸: 테스트를 고치면 실패를 다시 봐야 한다" 2

# --- 9. 대화 시작 안내 ---
new; start; ERR=$OUT; has "시작할 때 등록되어 있다고 알린다" 'tdd-guard가 등록되어'; has "시작할 때 플러그인 스킬을 부르라고 알린다" 'work-kit:tdd-guard\)을 불러'
say 'tdd-guard off'; start; [ -z "$OUT" ]; CODE=$?;                       is "끈 뒤에는 시작 안내를 하지 않는다" 0

# --- 10. 등록, 다시 등록, 제거 ---
S="$P/.claude/settings.local.json"; H="$P/.claude/hooks/tdd-guard.sh"
setup() { ERR=$(bash "$HERE/setup.sh" "$P" "$@" 2>&1); CODE=$?; }
q()     { jq -e "$1" "$S" >/dev/null 2>&1; CODE=$?; }
new; setup status; is "등록 전 상태" 0; has "등록 전 상태 문구" '등록되어 있지 않습니다'; [ ! -e "$P/.claude" ]; CODE=$?; is "상태만 보면 아무것도 만들지 않는다" 0
setup install; is "등록" 0; has "등록 문구" '등록했습니다'; cmp -s "$H" "$HERE/tdd-guard.sh"; CODE=$?; is "훅을 그대로 복사한다" 0
q '.hooks | has("SessionStart") and has("PreToolUse") and has("PostToolUse") and has("PostToolUseFailure") and has("Stop") and has("UserPromptSubmit")'; is "여섯 시점에 등록한다" 0
echo '# 예전 내용' >> "$H"; setup install; is "다시 등록" 0; has "다시 등록 문구" '최신'; cmp -s "$H" "$HERE/tdd-guard.sh"; CODE=$?; is "다시 등록하면 훅을 최신으로 바꾼다" 0
q '[.hooks[][].hooks[]] | length == 6'; is "다시 불러도 중복 등록하지 않는다" 0
setup status; has "등록 후 상태 문구" '등록되어 있습니다'
[ -z "$(git -C "$P" status --porcelain)" ]; CODE=$?; is "git에 새 파일로 나타나지 않는다" 0
CMD=$(jq -r '.hooks.PreToolUse[0].hooks[0].command' "$S")
jq -n --arg f "$P/src/calc.cpp" '{session_id:"r",tool_name:"Write",tool_input:{file_path:$f}}' | sh -c "$CMD" 2>/dev/null; CODE=$?; is "등록된 명령이 실제로 막는다 (경로에 공백 포함)" 2
q '.hooks.PreToolUse[0].matcher == "Edit|Write|Bash"'; is "쓰기 전 확인을 셸 명령에도 등록한다" 0
setup remove; is "제거" 0; [ ! -e "$H" ] && [ ! -e "$S" ]; CODE=$?; is "만든 파일을 모두 지운다" 0
setup remove; is "두 번 제거해도 오류가 아니다" 0
new; mkdir -p "$P/.claude/hooks"; echo mine > "$P/.claude/hooks/other.sh"
BEFORE='{"permissions":{"allow":["Bash(ls:*)"]},"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"my-hook"}]}]}}'
echo "$BEFORE" > "$S"; setup install; q '.permissions.allow[0]=="Bash(ls:*)" and (.hooks.PreToolUse|length==2)'; is "기존 설정과 훅을 남긴다" 0
setup remove; [ "$(jq -cS . "$S")" = "$(echo "$BEFORE" | jq -cS .)" ]; CODE=$?; is "제거하면 원래 설정으로 돌아온다" 0
[ -e "$P/.claude/hooks/other.sh" ]; CODE=$?; is "다른 훅 파일은 지우지 않는다" 0
new; mkdir -p "$P/.claude"; echo '{ 깨진 파일' > "$S"; setup install; is "설정 파일이 깨져 있으면 멈춘다" 1; [ "$(cat "$S")" = '{ 깨진 파일' ] && [ ! -e "$H" ]; CODE=$?; is "깨진 설정을 덮어쓰지 않는다" 0
new; mkdir -p "$P/.claude/hooks"; echo '# 다른 tdd-guard' > "$H"; setup install; is "다른 tdd-guard.sh가 있으면 멈춘다" 1; [ "$(cat "$H")" = '# 다른 tdd-guard' ]; CODE=$?; is "남의 파일을 덮어쓰지 않는다" 0
setup remove; [ -e "$H" ]; CODE=$?; is "남의 파일을 지우지 않는다" 0
for k in unknown default; do new; setup $k; is "없는 값은 거절한다: $k" 1; done; [ ! -e "$P/.claude" ]; CODE=$?; is "거절하면 아무것도 만들지 않는다" 0
new; rm -rf "$P/.git"; setup install; is "git이 아니어도 등록된다" 0
new; mkdir -p "$P/.claude/hooks"; printf '#!/bin/bash\n# tdd-guard 훅 (C/C++). setup.sh가 프로젝트의 .claude/hooks에 복사하고 등록한다.\nMODE=beginner\n' > "$H"
setup install; is "예전 복사본은 새 훅으로 바꾼다" 0; cmp -s "$H" "$HERE/tdd-guard.sh"; CODE=$?; is "예전 복사본을 최신으로 바꾼다" 0
for k in 초보 제거; do new; setup $k; is "한글 입력은 받지 않는다: $k" 1; done

# --- 11. 스킬 ---
grep -nE '(^- |")(안 )?됨|됨\*\*|됨\\' "$HERE/../SKILL.md" "$HERE/tdd-guard.sh" >/dev/null; [ $? = 1 ]; CODE=$?; is "보고 표시는 됨/안 됨이 아니라 PASS/FAIL이다" 0
grep -q '^name: tdd-guard$' "$HERE/../SKILL.md"; CODE=$?; is "스킬 이름은 tdd-guard" 0
for v in install remove status; do grep -q "\`$v\`" "$HERE/../SKILL.md"; CODE=$?; is "스킬이 setup.sh의 $v 을 쓴다" 0; done
grep -niE 'beginner|expert|refactor|MODE=|모드' "$HERE/../SKILL.md" "$HERE/tdd-guard.sh" "$HERE/setup.sh" >/dev/null; [ $? = 1 ]; CODE=$?; is "다른 모드의 흔적이 없다" 0

echo "통과 ${PASS}개, 실패 ${FAIL}개"; [ "$FAIL" = 0 ]
