#!/usr/bin/env bash
# Tests for skills/backend-scaffold (scaffold.sh and its templates), for test plan
# plans/2026-12-21-0857-backend-architecture-and-scaffold-test-plan.md (Tasks 4 and 5).
# Slow: builds real projects (cargo, npm) and downloads their dependencies.
# Run: bash plugins/groundwork/tests/scaffold.sh [test-id ...]   e.g. scaffold.sh 4_5 4_6
set -u

PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKILL="$PLUGIN/skills/backend-scaffold"
SCAFFOLD="$SKILL/scripts/scaffold.sh"
WORK="${SCAFFOLD_TEST_WORK:-$(mktemp -d)}"
[ -n "${SCAFFOLD_TEST_WORK:-}" ] || trap 'rm -rf "$WORK"' EXIT
RUST="$WORK/billing"
NEST="$WORK/billing-nest"

PASS=0; FAIL=0; WHY=""
fail() { WHY="${WHY}    - $1\n"; }
tail_of() { printf '%s' "$1" | tail -n 15; }

# Scaffold each stack once per run; later tests reuse the result.
ensure_rust() {
  [ -f "$WORK/rust.done" ] && return 0
  RUST_OUT="$(bash "$SCAFFOLD" --stack rust-axum-sqlx --name billing --dir "$RUST" 2>&1)"; RUST_RC=$?
  printf '%s' "$RUST_OUT" > "$WORK/rust.out"; printf '%s' "$RUST_RC" > "$WORK/rust.rc"; touch "$WORK/rust.done"
}
ensure_nest() {
  [ -f "$WORK/nest.done" ] && return 0
  NEST_OUT="$(bash "$SCAFFOLD" --stack nestjs-typeorm --name billing --dir "$NEST" 2>&1)"; NEST_RC=$?
  printf '%s' "$NEST_OUT" > "$WORK/nest.out"; printf '%s' "$NEST_RC" > "$WORK/nest.rc"; touch "$WORK/nest.done"
}

# run_in DIR CMD...: run a command in DIR, fail with its output tail when it exits non-zero.
run_in() {
  local dir="$1" out rc; shift
  out="$(cd "$dir" && "$@" 2>&1)"; rc=$?
  [ "$rc" -eq 0 ] || fail "'$*' exit $rc: $(tail_of "$out")"
}

free_port() { echo $(( 20000 + RANDOM % 20000 )); }

# get_health URL: wait up to 20 s for the URL, then print "<status> <body>".
get_health() {
  local i
  for i in $(seq 1 40); do
    if curl -s -o "$WORK/body" -w '%{http_code}' "$1" > "$WORK/code" 2>/dev/null; then
      echo "$(cat "$WORK/code") $(cat "$WORK/body")"; return 0
    fi
    sleep 0.5
  done
  echo "000 no-answer"
}

tree_sum() { (cd "$1" && find src -type f | LC_ALL=C sort | while IFS= read -r f; do cksum "$f"; done); }

check_no_placeholders() {
  local hits
  hits="$(grep -rlE '__NAME__|__CRATE__|__TITLE__' "$1" --exclude-dir=target --exclude-dir=node_modules --exclude-dir=dist 2>/dev/null || true)"
  [ -z "$hits" ] || fail "placeholders left in: $hits"
}

# 4.1 Sinh base Rust và mọi thứ xanh
t_4_1() {
  ensure_rust
  [ "$(cat "$WORK/rust.rc")" -eq 0 ] || { fail "scaffold exit $(cat "$WORK/rust.rc"): $(tail_of "$(cat "$WORK/rust.out")")"; return; }
  local o; o="$(cat "$WORK/rust.out")"
  for step in build test "layer check" "negative test"; do
    printf '%s' "$o" | grep -qiE "ok.*$step|$step.*ok" || fail "scaffold output does not report '$step' ok"
  done
  run_in "$RUST" cargo build
  run_in "$RUST" cargo test
  run_in "$RUST" cargo fmt --check
  run_in "$RUST" cargo clippy --all-targets -- -D warnings
  run_in "$RUST" make lint
}

# 4.2 Base có đúng khung và không có module nghiệp vụ
t_4_2() {
  ensure_rust
  local f
  for f in src/main.rs src/lib.rs src/common/mod.rs src/common/config.rs src/common/error.rs src/common/app_state.rs \
           src/common/clock.rs src/common/ports/mod.rs src/controllers/mod.rs src/controllers/dto/mod.rs \
           src/controllers/guards/mod.rs src/controllers/middleware/mod.rs src/controllers/routes/mod.rs \
           src/controllers/routes/health/mod.rs src/application/mod.rs src/shared/mod.rs \
           src/infrastructure/mod.rs src/infrastructure/database/mod.rs \
           Cargo.toml Makefile .github/workflows/ci.yml ARCHITECTURE.md CLAUDE.md README.md \
           .groundwork/layers scripts/check-layers.sh scripts/test-check-layers.sh; do
    [ -f "$RUST/$f" ] || fail "missing $f"
  done
  [ -d "$RUST/src/infrastructure/database/migrations" ] || fail "missing migrations folder"
  [ "$(ls "$RUST/src/common/ports")" = "mod.rs" ] || fail "common/ports holds more than mod.rs: $(ls "$RUST/src/common/ports")"
  [ "$(ls "$RUST/src/application")" = "mod.rs" ] || fail "application holds more than mod.rs: $(ls "$RUST/src/application")"
  [ "$(ls "$RUST/src/shared")" = "mod.rs" ] || fail "shared holds more than mod.rs: $(ls "$RUST/src/shared")"
  grep -q '^name = "billing"' "$RUST/Cargo.toml" || fail "Cargo.toml has no name billing"
  grep -q 'unwrap_used' "$RUST/Cargo.toml" || fail "Cargo.toml lacks the strict lints"
  grep -q '^language=rust' "$RUST/.groundwork/layers" || fail ".groundwork/layers is not language=rust"
  grep -q 'connect_lazy' "$RUST/src/infrastructure/database/mod.rs" || fail "database pool is not lazy"
  grep -q 'check-layers' "$RUST/Makefile" || fail "make lint does not run the layer check"
  check_no_placeholders "$RUST"
}

# 4.3 Route health trả lời thật
t_4_3() {
  ensure_rust
  local bin="$RUST/target/debug/billing" port pid res rc log="$WORK/rust-run.log"
  [ -x "$bin" ] || (cd "$RUST" && cargo build -q) || { fail "build failed"; return; }
  port="$(free_port)"
  DATABASE_URL=postgres://nobody@127.0.0.1:1/none RUN_MIGRATIONS=false BIND_ADDR="127.0.0.1:$port" "$bin" > "$log" 2>&1 &
  pid=$!
  res="$(get_health "http://127.0.0.1:$port/health")"
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  case "$res" in "200 "*'"status":"ok"'*) ;; *) fail "RUN_MIGRATIONS=false: got '$res', log: $(tail_of "$(cat "$log")")" ;; esac
  DATABASE_URL=postgres://nobody@127.0.0.1:1/none RUN_MIGRATIONS=true BIND_ADDR="127.0.0.1:$(free_port)" timeout 30 "$bin" > "$log" 2>&1
  rc=$?
  [ "$rc" -ne 0 ] && [ "$rc" -ne 124 ] || fail "RUN_MIGRATIONS=true without a database: exit $rc (want a non-zero exit, not a hang)"
  grep -qi 'migration' "$log" || fail "no migration error in the log: $(tail_of "$(cat "$log")")"
  grep -qi 'panicked' "$log" && fail "the service panicked: $(tail_of "$(cat "$log")")"
}

# 4.4 Test âm trong dự án mới bắt được vi phạm
t_4_4() {
  ensure_rust
  local before after out rc
  before="$(tree_sum "$RUST")"
  out="$(cd "$RUST" && bash scripts/test-check-layers.sh 2>&1)"; rc=$?
  after="$(tree_sum "$RUST")"
  [ "$rc" -eq 0 ] || fail "test-check-layers exit $rc: $(tail_of "$out")"
  for case_ in "routes" "module" "vendor"; do
    printf '%s' "$out" | grep -qiE "caught.*$case_|$case_.*caught" || fail "no 'caught' line for $case_ in: $(tail_of "$out")"
  done
  [ "$before" = "$after" ] || fail "the real source tree changed"
}

# 4.5 Từ chối đầu vào sai
t_4_5() {
  local d out rc
  d="$WORK/notempty"; mkdir -p "$d"; echo keep > "$d/file"
  out="$(bash "$SCAFFOLD" --stack rust-axum-sqlx --name billing --dir "$d" 2>&1)"; rc=$?
  [ "$rc" -ne 0 ] || fail "non-empty dir: exit 0"
  printf '%s' "$out" | grep -qi 'not empty' || fail "non-empty dir: message: $out"
  [ "$(ls -A "$d")" = "file" ] || fail "non-empty dir: something was written"

  d="$WORK/badstack"
  out="$(bash "$SCAFFOLD" --stack go-gin --name billing --dir "$d" 2>&1)"; rc=$?
  [ "$rc" -ne 0 ] || fail "bad stack: exit 0"
  printf '%s' "$out" | grep -qi 'not supported' || fail "bad stack: message: $out"
  printf '%s' "$out" | grep -q 'rust-axum-sqlx' && printf '%s' "$out" | grep -q 'nestjs-typeorm' || fail "bad stack: valid stacks not listed: $out"
  [ ! -e "$d" ] || [ -z "$(ls -A "$d")" ] || fail "bad stack: something was written"

  d="$WORK/badname"
  out="$(bash "$SCAFFOLD" --stack rust-axum-sqlx --name "Billing Service" --dir "$d" 2>&1)"; rc=$?
  [ "$rc" -ne 0 ] || fail "bad name: exit 0"
  printf '%s' "$out" | grep -qi 'kebab-case' || fail "bad name: message: $out"
  [ ! -e "$d" ] || [ -z "$(ls -A "$d")" ] || fail "bad name: something was written"

  d="$WORK/noname"
  out="$(bash "$SCAFFOLD" --stack rust-axum-sqlx --dir "$d" 2>&1)"; rc=$?
  [ "$rc" -ne 0 ] || fail "missing name: exit 0"
  printf '%s' "$out" | grep -qiE 'missing.*--name|--name.*required' || fail "missing name: message: $out"
  [ ! -e "$d" ] || [ -z "$(ls -A "$d")" ] || fail "missing name: something was written"
}

# 4.6 SKILL.md của backend-scaffold mô tả đúng quy trình
t_4_6() {
  local f="$SKILL/SKILL.md"
  [ -f "$f" ] || { fail "SKILL.md missing"; return; }
  grep -q '^name: backend-scaffold$' "$f" || fail "frontmatter name"
  grep -qiE 'stack' "$f" && grep -qiE 'name' "$f" && grep -qiE 'dir' "$f" || fail "does not ask stack, name, dir"
  grep -q 'scaffold.sh' "$f" || fail "does not run scaffold.sh"
  grep -qiE "(never|don't|do not) write .*(skeleton|files).* by hand|not by writing .* by hand" "$f" || fail "does not forbid writing the skeleton by hand"
  grep -qiE "(don't|do not|never) ask .*module" "$f" || fail "does not say not to ask for business modules"
  grep -qiE 'report' "$f" || fail "does not report the self-check results"
  grep -q 'backend-clean-architecture' "$f" || fail "does not point to backend-clean-architecture"
}

# 5.1 Sinh base NestJS và mọi thứ xanh
t_5_1() {
  ensure_nest
  [ "$(cat "$WORK/nest.rc")" -eq 0 ] || { fail "scaffold exit $(cat "$WORK/nest.rc"): $(tail_of "$(cat "$WORK/nest.out")")"; return; }
  local o; o="$(cat "$WORK/nest.out")"
  for step in build test "layer check" "negative test"; do
    printf '%s' "$o" | grep -qiE "ok.*$step|$step.*ok" || fail "scaffold output does not report '$step' ok"
  done
  run_in "$NEST" npm run build
  run_in "$NEST" npm test
  run_in "$NEST" npm run lint
  run_in "$NEST" bash scripts/check-layers.sh
}

# 5.2 Base NestJS đúng khung 5 tầng
t_5_2() {
  ensure_nest
  local f
  for f in src/main.ts src/app.module.ts src/common/config/configuration.ts src/common/config/env.validation.ts \
           src/common/errors/app.error.ts src/controllers/middleware/all-exceptions.filter.ts \
           src/controllers/routes/health/health.module.ts src/controllers/routes/health/health.controller.ts \
           src/controllers/dto/health.dto.ts src/infrastructure/database/database.module.ts \
           src/infrastructure/database/data-source.ts package.json .groundwork/layers \
           scripts/check-layers.sh scripts/test-check-layers.sh ARCHITECTURE.md CLAUDE.md README.md .github/workflows/ci.yml; do
    [ -f "$NEST/$f" ] || fail "missing $f"
  done
  for d in src/common/ports src/controllers/guards src/infrastructure/database/migrations; do
    [ -d "$NEST/$d" ] || fail "missing folder $d"
  done
  [ "$(ls -A "$NEST/src/application")" = ".gitkeep" ] || fail "application is not empty: $(ls -A "$NEST/src/application")"
  [ "$(ls -A "$NEST/src/shared")" = ".gitkeep" ] || fail "shared is not empty: $(ls -A "$NEST/src/shared")"
  [ "$(ls -A "$NEST/src/common/ports")" = ".gitkeep" ] || fail "common/ports is not empty: $(ls -A "$NEST/src/common/ports")"
  grep -q '"name": "billing"' "$NEST/package.json" || fail "package.json has no name billing"
  grep -q '^language=typescript' "$NEST/.groundwork/layers" || fail ".groundwork/layers is not language=typescript"
  check_no_placeholders "$NEST"
}

# 5.3 Route health NestJS trả lời thật
t_5_3() {
  ensure_nest
  local port pid res log="$WORK/nest-run.log"
  [ -f "$NEST/dist/main.js" ] || (cd "$NEST" && npm run build >/dev/null 2>&1) || { fail "build failed"; return; }
  port="$(free_port)"
  (cd "$NEST" && DATABASE_URL=postgres://nobody@127.0.0.1:1/none RUN_MIGRATIONS=false PORT="$port" exec node dist/main.js) > "$log" 2>&1 &
  pid=$!
  res="$(get_health "http://127.0.0.1:$port/health")"
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  case "$res" in "200 "*'"status":"ok"'*) ;; *) fail "got '$res', log: $(tail_of "$(cat "$log")")" ;; esac
}

# 5.4 Test âm trong dự án NestJS bắt được vi phạm
t_5_4() {
  ensure_nest
  local before after out rc
  before="$(tree_sum "$NEST")"
  out="$(cd "$NEST" && bash scripts/test-check-layers.sh 2>&1)"; rc=$?
  after="$(tree_sum "$NEST")"
  [ "$rc" -eq 0 ] || fail "test-check-layers exit $rc: $(tail_of "$out")"
  for case_ in "routes" "module" "vendor"; do
    printf '%s' "$out" | grep -qiE "caught.*$case_|$case_.*caught" || fail "no 'caught' line for $case_ in: $(tail_of "$out")"
  done
  printf '%s' "$out" | grep -qiE 'alias' || fail "no alias-import case in: $(tail_of "$out")"
  [ "$before" = "$after" ] || fail "the real source tree changed"
}

ALL=(4_5 4_6 4_1 4_2 4_3 4_4 5_1 5_2 5_3 5_4)
for id in "${@:-${ALL[@]}}"; do
  WHY=""
  "t_$id"
  if [ -z "$WHY" ]; then PASS=$((PASS+1)); echo "PASS $id"; else FAIL=$((FAIL+1)); printf 'FAIL %s\n%b' "$id" "$WHY"; fi
done
echo "scaffold tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
