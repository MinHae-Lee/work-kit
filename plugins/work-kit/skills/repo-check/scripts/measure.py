#!/usr/bin/env python3
"""repo-check 준비 점수. Python 3.8+ 표준 라이브러리만 쓴다. 언어를 가리지 않는다(폴더, 문서, git만 본다).

  measure.py measure <레포> --out <json> [--own 서브모듈]... [--exclude 폴더=이유]... [--include 폴더]... [--not-path 경로]...
      스크립트 항목(A1 A2 B1 B4 E1 E3 F1 F2)을 재서 JSON을 쓴다. 판단 항목(B2 B3 C D1 D2 E2)은 빈칸으로 둔다.
      --out 파일이 이미 있으면 그 총점과 분류 점수를 previous로 옮기고, 인자를 주지 않았으면 이전 인자와 흐름·연결을 이어받는다(--fresh로 끈다).
  measure.py total <json>
      판단 항목을 채운 JSON으로 항목 점수, 분류 점수, 총점, 등급을 계산해 같은 파일에 쓴다.
  measure.py fill <json> <템플릿> <html>
      total을 마친 JSON으로 템플릿의 숫자·막대·이름·흐름·강점·ROI 표를 채운다. {{STRUCTURE_MAP}}만 남긴다(Claude가 그린다).
  measure.py check-html <html> <템플릿>
      대시보드의 <style>이 템플릿과 같은지, style 속성·외부 자원·남은 자리표시가 없는지 본다. 문제가 있으면 exit 1.
"""
import json
import os
import re
import subprocess
import sys
from datetime import date

HERE = os.path.dirname(os.path.abspath(__file__))
CONTAINERS = {"apps", "packages", "services", "libs", "modules", "plugins"}
DOC_DIRS = {"docs", "doc"}
LIMIT_ROOT, LIMIT_SUB = 100, 50

ITEMS = [  # id, 분류, 배점, 재는 방법, 이름
    ("A1", "A", 12, "script", "핵심 모듈 중 CLAUDE.md가 안내하는 비율"),
    ("A2", "A", 8, "script", "루트에서 링크로 닿는 하위 CLAUDE.md의 비율"),
    ("B1", "B", 3, "script", "길이 기준 안의 문서 비율(루트 100줄, 하위 50줄)"),
    ("B2", "B", 4, "judgment", "그대로 복사해 쓸 수 있는 명령"),
    ("B3", "B", 4, "judgment", "고칠 때 볼 핵심 파일"),
    ("B4", "B", 4, "script", "하위 문서 중 맞닿은 부분으로 가는 링크가 있는 비율"),
    ("C", "C", 15, "judgment", "모듈별 다섯 질문(맡은 일, 자주 하는 수정, 모르면 실패하는 것, 다른 모듈과의 연결, 결정 기록)"),
    ("D1", "D", 12, "judgment", "찾은 흐름 중 고칠 곳이 빠짐없이 적힌 비율"),
    ("D2", "D", 8, "judgment", "도구가 잡지 못하는 연결 중 적힌 비율"),
    ("E1", "E", 8, "script", "문서의 경로가 실제로 있는 비율"),
    ("E2", "E", 8, "judgment", "흐름 중 적힌 확인 명령이 실제로 있는 비율"),
    ("E3", "E", 4, "script", "문서의 빌드·테스트 명령이 가리키는 파일·타깃이 있는 비율"),
    ("F1", "F", 6, "script", "CLAUDE.md를 고친 뒤 코드가 바뀌지 않은 모듈의 비율"),
    ("F2", "F", 4, "script", "문서 검사를 CI나 hook에서 돌리는가"),
]
CATEGORIES = {"A": "관절", "B": "문서 품질", "C": "숨은 규칙", "D": "변경 흐름", "E": "검증", "F": "최신 유지"}
CATEGORY_DESC = {"A": "CLAUDE.md가 안내하는 범위", "B": "짧고 바로 쓰는 문서", "C": "모듈별 다섯 질문",
                 "D": "고칠 곳과 숨은 연결", "E": "경로와 확인 명령", "F": "문서 이후 변경과 자동 검사"}
SHORT = {"A1": "모듈 커버리지", "A2": "루트에서 링크", "B1": "간결성", "B2": "바로 쓰는 명령", "B3": "핵심 파일",
         "B4": "맞닿은 곳 링크", "C": "다섯 질문", "D1": "흐름 완결성", "D2": "숨은 연결 기록", "E1": "경로 정확도",
         "E2": "흐름 확인 명령", "E3": "빌드·테스트 명령", "F1": "문서 최신", "F2": "CI·hook 검사"}
GRADES = [(90, "준비 완료", "green"), (75, "준비됨", "green"), (60, "일부 준비", "amber"),
          (40, "준비 부족", "amber"), (0, "준비 안 됨", "red")]


def run(args, cwd):
    p = subprocess.run(args, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    return p.returncode, p.stdout.decode("utf-8", "replace")


def list_files(repo, is_git):
    if is_git:
        _, out = run(["git", "-c", "core.quotepath=off", "ls-files", "-z", "-co", "--exclude-standard"], repo)
        return sorted(f for f in out.split("\0") if f and os.path.isfile(os.path.join(repo, f)))
    files = []
    for d, dirs, names in os.walk(repo):
        dirs[:] = sorted(x for x in dirs if not x.startswith("."))
        for n in names:
            files.append(os.path.relpath(os.path.join(d, n), repo).replace(os.sep, "/"))
    return sorted(files)


def submodules(repo, is_git):
    if not is_git:
        return []
    _, out = run(["git", "ls-files", "-s"], repo)
    return [line.split("\t", 1)[1] for line in out.splitlines() if line.startswith("160000")]


def is_text(path):
    try:
        with open(path, "rb") as f:
            head = f.read(4096)
    except OSError:
        return False
    if head[:2] in (b"\xff\xfe", b"\xfe\xff"):  # UTF-16(BOM). Windows 리소스 파일에 흔하다
        return True
    if not head or b"\0" in head:
        return False
    try:
        head.decode("utf-8")
        return True
    except UnicodeDecodeError:
        return False


def find_modules(repo, files, subs, own, excludes, includes):
    """루트 + 최상위 폴더(컨테이너 폴더는 그 자식). 자동 제외: 숨김, 문서 폴더, 바이너리만 있는 폴더, 남의 서브모듈."""
    cands = {}
    for f in files:
        parts = f.split("/")
        if len(parts) < 2 or parts[0].startswith("."):
            continue
        if parts[0] in CONTAINERS and len(parts) >= 3:
            key = parts[0] + "/" + parts[1]
        else:
            key = parts[0]
        cands.setdefault(key, []).append(f)
    for s in subs:
        cands.setdefault(s, [])
    modules = [{"path": ".", "excluded": None}]
    for key in sorted(set(cands) | set(includes)):
        reason = None
        if key in includes:
            reason = None
        elif key in excludes:
            reason = excludes[key]
        elif key in subs and key not in own:
            reason = "직접 관리하지 않는 서브모듈"
        elif key.split("/")[-1].lower() in DOC_DIRS:
            reason = "문서 폴더"
        elif not any(is_text(os.path.join(repo, f)) for f in cands.get(key, [])):
            reason = "텍스트 파일이 없음(바이너리만 있음)"
        modules.append({"path": key, "excluded": reason})
    return modules


def doc_of(module, files):
    base = "" if module == "." else module + "/"
    for name in ("CLAUDE.md", ".claude/CLAUDE.md"):
        if base + name in files:
            return base + name
    return None


REF_LINK = re.compile(r"\]\(([^)\s#]+)")
REF_CODE = re.compile(r"`([^`\s]+)`")


def refs(doc, repo):
    """문서가 가리키는 경로들(레포 루트 기준으로 정규화). 링크는 문서 폴더 기준, 백틱은 루트·문서 폴더 둘 다."""
    try:
        text = open(os.path.join(repo, doc), encoding="utf-8", errors="replace").read()
    except OSError:
        return set()
    d = os.path.dirname(doc)
    out = set()
    for m in REF_LINK.findall(text):
        if "://" not in m:
            out.add(os.path.normpath(os.path.join(d, m)).replace(os.sep, "/"))
    for m in REF_CODE.findall(text):
        m = m.rstrip("/")
        out.add(os.path.normpath(m).replace(os.sep, "/"))
        out.add(os.path.normpath(os.path.join(d, m)).replace(os.sep, "/"))
    return out


def item(iid, num=None, den=None, status="unchecked", evidence=None, note=None):
    meta = {i[0]: i for i in ITEMS}[iid]
    return {"id": iid, "category": meta[1], "max": meta[2], "how": meta[3], "name": meta[4],
            "num": num, "den": den, "status": status, "evidence": evidence or [], "note": note}


def ratio_item(iid, num, den, evidence=None, note=None):
    if den == 0:
        return item(iid, 0, 0, "na", evidence, note)
    return item(iid, num, den, "ok", evidence, note)


def measure_e1(repo, own, not_paths):
    script = os.path.join(HERE, "check_paths.sh")
    _, out = run(["bash", script, repo] + list(own), repo)
    missing, total, dropped = [], 0, 0
    for line in out.splitlines():
        cols = line.split("\t")
        if cols[0] == "TOTAL":
            total = int(cols[1])
        elif cols[0] == "MISSING" and cols[2] in not_paths:
            dropped += 1
        elif cols[0] == "MISSING":
            missing.append({"doc": cols[1], "path": cols[2], "candidate": cols[3] if len(cols) > 3 else ""})
    total -= dropped
    return ratio_item("E1", total - len(missing), total, [m["doc"] + " " + m["path"] for m in missing],
                      "경로 검사 check_paths.sh. 경로가 아니라고 판단해 뺀 것: %s" % (", ".join(not_paths) or "없음")), missing


CMD_RUN = re.compile(r"^(?:bash|sh|zsh|python3?|node|perl|ruby|pwsh|powershell)\s+(?:-\S+\s+)*([^\s;&|]+)")
CMD_DOT = re.compile(r"^(\./[^\s;&|]+)")
CMD_MAKE = re.compile(r"^make\s+(?:-C\s+(\S+)\s+)?([A-Za-z0-9_.-]+)")
CMD_NPM = re.compile(r"^(?:npm\s+run|yarn|pnpm(?:\s+run)?)\s+([A-Za-z0-9:_.-]+)")


def commands(doc, repo):
    text = open(os.path.join(repo, doc), encoding="utf-8", errors="replace").read()
    cmds, in_block = [], False
    for line in text.splitlines():
        if line.strip().startswith("```"):
            in_block = not in_block
            continue
        if in_block:
            c = line.strip()
            if c and not c.startswith("#"):
                cmds.append(c)
        else:
            cmds.extend(re.findall(r"`([^`]+)`", line))
    out = []
    for c in dict.fromkeys(cmds):
        for part in re.split(r"\s*(?:&&|;|\|\|)\s*", c.strip()):
            part = part.strip()
            if part.startswith("cd "):
                continue
            if (CMD_RUN.match(part) or CMD_DOT.match(part) or CMD_MAKE.match(part) or CMD_NPM.match(part)) and part not in out:
                out.append(part)
    return out


def check_cmd(cmd, doc, repo):
    d = os.path.dirname(doc)
    def exists(p):
        return os.path.exists(os.path.join(repo, p)) or os.path.exists(os.path.join(repo, d, p))
    m = CMD_MAKE.match(cmd)
    if m:
        mf = os.path.join(repo, m.group(1) or "", "Makefile")
        if not os.path.exists(mf):
            mf = os.path.join(repo, d, m.group(1) or "", "Makefile")
        try:
            return re.search(r"^" + re.escape(m.group(2)) + r"\s*:", open(mf, encoding="utf-8", errors="replace").read(), re.M) is not None
        except OSError:
            return False
    m = CMD_NPM.match(cmd)
    if m:
        for base in ("", d):
            try:
                return m.group(1) in json.load(open(os.path.join(repo, base, "package.json"))).get("scripts", {})
            except (OSError, ValueError):
                continue
        return False
    m = CMD_RUN.match(cmd) or CMD_DOT.match(cmd)
    return exists(m.group(1))


def measure_f1(repo, modules, files, is_git):
    if not is_git:
        return item("F1", 0, 0, "na", note="git 저장소가 아니라 잴 수 없음"), []
    rows = []
    for m in modules:
        if m["excluded"]:
            continue
        doc = doc_of(m["path"], files)
        if not doc:
            continue
        _, last = run(["git", "log", "-1", "--format=%H", "--", doc], repo)
        last = last.strip()
        if not last:
            continue  # 아직 커밋하지 않은 문서
        if m["path"] == ".":
            spec = [":(glob)*", ":(exclude)CLAUDE.md"]
        else:
            spec = [m["path"], ":(exclude)" + doc]
        _, cnt = run(["git", "rev-list", "--count", last + "..HEAD", "--"] + spec, repo)
        n = int(cnt.strip() or 0)
        rows.append({"module": m["path"], "doc": doc, "commits_after": n})
    fresh = [r for r in rows if r["commits_after"] == 0]
    stale = [r["doc"] + " 이후 커밋 %d" % r["commits_after"] for r in rows if r["commits_after"]]
    return ratio_item("F1", len(fresh), len(rows), stale, "git 커밋 기준"), rows


CI_GLOBS = [".github/workflows/", ".gitlab-ci.yml", "Jenkinsfile", ".circleci/", "azure-pipelines.yml",
            "bitbucket-pipelines.yml", ".pre-commit-config.yaml", ".husky/", "lefthook.yml"]
DOC_CHECK = re.compile(r"CLAUDE\.md|markdown-link-check|lychee|check_paths", re.I)


def measure_f2(repo, files):
    ci = [f for f in files if any(f == g or f.startswith(g) for g in CI_GLOBS)]
    hits = []
    for f in ci:
        text = open(os.path.join(repo, f), encoding="utf-8", errors="replace").read()
        if DOC_CHECK.search(text):
            hits.append(f)
            continue
        for tok in re.findall(r"[A-Za-z0-9_./-]+", text):  # CI가 부르는 스크립트가 CLAUDE.md를 다루는가
            p = os.path.join(repo, tok)
            if tok in files and os.path.isfile(p) and DOC_CHECK.search(open(p, encoding="utf-8", errors="replace").read()):
                hits.append(f + " → " + tok)
                break
    return item("F2", 1 if hits else 0, 1, "ok", hits, "CI·hook 파일 %d개 검사" % len(ci))


def cmd_measure(a):
    repo = os.path.abspath(a.repo)
    is_git = run(["git", "rev-parse", "--is-inside-work-tree"], repo)[0] == 0
    if is_git:
        top = run(["git", "rev-parse", "--show-toplevel"], repo)[1].strip()
        if os.path.realpath(top) != os.path.realpath(repo):
            is_git = False  # 다른 저장소 안의 폴더: git 정보를 쓰지 않는다
    files = list_files(repo, is_git)
    fileset = set(files)
    subs = submodules(repo, is_git)
    old = None
    if os.path.exists(a.out):
        try:
            old = json.load(open(a.out, encoding="utf-8"))
        except (OSError, ValueError):
            old = None
    reused = False
    if old and not a.fresh and not (a.exclude or a.include or a.own or a.not_path) and old.get("args"):
        oa = old["args"]  # 같은 레포를 다시 잴 때는 이전 인자를 그대로 쓴다(전/후를 같은 기준으로)
        a.exclude = ["%s=%s" % kv for kv in (oa.get("exclude") or {}).items()]
        a.include, a.own, a.not_path = oa.get("include") or [], oa.get("own") or [], oa.get("not_path") or []
        reused = True
    excludes = dict(e.split("=", 1) if "=" in e else (e, "Claude 판단") for e in a.exclude)
    modules = find_modules(repo, files, subs, set(a.own), excludes, set(a.include))
    for m in modules:
        m["doc"] = doc_of(m["path"], fileset)
    # 구조 지도용 파일 크기(텍스트 파일의 줄 수). 언어를 가리지 않는다. 300줄 이상 warm, 1000줄 이상 hot.
    sizes = {}
    for f in files:
        p = os.path.join(repo, f)
        if is_text(p):
            with open(p, "rb") as fh:
                sizes[f] = fh.read().count(b"\n")
    for m in modules:
        pre = "" if m["path"] == "." else m["path"] + "/"
        own = [(n, f) for f, n in sizes.items() if (f.startswith(pre) if pre else "/" not in f)]
        m["top_files"] = [{"path": f, "lines": n} for n, f in sorted(own, reverse=True)[:6]]
        m["text_files"] = len(own)
    large_files = [{"path": f, "lines": n, "level": "hot" if n >= 1000 else "warm"}
                   for n, f in sorted(((n, f) for f, n in sizes.items() if n >= 300), reverse=True)[:30]]
    active = [m for m in modules if not m["excluded"]]

    docs = [f for f in files if f.split("/")[-1] == "CLAUDE.md"
            and not any(f.startswith(s + "/") for s in subs if s not in a.own)]
    root_doc = doc_of(".", fileset)
    subdocs = [d for d in docs if d != root_doc]

    # A1
    covered = [m["path"] for m in active if m["doc"]]
    a1 = ratio_item("A1", len(covered), len(active), ["없음: " + m["path"] for m in active if not m["doc"]])
    # A2: 루트에서 링크(문서 경로를 직접 가리킴)를 따라 닿는 하위 문서. 하위 문서를 거쳐도 된다.
    reached, queue = set(), [root_doc] if root_doc else []
    while queue:
        d = queue.pop()
        for r in refs(d, repo):
            if r in subdocs and r not in reached:
                reached.add(r)
                queue.append(r)
    a2 = ratio_item("A2", len(reached), len(subdocs), ["닿지 않음: " + d for d in subdocs if d not in reached])
    # B1
    long_docs = []
    for d in docs:
        n = sum(1 for _ in open(os.path.join(repo, d), encoding="utf-8", errors="replace"))
        if n > (LIMIT_ROOT if d == root_doc else LIMIT_SUB):
            long_docs.append("%s %d줄" % (d, n))
    b1 = ratio_item("B1", len(docs) - len(long_docs), len(docs), long_docs)
    # B4: 하위 문서가 자기 폴더 밖(다른 모듈, 다른 문서)을 가리키는가
    linked = []
    for d in subdocs:
        base = os.path.dirname(d)
        base = "" if base == ".claude" else base
        if any(r in fileset or any(f.startswith(r + "/") for f in files) for r in refs(d, repo)
               if not r.startswith(base + "/") and r != base and not r.startswith("..")):
            linked.append(d)
    b4 = ratio_item("B4", len(linked), len(subdocs), ["맞닿은 곳 링크 없음: " + d for d in subdocs if d not in linked])
    # E1
    e1, missing = measure_e1(repo, a.own, a.not_path)
    # E3
    cmd_rows = []
    for d in docs:
        for c in commands(d, repo):
            cmd_rows.append({"doc": d, "cmd": c, "exists": check_cmd(c, d, repo)})
    if not cmd_rows:
        e3 = item("E3", 0, 1, "ok", ["문서에 빌드·테스트 명령이 없음"])
    else:
        e3 = ratio_item("E3", sum(r["exists"] for r in cmd_rows), len(cmd_rows),
                        ["없음: %s (%s)" % (r["cmd"], r["doc"]) for r in cmd_rows if not r["exists"]])
    f1, drift = measure_f1(repo, modules, fileset, is_git)
    f2 = measure_f2(repo, files)

    scripted = {i["id"]: i for i in (a1, a2, b1, b4, e1, e3, f1, f2)}
    items = [scripted.get(i[0]) or item(i[0]) for i in ITEMS]

    branch = run(["git", "rev-parse", "--abbrev-ref", "HEAD"], repo)[1].strip() if is_git else None
    data = {
        "tool": "repo-check", "rubric": "work-kit repo-check v1 (100점, 6분류)",
        "repo": os.path.basename(repo), "measured_at": date.today().isoformat(), "git": is_git, "branch": branch,
        "args": {"own": a.own, "exclude": excludes, "include": a.include, "not_path": a.not_path},
        "modules": modules, "large_files": large_files, "claude_md": docs, "missing_paths": missing, "commands": cmd_rows, "drift": drift,
        "items": items, "summary": "", "category_notes": {}, "flows": [], "connections": [],
        "strengths": [], "actions": [], "previous": None,
    }
    if old and old.get("total") is not None:
        data["previous"] = {k: old.get(k) for k in ("measured_at", "total", "grade", "categories")}
        if not a.fresh:  # 이전에 찾은 흐름과 연결에서 출발한다. Claude가 다시 확인하고, 더하거나 뺄 때 이유를 적는다
            data["flows"] = old.get("flows") or []
            data["connections"] = old.get("connections") or []
    if reused:
        print("이전 측정의 인자를 그대로 썼다: %s" % json.dumps(data["args"], ensure_ascii=False))
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    json.dump(data, open(a.out, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print_summary(data)


def cmd_total(a):
    data = json.load(open(a.json, encoding="utf-8"))
    cats = {c: {"name": CATEGORIES[c], "score": 0.0, "max": 0, "applicable_max": 0} for c in CATEGORIES}
    for it in data["items"]:
        c = cats[it["category"]]
        c["max"] += it["max"]
        if it["status"] == "na":
            it["score"] = None
            continue
        c["applicable_max"] += it["max"]
        if it["status"] == "ok" and it["den"]:
            if it["how"] == "judgment" and not it["evidence"] and it["num"]:
                sys.exit("근거 없는 판단 점수: %s. evidence에 파일 경로를 적는다" % it["id"])
            it["score"] = round(it["max"] * min(it["num"], it["den"]) / it["den"], 1)
        else:
            it["score"] = 0.0
        c["score"] = round(c["score"] + it["score"], 1)
    for act in data.get("actions", []):  # ROI = 오를 점수 ÷ 작업 시간
        act["hours"] = act.get("hours") or {"S": 0.5, "M": 2.5, "L": 6}.get(act.get("effort"), 1)
        act["roi"] = round(float(act.get("gain") or 0) / act["hours"], 1)
    data["actions"] = sorted(data.get("actions", []), key=lambda x: (-x["roi"], x["hours"]))
    got = sum(c["score"] for c in cats.values())
    applicable = sum(c["applicable_max"] for c in cats.values())
    total = int(round(got * 100.0 / applicable)) if applicable else 0
    grade = next(g for g in GRADES if total >= g[0])
    split = {h: round(sum(i["score"] or 0 for i in data["items"] if i["how"] == h), 1) for h in ("script", "judgment")}
    data.update({"categories": cats, "total": total, "script_points": split["script"], "judgment_points": split["judgment"], "grade": grade[1], "grade_color": grade[2],
                 "applicable_max": applicable,
                 "unchecked": [i["id"] for i in data["items"] if i["status"] == "unchecked"]})
    json.dump(data, open(a.json, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print_summary(data)


def print_summary(d):
    print("레포 %s · git %s · 모듈 %d(제외 %d) · CLAUDE.md %d" % (
        d["repo"], "예" if d["git"] else "아님", len([m for m in d["modules"] if not m["excluded"]]),
        len([m for m in d["modules"] if m["excluded"]]), len(d["claude_md"])))
    for it in d["items"]:
        frac = "-" if it["status"] == "na" else ("?" if it["num"] is None else "%s/%s" % (it["num"], it["den"]))
        sc = it.get("score")
        print("  %-3s %-9s %-6s %5s / %-2d %s" % (it["id"], it["how"], it["status"], "" if sc is None else sc,
                                                it["max"], frac))
    if d.get("total") is not None:
        print("총점 %d · %s (해당 배점 %d)" % (d["total"], d["grade"], d["applicable_max"]))


def md(t):
    """JSON의 문장을 HTML로. 이스케이프한 뒤 `코드`만 <code>로 바꾼다."""
    import html as h
    return re.sub(r"`([^`]+)`", r"<code>\1</code>", h.escape(str(t if t is not None else "")))


def bar_class(pct):
    return "good" if pct >= 75 else "warn" if pct >= 50 else "bad"


CAT_ROW = """    <div class="cat">
      <div class="name">{c} {name}<small>{desc}</small></div>
      <svg class="bar" viewBox="0 0 100 10" preserveAspectRatio="none"><rect class="track" width="100" height="10" rx="5"/>{prev}{cur}</svg>
      <div class="num">{num}</div>
      <div class="note">{note}</div>
      <div class="subs">{subs}</div>
    </div>"""


def category_rows(d):
    prev = (d.get("previous") or {}).get("categories") or {}
    rows = []
    for c, cat in d["categories"].items():
        app = cat["applicable_max"]
        pct = round(cat["score"] * 100.0 / app) if app else None
        pp = prev.get(c) or {}
        prev_rect = ('<rect class="prev" width="%d" height="10" rx="5"/>' % round(pp["score"] * 100.0 / pp["applicable_max"])
                     if pp.get("applicable_max") else "")
        cur = ""
        if pct is not None:
            cur = '<rect class="%s" width="%d" height="%s" y="%s" rx="5"/>' % (
                bar_class(pct), pct, "6" if prev_rect else "10", "2" if prev_rect else "0")
        subs = []
        for it in d["items"]:
            if it["category"] != c:
                continue
            cls = "sub" + (" judgment" if it["how"] == "judgment" else "")
            if it["status"] == "na":
                subs.append('<span class="%s na">%s %s · 해당 없음</span>' % (cls, it["id"], SHORT[it["id"]]))
                continue
            if not it.get("score"):
                cls += " zero"
            frac = "" if it["num"] is None else " · %s/%s" % (it["num"], it["den"])
            un = " · 확인 못 함" if it["status"] == "unchecked" else ""
            subs.append('<span class="%s">%s %s %s/%d%s%s</span>' % (
                cls, it["id"], SHORT[it["id"]], it["score"], it["max"], frac, un))
        num = "%s / %d" % (cat["score"], app) if app else "해당 없음"
        if app and pp.get("applicable_max"):
            num += " <small>← %s</small>" % pp["score"]
        rows.append(CAT_ROW.format(c=c, name=cat["name"], desc=CATEGORY_DESC[c], prev=prev_rect, cur=cur, num=num,
                                   note=md(d.get("category_notes", {}).get(c, "")), subs="".join(subs)))
    return "\n".join(rows)


def flows_table(flows):
    if not flows:
        return "<p>찾은 변경 흐름이 없다.</p>"
    out = ["<table><tr><th>흐름</th><th>고칠 곳</th><th>문서</th><th>확인 명령</th></tr>"]
    for f in flows:
        doc = {True: '<span class="ok-t">적힘</span>', False: '<span class="bad-t">없음</span>'}.get(
            f.get("documented"), '<span class="warn-t">일부</span>')
        chk = ('<code>%s</code> %s' % (md(f["check"]), '<span class="ok-t">있음</span>' if f.get("check_exists", True)
                                       else '<span class="bad-t">없음</span>') if f.get("check")
               else '<span class="bad-t">확인 방법 없음</span>')
        out.append("<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>" % (
            md(f.get("name")), " → ".join("<code>%s</code>" % md(x) for x in f.get("steps", [])), doc, chk))
    return "\n".join(out + ["</table>"])


def strengths_cards(ws):
    out = []
    for w in ws:
        out.append('<div class="win"><div class="t"><span class="tag %s">%s</span> %s</div><div class="d">%s</div>%s%s</div>' % (
            md(w.get("category")), md(w.get("category")), md(w.get("title")), md(w.get("detail")),
            '<div class="d">근거: %s</div>' % md(w["evidence"]) if w.get("evidence") else "",
            '<div class="lev">살리는 법 → %s</div>' % md(w["leverage"]) if w.get("leverage") else ""))
    return "\n".join(out) or "<p>아직 강점으로 꼽을 것이 없다.</p>"


def actions_table(acts):
    if not acts:
        return "<p>할 일이 없다.</p>"
    out = ["<table><tr><th></th><th>액션</th><th>Effort</th><th>점수</th><th>ROI</th></tr>"]
    for x in acts:
        src = ('<span class="src strength">강점 활용</span>' if x.get("source") == "strength"
               else '<span class="src gap">빈 곳</span>')
        out.append('<tr><td><span class="tag %s">%s</span></td><td>%s%s<br><small>%s</small></td>'
                   '<td>%s · %sh</td><td>+%s</td><td class="roi">%s</td></tr>' % (
                       md(x.get("category")), md(x.get("category")), md(x.get("title")), src, md(x.get("impact")),
                       md(x.get("effort")), x.get("hours"), x.get("gain") or 0, x.get("roi")))
    return "\n".join(out + ["</table>"])


def cmd_fill(a):
    d = json.load(open(a.json, encoding="utf-8"))
    if d.get("total") is None:
        sys.exit("total을 먼저 실행한다")
    cats = d["categories"]
    ranked = sorted((c_["score"] / c_["applicable_max"], c) for c, c_ in cats.items() if c_["applicable_max"])
    weakest = ", ".join("<b>%s %s</b> %s/%d" % (c, cats[c]["name"], cats[c]["score"], cats[c]["applicable_max"])
                        for _, c in ranked[:2])
    pv = d.get("previous") or {}
    delta = ""
    if pv.get("total") is not None:
        diff = d["total"] - pv["total"]
        delta = '<div class="delta %s">이전 %s → %+d</div>' % ("up" if diff > 0 else "down" if diff < 0 else "", pv["total"], diff)
    active = [m for m in d["modules"] if not m["excluded"]]
    e1 = {i["id"]: i for i in d["items"]}["E1"]
    flows = d.get("flows", [])
    vals = {
        "REPO_NAME": md(d["repo"]), "DATE": d["measured_at"], "BRANCH": md(d.get("branch") or "git 아님"),
        "MODULES": "%d%s" % (len(active), " (제외 %d)" % (len(d["modules"]) - len(active)) if len(d["modules"]) > len(active) else ""),
        "DOCS": str(len(d["claude_md"])), "TOTAL": str(d["total"]), "DELTA": delta, "GRADE": d["grade"],
        "GRADE_COLOR": d["grade_color"], "SCRIPT_PTS": str(d["script_points"]), "JUDGE_PTS": str(d["judgment_points"]),
        "APPLICABLE": str(d["applicable_max"]), "WEAKEST": weakest, "SUMMARY": md(d.get("summary")),
        "STAT_MODULES": "%d/%d" % (len([m for m in active if m["doc"]]), len(active)),
        "STAT_PATHS": "–" if e1["status"] == "na" else "%s/%s" % (e1["num"], e1["den"]),
        "STAT_FLOWS": "%d/%d" % (len([f for f in flows if f.get("documented") is True]), len(flows)),
        "CATEGORY_ROWS": category_rows(d), "FLOWS": flows_table(flows),
        "STRENGTHS": strengths_cards(d.get("strengths", [])), "ACTIONS": actions_table(d.get("actions", [])),
    }
    out = open(a.template, encoding="utf-8").read()
    for k, v in vals.items():
        out = out.replace("{{%s}}" % k, v)
    open(a.html, "w", encoding="utf-8").write(out)
    print("채움: %s ({{STRUCTURE_MAP}}은 Claude가 그린다)" % a.html)


def cmd_check_html(a):
    html = open(a.html, encoding="utf-8").read()
    tpl = open(a.template, encoding="utf-8").read()
    style = re.compile(r"<style[^>]*>.*?</style>", re.S)
    problems = []
    html = re.sub(r"<!--.*?-->", "", html, flags=re.S)  # 주석 안의 예시는 보지 않는다
    if not re.search(r'<svg\s+class="map"', html):
        problems.append('구조 지도(<svg class="map">)가 없다')
    if style.findall(html) != style.findall(tpl):
        problems.append("<style>이 템플릿과 다르다(고치거나 더하지 않는다)")
    if re.search(r"\sstyle\s*=", html):
        problems.append("style 속성이 있다(템플릿 클래스나 SVG 속성을 쓴다)")
    if re.search(r"<link\b|<script\b[^>]*\bsrc=|@import|url\(\s*['\"]?https?:|<img\b[^>]*src=['\"]?https?:", html, re.I):
        problems.append("외부 자원을 불러온다")
    left = re.findall(r"\{\{[A-Z_]+\}\}", html)
    if left:
        problems.append("채우지 않은 자리: " + ", ".join(sorted(set(left))))
    for p in problems:
        print("FAIL\t" + p)
    if not problems:
        print("OK")
    sys.exit(1 if problems else 0)


def main():
    import argparse
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sp = p.add_subparsers(dest="cmd")
    m = sp.add_parser("measure")
    m.add_argument("repo")
    m.add_argument("--out", required=True)
    m.add_argument("--own", action="append", default=[])
    m.add_argument("--exclude", action="append", default=[])
    m.add_argument("--include", action="append", default=[])
    m.add_argument("--not-path", dest="not_path", action="append", default=[])
    m.add_argument("--fresh", action="store_true", help="이전 측정의 인자·흐름·연결을 이어받지 않는다")
    t = sp.add_parser("total")
    t.add_argument("json")
    f = sp.add_parser("fill")
    f.add_argument("json")
    f.add_argument("template")
    f.add_argument("html")
    h = sp.add_parser("check-html")
    h.add_argument("html")
    h.add_argument("template")
    a = p.parse_args()
    if a.cmd == "measure":
        cmd_measure(a)
    elif a.cmd == "total":
        cmd_total(a)
    elif a.cmd == "fill":
        cmd_fill(a)
    elif a.cmd == "check-html":
        cmd_check_html(a)
    else:
        p.print_help()
        sys.exit(2)


if __name__ == "__main__":
    main()
