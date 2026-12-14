#!/usr/bin/env bash
# check_paths.sh 테스트. 사용법: bash check_paths_test.sh
# 테스트마다 임시 레포를 만들어 돌리고, 출력과 exit 코드를 기대값과 비교한다.
set -u
CHECK="$(cd "$(dirname "$0")" && pwd)/check_paths.sh"
T=$(printf '\t')
passed=0; failed=0
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT

g() { git -c user.name=t -c user.email=test@example.com -c protocol.file.allow=always -c init.defaultBranch=main "$@"; }

# 기본 레포: src/api.h, src/core/engine.cc, tools/run.sh
make_repo() {
  r="$TMP_ROOT/${1:-repo.$RANDOM$RANDOM}"
  mkdir -p "$r/src/core" "$r/tools"
  echo a > "$r/src/api.h"; echo b > "$r/src/core/engine.cc"; echo c > "$r/tools/run.sh"
  echo "build/" > "$r/.gitignore"; echo "local.cfg" >> "$r/.gitignore"
  g init -q "$r"; g -C "$r" add -A; g -C "$r" commit -qm init
}

# expect <이름> <기대 exit> <기대 출력> [check_paths.sh 인자…]
expect() {
  name=$1; want_code=$2; want=$3; shift 3
  got=$(bash "$CHECK" "$@" 2>"$TMP_ROOT/err"); code=$?
  if [ "$got" = "$want" ] && [ "$code" = "$want_code" ] && { [ "$want_code" = 2 ] || [ ! -s "$TMP_ROOT/err" ]; }; then
    passed=$((passed+1)); echo "PASS $name"
  else
    failed=$((failed+1)); echo "FAIL $name (exit $code, 기대 $want_code)"
    diff <(printf '%s\n' "$want") <(printf '%s\n' "$got") | sed 's/^/    /'; sed 's/^/    stderr: /' "$TMP_ROOT/err"
  fi
}

make_repo; echo '`src/api.h`와 `src/core/`, `tools`는 `src/core` 옆에 있다.' > "$r/CLAUDE.md"
expect test_existing_paths_pass 0 "TOTAL${T}2" "$r"   # src/core/와 src/core는 같은 경로, tools는 경로인지 알 수 없어 제외

make_repo; printf '첫 줄\n`src/gone.h`\n' > "$r/CLAUDE.md"
expect test_missing_path 1 "MISSING${T}CLAUDE.md:2${T}src/gone.h${T}
TOTAL${T}1" "$r"

make_repo; echo '`src/engine.cc`' > "$r/CLAUDE.md"
expect test_moved_file_reports_candidate 1 "MISSING${T}CLAUDE.md:1${T}src/engine.cc${T}src/core/engine.cc
TOTAL${T}1" "$r"

make_repo; echo '`engine.cc`, `gone.cc`' > "$r/CLAUDE.md"
expect test_bare_name_found_anywhere 1 "MISSING${T}CLAUDE.md:1${T}gone.cc${T}
TOTAL${T}2" "$r"

make_repo; echo '`os.path`, `method.compare`, `1.2.3`, `v2.0`, `.cc`' > "$r/CLAUDE.md"
expect test_unknown_extension_is_not_a_file 0 "TOTAL${T}0" "$r"

make_repo; echo '`core/engine.cc`, `../tools/run.sh`, `./api.h`' > "$r/src/CLAUDE.md"
expect test_relative_to_doc_folder 0 "TOTAL${T}3" "$r"

make_repo; echo '[a](api.h) [b](../tools/run.sh#L3) [c](src/api.h) [d](https://x.io/a.h) [e](#절) [f](mailto:test@example.com)' > "$r/src/CLAUDE.md"
expect test_links_resolve_from_doc_folder_only 1 "MISSING${T}src/CLAUDE.md:1${T}src/api.h${T}src/api.h
TOTAL${T}3" "$r"

make_repo; echo '`build/out.a`, `build`, `tools/local.cfg`' > "$r/CLAUDE.md"
expect test_ignored_paths 0 "IGNORED${T}CLAUDE.md:1${T}build/out.a${T}
IGNORED${T}CLAUDE.md:1${T}tools/local.cfg${T}
TOTAL${T}2" "$r"

make_repo; mkdir "$r/build"; echo x > "$r/build/out.a"; echo '`build/`, `build/out.a`' > "$r/CLAUDE.md"
expect test_ignored_even_if_present_locally 0 "IGNORED${T}CLAUDE.md:1${T}build/${T}
IGNORED${T}CLAUDE.md:1${T}build/out.a${T}
TOTAL${T}2" "$r"

make_repo; echo '`src/*.h`, `src/**/engine.cc`, `src/*/engine.cc`, `*.sh`, `src/*.py`, `src/**`' > "$r/CLAUDE.md"
expect test_globs 1 "MISSING${T}CLAUDE.md:1${T}src/*.py${T}
TOTAL${T}6" "$r"

make_repo; echo '`https://x.io/a/b`, `src/<이름>.h`, `$HOME/x`, `${A}/b`, `make -C src/none`, `--out=a/b`, `-Ia/b`, `~/x/y`, `/usr/lib/x`, `@org/pkg`, `a/b()`, `src/{a,b}.h`' > "$r/CLAUDE.md"
expect test_non_paths_are_skipped 0 "TOTAL${T}0" "$r"

make_repo; printf '```bash\ncat `src/none.h`\n[x](none.md)\n```\n~~~\n`src/none2.h`\n~~~\n`src/api.h`\n' > "$r/CLAUDE.md"
expect test_code_blocks_are_skipped 0 "TOTAL${T}1" "$r"

make_repo; printf '1. ```sh\n   cat `src/in1.h`\n   ```\n- ~~~\n  `src/in2.h`\n  ~~~\n```make smoke```\n> ```\n> `src/in3.h`\n> ```\n````\n```\n`src/in4.h`\n````\n`src/gone.h`\n' > "$r/CLAUDE.md"
expect test_fences_in_lists_quotes_and_one_line 1 "MISSING${T}CLAUDE.md:15${T}src/gone.h${T}
TOTAL${T}1" "$r"

make_repo; echo 'CLAUDE.md' >> "$r/.gitignore"; echo '`src/gone.h`, [src](src/CLAUDE.md)' > "$r/CLAUDE.md"; echo '`src/api.h`' > "$r/src/CLAUDE.md"; mkdir -p "$r/build/x"; echo '`src/none.h`' > "$r/build/x/CLAUDE.md"
expect test_ignored_docs_are_checked_but_not_ignored_folders 1 "MISSING${T}CLAUDE.md:1${T}src/gone.h${T}
TOTAL${T}3" "$r"

make_repo; echo '[`src/api.h`](src/api.h)' > "$r/src/CLAUDE.md"
expect test_broken_link_is_not_hidden_by_same_inline_path 1 "MISSING${T}src/CLAUDE.md:1${T}src/api.h${T}src/api.h
TOTAL${T}2" "$r"

make_repo; ln -s src "$r/inc"; echo '`inc/api.h`, `inc`, `inc/gone.h`' > "$r/CLAUDE.md"
expect test_symlinked_folder 1 "MISSING${T}CLAUDE.md:1${T}inc/gone.h${T}
TOTAL${T}2" "$r"

make_repo; echo '`src/api.h`' > "$r/CLAUDE.md"
expect test_empty_submodule_argument_is_ignored 0 "TOTAL${T}1" "$r" ""
expect test_unknown_submodule_argument_stops 2 "" "$r" libs/typo

make_repo "한글 폴더 레포"; mkdir "$r/문서 모음"; echo x > "$r/문서 모음/안내.md"; mkdir "$r/도구"; echo x > "$r/도구/실행.sh"
echo '`도구/실행.sh`, [안내](<문서 모음/안내.md>), [안내](문서%20모음/안내.md), `도구/없음.sh`' > "$r/CLAUDE.md"; cp "$r/CLAUDE.md" "$r/문서 모음/CLAUDE.md"
expect test_korean_and_spaces 1 "MISSING${T}CLAUDE.md:1${T}도구/없음.sh${T}
MISSING${T}문서 모음/CLAUDE.md:1${T}도구/없음.sh${T}
MISSING${T}문서 모음/CLAUDE.md:1${T}문서 모음/안내.md${T}문서 모음/안내.md
TOTAL${T}6" "$r"

make_repo; echo '`src/API.h`' > "$r/CLAUDE.md"
expect test_case_mismatch 1 "MISSING${T}CLAUDE.md:1${T}src/API.h${T}
TOTAL${T}1" "$r"

make_repo; echo '`src/api.h:12`, `src/api.h:12-20`, `src/api.h`' > "$r/CLAUDE.md"
expect test_line_suffix_and_duplicates 0 "TOTAL${T}1" "$r"

make_repo; echo new > "$r/src/new.h"; echo '`src/new.h`' > "$r/CLAUDE.md"
expect test_untracked_file_counts_as_present 0 "TOTAL${T}1" "$r"

make_repo; g -C "$r" rm -q --cached tools/run.sh; rm "$r/tools/run.sh"; rm "$r/src/api.h"; echo '`tools/run.sh`, `src/api.h`' > "$r/CLAUDE.md"
expect test_deleted_but_uncommitted_is_missing 1 "MISSING${T}CLAUDE.md:1${T}src/api.h${T}
MISSING${T}CLAUDE.md:1${T}tools/run.sh${T}
TOTAL${T}2" "$r"

# 서브모듈: own(직접 관리)과 ext(외부)
make_sub() {
  s="$TMP_ROOT/up.$RANDOM$RANDOM"; mkdir -p "$s/include"; echo x > "$s/include/lib.h"
  echo '`include/lib.h`, `src/api.h`, `include/none.h`' > "$s/CLAUDE.md"
  g init -q "$s"; g -C "$s" add -A; g -C "$s" commit -qm init
}
make_repo; make_sub
g -C "$r" submodule --quiet add "$s" libs/own 2>/dev/null; g -C "$r" submodule --quiet add "$s" libs/ext 2>/dev/null; g -C "$r" commit -qm sub
echo '`libs/ext/include/lib.h`, `libs/ext/include/none.h`, `libs/own`, `lib.h`' > "$r/CLAUDE.md"
expect test_submodule_docs_excluded_by_default 1 "MISSING${T}CLAUDE.md:1${T}libs/ext/include/none.h${T}
TOTAL${T}4" "$r"
expect test_own_submodule_docs_use_both_bases 1 "MISSING${T}CLAUDE.md:1${T}libs/ext/include/none.h${T}
MISSING${T}libs/own/CLAUDE.md:1${T}include/none.h${T}
TOTAL${T}7" "$r" libs/own/

g clone -q "$r" "$TMP_ROOT/noinit" 2>/dev/null; echo '`libs/ext/include/lib.h`, `libs/ext`, `src/api.h`' > "$TMP_ROOT/noinit/CLAUDE.md"
expect test_uninitialized_submodule_is_not_counted 0 "TOTAL${T}2" "$TMP_ROOT/noinit"

make_repo; rm -rf "$r/.git"; echo '`src/api.h`, `src/none.h`' > "$r/CLAUDE.md"
expect test_not_a_git_repo 1 "MISSING${T}CLAUDE.md:1${T}src/none.h${T}
TOTAL${T}2" "$r"

make_repo
expect test_no_docs 0 "TOTAL${T}0" "$r"
expect test_missing_root 2 "" "$TMP_ROOT/none"

make_repo; echo '`src/none.h`' > "$r/CLAUDE.md"
( cd "$r" && bash "$CHECK" >/dev/null 2>&1 ); [ $? = 1 ] && { passed=$((passed+1)); echo "PASS test_default_root_is_current_folder"; } || { failed=$((failed+1)); echo "FAIL test_default_root_is_current_folder"; }

echo "---"; echo "통과 $passed, 실패 $failed"
[ "$failed" = 0 ]
