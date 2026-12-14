#!/usr/bin/env bash
# check.sh 테스트. 사용법: bash check_test.sh
# 테스트마다 임시 보관함을 만들어 check.sh를 돌리고, 출력 줄 집합·exit 코드·stderr를 기대값과 비교한다.
set -u
CHECK="$(cd "$(dirname "$0")" && pwd)/check.sh"
TAB=$(printf '\t')
failed=0
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT

# 정상 보관함: 서로 링크한 concept 2장(index 등록, frontmatter 있음), source 1장, ingest된 raw 1개
make_vault() {
  v=$(mktemp -d "$TMP_ROOT/vault.XXXXXX")
  mkdir -p "$v/wiki/sources" "$v/wiki/concepts" "$v/wiki/patterns" "$v/raw"
  echo "원본" > "$v/raw/s.md"
  cat > "$v/wiki/sources/2026-12-01-S.md" <<'EOF'
---
type: source
created: 2026-12-01
updated: 2026-12-01
raw: "[[raw/s.md]]"
date: 2026-12-01
origin: 업무
tags: []
---
요약
EOF
  for pair in "A B" "B A"; do
    set -- $pair
    cat > "$v/wiki/concepts/$1.md" <<EOF
---
type: concept
created: 2026-12-01
updated: 2026-12-01
sources:
  - "[[sources/2026-12-01-S]]"
tags: []
---
[[concepts/$2]] 참고
EOF
  done
  cat > "$v/wiki/index.md" <<'EOF'
# Index
## Concepts
- [[concepts/A]] — A
- [[concepts/B]] — B
## Sources
- [[sources/2026-12-01-S]] — S
EOF
  echo "# Log" > "$v/wiki/log.md"
  echo "$v"
}

git_commit_all() {
  git -C "$1" add -A
  git -C "$1" -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false commit -q --no-verify -m init
}

# expect 이름 보관함 기대_exit [기대_줄...]
expect() {
  name=$1 v=$2 want_code=$3
  shift 3
  bash "$CHECK" "$v" >"$v.out" 2>"$v.err"
  code=$?
  got=$(sort "$v.out")
  want=$(for l in "$@"; do printf '%s\n' "$l"; done | sed '/^$/d' | sort)
  err=$(cat "$v.err"); rm -f "$v.out" "$v.err"
  if [ "$got" = "$want" ] && [ "$code" = "$want_code" ] && [ -z "$err" ]; then
    echo "PASS $name"
  else
    echo "FAIL $name (exit $code, 기대 $want_code)"
    diff <(printf '%s\n' "$want") <(printf '%s\n' "$got") | sed 's/^/    /'
    [ -n "$err" ] && echo "    stderr: $err"
    failed=1
  fi
}

test_clean_vault() {
  v=$(make_vault)
  expect test_clean_vault "$v" 0
}

test_broken_link() {
  v=$(make_vault)
  echo "[[concepts/없음]]" >> "$v/wiki/concepts/A.md"
  expect test_broken_link "$v" 1 "BROKEN_LINK${TAB}concepts/없음"
}

test_index_broken_link() {
  v=$(make_vault)
  echo "- [[patterns/지운-페이지]] — 지움" >> "$v/wiki/index.md"
  expect test_index_broken_link "$v" 1 "BROKEN_LINK${TAB}patterns/지운-페이지"
}

test_alias_and_heading_links_resolve() {
  v=$(make_vault)
  printf '%s\n' "[[concepts/B|비]]" "[[concepts/B#절]]" "| [[concepts/B\|표 안]] |" >> "$v/wiki/concepts/A.md"
  expect test_alias_and_heading_links_resolve "$v" 0
}

test_page_defects() {
  v=$(make_vault)
  echo "내용" > "$v/wiki/patterns/P.md"
  expect test_page_defects "$v" 1 \
    "NO_FRONTMATTER${TAB}patterns/P.md" \
    "NO_TYPE${TAB}patterns/P.md" \
    "NO_SOURCES${TAB}patterns/P.md" \
    "ORPHAN${TAB}patterns/P" \
    "NOT_IN_INDEX${TAB}patterns/P"
}

test_source_page_needs_no_sources() {
  v=$(make_vault)
  echo "원본2" > "$v/raw/t.md"
  sed -e 's#raw/s.md#raw/t.md#' "$v/wiki/sources/2026-12-01-S.md" > "$v/wiki/sources/2026-12-02-T.md"
  echo "[[sources/2026-12-02-T]]" >> "$v/wiki/concepts/B.md"
  echo "- [[sources/2026-12-02-T]] — T" >> "$v/wiki/index.md"
  grep -q '^sources:' "$v/wiki/sources/2026-12-02-T.md" && { echo "FAIL test_source_page_needs_no_sources (준비 오류)"; failed=1; return; }
  expect test_source_page_needs_no_sources "$v" 0
}

test_raw_not_ingested() {
  v=$(make_vault)
  echo "새 원본" > "$v/raw/t.md"
  expect test_raw_not_ingested "$v" 1 "RAW_NOT_INGESTED${TAB}raw/t.md"
}

test_raw_nfd_filename_ingested() {
  v=$(make_vault)
  # 맥 Finder가 흔히 만드는 NFD(자모 분리) 이름 "한글.md". source 페이지에는 NFC로 적는다.
  echo "원본" > "$v/raw/$(printf '\xe1\x84\x92\xe1\x85\xa1\xe1\x86\xab\xe1\x84\x80\xe1\x85\xb3\xe1\x86\xaf').md"
  echo "원본2: [[raw/한글.md]]" >> "$v/wiki/sources/2026-12-01-S.md"
  expect test_raw_nfd_filename_ingested "$v" 0
}

test_raw_modified() {
  v=$(make_vault)
  git init -q "$v" && git_commit_all "$v"
  echo "고침" >> "$v/raw/s.md"
  expect test_raw_modified "$v" 1 "RAW_MODIFIED${TAB}raw/s.md"
}

test_no_commits_yet() {
  v=$(make_vault)
  git init -q "$v"
  expect test_no_commits_yet "$v" 0
}

test_emoji_in_source_page() {
  v=$(make_vault)
  # 4바이트 문자(이모지)가 raw 경로보다 앞에 있어도 경로를 찾아야 한다.
  sed -e 's/^type: source$/type: source\
title: 🚀 상태 🔴 → 🟢/' "$v/wiki/sources/2026-12-01-S.md" > "$v/s.tmp" && mv "$v/s.tmp" "$v/wiki/sources/2026-12-01-S.md"
  grep -q '🚀' "$v/wiki/sources/2026-12-01-S.md" || { echo "FAIL test_emoji_in_source_page (준비 오류)"; failed=1; return; }
  expect test_emoji_in_source_page "$v" 0
}

test_code_is_not_a_link() {
  v=$(make_vault)
  cat >> "$v/wiki/concepts/A.md" <<'EOF'
```cpp
[[nodiscard]] int f();
```
~~~bash
if [[ -f x ]]; then :; fi
~~~
링크 형식은 `[[concepts/제목]]`이다.
EOF
  expect test_code_is_not_a_link "$v" 0
}

test_source_page_is_never_orphan() {
  v=$(make_vault)
  echo "원본2" > "$v/raw/t.md"
  sed -e 's#raw/s.md#raw/t.md#' "$v/wiki/sources/2026-12-01-S.md" > "$v/wiki/sources/2026-12-02-T.md"
  echo "- [[sources/2026-12-02-T]] — T" >> "$v/wiki/index.md"
  expect test_source_page_is_never_orphan "$v" 0
}

test_raw_deleted() {
  v=$(make_vault)
  git init -q "$v" && git_commit_all "$v"
  rm "$v/raw/s.md"
  expect test_raw_deleted "$v" 1 "RAW_MODIFIED${TAB}raw/s.md" "BROKEN_LINK${TAB}raw/s.md"
}

test_not_a_vault() {
  d=$(mktemp -d "$TMP_ROOT/empty.XXXXXX")
  bash "$CHECK" "$d" >"$d.out" 2>"$d.err"
  code=$?
  if [ "$code" = 2 ] && [ ! -s "$d.out" ] && [ -s "$d.err" ]; then
    echo "PASS test_not_a_vault"
  else
    echo "FAIL test_not_a_vault (exit $code, 기대 2, stdout 비어 있고 stderr에 안내)"
    failed=1
  fi
}

test_clean_vault
test_broken_link
test_index_broken_link
test_alias_and_heading_links_resolve
test_page_defects
test_source_page_needs_no_sources
test_raw_not_ingested
test_raw_nfd_filename_ingested
test_raw_modified
test_no_commits_yet
test_emoji_in_source_page
test_code_is_not_a_link
test_source_page_is_never_orphan
test_raw_deleted
test_not_a_vault

exit $failed
