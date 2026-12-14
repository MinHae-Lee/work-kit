#!/usr/bin/env bash
# wiki_root.sh 테스트. 사용법: bash wiki_root_test.sh
set -u
SCRIPT="$(cd "$(dirname "$0")" && pwd)/wiki_root.sh"
TAB=$(printf '\t')
failed=0
TMP_ROOT=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$TMP_ROOT"' EXIT
cd "$TMP_ROOT" || exit 1

new_dir() { mktemp -d "$TMP_ROOT/d.XXXXXX"; }
add_index() { mkdir -p "$1/wiki" && echo "# Index" > "$1/wiki/index.md"; }

# expect 이름 인자 기대_상태 기대_둘째_열
expect() {
  got=$(bash "$SCRIPT" "$2" 2>&1); code=$?
  if [ "$got" = "$3$TAB$4" ] && [ "$code" = 0 ]; then
    echo "PASS $1"
  else
    echo "FAIL $1 (exit $code)"
    echo "    기대: $3$TAB$4"
    echo "    실제: $got"
    failed=1
  fi
}

test_empty_value() { expect test_empty_value "" UNSET ""; }

test_unsubstituted_value() {
  expect test_unsubstituted_value '${user_config.wiki_path}' UNSET '${user_config.wiki_path}'
}

test_relative_path_is_unset() {
  # 실행한 폴더에 같은 이름의 위키가 있어도 쓰지 않는다.
  add_index "$TMP_ROOT/rel"; git init -q "$TMP_ROOT/rel"
  expect test_relative_path_is_unset "rel" UNSET "rel"
}

test_missing() { d=$(new_dir); expect test_missing "$d/a/b" EMPTY "$d/a/b"; }

test_missing_inside_other_repo() {
  d=$(new_dir); git init -q "$d"
  expect test_missing_inside_other_repo "$d/a/b" NESTED "$d/a/b"
}

test_empty_dir() {
  d=$(new_dir)
  expect test_empty_dir "$d" EMPTY "$d"
  touch "$d/.DS_Store"
  expect test_empty_dir_with_ds_store "$d" EMPTY "$d"
}

test_empty_git_repo() { d=$(new_dir); git init -q "$d"; expect test_empty_git_repo "$d" EMPTY "$d"; }

test_files_without_index() {
  d=$(new_dir); echo x > "$d/note.md"
  expect test_files_without_index "$d" NO_WIKI "$d"
}

test_wiki_folder_without_index() {
  d=$(new_dir); mkdir -p "$d/wiki/sources"; echo x > "$d/wiki/sources/a.md"
  expect test_wiki_folder_without_index "$d" NO_WIKI "$d"
}

test_names_ending_with_git_are_files() {
  # ".git"의 점이 아무 글자와 맞으면 egit만 든 폴더를 비었다고 잘못 본다.
  d=$(new_dir); mkdir "$d/egit"
  expect test_names_ending_with_git_are_files "$d" NO_WIKI "$d"
}

test_project_repo_root() {
  d=$(new_dir); git init -q "$d"; echo x > "$d/main.c"
  expect test_project_repo_root "$d" OTHER_REPO "$d"
}

test_nested() {
  d=$(new_dir); git init -q "$d"; add_index "$d/sub"
  expect test_nested "$d/sub" NESTED "$d/sub"
}

test_no_git() { d=$(new_dir); add_index "$d"; expect test_no_git "$d" NO_GIT "$d"; }

test_ready() {
  d=$(new_dir); add_index "$d"; git init -q "$d"
  expect test_ready "$d" READY "$d"
  expect test_ready_trailing_slash "$d/" READY "$d"
}

test_space_and_korean_path() {
  d="$(new_dir)/내 위키"; add_index "$d"; git init -q "$d"
  expect test_space_and_korean_path "$d" READY "$d"
}

test_tilde_path() {
  h=$(new_dir); add_index "$h/내 위키"; git init -q "$h/내 위키"
  HOME=$h expect test_tilde_path '~/내 위키' READY "$h/내 위키"
}

test_symlink_root() {
  d=$(new_dir); add_index "$d"; git init -q "$d"
  ln -s "$d" "$TMP_ROOT/link"
  expect test_symlink_root "$TMP_ROOT/link" READY "$TMP_ROOT/link"
}

test_empty_value
test_unsubstituted_value
test_relative_path_is_unset
test_missing
test_missing_inside_other_repo
test_empty_dir
test_empty_git_repo
test_files_without_index
test_wiki_folder_without_index
test_names_ending_with_git_are_files
test_project_repo_root
test_nested
test_no_git
test_ready
test_space_and_korean_path
test_tilde_path
test_symlink_root

exit $failed
