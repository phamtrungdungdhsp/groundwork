#!/usr/bin/env bash
# Tests for skills/backend-scaffold/scripts/check-layers.sh.
#   3_x   test plan plans/2026-12-21-0857-backend-architecture-and-scaffold-test-plan.md (Task 3)
#   n2_x, n3_x, n6_x   test plan plans/2026-12-21-1024-controllers-by-domain-and-sibling-cycles-test-plan.md
#         (Task 2, Task 3, Task 6 cases 6.4 and 6.5)
#   p_x   port wiring: implementations of a port are named only by the wiring code (entry files,
#         NestJS *.module.ts in application/) and test code
# Run: bash plugins/groundwork/tests/check-layers.sh [test-id ...]   e.g. check-layers.sh 3_2 n3_2
set -u

PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$PLUGIN/skills/backend-scaffold/scripts/check-layers.sh"
SCAFFOLD="$PLUGIN/skills/backend-scaffold/scripts/scaffold.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASS=0; FAIL=0; WHY=""
fail() { WHY="${WHY}    - $1\n"; }

# put FILE CONTENT: write a fixture file, creating folders.
# Content may use \n for line breaks (TypeScript fixtures are written with $"..." because of the quotes).
put() { mkdir -p "$(dirname "$1")"; printf '%b\n' "$2" > "$1"; }

# A clean Rust service: every import follows the rules, including the tricky but legal ones.
# Controllers are API groups (health, checkout, admin) that do not match the application modules.
# 2.C1: fixture moved from controllers/{routes,dto,guards,middleware} to controllers/<group>/{routes,dto}
#       and infrastructure/http/{guards,middleware}.
rust_fixture() {
  local p="$1" s="$1/src"
  put "$p/.groundwork/layers" $'language=rust\nsrc=src\nvendors=stripe'
  put "$s/lib.rs" $'pub mod application;\npub mod common;\npub mod controllers;\npub mod infrastructure;\npub mod shared;'
  put "$s/main.rs" $'use billing::controllers;\nfn main() { let _ = controllers::router; }'
  put "$s/common/mod.rs" $'pub mod config;\npub mod ports;'
  put "$s/common/config.rs" 'pub struct Config;'
  put "$s/common/ports/mod.rs" 'pub mod mail;'
  put "$s/common/ports/mail.rs" 'pub trait Mail {}'
  put "$s/infrastructure/mod.rs" $'pub mod database;\npub mod http;'
  put "$s/infrastructure/database/mod.rs" $'use crate::common::config::Config;\npub fn pool(_: &Config) {}'
  put "$s/infrastructure/http/mod.rs" $'pub mod guards;\npub mod middleware;'
  put "$s/infrastructure/http/guards/mod.rs" 'pub mod auth;'
  put "$s/infrastructure/http/guards/auth.rs" $'use crate::common::config::Config;\nuse crate::infrastructure::database;\npub struct CurrentUser;\npub fn check(_: &Config) { let _ = database::pool; }'
  put "$s/infrastructure/http/middleware/mod.rs" $'use crate::common::config::Config;\npub fn trace(_: &Config) {}'
  put "$s/shared/mod.rs" 'pub mod pricing;'
  put "$s/shared/pricing.rs" $'use crate::common::config::Config;\nuse crate::infrastructure::database;\npub fn price(_: &Config) { let _ = database::pool; }'
  put "$s/application/mod.rs" $'pub mod billing;\npub mod invoice;\npub mod payment;\npub mod wallet;'
  put "$s/application/billing/mod.rs" 'pub mod billing_usecase;'
  put "$s/application/billing/billing_usecase.rs" $'use crate::common::ports::mail::Mail;\npub struct BillingUsecase;'
  put "$s/application/invoice/mod.rs" $'pub mod a_usecase;\npub mod b_usecase;'
  put "$s/application/invoice/a_usecase.rs" $'use crate::{\n    common::{config::Config, ports::mail::Mail},\n    infrastructure::database,\n    shared::pricing,\n};\npub struct A;\npub fn run(_: &Config) { let _ = database::pool; let _ = pricing::price; }\n\n#[cfg(test)]\nmod tests {\n    use super::*;\n}'
  put "$s/application/invoice/b_usecase.rs" $'use crate::shared::pricing;\npub struct B;'
  put "$s/application/wallet/mod.rs" 'pub mod wallet_usecase;'
  put "$s/application/wallet/wallet_usecase.rs" $'use crate::infrastructure::database;\npub struct WalletUsecase;\npub fn balance() { let _ = database::pool; }'
  put "$s/application/payment/mod.rs" 'pub mod payment_usecase;'
  put "$s/application/payment/payment_usecase.rs" $'use crate::common::ports::mail::Mail;\npub struct PaymentUsecase;'
  put "$s/controllers/mod.rs" $'pub mod admin;\npub mod checkout;\npub mod health;\nuse crate::controllers::health::routes::health_route;\npub fn router() { let _ = health_route::health; }'
  put "$s/controllers/health/mod.rs" $'pub mod dto;\npub mod routes;'
  put "$s/controllers/health/dto/mod.rs" 'pub mod health_dto;'
  put "$s/controllers/health/dto/health_dto.rs" $'use crate::application::invoice::a_usecase::A;\npub struct HealthResponse(pub Option<A>);'
  put "$s/controllers/health/routes/mod.rs" 'pub mod health_route;'
  put "$s/controllers/health/routes/health_route.rs" $'use crate::application::invoice::a_usecase::A;\nuse crate::common::config::Config;\nuse crate::controllers::health::dto::health_dto::HealthResponse;\nuse crate::infrastructure::http::middleware;\nuse crate::shared::pricing;\npub fn health(_: &Config) -> HealthResponse { let _ = pricing::price; let _ = middleware::trace; HealthResponse(None::<A>) }'
  put "$s/controllers/checkout/mod.rs" $'pub mod dto;\npub mod routes;'
  put "$s/controllers/checkout/dto/mod.rs" 'pub mod checkout_dto;'
  put "$s/controllers/checkout/dto/checkout_dto.rs" 'pub struct CheckoutRequest;'
  put "$s/controllers/checkout/routes/mod.rs" 'pub mod checkout_route;'
  put "$s/controllers/checkout/routes/checkout_route.rs" $'use crate::application::payment::payment_usecase::PaymentUsecase;\nuse crate::application::wallet::wallet_usecase::WalletUsecase;\nuse crate::controllers::checkout::dto::checkout_dto::CheckoutRequest;\nuse crate::infrastructure::http::guards::auth::CurrentUser;\npub fn pay(_: CurrentUser, _: CheckoutRequest) -> (Option<WalletUsecase>, Option<PaymentUsecase>) { (None, None) }'
  put "$s/controllers/admin/mod.rs" $'pub mod dto;\npub mod routes;'
  put "$s/controllers/admin/dto/mod.rs" 'pub mod admin_dto;'
  put "$s/controllers/admin/dto/admin_dto.rs" 'pub struct AdminView;'
  put "$s/controllers/admin/routes/mod.rs" 'pub mod admin_route;'
  put "$s/controllers/admin/routes/admin_route.rs" $'use crate::application::wallet::wallet_usecase::WalletUsecase;\nuse crate::controllers::admin::dto::admin_dto::AdminView;\nuse crate::infrastructure::http::guards::auth::CurrentUser;\npub fn list(_: CurrentUser) -> (AdminView, Option<WalletUsecase>) { (AdminView, None) }'
}

# A clean TypeScript service without a framework key: the same general layout as Rust.
# 2.C1: fixture moved to controllers/health/{routes,dto} and infrastructure/http/{guards,middleware}.
ts_fixture() {
  local p="$1" s="$1/src"
  put "$p/.groundwork/layers" $'language=typescript\nsrc=src\nvendors=stripe'
  put "$s/main.ts" $"import { AppModule } from './app.module';\nvoid AppModule;"
  put "$s/app.module.ts" $"import { HealthModule } from './controllers/health/routes/health.module';\nimport { DatabaseModule } from './infrastructure/database/database.module';\nexport class AppModule { m = [HealthModule, DatabaseModule]; }"
  put "$s/common/config/configuration.ts" 'export const configuration = () => ({});'
  put "$s/common/ports/mail.port.ts" $"export const MAIL = Symbol('MAIL');\nexport interface MailService { send(): Promise<void>; }"
  put "$s/infrastructure/database/database.module.ts" $"import { Module } from '@nestjs/common';\nimport { configuration } from '../../common/config/configuration';\nexport class DatabaseModule { c = configuration; }"
  put "$s/infrastructure/database/repositories/invoice.repository.ts" $"import { configuration } from 'src/common/config/configuration';\nexport class InvoiceRepository { c = configuration; }"
  put "$s/infrastructure/http/guards/auth.guard.ts" $"import { configuration } from '../../../common/config/configuration';\nimport { InvoiceRepository } from '../../database/repositories/invoice.repository';\nexport class AuthGuard { d = [configuration, InvoiceRepository]; }"
  put "$s/infrastructure/http/middleware/all-exceptions.filter.ts" $"import { configuration } from '../../../common/config/configuration';\nexport class AllExceptionsFilter { c = configuration; }"
  put "$s/shared/pricing.ts" $"import { InvoiceRepository } from '../infrastructure/database/repositories/invoice.repository';\nimport { MAIL } from '@/common/ports/mail.port';\nexport const price = () => [InvoiceRepository, MAIL];"
  put "$s/application/billing/billing.usecase.ts" $"import { MAIL } from '../../common/ports/mail.port';\nexport class BillingUsecase { t = MAIL; }"
  put "$s/application/invoice/index.ts" $"export * from './a.usecase';\nexport * from './b.usecase';"
  put "$s/application/invoice/a.usecase.ts" $"import {\n  MAIL,\n  MailService,\n} from '../../common/ports/mail.port';\nimport { InvoiceRepository } from '../../infrastructure/database/repositories/invoice.repository';\nimport { price } from '../../shared/pricing';\nexport class AUsecase { d = [MAIL, InvoiceRepository, price]; m?: MailService; }"
  put "$s/application/invoice/a.usecase.spec.ts" $"import { AUsecase } from './a.usecase';\ndescribe('AUsecase', () => { it('exists', () => expect(AUsecase).toBeDefined()); });"
  put "$s/application/invoice/b.usecase.ts" $"import { price } from 'src/shared/pricing';\nexport class BUsecase { p = price; }"
  put "$s/controllers/health/dto/health.dto.ts" $"import { AUsecase } from '../../../application/invoice/a.usecase';\nexport class HealthResponse { a?: AUsecase; }"
  put "$s/controllers/health/routes/health.controller.ts" $"import { Controller, Get } from '@nestjs/common';\nimport { AUsecase } from '../../../application/invoice';\nimport { price } from '../../../shared/pricing';\nimport { AuthGuard } from '../../../infrastructure/http/guards/auth.guard';\nimport { HealthResponse } from '../dto/health.dto';\nexport class HealthController { d = [AUsecase, price, Controller, Get, AuthGuard]; r?: HealthResponse; }"
  put "$s/controllers/health/routes/health.module.ts" $"import { AUsecase } from '../../../application/invoice/a.usecase';\nimport { HealthController } from './health.controller';\nexport class HealthModule { d = [AUsecase, HealthController]; }"
}

# A clean NestJS service (framework=nestjs): controller, module and dto/ live in application/<domain>/.
nest_fixture() {
  local p="$1" s="$1/src"
  put "$p/.groundwork/layers" $'language=typescript\nframework=nestjs\nsrc=src\nvendors=stripe'
  put "$s/main.ts" $"import { AppModule } from './app.module.js';\nvoid AppModule;"
  put "$s/app.module.ts" $"import { PaymentModule } from './application/payment/payment.module.js';\nimport { DatabaseModule } from './infrastructure/database/database.module.js';\nexport class AppModule { m = [PaymentModule, DatabaseModule]; }"
  put "$s/common/config/configuration.ts" 'export const configuration = () => ({});'
  put "$s/infrastructure/database/database.module.ts" $"import { configuration } from '../../common/config/configuration.js';\nexport class DatabaseModule { c = configuration; }"
  put "$s/infrastructure/database/repositories/payment.repository.ts" $"import { configuration } from '../../../common/config/configuration.js';\nexport class PaymentRepository { c = configuration; }"
  put "$s/infrastructure/http/guards/auth.guard.ts" $"import { configuration } from '../../../common/config/configuration.js';\nexport class AuthGuard { c = configuration; }"
  put "$s/infrastructure/http/middleware/all-exceptions.filter.ts" $"import { configuration } from '../../../common/config/configuration.js';\nexport class AllExceptionsFilter { c = configuration; }"
  put "$s/application/payment/payment.usecase.ts" $"import { PaymentRepository } from '../../infrastructure/database/repositories/payment.repository.js';\nexport interface PaymentView { id: string }\nexport class PaymentUsecase { r?: PaymentRepository; }"
  put "$s/application/payment/dto/payment.dto.ts" $"import { PaymentView } from '../payment.usecase.js';\nexport class PaymentResponse { static from(v: PaymentView) { return v; } }"
  put "$s/application/payment/payment.controller.ts" $"import { AuthGuard } from '../../infrastructure/http/guards/auth.guard.js';\nimport { PaymentResponse } from './dto/payment.dto.js';\nimport { PaymentUsecase } from './payment.usecase.js';\nexport class PaymentController { d = [AuthGuard, PaymentResponse]; u?: PaymentUsecase; }"
  put "$s/application/payment/payment.module.ts" $"import { PaymentController } from './payment.controller.js';\nimport { PaymentUsecase } from './payment.usecase.js';\nexport class PaymentModule { d = [PaymentController, PaymentUsecase]; }"
  put "$s/application/payment/payment.controller.test.ts" $"import { PaymentController } from './payment.controller.js';\nvoid PaymentController;"
}

run_check() { OUT="$(bash "$CHECK" "$1" 2>&1)"; RC=$?; }

# 3.1 Dự án sạch thì xanh
# 2.C1: same check, on the fixtures in the new layout.
t_3_1() {
  rust_fixture "$WORK/r31"; ts_fixture "$WORK/t31"
  run_check "$WORK/r31"
  [ "$RC" -eq 0 ] || fail "rust: exit $RC, output: $OUT"
  case "$OUT" in *"layer check passed"*) ;; *) fail "rust: no 'layer check passed'" ;; esac
  run_check "$WORK/t31"
  [ "$RC" -eq 0 ] || fail "typescript: exit $RC, output: $OUT"
  case "$OUT" in *"layer check passed"*) ;; *) fail "typescript: no 'layer check passed'" ;; esac
}

# 3.2 Mỗi luật bị phạm thì đỏ, chỉ đúng file:dòng
# 2.C2: rows for routes/guards/middleware now use controllers/health/ and infrastructure/http/.
# Rows: name | rust file | rust line | ts file | ts line | text expected in the reason
ROWS_3_2=(
  "common up|common/config.rs|use crate::application::invoice::a_usecase::A;|common/config/configuration.ts|import { AUsecase } from '../../application/invoice/a.usecase';|common/ must not import"
  "infrastructure up|infrastructure/database/mod.rs|use crate::shared::pricing;|infrastructure/database/database.module.ts|import { price } from 'src/shared/pricing';|infrastructure/ must not import"
  "shared up|shared/pricing.rs|use crate::application::billing::billing_usecase::BillingUsecase;|shared/pricing.ts|import { BillingUsecase } from '@/application/billing/billing.usecase';|shared/ must not import"
  "group to infrastructure|controllers/health/routes/health_route.rs|use crate::infrastructure::database;|controllers/health/routes/health.controller.ts|import { InvoiceRepository } from '../../../infrastructure/database/repositories/invoice.repository';|controllers/health/ may use only infrastructure/http/"
  "http guard to application|infrastructure/http/guards/auth.rs|use crate::application::billing::billing_usecase::BillingUsecase;|infrastructure/http/guards/auth.guard.ts|import { BillingUsecase } from '../../../application/billing/billing.usecase';|infrastructure/ must not import application/"
  "http middleware to a group|infrastructure/http/middleware/mod.rs|use crate::controllers::health;|infrastructure/http/middleware/all-exceptions.filter.ts|import { HealthController } from '../../../controllers/health/routes/health.controller';|infrastructure/ must not import application/, shared/ or controllers/"
  "module to module|application/invoice/b_usecase.rs|use crate::application::billing::billing_usecase::BillingUsecase;|application/invoice/b.usecase.ts|import { BillingUsecase } from '../billing/billing.usecase';|application/invoice/ must not import other application modules"
  "file to file in a module|application/invoice/b_usecase.rs|use super::a_usecase::A;|application/invoice/b.usecase.ts|import { AUsecase } from './a.usecase';|must not import other files of its module"
  "layer to controllers|application/billing/billing_usecase.rs|use crate::controllers::health::dto::health_dto::HealthResponse;|application/billing/billing.usecase.ts|import { HealthResponse } from '../../controllers/health/dto/health.dto';|must not import controllers/"
  "vendor outside infrastructure|application/billing/billing_usecase.rs|// stripe charges the card|shared/pricing.ts|export const gateway = 'Stripe';|vendor names"
)
t_3_2() {
  local row name rf rl tf tl reason p file line_no
  rust_fixture "$WORK/r32"; ts_fixture "$WORK/t32"
  for row in "${ROWS_3_2[@]}"; do
    IFS='|' read -r name rf rl tf tl reason <<<"$row"
    for lang in rust ts; do
      if [ "$lang" = rust ]; then p="$WORK/r32"; file="src/$rf"; line="$rl"; else p="$WORK/t32"; file="src/$tf"; line="$tl"; fi
      cp "$p/$file" "$WORK/saved"
      printf '%s\n' "$line" >> "$p/$file"
      line_no="$(wc -l < "$p/$file" | tr -d ' ')"
      run_check "$p"
      [ "$RC" -eq 1 ] || fail "$lang / $name: exit $RC (want 1)"
      case "$OUT" in *"$reason"*) ;; *) fail "$lang / $name: reason '$reason' missing in: $OUT" ;; esac
      case "$OUT" in *"$file:$line_no:"*) ;; *) fail "$lang / $name: '$file:$line_no:' missing in: $OUT" ;; esac
      cp "$WORK/saved" "$p/$file"
      run_check "$p"
      [ "$RC" -eq 0 ] || fail "$lang / $name: still red after removing the line: $OUT"
    done
  done
}

# 3.3 Dòng comment và import hợp lệ không bị báo nhầm
# 2.C3: the added lines go into controllers/health/routes/.
t_3_3() {
  local r="$WORK/r33" t="$WORK/t33"
  rust_fixture "$r"; ts_fixture "$t"
  # Rust: a comment naming infrastructure in a route, the own-file full path, super::* in tests (already in fixture).
  printf '%s\n' '// crate::infrastructure::database is reached through the use case' >> "$r/src/controllers/health/routes/health_route.rs"
  printf '%s\n' 'pub fn x() -> A { A } // see crate::infrastructure::database' >> "$r/src/application/invoice/a_usecase.rs"
  printf '%s\n' 'use crate::application::invoice::b_usecase::B as Same;' > "$WORK/tmp" && cat "$WORK/tmp" >> "$r/src/application/invoice/b_usecase.rs"
  # TypeScript: comment lines, a package whose name contains a layer word, index re-exports (already in fixture).
  printf '%s\n' "// import { InvoiceRepository } from '../../../infrastructure/database/repositories/invoice.repository';" >> "$t/src/controllers/health/routes/health.controller.ts"
  printf '%s\n' "/* import { X } from '../../../infrastructure/x'; */" >> "$t/src/controllers/health/routes/health.controller.ts"
  printf '%s\n' "import { kit } from 'infrastructure-kit';" >> "$t/src/controllers/health/routes/health.controller.ts"
  printf '%s\n' "import { BUsecase } from 'src/application/invoice/b.usecase';" >> "$t/src/application/invoice/b.usecase.ts"
  run_check "$r"
  [ "$RC" -eq 0 ] || fail "rust: exit $RC: $OUT"
  run_check "$t"
  [ "$RC" -eq 0 ] || fail "typescript: exit $RC: $OUT"
}

# 3.4 Cấu hình sai thì exit 2
t_3_4() {
  local p
  p="$WORK/t34a"; rust_fixture "$p"; rm "$p/.groundwork/layers"
  run_check "$p"
  [ "$RC" -eq 2 ] || fail "no config: exit $RC (want 2)"
  case "$OUT" in *".groundwork/layers"*"not found"*) ;; *) fail "no config: message: $OUT" ;; esac
  p="$WORK/t34b"; rust_fixture "$p"; printf 'language=python\n' > "$p/.groundwork/layers"
  run_check "$p"
  [ "$RC" -eq 2 ] || fail "python: exit $RC (want 2)"
  case "$OUT" in *"python"*"not supported"*) ;; *) fail "python: message: $OUT" ;; esac
  p="$WORK/t34c"; rust_fixture "$p"; printf 'language=rust\nsrc=nowhere\n' > "$p/.groundwork/layers"
  run_check "$p"
  [ "$RC" -eq 2 ] || fail "missing src: exit $RC (want 2)"
  case "$OUT" in *"nowhere"*"not found"*) ;; *) fail "missing src: message: $OUT" ;; esac
  case "$OUT" in *"passed"*) fail "a bad config printed 'passed'" ;; esac
}

# 3.5 Chạy được không cần GNU-only
t_3_5() {
  [ -f "$CHECK" ] || { fail "script missing"; return; }
  local hits
  hits="$(grep -nE 'realpath[[:space:]]+-m|grep[^|]*[[:space:]]-[a-zA-Z]*P|sed[[:space:]]+-i([[:space:]]|$)|readlink[[:space:]]+-f|gawk|--null-data' "$CHECK" | grep -vE '^[0-9]+:[[:space:]]*#' || true)"
  [ -z "$hits" ] || fail "GNU-only usage: $hits"
}


# has TEXT: the last check output contains TEXT, else record WHAT.
has() { case "$OUT" in *"$1"*) ;; *) fail "$2: '$1' missing in: $OUT" ;; esac; }
# line_of FILE PATTERN: number of the first line of FILE matching the fixed string PATTERN.
line_of() { grep -nF -- "$2" "$1" | head -1 | cut -d: -f1; }

# ---- plan 2026-12-21-1024, Task 2 --------------------------------------------------------------

# 2.1 Dự án sạch theo cấu trúc mới thì xanh
t_n2_1() {
  rust_fixture "$WORK/rn21"; nest_fixture "$WORK/nn21"
  run_check "$WORK/rn21"
  [ "$RC" -eq 0 ] || fail "rust: exit $RC: $OUT"
  has "layer check passed" "rust"
  run_check "$WORK/nn21"
  [ "$RC" -eq 0 ] || fail "nestjs: exit $RC: $OUT"
  has "layer check passed" "nestjs"
}

# 2.2 Mỗi luật mới bị phạm thì đỏ, chỉ đúng file:dòng
# Rows: name | project (rust|nest) | file | line to append | text expected in the reason
ROWS_N2_2=(
  "group to other infrastructure|rust|controllers/checkout/routes/checkout_route.rs|use crate::infrastructure::database;|controllers/checkout/ may use only infrastructure/http/"
  "group to another group|rust|controllers/checkout/dto/checkout_dto.rs|use crate::controllers::admin::dto::admin_dto::AdminView;|controllers/checkout/ must not import other controller groups"
  "controller to other infrastructure|nest|application/payment/payment.controller.ts|import { PaymentRepository } from '../../infrastructure/database/repositories/payment.repository.js';|application/payment/payment.controller may use only infrastructure/http/"
  "dto to other infrastructure|nest|application/payment/dto/payment.dto.ts|import { DatabaseModule } from '../../../infrastructure/database/database.module.js';|application/payment/dto may use only infrastructure/http/"
  "use case to an HTTP file|nest|application/payment/payment.usecase.ts|import { PaymentResponse } from './dto/payment.dto.js';|must not import other files of its module"
  "use case to another use case|nest|application/payment/payment.usecase.ts|import { RefundUsecase } from './refund.usecase.js';|must not import other files of its module"
)
t_n2_2() {
  local row name kind rel line reason p file line_no
  rust_fixture "$WORK/rn22"; nest_fixture "$WORK/nn22"
  put "$WORK/nn22/src/application/payment/refund.usecase.ts" 'export class RefundUsecase {}'
  for row in "${ROWS_N2_2[@]}"; do
    IFS='|' read -r name kind rel line reason <<<"$row"
    if [ "$kind" = rust ]; then p="$WORK/rn22"; else p="$WORK/nn22"; fi
    file="src/$rel"
    cp "$p/$file" "$WORK/saved"
    printf '%s\n' "$line" >> "$p/$file"
    line_no="$(wc -l < "$p/$file" | tr -d ' ')"
    run_check "$p"
    [ "$RC" -eq 1 ] || fail "$name: exit $RC (want 1): $OUT"
    has "$reason" "$name"
    has "$file:$line_no:" "$name"
    cp "$WORK/saved" "$p/$file"
    run_check "$p"
    [ "$RC" -eq 0 ] || fail "$name: still red after removing the line: $OUT"
  done
}

# ---- plan 2026-12-21-1024, Task 3 --------------------------------------------------------------
# P.C1 (port wiring rule): the cycle fixtures use infrastructure/queue, not infrastructure/mail. mail is a
#       port in the fixtures, so database → mail would also break the wiring rule and blur these cases.

# queue_one_way DIR LANG: infrastructure/queue uses infrastructure/database (allowed).
queue_one_way() {
  if [ "$2" = rust ]; then
    printf '%s\n' 'pub mod queue;' >> "$1/src/infrastructure/mod.rs"
    put "$1/src/infrastructure/queue/mod.rs" $'use crate::infrastructure::database;\npub fn push() { let _ = database::pool; }'
  else
    put "$1/src/infrastructure/queue/job.queue.ts" $"import { DatabaseModule } from '../database/database.module';\nexport class JobQueue { d = DatabaseModule; }"
  fi
}
# queue_back DIR LANG: infrastructure/database uses infrastructure/queue back (a cycle). Prints file:line.
queue_back() {
  local f
  if [ "$2" = rust ]; then f="src/infrastructure/database/mod.rs"; printf '%s\n' 'use crate::infrastructure::queue;' >> "$1/$f"
  else f="src/infrastructure/database/database.module.ts"; printf '%s\n' "import { JobQueue } from '../queue/job.queue';" >> "$1/$f"; fi
  printf '%s:%s:' "$f" "$(wc -l < "$1/$f" | tr -d ' ')"
}
queue_file() { if [ "$1" = rust ]; then echo "src/infrastructure/queue/mod.rs:1:"; else echo "src/infrastructure/queue/job.queue.ts:1:"; fi; }
fixture_for() { if [ "$2" = rust ]; then rust_fixture "$1"; else ts_fixture "$1"; fi; }

# 3.1 Một chiều thì được
t_n3_1() {
  local lang p
  for lang in rust ts; do
    p="$WORK/n31$lang"; fixture_for "$p" "$lang"; queue_one_way "$p" "$lang"
    run_check "$p"
    [ "$RC" -eq 0 ] || fail "$lang: exit $RC: $OUT"
  done
}

# 3.2 Hai chiều trong infrastructure thì đỏ, có đủ hai dòng import
t_n3_2() {
  local lang p back
  for lang in rust ts; do
    p="$WORK/n32$lang"; fixture_for "$p" "$lang"; queue_one_way "$p" "$lang"
    local f; if [ "$lang" = rust ]; then f="$p/src/infrastructure/database/mod.rs"; else f="$p/src/infrastructure/database/database.module.ts"; fi
    cp "$f" "$WORK/saved"
    back="$(queue_back "$p" "$lang")"
    run_check "$p"
    [ "$RC" -eq 1 ] || fail "$lang: exit $RC (want 1): $OUT"
    has "sibling cycle under infrastructure/: database → queue → database" "$lang"
    has "$back" "$lang (database → queue)"
    has "$(queue_file "$lang")" "$lang (queue → database)"
    cp "$WORK/saved" "$f"
    run_check "$p"
    [ "$RC" -eq 0 ] || fail "$lang: still red after removing database → queue: $OUT"
  done
}

# 3.3 Vòng ba bước thì đỏ, theo đúng thứ tự
t_n3_3() {
  local lang p ext
  for lang in rust ts; do
    p="$WORK/n33$lang"; fixture_for "$p" "$lang"
    if [ "$lang" = rust ]; then
      ext=rs
      printf '%s\n' 'pub mod a;' 'pub mod b;' 'pub mod c;' >> "$p/src/common/mod.rs"
      put "$p/src/common/a.rs" 'use crate::common::b;'
      put "$p/src/common/b.rs" 'use crate::common::c;'
      put "$p/src/common/c.rs" 'use crate::common::a;'
    else
      ext=ts
      put "$p/src/common/a.ts" "import { b } from './b';"
      put "$p/src/common/b.ts" "import { c } from './c';"
      put "$p/src/common/c.ts" "import { a } from './a';"
    fi
    run_check "$p"
    [ "$RC" -eq 1 ] || fail "$lang: exit $RC (want 1): $OUT"
    has "sibling cycle under common/: a → b → c → a" "$lang"
    has "src/common/a.$ext:1:" "$lang"; has "src/common/b.$ext:1:" "$lang"; has "src/common/c.$ext:1:" "$lang"
    [ "$(printf '%s\n' "$OUT" | grep -c 'sibling cycle under common/')" -eq 1 ] || fail "$lang: the cycle is printed more than once: $OUT"
    : > "$p/src/common/c.$ext"
    run_check "$p"
    [ "$RC" -eq 0 ] || fail "$lang: still red after removing c → a: $OUT"
  done
}

# 3.4 Vòng ở cấp sâu thì đỏ
t_n3_4() {
  local r="$WORK/n34r" t="$WORK/n34t"
  rust_fixture "$r"; ts_fixture "$t"
  printf '%s\n' 'use crate::controllers::health::routes::health_route;' >> "$r/src/controllers/health/dto/health_dto.rs"
  run_check "$r"
  [ "$RC" -eq 1 ] || fail "rust: exit $RC (want 1): $OUT"
  has "sibling cycle under controllers/health/: dto → routes → dto" "rust"
  has "src/controllers/health/dto/health_dto.rs:3:" "rust"
  has "src/controllers/health/routes/health_route.rs:3:" "rust"
  printf '%s\n' "import { AllExceptionsFilter } from '../middleware/all-exceptions.filter';" >> "$t/src/infrastructure/http/guards/auth.guard.ts"
  printf '%s\n' "import { AuthGuard } from '../guards/auth.guard';" >> "$t/src/infrastructure/http/middleware/all-exceptions.filter.ts"
  run_check "$t"
  [ "$RC" -eq 1 ] || fail "ts: exit $RC (want 1): $OUT"
  has "sibling cycle under infrastructure/http/: guards → middleware → guards" "ts"
  has "src/infrastructure/http/guards/auth.guard.ts:4:" "ts"
  has "src/infrastructure/http/middleware/all-exceptions.filter.ts:3:" "ts"
}

# 3.5 Không báo nhầm, và file test cũng được tính
t_n3_5() {
  local r="$WORK/n35r" t="$WORK/n35t"
  rust_fixture "$r"; ts_fixture "$t"
  queue_one_way "$r" rust; queue_one_way "$t" ts
  printf '%s\n' 'pub use self::database::pool;' 'pub use self::http::guards::auth::CurrentUser;' >> "$r/src/infrastructure/mod.rs"
  printf '%s\n' 'use crate::infrastructure::http;' >> "$r/src/infrastructure/http/guards/auth.rs"
  put "$t/src/infrastructure/http/index.ts" $"export * from './guards/auth.guard';\nexport * from './middleware/all-exceptions.filter';"
  printf '%s\n' "import * as http from '../index';" >> "$t/src/infrastructure/http/guards/auth.guard.ts"
  run_check "$r"
  [ "$RC" -eq 0 ] || fail "rust, no cycle: exit $RC: $OUT"
  run_check "$t"
  [ "$RC" -eq 0 ] || fail "ts, no cycle: exit $RC: $OUT"
  printf '%s\n' '' '#[cfg(test)]' 'mod tests {' '    use crate::infrastructure::queue;' '}' >> "$r/src/infrastructure/database/mod.rs"
  put "$t/src/infrastructure/database/database.test.ts" "import { JobQueue } from '../queue/job.queue';"
  run_check "$r"
  [ "$RC" -eq 1 ] || fail "rust, test module: exit $RC (want 1): $OUT"
  has "sibling cycle under infrastructure/: database → queue → database" "rust, test module"
  run_check "$t"
  [ "$RC" -eq 1 ] || fail "ts, test file: exit $RC (want 1): $OUT"
  has "sibling cycle under infrastructure/: database → queue → database" "ts, test file"
}

# ---- plan 2026-12-21-1024, Task 6 (checker side) -----------------------------------------------

# 6.4 Ngoại lệ tạm không làm đỏ, nhưng vẫn được in ra
t_n6_4() {
  local p="$WORK/n64" legacy="src/controllers/legacy/routes/legacy_route.rs" ln aout arc
  rust_fixture "$p"
  put "$p/$legacy" $'use crate::infrastructure::database;\npub fn old() { let _ = database::pool; }'
  run_check "$p"
  [ "$RC" -eq 1 ] || fail "before the exception: exit $RC (want 1): $OUT"
  printf '%s\n' 'exception=controllers/legacy  # tạm: dự án cũ' >> "$p/.groundwork/layers"
  run_check "$p"
  [ "$RC" -eq 0 ] || fail "with the exception: exit $RC (want 0): $OUT"
  has "temporary exceptions (not counted)" "with the exception"
  has "$legacy:1:" "with the exception"
  aout="$(bash "$SCAFFOLD" --audit --stack rust-axum-sqlx --dir "$p" 2>&1)"; arc=$?
  [ "$arc" -eq 0 ] || fail "audit with the exception: exit $arc (want 0): $aout"
  printf '%s\n' 'use crate::infrastructure::database;' >> "$p/src/controllers/checkout/routes/checkout_route.rs"
  ln="$(wc -l < "$p/src/controllers/checkout/routes/checkout_route.rs" | tr -d ' ')"
  run_check "$p"
  [ "$RC" -eq 1 ] || fail "new violation: exit $RC (want 1): $OUT"
  has "src/controllers/checkout/routes/checkout_route.rs:$ln:" "new violation"
  has "check-layers: 1 rule(s) broken" "new violation (only the new one counts)"
  # the legacy line is still listed, after the exceptions heading
  printf '%s\n' "$OUT" | awk -v f="$legacy:1:" 'index($0, "temporary exceptions") { h = 1 } h && index($0, f) { ok = 1 } END { exit !ok }' \
    || fail "new violation: the legacy line is not under the exceptions heading: $OUT"
}

# 6.5 Vòng lặp chạm ngoại lệ thì không tính
t_n6_5() {
  local p="$WORK/n65"
  rust_fixture "$p"; queue_one_way "$p" rust; queue_back "$p" rust >/dev/null
  run_check "$p"
  [ "$RC" -eq 1 ] || fail "before the exception: exit $RC (want 1): $OUT"
  printf '%s\n' 'exception=infrastructure/queue' >> "$p/.groundwork/layers"
  run_check "$p"
  [ "$RC" -eq 0 ] || fail "with the exception: exit $RC (want 0): $OUT"
  has "temporary exceptions (not counted)" "with the exception"
  has "database → queue → database" "with the exception"
}

# ---- Port wiring: one port, several implementations, wired only by the wiring code ---------------
# A payment port with two implementations (paypal, mock) and a factory in infrastructure/payment/.

# p_1 Rust: only the entry files and test code name infrastructure/payment/
t_p_1() {
  local p="$WORK/p1" f ln
  rust_fixture "$p"
  printf '%s\n' 'pub mod payment;' >> "$p/src/common/ports/mod.rs"
  put "$p/src/common/ports/payment.rs" 'pub trait PaymentProvider: Send + Sync {}'
  printf '%s\n' 'pub mod payment;' >> "$p/src/infrastructure/mod.rs"
  put "$p/src/infrastructure/payment/mod.rs" $'pub mod mock;\npub mod paypal;\nuse crate::common::{config::Config, ports::payment::PaymentProvider};\nuse crate::infrastructure::payment::mock::MockPaymentProvider;\npub fn from_config(_: &Config) -> Box<dyn PaymentProvider> { Box::new(MockPaymentProvider) }'
  put "$p/src/infrastructure/payment/mock.rs" $'use crate::common::ports::payment::PaymentProvider;\npub struct MockPaymentProvider;\nimpl PaymentProvider for MockPaymentProvider {}'
  put "$p/src/infrastructure/payment/paypal.rs" $'use crate::common::ports::payment::PaymentProvider;\npub struct PaypalProvider;\nimpl PaymentProvider for PaypalProvider {}'
  printf '%s\n' 'pub fn wire() { let _ = crate::infrastructure::payment::from_config; }' >> "$p/src/lib.rs"
  f="src/application/payment/payment_usecase.rs"
  printf '%s\n' '' '#[cfg(test)]' 'mod tests {' '    use crate::infrastructure::payment::mock::MockPaymentProvider;' '}' >> "$p/$f"
  run_check "$p"
  [ "$RC" -eq 0 ] || fail "wired from lib.rs, mock in a test module: exit $RC (want 0): $OUT"
  for line in 'use crate::infrastructure::payment::paypal::PaypalProvider;' 'use crate::infrastructure::payment;'; do
    cp "$p/$f" "$WORK/saved"
    { printf '%s\n' "$line"; cat "$WORK/saved"; } > "$p/$f"
    run_check "$p"
    [ "$RC" -eq 1 ] || fail "use case → '$line': exit $RC (want 1): $OUT"
    case "$OUT" in *"infrastructure/payment/ implements the port common/ports/payment: only the entry files"*) ;; *) fail "use case → '$line': reason missing: $OUT" ;; esac
    case "$OUT" in *"$f:1:"*) ;; *) fail "use case → '$line': '$f:1:' missing: $OUT" ;; esac
    cp "$WORK/saved" "$p/$f"
  done
  ln="$(printf '%s\n' 'use crate::infrastructure::payment::paypal::PaypalProvider;' >> "$p/src/infrastructure/database/mod.rs"; wc -l < "$p/src/infrastructure/database/mod.rs" | tr -d ' ')"
  run_check "$p"
  [ "$RC" -eq 1 ] || fail "infrastructure/database → payment: exit $RC (want 1): $OUT"
  case "$OUT" in *"src/infrastructure/database/mod.rs:$ln:"*) ;; *) fail "infrastructure/database → payment: line missing: $OUT" ;; esac
}

# p_2 NestJS: app.module.ts and a domain's *.module.ts may wire it; use cases, controllers and dto/ may not
t_p_2() {
  local p="$WORK/p2" f up
  nest_fixture "$p"
  put "$p/src/common/ports/payment.port.ts" $"export const PAYMENT = Symbol('PAYMENT');\nexport interface PaymentProvider { charge(amount: number): Promise<string>; }"
  put "$p/src/infrastructure/payment/paypal.provider.ts" $"import { PaymentProvider } from '../../common/ports/payment.port.js';\nexport class PaypalProvider implements PaymentProvider { async charge() { return 'p'; } }"
  put "$p/src/infrastructure/payment/mock-payment.provider.ts" $"import { PaymentProvider } from '../../common/ports/payment.port.js';\nexport class MockPaymentProvider implements PaymentProvider { async charge() { return 'm'; } }"
  put "$p/src/infrastructure/payment/payment-provider.module.ts" $"import { PAYMENT } from '../../common/ports/payment.port.js';\nimport { MockPaymentProvider } from './mock-payment.provider.js';\nimport { PaypalProvider } from './paypal.provider.js';\nexport class PaymentProviderModule { d = [PAYMENT, MockPaymentProvider, PaypalProvider]; }"
  printf '%s\n' "import { PaymentProviderModule } from '../../infrastructure/payment/payment-provider.module.js';" >> "$p/src/application/payment/payment.module.ts"
  printf '%s\n' "import { PaymentProviderModule } from './infrastructure/payment/payment-provider.module.js';" >> "$p/src/app.module.ts"
  put "$p/src/application/payment/payment.usecase.test.ts" $"import { MockPaymentProvider } from '../../infrastructure/payment/mock-payment.provider.js';\nvoid MockPaymentProvider;"
  run_check "$p"
  [ "$RC" -eq 0 ] || fail "wired by the domain module and app.module, mock in a test: exit $RC (want 0): $OUT"
  for f in application/payment/payment.usecase.ts application/payment/payment.controller.ts application/payment/dto/payment.dto.ts; do
    cp "$p/src/$f" "$WORK/saved"
    up="../.."; [ "${f#*/dto/}" != "$f" ] && up="../../.."
    { printf '%s\n' "import { PaypalProvider } from '$up/infrastructure/payment/paypal.provider.js';"; cat "$WORK/saved"; } > "$p/src/$f"
    run_check "$p"
    [ "$RC" -eq 1 ] || fail "$f → PaypalProvider: exit $RC (want 1): $OUT"
    case "$OUT" in *"only app.module.ts or a domain's *.module.ts wires it"*) ;; *) fail "$f → PaypalProvider: reason missing: $OUT" ;; esac
    case "$OUT" in *"src/$f:1:"*) ;; *) fail "$f → PaypalProvider: 'src/$f:1:' missing: $OUT" ;; esac
    cp "$WORK/saved" "$p/src/$f"
  done
}

ALL=(3_1 3_2 3_3 3_4 3_5 n2_1 n2_2 n3_1 n3_2 n3_3 n3_4 n3_5 n6_4 n6_5 p_1 p_2)
for id in "${@:-${ALL[@]}}"; do
  WHY=""
  "t_$id"
  if [ -z "$WHY" ]; then PASS=$((PASS+1)); echo "PASS $id"; else FAIL=$((FAIL+1)); printf 'FAIL %s\n%b' "$id" "$WHY"; fi
done
echo "check-layers tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
