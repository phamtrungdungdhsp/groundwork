#!/usr/bin/env bash
# Create the base of a new backend service from a fixed template, then check it builds, its tests
# pass, its layer check passes and the layer check catches planted violations.
#
# Usage: scaffold.sh --stack <stack> --name <kebab-case-name> --dir <target-folder> [--skip-verify]
#   stacks: rust-axum-sqlx, nestjs-typeorm
#
# The target folder must not exist or be empty. Nothing is written when an argument is wrong.
# Exit: 0 created and verified, 1 created but a check failed, 2 bad arguments.
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES="$(cd "$HERE/../templates" && pwd)"
STACKS="rust-axum-sqlx nestjs-typeorm"

usage() {
  echo "usage: scaffold.sh --stack <$(echo "$STACKS" | tr ' ' '|')> --name <kebab-case-name> --dir <target-folder> [--skip-verify]"
}
die() { echo "scaffold: $1" >&2; usage >&2; exit 2; }

stack=""; name=""; dir=""; verify=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    --stack) [[ $# -ge 2 ]] || die "--stack needs a value"; stack="$2"; shift 2 ;;
    --name) [[ $# -ge 2 ]] || die "--name needs a value"; name="$2"; shift 2 ;;
    --dir) [[ $# -ge 2 ]] || die "--dir needs a value"; dir="$2"; shift 2 ;;
    --skip-verify) verify=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument '$1'" ;;
  esac
done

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
