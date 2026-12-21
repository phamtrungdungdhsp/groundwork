#!/usr/bin/env bash
# Tests for skills/backend-scaffold/scripts/check-layers.sh, for test plan
# plans/2026-12-21-0857-backend-architecture-and-scaffold-test-plan.md (Task 3).
# Run: bash plugins/groundwork/tests/check-layers.sh [test-id ...]   e.g. check-layers.sh 3_2
set -u

PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$PLUGIN/skills/backend-scaffold/scripts/check-layers.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASS=0; FAIL=0; WHY=""
fail() { WHY="${WHY}    - $1\n"; }

# put FILE CONTENT: write a fixture file, creating folders.
put() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; }

# A clean Rust service: every import follows the rules, including the tricky but legal ones.
rust_fixture() {
  local p="$1" s="$1/src"
  put "$p/.groundwork/layers" $'language=rust\nsrc=src\nvendors=stripe'
  put "$s/lib.rs" $'pub mod application;\npub mod common;\npub mod controllers;\npub mod infrastructure;\npub mod shared;'
  put "$s/main.rs" $'use billing::controllers;\nfn main() { let _ = controllers::router; }'
  put "$s/common/mod.rs" $'pub mod config;\npub mod ports;'
  put "$s/common/config.rs" 'pub struct Config;'
  put "$s/common/ports/mod.rs" 'pub mod mail;'
  put "$s/common/ports/mail.rs" 'pub trait Mail {}'
  put "$s/infrastructure/mod.rs" 'pub mod database;'
  put "$s/infrastructure/database/mod.rs" $'use crate::common::config::Config;\npub fn pool(_: &Config) {}'
  put "$s/shared/mod.rs" 'pub mod pricing;'
  put "$s/shared/pricing.rs" $'use crate::common::config::Config;\nuse crate::infrastructure::database;\npub fn price(_: &Config) { let _ = database::pool; }'
  put "$s/application/mod.rs" $'pub mod billing;\npub mod invoice;'
  put "$s/application/billing/mod.rs" 'pub mod billing_usecase;'
  put "$s/application/billing/billing_usecase.rs" $'use crate::common::ports::mail::Mail;\npub struct BillingUsecase;'
  put "$s/application/invoice/mod.rs" $'pub mod a_usecase;\npub mod b_usecase;'
  put "$s/application/invoice/a_usecase.rs" $'use crate::{\n    common::{config::Config, ports::mail::Mail},\n    infrastructure::database,\n    shared::pricing,\n};\npub struct A;\npub fn run(_: &Config) { let _ = database::pool; let _ = pricing::price; }\n\n#[cfg(test)]\nmod tests {\n    use super::*;\n}'
  put "$s/application/invoice/b_usecase.rs" $'use crate::shared::pricing;\npub struct B;'
  put "$s/controllers/mod.rs" $'pub mod dto;\npub mod guards;\npub mod middleware;\npub mod routes;\nuse crate::controllers::routes::health;\npub fn router() { let _ = health::health_route::health; }'
  put "$s/controllers/dto/mod.rs" 'pub mod health_dto;'
  put "$s/controllers/dto/health_dto.rs" $'use crate::application::invoice::a_usecase::A;\npub struct HealthResponse(pub Option<A>);'
  put "$s/controllers/guards/mod.rs" 'pub mod auth;'
  put "$s/controllers/guards/auth.rs" $'use crate::common::config::Config;\nuse crate::controllers::dto::health_dto::HealthResponse;\nuse crate::infrastructure::database;\npub fn check(_: &Config, _: HealthResponse) { let _ = database::pool; }'
  put "$s/controllers/middleware/mod.rs" 'pub fn trace() {}'
  put "$s/controllers/routes/mod.rs" 'pub mod health;'
  put "$s/controllers/routes/health/mod.rs" 'pub mod health_route;'
  put "$s/controllers/routes/health/health_route.rs" $'use crate::application::invoice::a_usecase::A;\nuse crate::common::config::Config;\nuse crate::controllers::dto::health_dto::HealthResponse;\nuse crate::shared::pricing;\npub fn health(_: &Config) -> HealthResponse { let _ = pricing::price; HealthResponse(None::<A>) }'
}

# A clean NestJS service: relative imports, both aliases, index re-exports and a spec next to its use case.
ts_fixture() {
  local p="$1" s="$1/src"
  put "$p/.groundwork/layers" $'language=typescript\nsrc=src\nvendors=stripe'
  put "$s/main.ts" $"import { AppModule } from './app.module';\nvoid AppModule;"
  put "$s/app.module.ts" $"import { HealthModule } from './controllers/routes/health/health.module';\nimport { DatabaseModule } from './infrastructure/database/database.module';\nexport class AppModule { m = [HealthModule, DatabaseModule]; }"
  put "$s/common/config/configuration.ts" 'export const configuration = () => ({});'
  put "$s/common/ports/mail.port.ts" $"export const MAIL = Symbol('MAIL');\nexport interface MailService { send(): Promise<void>; }"
  put "$s/infrastructure/database/database.module.ts" $"import { Module } from '@nestjs/common';\nimport { configuration } from '../../common/config/configuration';\nexport class DatabaseModule { c = configuration; }"
  put "$s/infrastructure/database/repositories/invoice.repository.ts" $"import { configuration } from 'src/common/config/configuration';\nexport class InvoiceRepository { c = configuration; }"
  put "$s/shared/pricing.ts" $"import { InvoiceRepository } from '../infrastructure/database/repositories/invoice.repository';\nimport { MAIL } from '@/common/ports/mail.port';\nexport const price = () => [InvoiceRepository, MAIL];"
  put "$s/application/billing/billing.usecase.ts" $"import { MAIL } from '../../common/ports/mail.port';\nexport class BillingUsecase { t = MAIL; }"
  put "$s/application/invoice/index.ts" $"export * from './a.usecase';\nexport * from './b.usecase';"
  put "$s/application/invoice/a.usecase.ts" $"import {\n  MAIL,\n  MailService,\n} from '../../common/ports/mail.port';\nimport { InvoiceRepository } from '../../infrastructure/database/repositories/invoice.repository';\nimport { price } from '../../shared/pricing';\nexport class AUsecase { d = [MAIL, InvoiceRepository, price]; m?: MailService; }"
  put "$s/application/invoice/a.usecase.spec.ts" $"import { AUsecase } from './a.usecase';\ndescribe('AUsecase', () => { it('exists', () => expect(AUsecase).toBeDefined()); });"
  put "$s/application/invoice/b.usecase.ts" $"import { price } from 'src/shared/pricing';\nexport class BUsecase { p = price; }"
  put "$s/controllers/dto/health.dto.ts" $"import { AUsecase } from '../../application/invoice/a.usecase';\nexport class HealthResponse { a?: AUsecase; }"
  put "$s/controllers/guards/auth.guard.ts" $"import { configuration } from '../../common/config/configuration';\nimport { InvoiceRepository } from '../../infrastructure/database/repositories/invoice.repository';\nimport { HealthResponse } from '../dto/health.dto';\nexport class AuthGuard { d = [configuration, InvoiceRepository]; r?: HealthResponse; }"
  put "$s/controllers/middleware/all-exceptions.filter.ts" $"import { HealthResponse } from '../dto/health.dto';\nexport class AllExceptionsFilter { r?: HealthResponse; }"
  put "$s/controllers/routes/health/health.controller.ts" $"import { Controller, Get } from '@nestjs/common';\nimport { AUsecase } from '../../../application/invoice';\nimport { price } from '../../../shared/pricing';\nimport { HealthResponse } from '../../dto/health.dto';\nexport class HealthController { d = [AUsecase, price, Controller, Get]; r?: HealthResponse; }"
  put "$s/controllers/routes/health/health.module.ts" $"import { AUsecase } from '../../../application/invoice/a.usecase';\nimport { HealthController } from './health.controller';\nexport class HealthModule { d = [AUsecase, HealthController]; }"
}

run_check() { OUT="$(bash "$CHECK" "$1" 2>&1)"; RC=$?; }

# 3.1 Dự án sạch thì xanh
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
# Rows: name | rust file | rust line | ts file | ts line | text expected in the reason
ROWS_3_2=(
  "common up|common/config.rs|use crate::application::invoice::a_usecase::A;|common/config/configuration.ts|import { AUsecase } from '../../application/invoice/a.usecase';|common/ must not import"
  "infrastructure up|infrastructure/database/mod.rs|use crate::shared::pricing;|infrastructure/database/database.module.ts|import { price } from 'src/shared/pricing';|infrastructure/ must not import"
  "shared up|shared/pricing.rs|use crate::application::billing::billing_usecase::BillingUsecase;|shared/pricing.ts|import { BillingUsecase } from '@/application/billing/billing.usecase';|shared/ must not import"
  "routes to infrastructure|controllers/routes/health/health_route.rs|use crate::infrastructure::database;|controllers/routes/health/health.controller.ts|import { InvoiceRepository } from '../../../infrastructure/database/repositories/invoice.repository';|controllers/routes/ must not import infrastructure/"
  "guards to application|controllers/guards/auth.rs|use crate::application::billing::billing_usecase::BillingUsecase;|controllers/guards/auth.guard.ts|import { BillingUsecase } from '../../application/billing/billing.usecase';|controllers/guards/ must not import application/"
  "middleware to routes|controllers/middleware/mod.rs|use crate::controllers::routes::health;|controllers/middleware/all-exceptions.filter.ts|import { HealthController } from '../routes/health/health.controller';|controllers/middleware/ must not import controllers/routes/"
  "module to module|application/invoice/b_usecase.rs|use crate::application::billing::billing_usecase::BillingUsecase;|application/invoice/b.usecase.ts|import { BillingUsecase } from '../billing/billing.usecase';|application/invoice/ must not import other application modules"
  "file to file in a module|application/invoice/b_usecase.rs|use super::a_usecase::A;|application/invoice/b.usecase.ts|import { AUsecase } from './a.usecase';|must not import other files of its module"
  "layer to controllers|application/billing/billing_usecase.rs|use crate::controllers::dto::health_dto::HealthResponse;|application/billing/billing.usecase.ts|import { HealthResponse } from '../../controllers/dto/health.dto';|must not import controllers/"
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
t_3_3() {
  local r="$WORK/r33" t="$WORK/t33"
  rust_fixture "$r"; ts_fixture "$t"
  # Rust: a comment naming infrastructure in a route, the own-file full path, super::* in tests (already in fixture).
  printf '%s\n' '// crate::infrastructure::database is reached through the use case' >> "$r/src/controllers/routes/health/health_route.rs"
  printf '%s\n' 'pub fn x() -> A { A } // see crate::infrastructure::database' >> "$r/src/application/invoice/a_usecase.rs"
  printf '%s\n' 'use crate::application::invoice::b_usecase::B as Same;' > "$WORK/tmp" && cat "$WORK/tmp" >> "$r/src/application/invoice/b_usecase.rs"
  # TypeScript: comment lines, a package whose name contains a layer word, index re-exports (already in fixture).
  printf '%s\n' "// import { InvoiceRepository } from '../../../infrastructure/database/repositories/invoice.repository';" >> "$t/src/controllers/routes/health/health.controller.ts"
  printf '%s\n' "/* import { X } from '../../../infrastructure/x'; */" >> "$t/src/controllers/routes/health/health.controller.ts"
  printf '%s\n' "import { kit } from 'infrastructure-kit';" >> "$t/src/controllers/routes/health/health.controller.ts"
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

ALL=(3_1 3_2 3_3 3_4 3_5)
for id in "${@:-${ALL[@]}}"; do
  WHY=""
  "t_$id"
  if [ -z "$WHY" ]; then PASS=$((PASS+1)); echo "PASS $id"; else FAIL=$((FAIL+1)); printf 'FAIL %s\n%b' "$id" "$WHY"; fi
done
echo "check-layers tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
