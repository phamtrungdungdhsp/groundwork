#!/usr/bin/env bash
# Checks on the skill texts and manifests.
#   1_x, 2_x, 7_1   test plan plans/2026-12-21-0857-backend-architecture-and-scaffold-test-plan.md (Tasks 1, 2, 7)
#   n1_x, n5_1, n6_6  test plan plans/2026-12-21-1024-controllers-by-domain-and-sibling-cycles-test-plan.md
#   p_3   port wiring rule (one port, several implementations, wired only by the wiring code)
#   m2_x to m5_x  test plan plans/2026-12-26-1023-pm-assistant-and-agents-test-plan.md (Tasks 2 to 5)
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
# 5.C1 (plan 2026-12-26-1023): pair-planning was removed, so its two checks are gone.
t_2_1() {
  local wp="$PLUGIN/skills/writing-plans/SKILL.md"
  need "writing-plans template has **Placement:**" has "$wp" '^\*\*Placement:\*\*'
  need "writing-plans explains Placement" has "$wp" "^### Writing a task's Placement"
  need "writing-plans: module, layer, port, route" has "$wp" 'module.*layer.*port.*route|module.*tầng'
  need "writing-plans: no function names" has "$wp" 'not function names|no function names'
  need "writing-plans points to backend-clean-architecture" has "$wp" 'backend-clean-architecture'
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

# 2.3 README và pm-assistant nhắc tới skill mới
# 5.C2 (plan 2026-12-26-1023): feature-development was replaced by pm-assistant.
t_2_3() {
  local r="$ROOT/README.md" fd="$PLUGIN/skills/pm-assistant/SKILL.md"
  for f in "$r" "$fd"; do
    need "$(basename "$(dirname "$f")")/$(basename "$f") mentions backend-clean-architecture" has "$f" 'backend-clean-architecture'
    need "$(basename "$(dirname "$f")")/$(basename "$f") mentions backend-scaffold" has "$f" 'backend-scaffold'
  done
}

# 7.1 Version đồng bộ ở mọi nơi
# 5.C3 (plan 2026-12-26-1023): the version is 0.13.2.
t_7_1() {
  need "plugin.json 0.15.0" has "$PLUGIN/plugin.json" '"version": "0\.15\.0"'
  need ".claude-plugin/plugin.json 0.15.0" has "$PLUGIN/.claude-plugin/plugin.json" '"version": "0\.15\.0"'
  need "marketplace.json 0.15.0" has "$ROOT/.claude-plugin/marketplace.json" '"version": "0\.15\.0"'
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

# ---- plan 2026-12-26-1023: PM assistant and agents ----
AGENTS="$PLUGIN/agents"
PM="$PLUGIN/skills/pm-assistant/SKILL.md"
fm() { awk 'NR==1 && /^---$/ {f=1; next} f && /^---$/ {exit} f' "$1"; }   # frontmatter of FILE
fm_has()   { fm "$1" | grep -qiE -- "$2"; }
fm_lacks() { ! fm "$1" | grep -qiE -- "$2"; }

# 2.1 Bốn agent, đúng tên, ba và tech-lead không có tool sửa file
t_m2_1() {
  local a
  for a in ba tech-lead dev tester; do
    need "agents/$a.md exists" test -f "$AGENTS/$a.md"
    need "agents/$a.md is named $a" fm_has "$AGENTS/$a.md" "^name: $a\$"
    need "agents/$a.md has a description" fm_has "$AGENTS/$a.md" '^description: .{40,}'
    need "agents/$a.md: not the coordinator, never talks to the user" has "$AGENTS/$a.md" 'not the coordinator.*never (to )?the user'
  done
  for a in ba tech-lead; do
    need "agents/$a.md lists its tools" fm_has "$AGENTS/$a.md" '^tools: .*Read'
    need "agents/$a.md has no Edit or Write tool" fm_lacks "$AGENTS/$a.md" '^tools:.*(Edit|Write)'
    need "agents/$a.md returns file:line" has "$AGENTS/$a.md" 'file:line'
    need "agents/$a.md has a Not checked part" has "$AGENTS/$a.md" '\*\*Not checked:\*\*'
  done
  need "tech-lead raises the lost response" has "$AGENTS/tech-lead.md" '\*\*Lost response:\*\*'
  need "tech-lead raises data loss" has "$AGENTS/tech-lead.md" '\*\*Data loss:\*\*'
}

# 2.2 dev và tester nạp sẵn đúng skill
t_m2_2() {
  need "dev has a turn limit" fm_has "$AGENTS/dev.md" '^maxTurns: 150$'
  need "dev preloads test-driven-development" fm_has "$AGENTS/dev.md" '^ *- test-driven-development$'
  need "tester preloads verify-change" fm_has "$AGENTS/tester.md" '^ *- verify-change$'
  need "dev never edits the plan or test plan" has "$AGENTS/dev.md" 'Never edit the plan or the test plan'
  need "tester: no evidence, no pass" has "$AGENTS/tester.md" 'No evidence, no pass'
  need "tester ignores the diff" has "$AGENTS/tester.md" 'diff'
}

# 3.1 Thẻ task đủ 5 phần, mỗi test case một dòng
t_m3_1() {
  local k
  for k in 'Scenario' 'Database' 'Solution' 'Decisions / Rules' 'Tests'; do
    need "card has **$k:**" has "$PM" "^\*\*$k:\*\*"
  done
  need "tests are one line each" has "$PM" 'Tests are one line each'
  for k in 'Uses' 'On' 'Runs' 'Rejected'; do
    need "solution has $k:" has "$PM" "^- $k: "
  done
  need "general solutions are refused" has "$PM" 'are not Solutions'
  need "tech-lead returns Uses / On / Runs" has "$AGENTS/tech-lead.md" '^  - Runs: '
  need "frontmatter name" has "$PM" '^name: pm-assistant$'
  need "files are written in English" has "$PM" 'Everything written to a file is in English'
}

# 3.2 Một lần duyệt, sau đó mới viết hai file
t_m3_2() {
  need "solution says when it is our own code" has "$PM" 'Say when it is our own code'
  need "the rest at once only when asked" has "$PM" 'only when the user asks for the rest at once'
  need "a later card that changes an approved one is approved too" has "$PM" 'get that change approved too'
  need "no code before the last card" has "$PM" 'No code is written before the last card is approved'
  need "tester that can't write the verification file" has "$PM" "Copied by the coordinator from the tester's report"
  need ".gitattributes keeps scripts on LF" has "$ROOT/.gitattributes" '^\*\.sh text eol=lf$'
  need "CI runs the hook tests on Windows" has "$ROOT/.github/workflows/groundwork-tests.yml" 'windows-latest'
  need "pm-assistant has the code map section" has "$PM" '^## The code map'
  need "the map finds, it never answers" has "$PM" 'The map finds; it never answers'
  need "first-time setup asks the user once" has "$PM" 'wait for their yes'
  need "setup writes code-map.conf" has "$PM" 'app=<folder, from the project root>'
  for k in ba tech-lead dev; do
    need "$k starts from the code map" has "$AGENTS/$k.md" 'Start from the code map when there is one'
    need "$k still reads the code" has "$AGENTS/$k.md" 'read the code before you claim anything about it'
  done
  need "README documents the code map" has "$ROOT/README.md" 'GROUNDWORK_CODE_MAP=0'
  need "templates ignore the map" has "$PLUGIN/skills/backend-scaffold/templates/rust-axum-sqlx/.gitignore" '^\.groundwork/code-map\.md$'
  need "templates ignore the map (nestjs)" has "$PLUGIN/skills/backend-scaffold/templates/nestjs-typeorm/.gitignore" '^\.groundwork/code-map\.md$'
  need "readable by a non-technical reader, in order" has "$PM" 'Readable by someone who is not technical, in an order they can follow'
  need "task list comes first" has "$PM" '^### 3a. The task list'
  need "no detail before the list is approved" has "$PM" 'Nothing is detailed before the list is approved'
  need "one card per message" has "$PM" '^### 3b. One card per message'
  need "never two cards in one message" has "$PM" 'Never two cards in one message'
  need "stop and wait after each card" has "$PM" 'After each card, stop and wait'
  need "files are written after the approval" has "$PM" 'After the last card is approved, write the full plan'
  need "no second approval" has "$PM" "don't need a second approval"
  need "files only spell out the cards" has "$PM" 'The files only spell out the cards'
  need "a new decision goes back to the user" has "$PM" 'go back to the user'
}

# 3.3 Rule 50/50 và ghi lại mọi quyết định
t_m3_3() {
  need "asks only on a real 50/50" has "$PM" 'real 50/50'
  need "hard stops section" has "$PM" '^### Hard stops'
  need "dev still red: sent back once, then stop" has "$PM" 'You may send it back once.*If it comes back red again, stop'
  need "verification: three fix rounds, then stop" has "$PM" 'survives three fix rounds'
  need "same failure twice for the same reason" has "$PM" 'fails twice for the same reason'
  need "the stop report says what was tried and ruled out" has "$PM" 'what was tried, what was ruled out'
  need "a hook block is a signal to stop" has "$PM" 'a block is a signal to stop, never something to get around'
  need "marker stays after a hard stop" has "$PM" 'Leave `plans/\.groundwork-active` in place'
  need "writes every decision down" has "$PM" 'Write every decision down'
  need "only the coordinator edits the test plan" has "$PM" 'Only you edit the test plan'
  need "the coordinator does not read the project to answer" has "$PM" "You don't read the project to answer; agents do"
  need "routing table: ba, tech-lead, dev, tester" has "$PM" '`ba` and `tech-lead`'
  need "tester gets only the three paths" has "$PM" 'only the plan, the test plan and the verification file path'
}

# 3.4 Mẫu report đủ 5 mục
t_m3_4() {
  local k
  for k in 'Result' 'Decisions I made' 'Bugs found and fixed' 'Changed in the test plan' 'Please look at'; do
    need "report has ## $k" has "$PM" "^## $k\$"
  done
  need "report file name" has "$PM" 'slug>-report\.md'
}

# 3.6 Đọc code trước khi lên thẻ
t_m3_6() {
  need "requirement first, then the code" has "$PM" '^## Step 2 - The requirement first, then the code'
  need "no code is read while the requirement is open" has "$PM" 'Make the requirement clear with the user\. No code is read yet'
  need "ba only for one fact during the discussion" has "$PM" 'send `ba` with exactly that question and nothing wider'
  need "the user confirms the requirement before agents" has "$PM" 'wait for the user to confirm it\. The agents come after that'
  need "a question about the system goes straight to the team" has "$PM" 'the code is the answer\. Go to 2c'
  need "nothing about existing code from memory" has "$PM" 'Nothing about existing code is said from memory'
  need "file:line required" has "$PM" 'file:line'
  need "not checked label" has "$PM" '"not checked"'
  need "card has **Code today:**" has "$PM" '^\*\*Code today:\*\*'
}

# 4.1 TDD có mục lost response / data loss
t_m4_1() {
  local f="$PLUGIN/skills/test-driven-development/SKILL.md"
  need "section" has "$f" '^\*\*Lost response and data loss\.\*\*'
  need "the example: B does the work, the response never reaches A" has "$f" 'response never reaches A'
  need "idempotency key" has "$f" 'idempotency key'
  need "record pending before the call" has "$f" 'record "pending"'
  need "reconcile" has "$f" 'reconcile job'
  need "report when the plan is silent" has "$f" "don't ship the gap silently"
  need "reports to the coordinator" has "$f" 'The coordinator: the agent that gave you the work'
}

# 4.2 writing-plans yêu cầu nêu data loss
t_m4_2() {
  local f="$PLUGIN/skills/writing-plans/SKILL.md"
  need "section" has "$f" '^### Failures to raise'
  need "lost response" has "$f" '^- \*\*Lost response\.\*\*'
  need "data loss" has "$f" '^- \*\*Data loss\.\*\*'
  need "every call that changes another service" has "$f" 'Every call that changes something in another service'
  need "say so when there is no handling" has "$f" 'never leave it silent'
}

# 4.3 writing-test-plan yêu cầu case mất response
t_m4_3() {
  local f="$PLUGIN/skills/writing-test-plan/SKILL.md"
  need "lost response case" has "$f" '^- \*\*Lost response:\*\*.*response never arrives'
  need "both sides agree, done once" has "$f" 'both sides agree'
  need "data loss case" has "$f" '^- \*\*Data loss:\*\*'
}

# 4.4 Không còn nhắc skill đã xóa
t_m4_4() {
  local hits
  hits="$(grep -rnE 'feature-development|pair-development|pair-planning|`discovery`' "$PLUGIN/skills" "$PLUGIN/agents" "$PLUGIN/hooks/hooks.json" "$PLUGIN/hooks/session-start.sh" "$ROOT/.claude-plugin/marketplace.json" "$PLUGIN/plugin.json" "$PLUGIN/.claude-plugin/plugin.json" 2>/dev/null)"
  need "no file names a removed skill: $(printf '%s' "$hits" | head -3 | tr '\n' ' ')" test -z "$hits"
  need "verify-change reports to the coordinator" has "$PLUGIN/skills/verify-change/SKILL.md" 'report to the coordinator'
  need "course-correct: list, then one card at a time" has "$PLUGIN/skills/course-correct/SKILL.md" '^## Step 4 - The correction list, then one card at a time'
}

# 5.1 Bốn skill cũ không còn
t_m5_1() {
  local s
  for s in feature-development pair-development pair-planning discovery; do
    need "skills/$s is gone" test ! -e "$PLUGIN/skills/$s"
  done
}

# 5.3 README mô tả luồng mới và giới hạn trên Codex
t_m5_3() {
  local r="$ROOT/README.md"
  need "README: pm-assistant" has "$r" 'pm-assistant'
  need "README: the four agents" has "$r" '`ba`.*`tech-lead`.*`dev`.*`tester`'
  need "README: session-start.sh" has "$r" 'session-start\.sh'
  need "README: GROUNDWORK_PM=0" has "$r" 'GROUNDWORK_PM=0'
  need "README: role limits hook" has "$r" '^\*\*Role limits\.\*\*.*roles\.sh'
  need "README: GROUNDWORK_ROLE_LIMITS=0" has "$r" 'GROUNDWORK_ROLE_LIMITS=0'
  need "README: what stays an instruction" has "$r" 'What stays an instruction'
  need "README: Codex does not coordinate" has "$r" 'Codex.*(no agents|does not coordinate|doesn.t coordinate|without the agents)'
  need "README names no removed skill" lacks "$r" 'feature-development/|pair-development|pair-planning'
}

ALL=(1_1 1_2 1_3 2_1 2_2 2_3 7_1 n1_1 n1_2 n1_3 n5_1 n6_6 p_3 m2_1 m2_2 m3_1 m3_2 m3_3 m3_4 m3_6 m4_1 m4_2 m4_3 m4_4 m5_1 m5_3)
for id in "${@:-${ALL[@]}}"; do
  WHY=""
  "t_$id"
  if [ -z "$WHY" ]; then PASS=$((PASS+1)); echo "PASS $id"; else FAIL=$((FAIL+1)); printf 'FAIL %s\n%b' "$id" "$WHY"; fi
done
echo "docs: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
