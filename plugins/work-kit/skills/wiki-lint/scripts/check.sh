#!/usr/bin/env bash
# 위키의 기계적으로 확인할 수 있는 문제를 찾는다.
# 사용법: bash check.sh [보관함_루트=.]
# 출력: 문제마다 "CODE<TAB>대상" 한 줄. 문제가 있으면 exit 1, 없으면 출력 없이 exit 0.
#       루트에 wiki/가 없으면 stderr에 안내하고 exit 2.
#   BROKEN_LINK       링크 대상          (페이지와 index.md의 링크. log.md는 기록이라 제외. 코드 블록·인라인 코드 안은 링크가 아님)
#   NOT_IN_INDEX      폴더/이름
#   NO_FRONTMATTER    wiki 기준 경로
#   NO_TYPE           wiki 기준 경로
#   NO_SOURCES        wiki 기준 경로     (wiki/sources/ 밖의 페이지만)
#   ORPHAN            폴더/이름          (index·log·자기 자신 말고는 링크하는 페이지가 없음. sources/는 제외)
#   RAW_MODIFIED      raw 경로           (마지막 커밋 이후 바뀌거나 지워진 raw)
#   RAW_NOT_INGESTED  raw 경로           (wiki/sources/ 어디에도 경로가 없는 raw .md)
# 페이지는 wiki/<폴더>/ 아래 .md 파일이다. bash 3.2(macOS 기본)에서 돈다.
set -u
cd "${1:-.}" || exit 2
[ -d wiki ] || { echo "wiki/ 폴더가 없다: $PWD (보관함 루트에서 실행하거나 루트를 인자로 준다)" >&2; exit 2; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
: > "$tmp/out"

report() { printf '%s\t%s\n' "$1" "$2" >> "$tmp/out"; }

# 맥에서 만든 한글 파일 이름은 NFD(자모 분리)일 수 있다. 비교 전에 모두 NFC로 맞춘다.
# (macOS iconv의 UTF-8-MAC은 이모지 같은 4바이트 문자에서 멈추므로 perl을 쓴다.)
nfc() { perl -CSD -MUnicode::Normalize -pe '$_ = NFC($_)'; }

# [[대상|별칭]], [[대상#제목]], 표 안의 [[대상\|별칭]]에서 대상만 뽑는다.
# ``` 또는 ~~~ 코드 블록과 `인라인 코드` 안의 [[...]]는 링크가 아니므로 먼저 지운다.
links_of() {
  awk '/^[ \t]*(```|~~~)/ { code = !code; next } !code' "$1" \
    | sed 's/`[^`]*`//g' \
    | grep -o '\[\[[^]]*\]\]' \
    | sed -e 's/^\[\[//' -e 's/\]\]$//' -e 's/|.*//' -e 's/\\$//' -e 's/#.*//' \
    | nfc | grep -v '^$'
}

find wiki -mindepth 2 -type f -name '*.md' | nfc | sort > "$tmp/pages"

# 페이지 링크: "출발 페이지<TAB>대상"
while IFS= read -r p; do
  id=${p#wiki/}; id=${id%.md}
  links_of "$p" | while IFS= read -r t; do printf '%s\t%s\n' "$id" "$t"; done
done < "$tmp/pages" > "$tmp/links"

: > "$tmp/index_links"
[ -f wiki/index.md ] && links_of wiki/index.md > "$tmp/index_links"

# BROKEN_LINK: wiki/<t>.md → <루트>/<t>.md → <루트>/<t> 순서로 찾는다.
{ cut -f2 "$tmp/links"; cat "$tmp/index_links"; } | sort -u | while IFS= read -r t; do
  [ -e "wiki/$t.md" ] || [ -e "$t.md" ] || [ -e "$t" ] || report BROKEN_LINK "$t"
done

while IFS= read -r p; do
  rel=${p#wiki/}; id=${rel%.md}
  fm=$(awk 'NR == 1 { if ($0 != "---") exit; next } $0 == "---" { exit } { print }' "$p")
  [ "$(head -n 1 "$p")" = "---" ] || report NO_FRONTMATTER "$rel"
  printf '%s\n' "$fm" | grep -q '^type: *[^ ]' || report NO_TYPE "$rel"
  grep -Fxq "$id" "$tmp/index_links" || report NOT_IN_INDEX "$id"
  case $rel in
    sources/*) ;;
    *)
      printf '%s\n' "$fm" | grep -q '^sources:' || report NO_SOURCES "$rel"
      awk -F '\t' -v id="$id" '$1 != id && $2 == id { found = 1 } END { exit !found }' "$tmp/links" \
        || report ORPHAN "$id"
      ;;
  esac
done < "$tmp/pages"

# RAW_MODIFIED: 저장소가 아니거나 커밋이 없으면 건너뛴다.
if git rev-parse --verify -q HEAD >/dev/null 2>&1; then
  git -c core.quotepath=false diff --relative --name-only --diff-filter=MD HEAD -- raw/ \
    | nfc | while IFS= read -r f; do report RAW_MODIFIED "$f"; done
fi

if [ -d raw ]; then
  find wiki/sources -type f -name '*.md' -exec cat {} + 2>/dev/null | nfc > "$tmp/sources_text"
  find raw -type f -name '*.md' | nfc | sort | while IFS= read -r r; do
    grep -Fq "$r" "$tmp/sources_text" || report RAW_NOT_INGESTED "$r"
  done
fi

[ -s "$tmp/out" ] || exit 0
sort -u "$tmp/out"
exit 1
