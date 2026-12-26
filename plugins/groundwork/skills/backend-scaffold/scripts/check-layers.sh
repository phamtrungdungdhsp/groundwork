#!/usr/bin/env bash
# Layer check for a backend service built on the groundwork clean architecture
# (common / controllers / application / shared / infrastructure).
#
#   common                   may use: nothing above it
#   infrastructure           may use: common, and other infrastructure folders (one way, see cycles)
#                            infrastructure/http holds the HTTP tools: guards and middleware
#   shared                   may use: infrastructure, common
#   application/<a>          may use: infrastructure, shared, common, and itself
#                            (never application/<b>, never controllers; files of one module never
#                            import each other; a spec/test file may import the file it tests)
#   controllers/<group>      an API group, named freely (checkout, admin, webhook); not tied to one
#                            application module. May use: application, shared, common, itself, and
#                            from infrastructure only infrastructure/http. Never another group.
#   anything else            never imports controllers, except the entry files
#                            (Rust: main.rs, lib.rs; TypeScript: main.ts, app.module.ts)
#   framework=nestjs         no controllers layer: controller, module and dto/ live in application/<a>/.
#                            Those HTTP files may import the other files of their module, and from
#                            infrastructure only infrastructure/http. Use case files keep the rule above.
#   port implementations     infrastructure/<dep>/ for a port in common/ports/<dep> (<dep>.rs, <dep>.ts,
#                            <dep>.port.ts or a folder) holds its implementations (real and mock) and
#                            their factory. Only the wiring names it: the entry files, (framework=nestjs)
#                            a *.module.ts in application/, the folder itself, and test code (*.test,
#                            *.spec, Rust inline `mod tests`). Everything else depends on the port.
#   sibling cycles           children of one folder (files or folders, at any depth below a layer) may
#                            use each other one way only: a -> b -> ... -> a is reported with the
#                            import behind each step. Files named mod.rs / index.ts count as their folder.
#   vendor names             (config `vendors`, any case, comments included) only under infrastructure/
#   exceptions               (config `exception`, a path inside src) temporary exceptions of a project:
#                            violations in that path are listed apart and don't fail the check; a cycle
#                            is an exception when one of its steps is in that path.
#
# Imports read:
#   rust        `use` trees (nested groups, multi-line, `as`, `self`) and inline paths starting with
#               crate::, super:: or self::, resolved against the file's module (inline `mod x { }` blocks
#               included, so `use super::*` inside `mod tests` means the file itself).
#   typescript  `from '...'`, `import '...'`, `require('...')`, `import('...')`; relative paths and the
#               `src/` and `@/` aliases are resolved inside the source folder; anything else is a package.
#   Comments are skipped (except for vendor names).
#
# Config: <project>/.groundwork/layers, key=value lines (`#` starts a comment):
#   language=rust|typescript   src=src   vendors=stripe keycloak   framework=nestjs (optional)
#   exception=controllers/legacy   (repeatable)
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

language=""; src="src"; vendors=""; framework=""; exceptions=""
while IFS= read -r line || [[ -n "$line" ]]; do
  line="${line%%#*}"
  [[ "$line" == *=* ]] || continue
  key="$(printf '%s' "${line%%=*}" | tr -d '[:space:]')"
  value="$(printf '%s' "${line#*=}" | awk '{$1=$1; print}')"
  case "$key" in
    language) language="$value" ;;
    src) src="$value" ;;
    vendors) vendors="$value" ;;
    framework) framework="$value" ;;
    exception) value="${value%/}"; [[ -n "$value" ]] && exceptions="${exceptions:+$exceptions }$value" ;;
  esac
done < "$config"

case "$framework" in
  ""|nestjs) ;;
  *) echo "check-layers: framework '$framework' is not supported (use nestjs, or leave it out)" >&2; exit 2 ;;
esac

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
# Field 6 says whether the import is test code: a *.test / *.spec file, or (Rust) inside an inline
# `mod tests` / `mod test` block.
function emit(target, ln, text,   t, i) {
  if (target == "") return
  t = (fileseg ~ /\.(test|spec)$/) ? "test" : ""
  for (i = 1; i <= nstack; i++) if (stackname[i] == "tests" || stackname[i] == "test") t = "test"
  text = trim(text); gsub(/\t/, " ", text)
  printf "%s\t%d\t%s\t%s\t%s\t%s\n", FILENAME, ln, fileseg, target, text, t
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
BEGIN { FS = "\t"; np = split(ports, P, " "); for (i = 1; i <= np; i++) port[P[i]]; layer["common"]; layer["controllers"]; layer["application"]; layer["shared"]; layer["infrastructure"] }
{
  n = split($3, S, "/"); split($4, T, "/")
  tl = T[1]
  if (!(tl in layer)) next
  sl = S[1]
  entry = (n == 1 && (S[1] == "main" || S[1] == "lib" || S[1] == "app.module"))

  # Port implementations: infrastructure/<dep>/ for a port common/ports/<dep>. Only the wiring may name
  # them: the entry files, (NestJS) a *.module.ts in application/, the folder itself, and test code.
  if (tl == "infrastructure" && (T[2] in port) && !(sl == "infrastructure" && S[2] == T[2])) {
    nestmod = (framework == "nestjs" && sl == "application" && n >= 3 && S[n] ~ /\.module$/)
    if (entry || nestmod || $6 == "test") next
    if (framework == "nestjs")
      out("infrastructure/" T[2] "/ implements the port common/ports/" T[2] ": only app.module.ts or a domain's *.module.ts wires it; inject the port token")
    else
      out("infrastructure/" T[2] "/ implements the port common/ports/" T[2] ": only the entry files (main, lib) wire it; use the port from the app state")
    next
  }

  if (sl == "common" && tl != "common")
    out("common/ must not import application/, shared/, infrastructure/ or controllers/")
  else if (sl == "infrastructure" && (tl == "application" || tl == "shared" || tl == "controllers"))
    out("infrastructure/ must not import application/, shared/ or controllers/")
  else if (sl == "shared" && (tl == "application" || tl == "controllers"))
    out("shared/ must not import application/ or controllers/")
  else if (sl == "controllers") {
    if (n >= 3) {
      g = S[2]
      if (tl == "infrastructure" && T[2] != "http")
        out("controllers/" g "/ may use only infrastructure/http/ from infrastructure/; reach other tools through a use case in application/")
      else if (tl == "controllers" && T[2] != "" && T[2] != "*" && T[2] != g)
        out("controllers/" g "/ must not import other controller groups; put what they share in common/ or application/")
    }
  } else if (sl == "application" && n >= 2) {
    m = S[2]; f = (n >= 3) ? S[3] : ""
    http = (framework == "nestjs" && n >= 3 && (f ~ /\.controller$/ || f ~ /\.module$/ || (f == "dto" && n >= 4)))
    if (tl == "controllers")
      out("application/" m "/ must not import controllers/")
    else if (tl == "application" && T[2] != "" && T[2] != "*" && T[2] != m)
      out("application/" m "/ must not import other application modules; put shared rules in shared/ or duplicate them")
    else if (http && tl == "infrastructure" && T[2] != "http")
      out("application/" m "/" f " may use only infrastructure/http/ from infrastructure/; repositories and providers reach it through the use case")
    else if (!http && tl == "application" && T[2] == m && n >= 3 && f != "mod" && f != "index" && T[3] != "" && T[3] != "*" \
             && T[3] != f && f != T[3] ".spec" && f != T[3] ".test")
      out("application/" m "/" f " must not import other files of its module; put shared code in shared/ or duplicate it")
  } else if (!entry && tl == "controllers")
    out("only the entry files may import controllers/")
}
AWK

# ---------------------------------------------------------------------------------------------
# Step 3: sibling cycles. Each import between two children of one folder is an edge; a cycle among
# the children of a folder is reported once, with the import behind each step.
# ---------------------------------------------------------------------------------------------
read -r -d '' CYCLES <<'AWK'
function unit(p) { sub(/\/\*$/, "", p); sub(/\/(mod|index)$/, "", p); return p }
function under(a, b) { return a == b || index(a, b "/") == 1 }
function isort(arr, k,   i, j, v) { for (i = 2; i <= k; i++) { v = arr[i]; for (j = i - 1; j >= 1 && arr[j] > v; j--) arr[j + 1] = arr[j]; arr[j + 1] = v } }
BEGIN { FS = "\t" }
{
  s = unit($3); t = unit($4)
  if (s == "" || t == "" || under(s, t) || under(t, s)) next
  ns = split(s, S, "/"); nt = split(t, T, "/")
  k = 0; while (k < ns && k < nt && S[k + 1] == T[k + 1]) k++
  if (k == 0) next                       # between layers: the layer rules cover it
  par = S[1]; for (i = 2; i <= k; i++) par = par "/" S[i]
  a = S[k + 1]; b = T[k + 1]
  if ((par, a, b) in loc) next
  loc[par, a, b] = $1 ":" $2 ": " $5
  if (!((par, a) in isnode)) { isnode[par, a] = 1; nodes[par] = nodes[par] " " a }
  if (!((par, b) in isnode)) { isnode[par, b] = 1; nodes[par] = nodes[par] " " b }
  adj[par, a] = adj[par, a] " " b
  parents[par] = 1
}
END {
  np = 0; for (par in parents) plist[++np] = par
  isort(plist, np)
  for (pi = 1; pi <= np; pi++) {
    par = plist[pi]
    nn = split(nodes[par], N, " "); isort(N, nn)
    # reach[u, v]: v reachable from u in one or more steps
    for (x in reach) delete reach[x]
    for (i = 1; i <= nn; i++) {
      u = N[i]; qh = 1; qt = 0
      m = split(adj[par, u], A, " "); for (j = 1; j <= m; j++) if (!((u, A[j]) in reach)) { reach[u, A[j]] = 1; Q[++qt] = A[j] }
      while (qh <= qt) {
        v = Q[qh++]; m = split(adj[par, v], A, " ")
        for (j = 1; j <= m; j++) if (!((u, A[j]) in reach)) { reach[u, A[j]] = 1; Q[++qt] = A[j] }
      }
    }
    for (i = 1; i <= nn; i++) {
      u = N[i]
      if (!((u, u) in reach)) continue
      smallest = 1
      for (j = 1; j < i; j++) if (((u, N[j]) in reach) && ((N[j], u) in reach)) { smallest = 0; break }
      if (!smallest) continue
      # shortest way back to u, neighbours in name order
      for (x in prev) delete prev[x]
      qh = 1; qt = 1; Q[1] = u; found = 0
      while (qh <= qt && !found) {
        v = Q[qh++]; m = split(adj[par, v], A, " "); isort(A, m)
        for (j = 1; j <= m; j++) {
          w = A[j]
          if (w == u) { last = v; found = 1; break }
          if (!(w in prev) && ((w, u) in reach)) { prev[w] = v; Q[++qt] = w }
        }
      }
      ns = 0; w = last; path[++ns] = w
      while (w != u) { w = prev[w]; path[++ns] = w }
      text = u; for (j = ns - 1; j >= 1; j--) text = text " → " path[j]; text = text " → " u
      reason = "sibling cycle under " par "/: " text "; children of one folder may use each other one way only"
      for (j = ns; j >= 1; j--) { from = path[j]; to = (j == 1) ? u : path[j - 1]; printf "%s\t%s\n", reason, loc[par, from, to] }
    }
  }
}
AWK

imports="$(find "$src" -type f -name "*.$ext" ! -name '*.d.ts' -print | LC_ALL=C sort | while IFS= read -r f; do printf '%s\0' "$f"; done \
  | xargs -0 awk -v lang="$language" -v srcdir="$src" -v q="'" "$EXTRACT")"
# Ports: common/ports/<dep>.<ext>, <dep>.port.ts or a folder <dep>/; mod / index don't count.
ports="$( { [[ -d "$src/common/ports" ]] && find "$src/common/ports" -mindepth 1 -maxdepth 1 -print; } 2>/dev/null \
  | awk -v ext="$ext" '{ n = split($0, p, "/"); d = p[n]; sub("\\." ext "$", "", d); sub(/\.port$/, "", d)
                         if (d != "mod" && d != "index" && d !~ /\./ && d != "") print d }' | LC_ALL=C sort -u | tr '\n' ' ')"
violations="$(printf '%s\n' "$imports" | awk -v framework="$framework" -v ports="$ports" "$RULES")"
cycles="$(printf '%s\n' "$imports" | awk -v src="$src" "$CYCLES")"
if [[ -n "$cycles" ]]; then violations="${violations:+$violations
}$cycles"; fi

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

# Split off the project's temporary exceptions: X = excepted, C = counted.
marked="$(printf '%s\n' "$violations" | awk -F '\t' -v src="$src" -v ex="$exceptions" '
  function excepted(l,   f, i, n, E, pre) {
    f = l; sub(/:.*/, "", f); n = split(ex, E, " ")
    for (i = 1; i <= n; i++) { pre = src "/" E[i]; if (f == pre || index(f, pre "/") == 1 || index(f, pre ".") == 1) return 1 }
    return 0
  }
  NF < 2 { next }
  { r[NR] = $1; l[NR] = $2; if ($1 ~ /^sibling cycle/ && excepted($2)) cyc[$1] = 1 }
  END { for (i = 1; i <= NR; i++) if (i in r) printf "%s\t%s\t%s\n", ((r[i] in cyc) || excepted(l[i])) ? "X" : "C", r[i], l[i] }')"

group() { awk -F '\t' -v pre="$1" '
    !($1 in seen) { seen[$1] = 1; order[++n] = $1 }
    { lines[$1] = lines[$1] pre "  " $2 "\n" }
    END { for (i = 1; i <= n; i++) printf "%s%s\n%s", pre == "" ? "check-layers: " : pre, order[i], lines[order[i]] }'; }

excepted_lines="$(printf '%s\n' "$marked" | awk -F '\t' '$1 == "X" { print $2 "\t" $3 }')"
counted_lines="$(printf '%s\n' "$marked" | awk -F '\t' '$1 == "C" { print $2 "\t" $3 }')"

if [[ -n "$excepted_lines" ]]; then
  echo "check-layers: temporary exceptions (not counted): exception= in .groundwork/layers"
  printf '%s\n' "$excepted_lines" | group "  "
fi
if [[ -n "$counted_lines" ]]; then
  printf '%s\n' "$counted_lines" | group ""
  broken="$(printf '%s\n' "$counted_lines" | cut -f1 | LC_ALL=C sort -u | wc -l | tr -d ' ')"
  echo "check-layers: $broken rule(s) broken" >&2
  exit 1
fi
if [[ -n "$excepted_lines" ]]; then
  n_ex="$(printf '%s\n' "$excepted_lines" | cut -f1 | LC_ALL=C sort -u | wc -l | tr -d ' ')"
  echo "check-layers: layer check passed ($n_ex temporary exception(s) not counted)"
else
  echo "check-layers: layer check passed"
fi
