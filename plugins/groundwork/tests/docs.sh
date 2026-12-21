#!/usr/bin/env bash
# Checks on the skill texts and manifests.
#   1_x, 2_x, 7_1   test plan plans/2026-12-21-0857-backend-architecture-and-scaffold-test-plan.md (Tasks 1, 2, 7)
#   n1_x, n5_1, n6_6  test plan plans/2026-12-21-1024-controllers-by-domain-and-sibling-cycles-test-plan.md
#   p_3   port wiring rule (one port, several implementations, wired only by the wiring code)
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

# 1.1 Skill nằm trong plugin
# 1.C1 (plan 2026-12-21-1024): Part 1 and the Rust reference were rewritten, so the comparison with
#       the 16/12 copy is gone; their content is checked by n1_1 to n1_3.
t_1_1() {
  need "SKILL.md exists" test -f "$SKILL_DIR/SKILL.md"
  need "rust reference exists" test -f "$SKILL_DIR/references/rust-axum-sqlx.md"
  need "nestjs reference exists" test -f "$SKILL_DIR/references/nestjs-typeorm.md"
  need "frontmatter name" has "$SKILL_DIR/SKILL.md" '^name: backend-clean-architecture$'
}

# 1.2 Reference NestJS theo 5 tầng
# 1.C2 (plan 2026-12-21-1024): no controllers/ folder; the module lives in application/{domain}/,
#       guards and middleware in infrastructure/http/.
t_1_2() {
  local f="$SKILL_DIR/references/nestjs-typeorm.md"
  need "nestjs reference exists" test -f "$f"
  for d in 'common/' 'ports/' 'application/' 'dto/' 'shared/' 'infrastructure/' 'http/' 'guards/' 'middleware/'; do
    need "tree has $d" has "$f" "[├└]── ${d}"
  done
  need "tree has no controllers/" lacks "$f" '[├└]── controllers/'
  need "module file lives in application/{domain}/" has "$f" 'application/\{domain\}/.*\.module\.ts|\{domain\}\.module\.ts.*application/\{domain\}'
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


# ---- plan 2026-12-21-1024 -----------------------------------------------------------------------

part1() { awk '/^## Part 1/{on=1} /^## Part 2/{on=0} on' "$1"; }
# general_before_framework FILE: the general rules come before the per-framework section.
general_before_framework() {
  local g f
  g="$(grep -niE '^#+ .*(general|the idea|ideas)' "$1" | head -1 | cut -d: -f1)"
  f="$(grep -niE '^#+ .*(per framework|by framework|framework)' "$1" | head -1 | cut -d: -f1)"
  [ -n "$g" ] && [ -n "$f" ] && [ "$g" -lt "$f" ]
}

# 1.1 Skill trình bày ý tưởng chung trước, framework sau
t_n1_1() {
  local f="$SKILL_DIR/SKILL.md" p1="$WORKDIR/part1.md"
  part1 "$f" > "$p1"
  need "general rules before the per-framework section" general_before_framework "$p1"
  need "API groups are not tied 1:1 to application modules" has "$p1" 'group.*(not|never).*(1:1|one-to-one|one to one|match|tied)|(not|never) (tied|mapped|matched).*(application )?module'
  need "one group may call use cases of several modules" has "$p1" 'several (application )?modules|more than one (application )?module'
  need "guards and middleware are HTTP tools in infrastructure/http/" has "$p1" 'infrastructure/http/'
  need "the only exception: routes/controllers use only infrastructure/http/" has "$p1" 'only (exception|infrastructure/http)'
  need "Rust: controllers/<group>/{routes,dto}/, always folders" has "$p1" 'controllers/(<group>|\{group\})/'
  need "always folders, even with one file" has "$p1" 'always (a )?folders?|even (with|for) (one|a single) file'
  need "NestJS: controller, module and dto/ in application/<domain>/" has "$p1" 'nestjs.*application/(<domain>|\{domain\})|application/(<domain>|\{domain\}).*nestjs'
  need "no flat controllers/routes|dto|guards|middleware" lacks "$p1" 'controllers/(routes|dto|guards|middleware)'
  need "no deslop" lacks "$f" 'deslop'
}

# 1.2 Skill giải thích quan điểm và các quy tắc mới
t_n1_2() {
  local f="$SKILL_DIR/SKILL.md"
  need "application answers why" has "$f" 'application.*(why|"why")'
  need "infrastructure answers what to do with this object" has "$f" 'what to do with (this|the|an) object'
  need "payment example: wallet repository, payment provider, update the balance" has "$f" 'wallet.*payment provider|payment provider.*wallet'
  need "use cases may call findOne/update directly" has "$f" 'findOne'
  need "don't wrap ORM calls in business-named methods" has "$f" "(don't|do not|never) wrap"
  need "infrastructure may use infrastructure one way (mail -> database)" has "$f" 'mail.*database'
  need "no sibling cycles, long ones included" has "$f" 'cycle'
  need "cycles of any length" has "$f" 'a → b → c → a|A → B → C → A|any length|longer'
  need "tests don't sleep or read the real clock" has "$f" 'sleep'
  need "inject a Clock" has "$f" 'Clock'
  need "AppState is a plain container" has "$f" 'AppState.*(container|public)'
}

# 1.3 Hai reference theo cấu trúc mới
t_n1_3() {
  local r="$SKILL_DIR/references/rust-axum-sqlx.md" n="$SKILL_DIR/references/nestjs-typeorm.md"
  need "rust: controllers/{group}/routes|dto in the tree" has "$r" '[├└]── \{group\}/'
  need "rust: routes/ under the group" has "$r" '[├└]── routes/'
  need "rust: infrastructure/http in the tree" has "$r" '[├└]── http/'
  need "rust: no flat controllers/routes or controllers/dto paths" lacks "$r" 'controllers/(routes|dto|guards|middleware)/'
  need "nestjs: application/{domain}/{domain}.controller.ts" has "$n" '\{domain\}\.controller\.ts'
  need "nestjs: no controllers/ paths" lacks "$n" 'controllers/(routes|dto|guards|middleware)'
  need "nestjs: Repository<Entity>" has "$n" 'extends Repository<'
  need "nestjs: framework=nestjs" has "$n" 'framework=nestjs'
}

# 5.1 Ví dụ Placement và README theo cấu trúc mới
t_n5_1() {
  local wp="$PLUGIN/skills/writing-plans/SKILL.md" rd="$ROOT/README.md"
  need "Placement example names an API group in controllers" has "$wp" 'controllers/[a-z]+/|API group'
  need "Placement example names a guard in infrastructure/http" has "$wp" 'infrastructure/http'
  need "writing-plans has no flat controllers/ paths" lacks "$wp" 'controllers/(routes|dto|guards|middleware)'
  need "README: API groups" has "$rd" 'API group'
  need "README: infrastructure/http" has "$rd" 'infrastructure/http'
  need "README: sibling cycles" has "$rd" 'cycle'
  need "README has no flat controllers/ paths" lacks "$rd" 'controllers/(routes|dto|guards|middleware)'
}

# 6.6 Skill hướng dẫn đối chiếu và ghi ngoại lệ
t_n6_6() {
  local bs="$PLUGIN/skills/backend-scaffold/SKILL.md" ca="$SKILL_DIR/SKILL.md"
  need "scaffold: an existing project is audited, nothing generated" has "$bs" 'scaffold\.sh --audit'
  need "scaffold: suggest each mismatch to the user" has "$bs" 'suggest'
  need "scaffold: exception= only for what the user keeps" has "$bs" 'exception=.*(keep|decline|doesn.t want|does not want)|(keep|decline|doesn.t want|does not want).*exception='
  need "scaffold: tell the user what was written" has "$bs" 'tell the user'
  need "scaffold: accepted fixes go through the groundwork chain" has "$bs" 'feature-development|groundwork chain'
  need "architecture: exception= is a temporary exception" has "$ca" 'exception=.*temporary|temporary.*exception='
  need "architecture: new code still follows the rules" has "$ca" 'new code'
  need "architecture: don't raise it again on every edit" has "$ca" "(don't|do not|never) (raise|repeat|mention)"
  need "architecture: to clean up, remove the line and fix the code" has "$ca" 'remove the (exception= )?line|delete the (exception= )?line'
}

WORKDIR="$(mktemp -d)"; trap 'rm -rf "$WORKDIR"' EXIT
# p_3 Port wiring: one port, several implementations, created and chosen only by the wiring code
t_p_3() {
  local f="$SKILL_DIR/SKILL.md" r="$SKILL_DIR/references/rust-axum-sqlx.md" n="$SKILL_DIR/references/nestjs-typeorm.md"
  local tr="$PLUGIN/skills/backend-scaffold/templates/rust-axum-sqlx/ARCHITECTURE.md"
  local tn="$PLUGIN/skills/backend-scaffold/templates/nestjs-typeorm/ARCHITECTURE.md"
  need "skill: Ports, providers and wiring section" has "$f" '^#### Ports, providers and wiring'
  need "skill: PayPal and mock implement one port" has "$f" 'PaypalProvider.*MockPaymentProvider.*implementing'
  need "skill: only the wiring code creates and chooses" has "$f" 'Only the wiring code creates and chooses'
  need "skill: Rust wires in main.rs" has "$f" 'Rust:\*\* the entry point \(`main.rs`\)'
  need "skill: NestJS wires per module" has "$f" "domain module that needs it"
  need "skill: dependency rule" has "$f" '❌ anything but the wiring code'
  need "skill: enforcement mentions port implementations" has "$f" 'port implementations in'
  need "rust: main.rs calls the factory" has "$r" 'mail::from_config\(&config\)'
  need "rust: port file named like its folder" has "$r" '// common/ports/mail.rs'
  need "nestjs: domain module imports the provider module" has "$n" 'imports: \[MailProviderModule\]'
  need "nestjs: provider module is not global" lacks "$n" '@Global\(\) factory'
  need "templates: one port, many implementations" has "$tr" 'One port, many implementations'
  need "templates: one port, many implementations (nest)" has "$tn" 'One port, many implementations'
}

ALL=(1_1 1_2 1_3 2_1 2_2 2_3 7_1 n1_1 n1_2 n1_3 n5_1 n6_6 p_3)
for id in "${@:-${ALL[@]}}"; do
  WHY=""
  "t_$id"
  if [ -z "$WHY" ]; then PASS=$((PASS+1)); echo "PASS $id"; else FAIL=$((FAIL+1)); printf 'FAIL %s\n%b' "$id" "$WHY"; fi
done
echo "docs: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
