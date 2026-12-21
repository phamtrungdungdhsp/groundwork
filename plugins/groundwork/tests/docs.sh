#!/usr/bin/env bash
# Checks on the skill texts and manifests, for test plan
# plans/2026-12-21-0857-backend-architecture-and-scaffold-test-plan.md (Tasks 1, 2 and 7).
# Run: bash plugins/groundwork/tests/docs.sh [test-id ...]   e.g. docs.sh 1_1 2_2
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
PLUGIN="$ROOT/plugins/groundwork"
SKILL_DIR="$PLUGIN/skills/backend-clean-architecture"
SOURCE_DIR="${GROUNDWORK_SOURCE_SKILL:-$HOME/.claude/skills/backend-clean-architecture}"

PASS=0; FAIL=0; WHY=""
need() { # need DESCRIPTION COMMAND...: run COMMAND, record DESCRIPTION when it fails
  local what="$1"; shift
  if ! "$@" >/dev/null 2>&1; then WHY="${WHY}    - ${what}\n"; fi
}
has()   { grep -qiE -- "$2" "$1"; }
lacks() { ! grep -qiE -- "$2" "$1"; }

# 1.1 Skill nằm trong plugin, đúng bản 16/12
t_1_1() {
  need "SKILL.md exists" test -f "$SKILL_DIR/SKILL.md"
  need "rust reference exists" test -f "$SKILL_DIR/references/rust-axum-sqlx.md"
  need "nestjs reference exists" test -f "$SKILL_DIR/references/nestjs-typeorm.md"
  need "frontmatter name" has "$SKILL_DIR/SKILL.md" '^name: backend-clean-architecture$'
  if [ -d "$SOURCE_DIR" ]; then
    need "rust reference identical to the 16/12 copy" cmp -s "$SKILL_DIR/references/rust-axum-sqlx.md" "$SOURCE_DIR/references/rust-axum-sqlx.md"
    # Part 1 (the rules) must be unchanged: everything from "## Part 1" up to "## Part 2".
    part1() { awk '/^## Part 1/{on=1} /^## Part 2/{on=0} on' "$1"; }
    need "Part 1 rules identical to the 16/12 copy" cmp -s <(part1 "$SKILL_DIR/SKILL.md") <(part1 "$SOURCE_DIR/SKILL.md")
  else
    WHY="${WHY}    - source copy $SOURCE_DIR not found (set GROUNDWORK_SOURCE_SKILL)\n"
  fi
}

# 1.2 Reference NestJS theo 5 tầng
t_1_2() {
  local f="$SKILL_DIR/references/nestjs-typeorm.md"
  need "nestjs reference exists" test -f "$f"
  for d in 'common/' 'ports/' 'controllers/' 'routes/' 'dto/' 'guards/' 'middleware/' 'application/' 'shared/' 'infrastructure/'; do
    need "tree has $d" has "$f" "[├└]── ${d}"
  done
  need "module file lives under controllers/routes/<domain>/" has "$f" 'controllers/routes/\{?domain\}?/.*\.module\.ts|\{domain\}\.module\.ts.*controllers/routes'
  need "port + provider factory with <DEP>_PROVIDER" has "$f" '_PROVIDER'
  need "no 'not yet updated'" lacks "$f" 'not yet updated'
  need "no modules/ folder" lacks "$f" '[├└]── modules/'
  need "SKILL.md Part 2 has no 'not yet updated'" lacks "$SKILL_DIR/SKILL.md" 'not yet updated'
}

# 1.3 Skill có mục Enforcement
t_1_3() {
  local f="$SKILL_DIR/SKILL.md"
  need "Enforcement section" has "$f" '^#+ .*Enforcement'
  need "mentions .groundwork/layers" has "$f" '\.groundwork/layers'
  need "mentions scripts/check-layers.sh" has "$f" 'scripts/check-layers\.sh'
  need "mentions the hook" has "$f" 'hook'
  need "mentions backend-scaffold" has "$f" 'backend-scaffold'
}

# 2.1 Plan có field Placement cho task backend
t_2_1() {
  local wp="$PLUGIN/skills/writing-plans/SKILL.md" pp="$PLUGIN/skills/pair-planning/SKILL.md"
  need "writing-plans template has **Placement:**" has "$wp" '^\*\*Placement:\*\*'
  need "writing-plans explains Placement" has "$wp" "^### Writing a task's Placement"
  need "writing-plans: module, layer, port, route" has "$wp" 'module.*layer.*port.*route|module.*tầng'
  need "writing-plans: no function names" has "$wp" 'not function names|no function names'
  need "writing-plans points to backend-clean-architecture" has "$wp" 'backend-clean-architecture'
  need "pair-planning asks for Placement" has "$pp" 'Placement'
  need "pair-planning points to backend-clean-architecture" has "$pp" 'backend-clean-architecture'
}

# 2.2 TDD load quy tắc và chạy layer check
t_2_2() {
  local f="$PLUGIN/skills/test-driven-development/SKILL.md"
  need "loads backend-clean-architecture for backend projects" has "$f" 'load .*backend-clean-architecture'
  need "loads the reference for the stack" has "$f" 'reference.*stack'
  need "priority: project rules > skill > general heuristic" has "$f" "project's own rules.*backend-clean-architecture.*Step 2"
  need "layer check after each task, red means not done" has "$f" 'layer check.*(not done|isn.t done)'
  need "clean-build check lists the layer check" has "$f" 'clean checkout.*layer check|layer check.*clean checkout'
}

# 2.3 README và feature-development nhắc tới skill mới
t_2_3() {
  local r="$ROOT/README.md" fd="$PLUGIN/skills/feature-development/SKILL.md"
  for f in "$r" "$fd"; do
    need "$(basename "$(dirname "$f")")/$(basename "$f") mentions backend-clean-architecture" has "$f" 'backend-clean-architecture'
    need "$(basename "$(dirname "$f")")/$(basename "$f") mentions backend-scaffold" has "$f" 'backend-scaffold'
  done
}

# 7.1 Version đồng bộ ở mọi nơi
t_7_1() {
  need "plugin.json 0.12.0" has "$PLUGIN/plugin.json" '"version": "0\.12\.0"'
  need ".claude-plugin/plugin.json 0.12.0" has "$PLUGIN/.claude-plugin/plugin.json" '"version": "0\.12\.0"'
  need "marketplace.json 0.12.0" has "$ROOT/.claude-plugin/marketplace.json" '"version": "0\.12\.0"'
  need "README: backend-clean-architecture" has "$ROOT/README.md" 'backend-clean-architecture'
  need "README: backend-scaffold" has "$ROOT/README.md" 'backend-scaffold'
  need "README: layer check hook" has "$ROOT/README.md" 'layers\.sh'
  need "README: removing the separately installed skill" has "$ROOT/README.md" '~/\.claude/skills/backend-clean-architecture'
}

ALL=(1_1 1_2 1_3 2_1 2_2 2_3 7_1)
for id in "${@:-${ALL[@]}}"; do
  WHY=""
  "t_$id"
  if [ -z "$WHY" ]; then PASS=$((PASS+1)); echo "PASS $id"; else FAIL=$((FAIL+1)); printf 'FAIL %s\n%b' "$id" "$WHY"; fi
done
echo "docs: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
