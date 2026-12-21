#!/usr/bin/env bash
# Negative test for scripts/check-layers.sh: proves the layer check still catches violations.
# Works on a throwaway copy of the source; the real project is never changed.
#
# For each case it plants one forbidden import in a fresh copy and expects the check to fail:
#   routes (NestJS: a controller) → infrastructure outside infrastructure/http, application module →
#   another module, vendor name outside infrastructure, a cycle between two infrastructure folders,
#   a use case naming a port implementation instead of the port (only the wiring may), and
#   (TypeScript) the first case again through the `src/` alias.
# It first checks the untouched copy passes, so a failure here is about the check, not the project.
#
# Usage: scripts/test-check-layers.sh      Exit: 0 every case caught, 1 otherwise.
set -u

root="$(cd "$(dirname "$0")/.." && pwd)"
config="$root/.groundwork/layers"
[[ -f "$config" ]] || { echo "test-check-layers: .groundwork/layers not found in $root" >&2; exit 1; }
language="$(awk -F= '$1 ~ /^[ \t]*language[ \t]*$/ { v = $2; sub(/#.*/, "", v); gsub(/[ \t]/, "", v); print v }' "$config")"
src="$(awk -F= '$1 ~ /^[ \t]*src[ \t]*$/ { v = $2; sub(/#.*/, "", v); gsub(/[ \t]/, "", v); print v }' "$config")"
src="${src:-src}"
framework="$(awk -F= '$1 ~ /^[ \t]*framework[ \t]*$/ { v = $2; sub(/#.*/, "", v); gsub(/[ \t]/, "", v); print v }' "$config")"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
pristine="$work/pristine"
mkdir -p "$pristine/$(dirname "$src")"
cp -R "$root/.groundwork" "$root/scripts" "$pristine/"
cp -R "$root/$src" "$pristine/$src"

missed=0
fresh() { rm -rf "$work/case"; cp -R "$pristine" "$work/case"; C="$work/case"; S="$work/case/$src"; }
put() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; }
expect_caught() { # expect_caught LABEL
  local out rc
  out="$(bash "$C/scripts/check-layers.sh" "$C" 2>&1)"; rc=$?
  if [[ "$rc" -eq 1 ]]; then
    echo "caught: $1"
  else
    echo "MISSED: $1 (check exit $rc)"; printf '%s\n' "$out" | sed 's/^/  /'; missed=1
  fi
}

fresh
if ! out="$(bash "$C/scripts/check-layers.sh" "$C" 2>&1)"; then
  echo "test-check-layers: the project itself fails the layer check; fix that first:"; printf '%s\n' "$out"
  exit 1
fi

add_vendor() { # add a made-up vendor name to the copy's config
  awk '/^[ \t]*vendors[ \t]*=/ { sub(/#.*/, ""); print $0 " acmepay"; found = 1; next } { print } END { if (!found) print "vendors=acmepay" }' \
    "$C/.groundwork/layers" > "$C/.groundwork/layers.new" && mv "$C/.groundwork/layers.new" "$C/.groundwork/layers"
}

case "$language" in
  rust)
    fresh
    put "$S/controllers/zz_probe/routes/zz_probe_route.rs" 'use crate::infrastructure::database;'
    expect_caught "routes → infrastructure outside infrastructure/http"

    fresh
    put "$S/application/zz_alpha/mod.rs" 'pub mod zz_alpha_usecase;'
    put "$S/application/zz_alpha/zz_alpha_usecase.rs" 'use crate::application::zz_beta::zz_beta_usecase::Beta;'
    put "$S/application/zz_beta/mod.rs" 'pub mod zz_beta_usecase;'
    put "$S/application/zz_beta/zz_beta_usecase.rs" 'pub struct Beta;'
    expect_caught "application module → another module"

    fresh; add_vendor
    put "$S/shared/zz_probe.rs" 'pub const GATEWAY: &str = "AcmePay";'
    expect_caught "vendor name outside infrastructure"

    fresh
    put "$S/infrastructure/zz_alpha/mod.rs" 'use crate::infrastructure::zz_beta;'
    put "$S/infrastructure/zz_beta/mod.rs" 'use crate::infrastructure::zz_alpha;'
    expect_caught "sibling cycle between two infrastructure folders"

    fresh
    put "$S/common/ports/zz_probe.rs" 'pub trait ZzProbe {}'
    put "$S/infrastructure/zz_probe/mod.rs" 'pub struct MockZzProbe;'
    put "$S/application/zz_alpha/zz_alpha_usecase.rs" 'use crate::infrastructure::zz_probe::MockZzProbe;'
    expect_caught "use case → a port implementation (only main.rs wires it)"
    ;;
  typescript)
    if [[ "$framework" == "nestjs" ]]; then
      probe="application/zz-probe/zz-probe.controller.ts"; up="../.."; what="controller"
    else
      probe="controllers/zz-probe/routes/zz-probe.controller.ts"; up="../../.."; what="routes"
    fi
    fresh
    put "$S/$probe" "import { DatabaseModule } from '$up/infrastructure/database/database.module.js';"
    expect_caught "$what → infrastructure outside infrastructure/http"

    fresh
    put "$S/$probe" "import { DatabaseModule } from 'src/infrastructure/database/database.module.js';"
    expect_caught "$what → infrastructure through the src/ alias"

    fresh
    put "$S/application/zz-alpha/zz-alpha.usecase.ts" "import { Beta } from '../zz-beta/zz-beta.usecase';"
    put "$S/application/zz-beta/zz-beta.usecase.ts" 'export class Beta {}'
    expect_caught "application module → another module"

    fresh; add_vendor
    put "$S/shared/zz-probe.ts" "export const gateway = 'AcmePay';"
    expect_caught "vendor name outside infrastructure"

    fresh
    put "$S/infrastructure/zz-alpha/zz-alpha.ts" "import { Beta } from '../zz-beta/zz-beta.js';"
    put "$S/infrastructure/zz-beta/zz-beta.ts" "import { Alpha } from '../zz-alpha/zz-alpha.js';"
    expect_caught "sibling cycle between two infrastructure folders"

    fresh
    put "$S/common/ports/zz-probe.port.ts" 'export interface ZzProbe {}'
    put "$S/infrastructure/zz-probe/mock.zz-probe.ts" 'export class MockZzProbe {}'
    put "$S/application/zz-alpha/zz-alpha.usecase.ts" "import { MockZzProbe } from '../../infrastructure/zz-probe/mock.zz-probe.js';"
    expect_caught "use case → a port implementation (only the wiring modules may)"
    ;;
  *)
    echo "test-check-layers: language '$language' is not supported" >&2; exit 1 ;;
esac

if [[ "$missed" -ne 0 ]]; then
  echo "test-check-layers: the layer check missed a violation" >&2
  exit 1
fi
echo "test-check-layers: every planted violation was caught"
