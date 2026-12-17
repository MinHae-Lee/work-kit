#!/usr/bin/env bash
# 작은 C 레포: 소스, 헤더, 테스트, Makefile, README. CLAUDE.md는 없다.
set -euo pipefail
mkdir -p src include tests
printf '#pragma once\nint add(int a, int b);\n' > include/calc.h
printf '#include "calc.h"\nint add(int a, int b) { return a + b; }\n' > src/calc.c
printf '#include <assert.h>\n#include "calc.h"\nint main(void) { assert(add(1, 2) == 3); return 0; }\n' > tests/calc_test.c
printf 'test:\n\tcc -Iinclude src/calc.c tests/calc_test.c -o calc_test && ./calc_test\n' > Makefile
printf '# calc\n\n`make test`로 테스트합니다.\n' > README.md
git init -q && git -c user.name=t -c user.email=t@example.com add . \
  && git -c user.name=t -c user.email=t@example.com commit -qm init
