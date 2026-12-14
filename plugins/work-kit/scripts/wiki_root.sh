#!/usr/bin/env bash
# 설정된 위키 경로의 상태를 알려 준다. 아무것도 만들거나 바꾸지 않는다.
# 사용법: bash wiki_root.sh '<wiki_path 설정값>'
#         (작은따옴표로 감싼다. 미설정이면 ${user_config...} 글자가 그대로 오는데 큰따옴표면 bash가 오류를 낸다.)
# 출력: "상태<TAB>절대 경로" 한 줄
#   UNSET    설정되지 않았거나 절대 경로(~/ 포함)가 아님. 둘째 열은 받은 값
#   NESTED   다른 git 저장소 안의 하위 폴더 (아직 없는 폴더면 만들었을 때 그렇게 됨)
#   EMPTY    폴더가 없거나 비어 있음
#   NO_WIKI  파일은 있는데 wiki/index.md가 없고, git 저장소가 아님
#   OTHER_REPO  파일은 있는데 wiki/index.md가 없고, 이미 git 저장소임 (프로젝트 저장소일 수 있음)
#   NO_GIT   wiki/index.md는 있는데 git 저장소가 아님
#   READY    wiki/index.md가 있고 git 저장소의 루트임
set -u
root=${1:-}

result() { printf '%s\t%s\n' "$1" "$root"; exit 0; }

case $root in "~" | "~/"*) root=$HOME${root#"~"} ;; esac
case $root in /*) ;; *) result UNSET ;; esac
[ "$root" = / ] || root=${root%/}

# 아직 없는 폴더는 가장 가까운 상위 폴더로 저장소 안인지 본다.
dir=$root
while [ ! -d "$dir" ]; do dir=$(dirname "$dir"); done

# --show-cdup은 저장소 루트에서만 빈 값이다. 경로를 비교하지 않으므로 심볼릭 링크에도 맞다.
in_repo=no
if up=$(git -C "$dir" rev-parse --show-cdup 2>/dev/null); then
  in_repo=yes
  if [ -n "$up" ] || [ "$dir" != "$root" ]; then result NESTED; fi
fi

if [ ! -f "$root/wiki/index.md" ]; then
  if [ "$dir" != "$root" ] || [ -z "$(ls -A "$root" | grep -vxF -e .DS_Store -e .git)" ]; then
    result EMPTY
  fi
  [ "$in_repo" = yes ] && result OTHER_REPO
  result NO_WIKI
fi
[ "$in_repo" = yes ] || result NO_GIT
result READY
