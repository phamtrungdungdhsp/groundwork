#!/usr/bin/env bash
# Layer check for a backend service built on the groundwork clean architecture
# (common / controllers / application / shared / infrastructure).
#
#   common                   may use: nothing above it
#   infrastructure           may use: common
#   shared                   may use: infrastructure, common
#   application/<a>          may use: infrastructure, shared, common, and itself
#                            (never application/<b>, never controllers; files of one module never
#                            import each other; a spec/test file may import the file it tests)
#   controllers/routes       may use: application, shared, common, controllers/dto (never infrastructure)
#   controllers/guards       may use: infrastructure, common, controllers/dto
#   controllers/middleware   (never application, never controllers/routes)
#   anything else            never imports controllers, except the entry files
#                            (Rust: main.rs, lib.rs; TypeScript: main.ts, app.module.ts)
#   vendor names             (config `vendors`, any case, comments included) only under infrastructure/
#
# Imports read:
#   rust        `use` trees (nested groups, multi-line, `as`, `self`) and inline paths starting with
#               crate::, super:: or self::, resolved against the file's module (inline `mod x { }` blocks
#               included, so `use super::*` inside `mod tests` means the file itself).
#   typescript  `from '...'`, `import '...'`, `require('...')`, `import('...')`; relative paths and the
#               `src/` and `@/` aliases are resolved inside the source folder; anything else is a package.
#   Comments are skipped (except for vendor names).
#
# Config: <project>/.groundwork/layers, key=value lines:
#   language=rust|typescript   src=src   vendors=stripe keycloak
#
# Usage: scripts/check-layers.sh [project-root]   (default: the folder above this script)
# Exit:  0 passed, 1 violations (file:line and the rule broken), 2 bad config.
# Needs only bash, find, grep, awk, sort (POSIX awk; no GNU-only options).
set -u

root="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
config="$root/.groundwork/layers"

if [[ ! -f "$config" ]]; then
  echo "check-layers: config file .groundwork/layers not found in $root" >&2
  exit 2
fi

language=""; src="src"; vendors=""
while IFS= read -r line || [[ -n "$line" ]]; do
  line="${line%%#*}"
  [[ "$line" == *=* ]] || continue
  key="$(printf '%s' "${line%%=*}" | tr -d '[:space:]')"
  value="$(printf '%s' "${line#*=}" | awk '{$1=$1; print}')"
  case "$key" in
    language) language="$value" ;;
    src) src="$value" ;;
    vendors) vendors="$value" ;;
  esac
done < "$config"

case "$language" in
  rust) ext="rs" ;;
  typescript) ext="ts" ;;
  *) echo "check-layers: language '$language' is not supported (use rust or typescript)" >&2; exit 2 ;;
esac

src="${src%/}"
if [[ ! -d "$root/$src" ]]; then
  echo "check-layers: source folder '$src' not found in $root" >&2
  exit 2
fi
cd "$root" || exit 2

# ---------------------------------------------------------------------------------------------
# Step 1: list every import as  file <TAB> line <TAB> file-path-in-src <TAB> target-path <TAB> text
# ---------------------------------------------------------------------------------------------
read -r -d '' EXTRACT <<'AWK'
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t\r]+$/, "", s); return s }
function count(s, c,   n) { n = gsub(c, "", s); return n }
function parent(p) { if (p !~ /\//) return ""; sub(/\/[^\/]*$/, "", p); return p }
function join(a, b) { return a == "" ? b : (b == "" ? a : a "/" b) }
function emit(target, ln, text) {
  if (target != "") printf "%s\t%d\t%s\t%s\t%s\n", FILENAME, ln, fileseg, target, trim(text)
}

# ---- Rust -------------------------------------------------------------------------------------
# Resolve a `::`-path (segments joined by "/") against module path `mod`. "" when external.
function rs_resolve(path, mod,   s, n, k, out, first) {
  n = split(path, s, "/")
  first = s[1]
  if (first == "crate") { out = ""; k = 2 }
  else if (first == "self") { out = mod; k = 2 }
  else if (first == "super") {
    out = mod; k = 1
    while (k <= n && s[k] == "super") { out = parent(out); k++ }
  } else return ""
  for (; k <= n; k++) if (s[k] != "self") out = join(out, s[k])
  return out == "" ? "" : out
}
function rs_tokenize(text, ln,   t) {
  while (length(text) > 0) {
    if (match(text, /^[ \t\r]+/)) { text = substr(text, RLENGTH + 1); continue }
    if (match(text, /^[A-Za-z_][A-Za-z0-9_]*/)) {
      t = substr(text, 1, RLENGTH); text = substr(text, RLENGTH + 1)
      ntok++; tok[ntok] = t; tline[ntok] = ln; continue
    }
    if (substr(text, 1, 2) == "::") { ntok++; tok[ntok] = "::"; tline[ntok] = ln; text = substr(text, 3); continue }
    t = substr(text, 1, 1); text = substr(text, 2)
    if (t == "{" || t == "}" || t == "," || t == "*") { ntok++; tok[ntok] = t; tline[ntok] = ln }
    else if (t == ";") { ntok++; tok[ntok] = ";"; tline[ntok] = ln; return 1 }
  }
  return 0
}
function rs_tree(prefix,   path, last) {
  path = prefix
  while (pos <= ntok) {
    if (tok[pos] == "{") { pos++; rs_list(path); return }
    if (tok[pos] == "*") { rs_leaf(join(path, "*"), tline[pos]); pos++; return }
    if (tok[pos] ~ /^[A-Za-z_]/) {
      path = join(path, tok[pos]); last = tline[pos]; pos++
      if (tok[pos] == "::") { pos++; continue }
      if (tok[pos] == "as") pos += 2
      rs_leaf(path, last); return
    }
    pos++; return
  }
}
function rs_list(prefix) {
  while (pos <= ntok) {
    if (tok[pos] == "}") { pos++; return }
    if (tok[pos] == ";") return
    rs_tree(prefix)
    if (tok[pos] == ",") pos++
  }
}
function rs_leaf(path, ln) { emit(rs_resolve(path, usemod), ln, linetext[ln]) }
function rs_modpath(   p, i) { p = filemod; for (i = 1; i <= nstack; i++) p = join(p, stackname[i]); return p }

# ---- TypeScript -------------------------------------------------------------------------------
function ts_resolve(spec,   path, s, n, i, out, m, parts) {
  if (spec ~ /^\.\.?(\/|$)/) path = join(filedir, spec)
  else if (spec ~ /^src\//) path = substr(spec, 5)
  else if (spec ~ /^@\//) path = substr(spec, 3)
  else return ""
  n = split(path, s, "/"); m = 0
  for (i = 1; i <= n; i++) {
    if (s[i] == "" || s[i] == ".") continue
    if (s[i] == "..") { if (m == 0) return ""; m--; continue }
    parts[++m] = s[i]
  }
  out = ""
  for (i = 1; i <= m; i++) out = join(out, parts[i])
  sub(/\.(ts|js|mjs|cjs)$/, "", out)
  return out
}

FNR == 1 {
  rel = FILENAME
  if (index(rel, srcdir "/") == 1) rel = substr(rel, length(srcdir) + 2)
  fileseg = rel; sub(/\.[A-Za-z]+$/, "", fileseg)
  filedir = parent(fileseg)
  filemod = fileseg
  if (filemod ~ /(^|\/)mod$/) filemod = parent(filemod)
  if (filemod == "lib" || filemod == "main") filemod = ""
  nstack = 0; depth = 0; in_use = 0; ntok = 0; in_block = 0
  for (k in linetext) delete linetext[k]
}

lang == "rust" {
  linetext[FNR] = $0
  line = $0
  if (line ~ /^[ \t]*\/\//) next
  sub(/\/\/.*$/, "", line)

  # inline `mod name {` blocks change what super:: means
  d0 = depth
  if (!in_use && match(line, /^[ \t]*(pub(\([a-z]+\))?[ \t]+)?mod[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*\{/)) {
    name = substr(line, RSTART, RLENGTH); sub(/^.*mod[ \t]+/, "", name); sub(/[ \t]*\{$/, "", name)
    nstack++; stackname[nstack] = name; stackdepth[nstack] = d0
  }

  if (!in_use && match(line, /^[ \t]*(pub(\([a-z]+\))?[ \t]+)?use[ \t]+/)) {
    in_use = 1; ntok = 0; usemod = rs_modpath()
    rest = substr(line, RSTART + RLENGTH)
    if (rs_tokenize(rest, FNR)) { pos = 1; rs_tree(""); in_use = 0 }
  } else if (in_use) {
    if (rs_tokenize(line, FNR)) { pos = 1; rs_tree(""); in_use = 0 }
  } else {
    scan = line; mod = rs_modpath()
    while (match(scan, /(crate|super|self)(::[A-Za-z_][A-Za-z0-9_]*)+/)) {
      p = substr(scan, RSTART, RLENGTH); gsub(/::/, "/", p)
      if (RSTART == 1 || substr(scan, RSTART - 1, 1) !~ /[A-Za-z0-9_]/) emit(rs_resolve(p, mod), FNR, $0)
      scan = substr(scan, RSTART + RLENGTH)
    }
  }

  depth += count(line, "{") - count(line, "}")
  while (nstack > 0 && depth <= stackdepth[nstack]) nstack--
  next
}

lang == "typescript" {
  line = $0
  if (in_block) {
    if (index(line, "*/") == 0) next
    line = substr(line, index(line, "*/") + 2); in_block = 0
  }
  while (match(line, /\/\*.*\*\//)) line = substr(line, 1, RSTART - 1) " " substr(line, RSTART + RLENGTH)
  if (index(line, "/*") > 0) { line = substr(line, 1, index(line, "/*") - 1); in_block = 1 }
  if (line ~ /^[ \t]*\/\//) next
  sub(/(^|[ \t;])\/\/.*$/, "", line)

  scan = line
  re = "(from[ \t]*|^[ \t]*import[ \t]*|require[ \t]*\\([ \t]*|import[ \t]*\\([ \t]*)[" q "\"][^" q "\"]+[" q "\"]"
  while (match(scan, re)) {
    m = substr(scan, RSTART, RLENGTH)
    spec = m; sub("^[^" q "\"]*[" q "\"]", "", spec); sub("[" q "\"]$", "", spec)
    emit(ts_resolve(spec), FNR, $0)
    scan = substr(scan, RSTART + RLENGTH)
  }
  next
}
AWK

# ---------------------------------------------------------------------------------------------
# Step 2: apply the rules to each import:  reason <TAB> file:line: text
# ---------------------------------------------------------------------------------------------
read -r -d '' RULES <<'AWK'
function out(reason) { printf "%s\t%s:%s: %s\n", reason, $1, $2, $5 }
BEGIN { FS = "\t"; layer["common"]; layer["controllers"]; layer["application"]; layer["shared"]; layer["infrastructure"] }
{
  n = split($3, S, "/"); split($4, T, "/")
  tl = T[1]
  if (!(tl in layer)) next
  sl = S[1]
  entry = (n == 1 && (S[1] == "main" || S[1] == "lib" || S[1] == "app.module"))
  sub_ = (sl == "controllers" && n >= 3) ? S[2] : ""
  tsub = (tl == "controllers") ? T[2] : ""

  if (sl == "common" && tl != "common")
    out("common/ must not import application/, shared/, infrastructure/ or controllers/")
  else if (sl == "infrastructure" && (tl == "application" || tl == "shared" || tl == "controllers"))
    out("infrastructure/ must not import application/, shared/ or controllers/")
  else if (sl == "shared" && (tl == "application" || tl == "controllers"))
    out("shared/ must not import application/ or controllers/")
  else if (sl == "controllers" && sub_ == "routes" && tl == "infrastructure")
    out("controllers/routes/ must not import infrastructure/; return a use case type from application/ instead")
  else if (sl == "controllers" && (sub_ == "guards" || sub_ == "middleware")) {
    if (tl == "application")
      out("controllers/" sub_ "/ must not import application/; guards and middleware are HTTP plumbing, not business rules")
    else if (tl == "controllers" && tsub == "routes")
      out("controllers/" sub_ "/ must not import controllers/routes/")
  } else if (sl == "application" && n >= 2) {
    m = S[2]
    if (tl == "controllers")
      out("application/" m "/ must not import controllers/")
    else if (tl == "application" && T[2] != "" && T[2] != "*" && T[2] != m)
      out("application/" m "/ must not import other application modules; put shared rules in shared/ or duplicate them")
    else if (tl == "application" && T[2] == m && n >= 3 && S[3] != "mod" && S[3] != "index" && T[3] != "" && T[3] != "*" \
             && T[3] != S[3] && S[3] != T[3] ".spec" && S[3] != T[3] ".test")
      out("application/" m "/" S[3] " must not import other files of its module; put shared code in shared/ or duplicate it")
  } else if (sl != "controllers" && !entry && tl == "controllers")
    out("only the entry files may import controllers/")
}
AWK

imports="$(find "$src" -type f -name "*.$ext" ! -name '*.d.ts' -print | LC_ALL=C sort | while IFS= read -r f; do printf '%s\0' "$f"; done \
  | xargs -0 awk -v lang="$language" -v srcdir="$src" -v q="'" "$EXTRACT")"
violations="$(printf '%s\n' "$imports" | awk "$RULES")"

# Vendor names: one list, matched ignoring case, comments included, anywhere but infrastructure/.
if [[ -n "$vendors" ]]; then
  pattern="$(printf '%s' "$vendors" | awk '{$1=$1; gsub(/ /, "|"); print}')"
  hits="$(grep -rniE --include="*.$ext" --exclude-dir=infrastructure "$pattern" "$src" | LC_ALL=C sort || true)"
  if [[ -n "$hits" ]]; then
    reason="vendor names ($pattern) may appear only under infrastructure/"
    violations="${violations:+$violations
}$(printf '%s\n' "$hits" | awk -v r="$reason" '{ i = index($0, ":"); rest = substr($0, i + 1); j = index(rest, ":"); t = substr(rest, j + 1); sub(/^[ \t]+/, "", t); printf "%s\t%s:%s: %s\n", r, substr($0, 1, i - 1), substr(rest, 1, j - 1), t }')"
  fi
fi

if [[ -n "$violations" ]]; then
  printf '%s\n' "$violations" | awk -F '\t' '
    !($1 in seen) { seen[$1] = 1; order[++n] = $1 }
    { lines[$1] = lines[$1] "  " $2 "\n" }
    END { for (i = 1; i <= n; i++) printf "check-layers: %s\n%s", order[i], lines[order[i]] }'
  broken="$(printf '%s\n' "$violations" | cut -f1 | LC_ALL=C sort -u | wc -l | tr -d ' ')"
  echo "check-layers: $broken rule(s) broken" >&2
  exit 1
fi
echo "check-layers: layer check passed"
