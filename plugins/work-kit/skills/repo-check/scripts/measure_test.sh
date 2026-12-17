#!/usr/bin/env bash
# measure.py 시험. 사용: bash measure_test.sh   (python3 3.8 이상, git)
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
M="$HERE/measure.py"; TPL="$HERE/../assets/dashboard.html"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); }
no() { fail=$((fail+1)); echo "FAIL: $1"; }
q() { python3 -c "import json,sys;d=json.load(open(sys.argv[1]));$2" "$1"; }   # q <json> <파이썬 식 출력>
gc() { git -c user.name=t -c user.email=t@example.com commit -qm "$1"; }

# --- 여러 모듈 레포: 모듈 판정, A1 A2 B4 E1 E3 F1 F2 ---
R="$T/모듈 레포"; mkdir -p "$R"/{api,worker,scripts,docs,bin,packages/a,packages/b}; cd "$R"; git init -q
echo 'package api' > api/order.go
echo 'STATES = ["a"]' > worker/states.py
printf '#!/bin/sh\necho ok\n' > scripts/check.sh
echo '# 설계' > docs/design.md
printf '\0\1\2' > bin/tool.bin
echo 'x' > packages/a/a.txt; echo 'y' > packages/b/b.txt
printf 'check:\n\tbash scripts/check.sh\n' > Makefile
cat > CLAUDE.md <<'EOF'
# 루트
- [api](api/CLAUDE.md)
- 확인: `make check`, `make nope`
- 주문: `api/order.go`, 장바구니: `web/cart.ts`
EOF
printf '# api\n맞닿은 곳: `worker/states.py`\n' > api/CLAUDE.md
printf '# a\n' > packages/a/CLAUDE.md
git add -A; gc init
echo '// 바뀜' >> api/order.go; git add -A; gc change
python3 "$M" measure "$R" --out "$T/m.json" >/dev/null || no "measure 실행"
[ "$(q "$T/m.json" "print(' '.join(m['path'] for m in d['modules'] if not m['excluded']))")" = ". api packages/a packages/b scripts worker" ] && ok || no "모듈 목록: $(q "$T/m.json" "print([(m['path'],m['excluded']) for m in d['modules']])")"
[ "$(q "$T/m.json" "print(sorted(m['path'] for m in d['modules'] if m['excluded']))")" = "['bin', 'docs']" ] && ok || no "자동 제외(bin 바이너리, docs 문서)"
it() { q "$T/m.json" "i={x['id']:x for x in d['items']}['$1'];print('%s/%s %s'%(i['num'],i['den'],i['status']))"; }
[ "$(it A1)" = "3/6 ok" ] && ok || no "A1 $(it A1)"
[ "$(it A2)" = "1/2 ok" ] && ok || no "A2 $(it A2)"
[ "$(it B4)" = "1/2 ok" ] && ok || no "B4 $(it B4)"
[ "$(it E1)" = "3/4 ok" ] && ok || no "E1 $(it E1)"
[ "$(it E3)" = "1/2 ok" ] && ok || no "E3 $(it E3)"
[ "$(it F1)" = "2/3 ok" ] && ok || no "F1(api 문서 뒤 코드 변경) $(it F1)"
[ "$(it F2)" = "0/1 ok" ] && ok || no "F2 $(it F2)"
[ "$(it C)" = "None/None unchecked" ] && ok || no "판단 항목은 빈칸"
# 같은 상태에서 다시 재면 같은 값
python3 "$M" measure "$R" --out "$T/m2.json" >/dev/null
[ "$(q "$T/m.json" "print(json.dumps(d['items']))")" = "$(q "$T/m2.json" "print(json.dumps(d['items']))")" ] && ok || no "재측정 값이 다름"
# --exclude, --include
python3 "$M" measure "$R" --out "$T/x.json" --exclude "worker=외부 코드" --include bin >/dev/null
[ "$(q "$T/x.json" "print([(m['path'],m['excluded']) for m in d['modules'] if m['path'] in ('worker','bin')])")" = "[('bin', None), ('worker', '외부 코드')]" ] && ok || no "--exclude/--include"
# --not-path는 분모에서 뺀다
python3 "$M" measure "$R" --out "$T/n.json" --not-path web/cart.ts >/dev/null
[ "$(q "$T/n.json" "i={x['id']:x for x in d['items']}['E1'];print(i['num'],i['den'])")" = "3 3" ] && ok || no "--not-path"
# CI가 CLAUDE.md를 다루는 스크립트를 부르면 F2
mkdir -p .github/workflows; printf 'grep CLAUDE.md -r .\n' > scripts/doccheck.sh
printf 'jobs:\n  d:\n    steps:\n      - run: bash scripts/doccheck.sh\n' > .github/workflows/d.yml
python3 "$M" measure "$R" --out "$T/f.json" >/dev/null
[ "$(q "$T/f.json" "i={x['id']:x for x in d['items']}['F2'];print(i['num'])")" = "1" ] && ok || no "F2: CI → 스크립트 → CLAUDE.md"

# 구조 지도용 파일 크기: 모듈 top_files, 레포 large_files(300줄 이상 warm, 1000줄 이상 hot)
seq 1 350 > worker/big.txt; seq 1 1200 > api/huge.txt; git add -A; gc sizes
python3 "$M" measure "$R" --out "$T/z.json" >/dev/null
[ "$(q "$T/z.json" "print([(f['path'],f['lines'],f['level']) for f in d['large_files']])")" = "[('api/huge.txt', 1200, 'hot'), ('worker/big.txt', 350, 'warm')]" ] && ok || no "large_files $(q "$T/z.json" "print(d['large_files'])")"
[ "$(q "$T/z.json" "print([m['top_files'][0]['path'] for m in d['modules'] if m['path']=='api'])")" = "['api/huge.txt']" ] && ok || no "top_files"
[ "$(q "$T/z.json" "print([f['path'] for m in d['modules'] if m['path']=='.' for f in m['top_files']])")" = "['CLAUDE.md', 'Makefile']" ] && ok || no "루트 top_files는 루트 바로 아래 파일만: $(q "$T/z.json" "print([m['top_files'] for m in d['modules'] if m['path']=='.'])")"

# --- 언어 무관: 확장자만 바꾼 레포에서 모듈이 같다 ---
for ext in go txt; do
  R2="$T/ext-$ext"; mkdir -p "$R2"/{core,cli}; cd "$R2"; git init -q
  echo 'x' > "core/main.$ext"; echo 'y' > "cli/run.$ext"; git add -A; gc init
  python3 "$M" measure "$R2" --out "$T/e-$ext.json" >/dev/null
done
[ "$(q "$T/e-go.json" "print([m['path'] for m in d['modules']])")" = "$(q "$T/e-txt.json" "print([m['path'] for m in d['modules']])")" ] && ok || no "확장자에 따라 모듈이 달라짐"

# --- git이 아닌 폴더, UTF-16 텍스트 ---
R3="$T/plain"; mkdir -p "$R3"/{res,bin}; printf '\xff\xfe/\x00/\x00' > "$R3/res/app.rc2"; printf '\0\0' > "$R3/bin/a.dll"; echo 'int main(){}' > "$R3/main.cpp"
python3 "$M" measure "$R3" --out "$T/p.json" >/dev/null
[ "$(q "$T/p.json" "print(d['git'], [(m['path'],bool(m['excluded'])) for m in d['modules']])")" = "False [('.', False), ('bin', True), ('res', False)]" ] && ok || no "git 아님 / UTF-16: $(q "$T/p.json" "print(d['modules'])")"
[ "$(q "$T/p.json" "i={x['id']:x for x in d['items']}['F1'];print(i['status'])")" = "na" ] && ok || no "git 아니면 F1 해당 없음"
# 다른 저장소 안의 폴더는 그 저장소의 git을 쓰지 않는다
mkdir -p "$R/sub/plain"; echo a > "$R/sub/plain/a.txt"
python3 "$M" measure "$R/sub/plain" --out "$T/s.json" >/dev/null
[ "$(q "$T/s.json" "print(d['git'])")" = "False" ] && ok || no "상위 저장소 git을 씀"

# --- total: 환산, 확인하지 못함, 근거 필수, 등급 경계, previous ---
cat > "$T/t.py" <<'EOF'
import json,sys
d=json.load(open(sys.argv[1])); mode=sys.argv[2]
for i in d["items"]:
    if mode=="full": i.update(num=1,den=1,status="ok",evidence=["x"])
    elif mode.startswith("ratio"):
        n=int(mode[5:]); i.update(num=n,den=100,status="ok",evidence=["x"])
    elif mode=="na_f":
        i.update(num=1,den=1,status="na" if i["category"]=="F" else "ok",evidence=["x"])
    elif mode=="noev" and i["id"]=="C": i.update(num=1,den=1,status="ok",evidence=[])
json.dump(d,open(sys.argv[1],"w"))
EOF
tot() { cp "$T/m.json" "$T/t.json"; python3 "$T/t.py" "$T/t.json" "$1"; python3 "$M" total "$T/t.json" >/dev/null 2>&1; echo "$?"; }
[ "$(tot full)" = 0 ] && [ "$(q "$T/t.json" "print(d['total'],d['grade'])")" = "100 준비 완료" ] && ok || no "만점"
[ "$(tot na_f)" = 0 ] && [ "$(q "$T/t.json" "print(d['total'],d['applicable_max'])")" = "100 90" ] && ok || no "해당 없음 환산"
[ "$(tot noev)" = 1 ] && ok || no "근거 없는 판단 점수를 막지 않음"
for pair in "89:준비됨" "90:준비 완료" "74:일부 준비" "75:준비됨" "59:준비 부족" "60:일부 준비" "39:준비 안 됨" "40:준비 부족"; do
  n=${pair%%:*}; g=${pair#*:}; tot "ratio$n" >/dev/null
  [ "$(q "$T/t.json" "print(d['total'],d['grade'])")" = "$n $g" ] && ok || no "등급 경계 $n → $(q "$T/t.json" "print(d['total'],d['grade'])")"
done
cp "$T/t.json" "$T/prev.json"; python3 "$M" measure "$R" --out "$T/prev.json" >/dev/null
[ "$(q "$T/prev.json" "print(d['previous']['total'])")" = "40" ] && ok || no "previous로 옮겨지지 않음"
cp "$T/m.json" "$T/u.json"; python3 "$M" total "$T/u.json" >/dev/null
[ "$(q "$T/u.json" "print(len(d['unchecked']))")" = "6" ] && ok || no "확인하지 못함 목록"

# --- 다시 잴 때: 이전 인자·흐름·연결을 이어받는다, --fresh는 끈다 ---
python3 "$M" measure "$R" --out "$T/re.json" --exclude "worker=외부 코드" >/dev/null
python3 -c "
import json,sys
d=json.load(open(sys.argv[1])); d['flows']=[{'name':'f1','steps':['a','b'],'documented':True}]; d['connections']=[{'kind':'k','where':['a','b'],'documented':False}]
json.dump(d,open(sys.argv[1],'w'))" "$T/re.json"
python3 "$M" total "$T/re.json" >/dev/null; python3 "$M" measure "$R" --out "$T/re.json" >/dev/null
[ "$(q "$T/re.json" "print(d['args']['exclude'], len(d['flows']), len(d['connections']), d['previous'] is not None)")" = "{'worker': '외부 코드'} 1 1 True" ] && ok || no "이전 인자·흐름 이어받기"
python3 "$M" measure "$R" --out "$T/re.json" --fresh >/dev/null
[ "$(q "$T/re.json" "print(d['args']['exclude'], len(d['flows']))")" = "{} 0" ] && ok || no "--fresh"

# --- check-html ---
sed 's#{{STRUCTURE_MAP}}#<svg class="map" viewBox="0 0 10 10"></svg>#; s/{{[A-Z0-9_]*}}/x/g' "$TPL" > "$T/ok.html"
sed 's/{{[A-Z0-9_]*}}/x/g' "$TPL" > "$T/nomap.html"; python3 "$M" check-html "$T/nomap.html" "$TPL" >/dev/null && no "구조 지도가 없는데 통과" || ok
python3 "$M" check-html "$T/ok.html" "$TPL" >/dev/null && ok || no "채운 템플릿이 통과하지 않음"
python3 "$M" check-html "$TPL" "$TPL" >/dev/null && no "자리표시가 남았는데 통과" || ok
sed 's/--blue:#2f6fde/--blue:#000/' "$T/ok.html" > "$T/b1.html"; python3 "$M" check-html "$T/b1.html" "$TPL" >/dev/null && no "<style> 변경을 못 잡음" || ok
sed 's#<section class="card">#<section class="card" style="color:red">#' "$T/ok.html" > "$T/b2.html"; python3 "$M" check-html "$T/b2.html" "$TPL" >/dev/null && no "style 속성을 못 잡음" || ok
sed 's#</head>#<link rel="stylesheet" href="https://example.com/a.css"></head>#' "$T/ok.html" > "$T/b3.html"; python3 "$M" check-html "$T/b3.html" "$TPL" >/dev/null && no "외부 자원을 못 잡음" || ok
sed 's#</head>#<style>.x{}</style></head>#' "$T/ok.html" > "$T/b4.html"; python3 "$M" check-html "$T/b4.html" "$TPL" >/dev/null && no "추가 <style>을 못 잡음" || ok

# --- fill: ROI 정렬, 채운 뒤 구조 지도 자리만 남음, 지도를 넣으면 check-html 통과 ---
cp "$T/m.json" "$T/fl.json"
python3 - "$T/fl.json" <<'EOF'
import json,sys
d=json.load(open(sys.argv[1]))
d["strengths"]=[{"category":"E","title":"<b>경로</b> 검사","detail":"`make check`","evidence":"Makefile:1","leverage":"CI에 붙인다"}]
d["actions"]=[{"category":"A","title":"느린 일","effort":"L","hours":4,"gain":4,"source":"gap"},
              {"category":"F","title":"빠른 일","effort":"S","gain":2,"source":"strength"}]
json.dump(d,open(sys.argv[1],"w"))
EOF
python3 "$M" total "$T/fl.json" >/dev/null
[ "$(q "$T/fl.json" "print([(a['title'],a['hours'],a['roi']) for a in d['actions']])")" = "[('빠른 일', 0.5, 4.0), ('느린 일', 4, 1.0)]" ] && ok || no "ROI 계산·정렬"
python3 "$M" fill "$T/fl.json" "$TPL" "$T/fl.html" >/dev/null
[ "$(grep -o '{{[A-Z_]*}}' "$T/fl.html" | sort -u | tr -d '\n')" = "{{STRUCTURE_MAP}}" ] && ok || no "fill 뒤 남은 자리: $(grep -o '{{[A-Z_]*}}' "$T/fl.html" | sort -u | tr '\n' ' ')"
grep -q '&lt;b&gt;경로&lt;/b&gt;' "$T/fl.html" && grep -q '<code>make check</code>' "$T/fl.html" && ok || no "JSON 문장 이스케이프·코드 표시"
grep -q '강점 활용' "$T/fl.html" && grep -q '최우선 ROI 액션' "$T/fl.html" && ok || no "ROI 표·강점 활용 표시"
sed 's#{{STRUCTURE_MAP}}#<svg class="map" viewBox="0 0 100 10"><rect class="node ok" width="10" height="5"/></svg>#' "$T/fl.html" > "$T/fl2.html"
python3 "$M" check-html "$T/fl2.html" "$TPL" >/dev/null && ok || no "fill 결과가 check-html을 통과하지 않음"
python3 "$M" fill "$T/m.json" "$TPL" "$T/x.html" >/dev/null 2>&1 && no "total 전에 fill이 됨" || ok

echo "통과 $pass · 실패 $fail"
[ "$fail" -eq 0 ]
