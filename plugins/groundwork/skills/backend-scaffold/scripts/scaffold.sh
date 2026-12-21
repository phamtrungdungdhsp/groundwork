#!/usr/bin/env bash
# Create the base of a new backend service from a fixed template, then check it builds, its tests
# pass, its layer check passes and the layer check catches planted violations.
#
# Usage: scaffold.sh --stack <stack> --name <kebab-case-name> --dir <target-folder> [--skip-verify]
#        scaffold.sh --audit --dir <existing-project> [--stack <stack>]
#   stacks: rust-axum-sqlx, nestjs-typeorm
#
# Create: the target folder must not exist or be empty. Nothing is written when an argument is wrong.
# Exit: 0 created and verified, 1 created but a check failed, 2 bad arguments.
#
# Audit (--audit): compares a project that already exists with the groundwork layout and writes
# nothing. The stack is guessed from Cargo.toml or a package.json with @nestjs/core unless --stack is
# given. Prints one `mismatch:` line with a suggestion for each difference: missing .groundwork/layers,
# missing folders, folders in an old layout, and the layer check's failures. Paths listed as
# `exception=` in .groundwork/layers are temporary exceptions of the project and are not mismatches.
# Exit: 0 matches, 1 mismatches found, 2 bad arguments or unknown stack.
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES="$(cd "$HERE/../templates" && pwd)"
STACKS="rust-axum-sqlx nestjs-typeorm"

usage() {
  echo "usage: scaffold.sh --stack <$(echo "$STACKS" | tr ' ' '|')> --name <kebab-case-name> --dir <target-folder> [--skip-verify]"
  echo "       scaffold.sh --audit --dir <existing-project> [--stack <$(echo "$STACKS" | tr ' ' '|')>]"
}
die() { echo "scaffold: $1" >&2; usage >&2; exit 2; }

stack=""; name=""; dir=""; verify=1; audit=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --stack) [[ $# -ge 2 ]] || die "--stack needs a value"; stack="$2"; shift 2 ;;
    --name) [[ $# -ge 2 ]] || die "--name needs a value"; name="$2"; shift 2 ;;
    --dir) [[ $# -ge 2 ]] || die "--dir needs a value"; dir="$2"; shift 2 ;;
    --skip-verify) verify=0; shift ;;
    --audit) audit=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument '$1'" ;;
  esac
done

# ---------------------------------------------------------------------------------------------
# Audit an existing project
# ---------------------------------------------------------------------------------------------
run_audit() {
  local how src="src" exceptions="" language="" framework="" line key value mismatches=0 kept=0
  [[ -n "$dir" ]] || die "missing --dir (required)"
  if [[ ! -d "$dir" ]]; then echo "audit: folder '$dir' not found" >&2; exit 2; fi
  if [[ -n "$stack" ]]; then
    case " $STACKS " in *" $stack "*) ;; *) die "stack '$stack' is not supported; supported stacks: $STACKS" ;; esac
    how="--stack"
  elif [[ -f "$dir/Cargo.toml" ]]; then stack="rust-axum-sqlx"; how="Cargo.toml"
  elif [[ -f "$dir/package.json" ]] && grep -q '"@nestjs/core"' "$dir/package.json"; then stack="nestjs-typeorm"; how="package.json with @nestjs/core"
  else
    echo "audit: cannot tell the stack of '$dir' (no Cargo.toml, no package.json with @nestjs/core); pass --stack <$(echo "$STACKS" | tr ' ' '|')>" >&2
    exit 2
  fi
  echo "audit: $dir is a $stack project ($how)"

  local config="$dir/.groundwork/layers"
  if [[ -f "$config" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      line="${line%%#*}"
      [[ "$line" == *=* ]] || continue
      key="$(printf '%s' "${line%%=*}" | tr -d '[:space:]')"
      value="$(printf '%s' "${line#*=}" | awk '{$1=$1; print}')"
      case "$key" in
        src) src="${value%/}" ;;
        language) language="$value" ;;
        framework) framework="$value" ;;
        exception) value="${value%/}"; [[ -n "$value" ]] && exceptions="${exceptions:+$exceptions }$value" ;;
      esac
    done < "$config"
  fi

  mismatch() { echo "mismatch: $1"; mismatches=$((mismatches + 1)); }
  # kept PATH: PATH (inside src) is, or is inside, a temporary exception of the project.
  kept() { local e; for e in $exceptions; do [[ "$1" == "$e" || "$1" == "$e/"* ]] && return 0; done; return 1; }
  note_kept() { echo "exception: $src/$1 is kept as a temporary exception (exception= in .groundwork/layers)"; kept=$((kept + 1)); }

  local want_language="rust" want_framework=""
  [[ "$stack" == "nestjs-typeorm" ]] && { want_language="typescript"; want_framework="nestjs"; }
  if [[ ! -f "$config" ]]; then
    mismatch ".groundwork/layers is missing; suggestion: create it (language=$want_language${want_framework:+, framework=$want_framework}, src=src, vendors=) so the layer check, the hook and CI can run"
  else
    [[ "$language" == "$want_language" ]] || mismatch ".groundwork/layers says language=$language; suggestion: set language=$want_language"
    if [[ -n "$want_framework" && "$framework" != "$want_framework" ]]; then
      mismatch ".groundwork/layers has no framework=$want_framework; suggestion: add it, so controllers in application/<domain>/ are checked as NestJS HTTP files"
    fi
  fi

  local expected old
  case "$stack" in
    rust-axum-sqlx)
      expected="common common/ports controllers application shared infrastructure infrastructure/database infrastructure/http infrastructure/http/guards infrastructure/http/middleware"
      old="controllers/routes controllers/dto controllers/guards controllers/middleware" ;;
    nestjs-typeorm)
      expected="common common/ports application shared infrastructure infrastructure/database infrastructure/http infrastructure/http/guards infrastructure/http/middleware"
      old="controllers" ;;
  esac

  local d missing="" m skip
  for d in $expected; do
    skip=0; for m in $missing; do [[ "$d" == "$m/"* ]] && skip=1; done
    [[ "$skip" -eq 1 || -d "$dir/$src/$d" ]] && continue
    missing="$missing $d"
    if kept "$d"; then note_kept "$d"; continue; fi
    case "$d" in
      infrastructure/http) mismatch "$src/$d is missing; suggestion: create it with guards/ and middleware/, the HTTP tools every route may use" ;;
      common/ports) mismatch "$src/$d is missing; suggestion: create it, one trait or interface per outside dependency" ;;
      *) mismatch "$src/$d is missing; suggestion: create it (see ARCHITECTURE.md of the $stack template)" ;;
    esac
  done
  for d in $old; do
    [[ -d "$dir/$src/$d" ]] || continue
    if kept "$d"; then note_kept "$d"; continue; fi
    case "$stack:$d" in
      *:controllers/routes) mismatch "$src/$d is the old flat layout; suggestion: move each folder to controllers/<group>/routes/ (an API group, named freely) and its DTOs to controllers/<group>/dto/" ;;
      *:controllers/dto) mismatch "$src/$d is the old flat layout; suggestion: move each DTO next to its routes, in controllers/<group>/dto/" ;;
      *:controllers/guards|*:controllers/middleware) mismatch "$src/$d is the old layout; suggestion: move it to infrastructure/http/${d#controllers/}/" ;;
      nestjs-typeorm:controllers) mismatch "$src/$d is not used by NestJS projects; suggestion: move each controller, module and dto/ into application/<domain>/, and guards, middleware and filters into infrastructure/http/" ;;
    esac
  done

  if [[ -f "$config" ]]; then
    local out rc
    out="$(bash "$HERE/check-layers.sh" "$dir" 2>&1)"; rc=$?
    if [[ "$rc" -ne 0 ]]; then
      mismatch "the layer check fails (exit $rc); suggestion: move each import below to the layer its rule allows, or keep a path as a temporary exception"
      printf '%s
' "$out" | sed 's/^/    /'
    elif [[ "$out" == *"temporary exception"* ]]; then
      printf '%s
' "$out" | sed 's/^/    /'
    fi
  fi

  if [[ "$mismatches" -eq 0 ]]; then
    if [[ "$kept" -gt 0 ]]; then echo "audit: matches the groundwork layout ($kept temporary exception(s) kept)"; else echo "audit: matches the groundwork layout"; fi
    exit 0
  fi
  echo "audit: $mismatches mismatch(es); nothing was changed"
  exit 1
}
[[ "$audit" -eq 1 ]] && run_audit

[[ -n "$stack" ]] || die "missing --stack (required)"
[[ -n "$name" ]] || die "missing --name (required)"
[[ -n "$dir" ]] || die "missing --dir (required)"
case " $STACKS " in *" $stack "*) ;; *) die "stack '$stack' is not supported; supported stacks: $STACKS" ;; esac
[[ -d "$TEMPLATES/$stack" ]] || die "template for '$stack' is missing from $TEMPLATES"
if ! [[ "$name" =~ ^[a-z][a-z0-9]*(-[a-z0-9]+)*$ ]]; then
  die "name '$name' is not valid: use kebab-case, lowercase letters, digits and single dashes (e.g. billing-api)"
fi
if [[ -e "$dir" && ! -d "$dir" ]]; then die "target '$dir' exists and is not a folder"; fi
if [[ -d "$dir" && -n "$(ls -A "$dir")" ]]; then die "target folder '$dir' is not empty"; fi

crate="$(printf '%s' "$name" | tr '-' '_')"
title="$(printf '%s' "$name" | awk -F- '{ for (i = 1; i <= NF; i++) $i = toupper(substr($i, 1, 1)) substr($i, 2); print }' OFS=' ')"

# --- copy and fill in ------------------------------------------------------------------------
mkdir -p "$dir" || die "cannot create '$dir'"
dir="$(cd "$dir" && pwd)"
cp -R "$TEMPLATES/$stack/." "$dir/"
# Placeholders: __NAME__ (kebab-case), __CRATE__ (snake_case), __TITLE__ (Title Case).
find "$dir" -type f -print | while IFS= read -r f; do
  if grep -qE '__NAME__|__CRATE__|__TITLE__' "$f"; then
    sed -e "s/__NAME__/$name/g" -e "s/__CRATE__/$crate/g" -e "s/__TITLE__/$title/g" "$f" > "$f.scaffold-tmp" \
      && cat "$f.scaffold-tmp" > "$f" && rm -f "$f.scaffold-tmp"
  fi
done
mkdir -p "$dir/scripts"
cp "$HERE/check-layers.sh" "$HERE/test-check-layers.sh" "$dir/scripts/"
chmod +x "$dir/scripts/"*.sh

echo "scaffold: created $stack service '$name' in $dir"
[[ "$verify" -eq 1 ]] || { echo "scaffold: checks skipped (--skip-verify)"; exit 0; }

# --- self-check ------------------------------------------------------------------------------
failed=0
step() { # step LABEL COMMAND...
  local label="$1" out rc; shift
  out="$(cd "$dir" && "$@" 2>&1)"; rc=$?
  if [[ "$rc" -eq 0 ]]; then
    printf 'ok    %-14s (%s)\n' "$label" "$*"
  else
    printf 'FAIL  %-14s (%s), exit %s:\n' "$label" "$*" "$rc"
    printf '%s\n' "$out" | tail -n 30 | sed 's/^/      /'
    failed=1
  fi
}

case "$stack" in
  rust-axum-sqlx)
    step "build" cargo build
    step "test" cargo test
    step "format" cargo fmt --check
    step "lint" cargo clippy --all-targets -- -D warnings
    ;;
  nestjs-typeorm)
    step "install" npm install --no-audit --no-fund
    step "build" npm run build
    step "test" npm test
    step "lint" npm run lint
    ;;
esac
step "layer check" bash scripts/check-layers.sh
step "negative test" bash scripts/test-check-layers.sh

if [[ "$failed" -ne 0 ]]; then
  echo "scaffold: the service was created, but a check failed (see above)" >&2
  exit 1
fi
echo "scaffold: all checks passed"
