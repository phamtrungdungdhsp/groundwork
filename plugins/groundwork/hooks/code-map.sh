#!/usr/bin/env bash
# groundwork code map (Claude Code hook, and a command anyone can run).
#
# Writes <project>/.groundwork/code-map.md: every file of the project's application layer, the
# functions in it with their line numbers, and what the file imports from the rest of the project.
# Agents open it to find the right module, then read the code; it replaces searching the whole tree.
#
#   bash code-map.sh [--quiet] [DIR]
#
# - DIR given: build the map for the project DIR is in. Without DIR (hook mode): the folder comes from
#   the hook's JSON on stdin (.cwd), then $CLAUDE_PROJECT_DIR, then the current folder.
# - A project is a folder holding .groundwork/code-map.conf or .groundwork/layers: the nearest one at
#   or above DIR, or, when there is none, every one up to three folders below it (several services).
# - The application folder is `app=<path>` in .groundwork/code-map.conf (relative to the project;
#   `app=none` means this project has no map), else <src>/application with `src=` from .groundwork/layers.
# - Functions and imports are found by pattern for Rust, TypeScript and Go. A file in another language
#   is listed without them. Test files (*_test.go, *.spec.ts, *.test.ts) and Rust test modules are left out.
# - Prints the path of each map on stdout (nothing with --quiet). A project with no config is skipped
#   silently in hook mode and is an error (exit 1) when DIR was given.
# Set GROUNDWORK_CODE_MAP=0 to turn it off. Needs find, sort and awk; jq only to read the hook input.

[ "${GROUNDWORK_CODE_MAP:-1}" = "0" ] && exit 0

QUIET=0; START=""; HOOK=1
for a in "$@"; do
  case "$a" in
    --quiet) QUIET=1 ;;
    *) START="$a"; HOOK=0 ;;
  esac
done
if [ $HOOK = 1 ]; then
  INPUT="$(cat 2>/dev/null || true)"
  if command -v jq >/dev/null 2>&1; then START="$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null | tr -d '\r')"; fi
  [ -n "$START" ] || START="${CLAUDE_PROJECT_DIR:-$PWD}"
fi
[ -d "$START" ] || { [ $HOOK = 1 ] && exit 0; echo "code-map: not a folder: $START" >&2; exit 1; }
START="$(cd "$START" && pwd)"

has_conf() { [ -f "$1/.groundwork/code-map.conf" ] || [ -f "$1/.groundwork/layers" ]; }

# conf FILE KEY -> value of the first "KEY=value" line, without comments or spaces around it.
conf() {
  [ -f "$1" ] || return 0
  awk -F= -v k="$2" '
    { key = $1; gsub(/[ \t]/, "", key) }
    key == k { v = substr($0, index($0, "=") + 1); sub(/#.*/, "", v); sub(/\r$/, "", v); gsub(/^[ \t]+|[ \t]+$/, "", v); print v; exit }
  ' "$1"
}

# The projects to map: the nearest one upward, else those below.
ROOTS=()
d="$START"
while :; do
  if has_conf "$d"; then ROOTS+=("$d"); break; fi
  [ "$d" = "/" ] && break
  d="${d%/*}"; [ -n "$d" ] || d="/"
done
if [ ${#ROOTS[@]} -eq 0 ]; then
  while IFS= read -r g; do
    [ -n "$g" ] || continue
    r="${g%/*}"
    has_conf "$r" && ROOTS+=("$r")
  done <<EOF
$(find "$START" -maxdepth 4 \( -name node_modules -o -name target -o -name dist -o -name .git \) -prune -o -type d -name .groundwork -print 2>/dev/null | LC_ALL=C sort)
EOF
fi
if [ ${#ROOTS[@]} -eq 0 ]; then
  [ $HOOK = 1 ] && exit 0
  echo "code-map: no .groundwork/code-map.conf or .groundwork/layers at or near $START. Write .groundwork/code-map.conf with a line app=<application folder> first." >&2
  exit 1
fi

read -r -d '' AWK_PROG <<'AWK'
function trim(s) { sub(/^[ \t\r]+/, "", s); sub(/[ \t\r]+$/, "", s); return s }
function indent(s) { match(s, /^[ \t]*/); return RLENGTH }
function adduse(u) { if (u == "" || (u in seen)) return; seen[u] = 1; uses = (uses == "" ? u : uses ", " u) }
function addfn(n, name) { nfn++; fns[nfn] = n " " name; total_fn++ }
# normpath(DIR, REL) -> DIR/REL with . and .. resolved.
function normpath(dir, rel,    parts, n, i, m, o, out) {
  n = split(dir "/" rel, parts, "/"); m = 0
  for (i = 1; i <= n; i++) {
    if (parts[i] == "" || parts[i] == ".") continue
    if (parts[i] == "..") { if (m > 0) m--; continue }
    o[++m] = parts[i]
  }
  out = ""
  for (i = 1; i <= m; i++) out = out (i > 1 ? "/" : "") o[i]
  return out
}
function dirof(f) { if (f !~ /\//) return "."; sub(/\/[^\/]*$/, "", f); return f }

# ---- Rust ----
function rust_use(s) {
  sub(/^(pub(\([a-z ]*\))? +)?use +/, "", s); sub(/;.*$/, "", s)
  gsub(/[ \t]+/, " ", s); gsub(/\{ /, "{", s); gsub(/,? \}/, "}", s)
  if (s ~ /^crate::/) { sub(/^crate::/, "", s); adduse(s) }
  else if (s ~ /^super::/) adduse(s)
}
function rust_impl(s) {
  sub(/^(unsafe +)?impl(<[^>]*>)? +/, "", s)
  if (s ~ / for /) sub(/^.* for +/, "", s)
  if (match(s, /^[A-Za-z_][A-Za-z0-9_]*/)) return substr(s, 1, RLENGTH)
  return ""
}
function rust_line(line, n,    t, s) {
  t = trim(line)
  if (t ~ /^#\[cfg\(test\)\]/) { pendtest = 1; return 1 }
  if (pendtest) {
    if (t ~ /^#\[/ || t == "") return 1
    if (t ~ /^(pub +)?mod /) return 0          # the test module: nothing after it is listed
    pendtest = 0
  }
  if (inuse) { usebuf = usebuf " " t; if (t ~ /;/) { rust_use(usebuf); inuse = 0 } return 1 }
  if (t ~ /^(pub(\([a-z ]*\))? +)?use +/) { if (t ~ /;/) rust_use(t); else { usebuf = t; inuse = 1 } return 1 }
  if (line ~ /^(unsafe +)?impl[ <]/) { ctx = rust_impl(t); return 1 }
  if (line ~ /^(pub(\([a-z ]*\))? +)?(unsafe +)?trait +/) {
    s = t; sub(/^.*trait +/, "", s)
    if (match(s, /^[A-Za-z_][A-Za-z0-9_]*/)) ctx = substr(s, 1, RLENGTH)
    return 1
  }
  if (line ~ /^\}/) { ctx = ""; return 1 }
  if (indent(line) <= 4 && match(t, /^(pub(\([a-z: ]*\))? +)?(default +)?(const +)?(async +)?(unsafe +)?(extern +("[^"]*" +)?)?fn +[A-Za-z_][A-Za-z0-9_]*/)) {
    s = substr(t, 1, RLENGTH); sub(/^.*fn +/, "", s)
    addfn(n, ctx == "" ? s : ctx "::" s)
  }
  return 1
}

# ---- TypeScript ----
function ts_use(p) {
  sub(/\.(js|mjs|cjs)$/, "", p)             # ESM projects write the built extension in the import
  if (p ~ /^\./) adduse(normpath(fdir, p))
  else if (p ~ /^(@\/|~\/|src\/)/) adduse(p)
}
function ts_quoted(s) { if (match(s, /['"][^'"]+['"]/)) return substr(s, RSTART + 1, RLENGTH - 2); return "" }
function ts_line(line, n,    t, ind, s, name, rest) {
  t = trim(line); ind = indent(line)
  if (inimp) {
    if (match(t, /from +['"][^'"]+['"]/)) { ts_use(ts_quoted(substr(t, RSTART, RLENGTH))); inimp = 0 }
    else if (t ~ /;$/) inimp = 0
    return 1
  }
  if (ind == 0 && (t ~ /^import[ {*'"]/ || t ~ /^export +(\*|\{)/)) {
    if (match(t, /from +['"][^'"]+['"]/)) ts_use(ts_quoted(substr(t, RSTART, RLENGTH)))
    else if (t ~ /^import +['"]/) ts_use(ts_quoted(t))
    else if (t ~ /^import/ && t !~ /;$/) inimp = 1
    else if (t ~ /^export +\{/ && t !~ /\}/) inimp = 1
    return 1
  }
  if (match(t, /^(export +)?(default +)?(abstract +)?class +[A-Za-z_$][A-Za-z0-9_$]*/)) {
    s = substr(t, 1, RLENGTH); sub(/^.*class +/, "", s)
    ctx = s; cind = ind; bind = -1
    return 1
  }
  if (ctx != "") {
    if (t == "") return 1
    if (ind == cind && t ~ /^\}/) { ctx = ""; return 1 }
    if (bind < 0 && ind > cind && t !~ /^(extends|implements|\{)/) bind = ind
    if (ind != bind) return 1
    s = t
    while (sub(/^(public|private|protected|static|async|readonly|override|abstract|get|set) +/, "", s)) ;
    sub(/^\* */, "", s)
    if (!match(s, /^[A-Za-z_$][A-Za-z0-9_$]*/)) return 1
    name = substr(s, 1, RLENGTH); rest = substr(s, RLENGTH + 1)
    if (name ~ /^(constructor|if|for|while|switch|return|catch|else|do|try|throw|new|await|super|this)$/) return 1
    if (rest ~ /^(<[^(]*>)?\(/ && t !~ /;$/) addfn(n, ctx "." name)
    else if (rest ~ /^(: *[^=]+)? *= *(async +)?(\(|function|[A-Za-z_$][A-Za-z0-9_$]* *=>)/) addfn(n, ctx "." name)
    return 1
  }
  if (ind != 0) return 1
  if (match(t, /^(export +)?(default +)?(declare +)?(async +)?function *\*? *[A-Za-z_$][A-Za-z0-9_$]*/)) {
    s = substr(t, 1, RLENGTH); sub(/^.*function *\*? */, "", s)
    if (s != "") addfn(n, s)
    return 1
  }
  if (match(t, /^(export +)?(const|let|var) +[A-Za-z_$][A-Za-z0-9_$]*/)) {
    s = substr(t, 1, RLENGTH); rest = substr(t, RLENGTH + 1); sub(/^.*(const|let|var) +/, "", s)
    if (rest ~ /^(: *[^=]+)? *= *(async +)?(\(|<|function|[A-Za-z_$][A-Za-z0-9_$]* *=>)/) addfn(n, s)
  }
  return 1
}

# ---- Go ----
function go_use(t,    p) {
  if (!match(t, /"[^"]+"/)) return
  p = substr(t, RSTART + 1, RLENGTH - 2)
  if (MOD != "" && index(p, MOD "/") == 1) adduse(substr(p, length(MOD) + 2))
}
function go_line(line, n,    t, s, r, a, k, recv, name) {
  t = trim(line)
  if (inimp) { if (t ~ /^\)/) inimp = 0; else go_use(t); return 1 }
  if (t ~ /^import +\(/) { inimp = 1; return 1 }
  if (t ~ /^import +/) { go_use(t); return 1 }
  if (line !~ /^func[ (]/) return 1
  s = line; recv = ""
  if (match(s, /^func *\([^)]*\) */)) {
    r = substr(s, 1, RLENGTH); s = substr(s, RLENGTH + 1)
    sub(/^func *\(/, "", r); sub(/\) *$/, "", r); sub(/\[.*$/, "", r)
    k = split(trim(r), a, /[ \t]+/); recv = a[k]; gsub(/\*/, "", recv)
  } else sub(/^func +/, "", s)
  if (match(s, /^[A-Za-z_][A-Za-z0-9_]*/)) {
    name = substr(s, 1, RLENGTH)
    addfn(n, recv == "" ? name : recv "." name)
  }
  return 1
}

{
  f = $0
  if (f ~ /_test\.go$/ || f ~ /\.(spec|test|e2e-spec)\.(ts|tsx|mts|cts)$/ || f ~ /\.d\.ts$/) next
  lang = ""
  if (f ~ /\.rs$/) lang = "rust"
  else if (f ~ /\.(ts|tsx|mts|cts)$/) lang = "ts"
  else if (f ~ /\.go$/) lang = "go"
  nfn = 0; uses = ""; ctx = ""; inuse = 0; inimp = 0; pendtest = 0; bind = -1; cind = 0
  split("", seen); split("", fns)
  fdir = dirof(f)
  if (lang != "") {
    n = 0
    while ((getline line < f) > 0) {
      n++
      if (lang == "rust") { if (!rust_line(line, n)) break }
      else if (lang == "ts") ts_line(line, n)
      else go_line(line, n)
    }
    close(f)
  }
  total_files++
  print "## " f
  if (uses != "") print "uses: " uses
  for (i = 1; i <= nfn; i++) print fns[i]
}
END { print total_files + 0, total_fn + 0 > COUNT }
AWK

RC=0
for ROOT in "${ROOTS[@]}"; do
  APP="$(conf "$ROOT/.groundwork/code-map.conf" app)"
  if [ -z "$APP" ]; then
    SRC="$(conf "$ROOT/.groundwork/layers" src)"
    [ -n "$SRC" ] && [ -d "$ROOT/$SRC/application" ] && APP="$SRC/application"
  fi
  APP="${APP#./}"; APP="${APP%/}"
  case "$APP" in
    none) continue ;;
    ""|/*|..|../*|*/../*|*/..)
      [ $HOOK = 1 ] && continue
      echo "code-map: $ROOT: no application folder. Set app=<folder inside the project> in .groundwork/code-map.conf." >&2; RC=1; continue ;;
  esac
  if [ ! -d "$ROOT/$APP" ]; then
    [ $HOOK = 1 ] && continue
    echo "code-map: $ROOT: application folder not found: $APP" >&2; RC=1; continue
  fi

  # The Go module name, to tell the project's own imports from libraries.
  MOD=""; d="$ROOT/$APP"
  while :; do
    if [ -f "$d/go.mod" ]; then MOD="$(awk '$1 == "module" { print $2; exit }' "$d/go.mod")"; break; fi
    [ "$d" = "$ROOT" ] && break
    d="${d%/*}"; [ -n "$d" ] || d="/"
  done

  OUT="$ROOT/.groundwork/code-map.md"
  TMP="$OUT.tmp.$$"
  mkdir -p "$ROOT/.groundwork" 2>/dev/null
  {
    printf '# Code map: %s\n' "$APP"
    printf 'Built by groundwork (code-map.sh) at session start and after each agent; never edit it.\n'
    printf 'Each file of the application layer, with `uses:` (what it imports from this project) and its functions as `<line> <name>`. Paths start at the project root. Test files are left out.\n'
    printf 'It shows where things are. Read the code before saying anything about it.\n\n'
    ( cd "$ROOT" && find "$APP" \( -name node_modules -o -name target -o -name dist -o -path '*/.*' \) -prune -o -type f -print 2>/dev/null \
        | LC_ALL=C sort | LC_ALL=C awk -v MOD="$MOD" -v COUNT="$TMP.count" "$AWK_PROG" )
  } > "$TMP" 2>/dev/null
  if [ ! -s "$TMP" ]; then rm -f "$TMP" "$TMP.count"; [ $HOOK = 1 ] || { echo "code-map: $ROOT: could not write the map" >&2; RC=1; }; continue; fi
  COUNTS="$(cat "$TMP.count" 2>/dev/null)"; rm -f "$TMP.count"
  if [ -f "$OUT" ] && cmp -s "$TMP" "$OUT"; then rm -f "$TMP"; else mv -f "$TMP" "$OUT"; fi
  if [ $QUIET = 0 ]; then
    if [ $HOOK = 1 ]; then printf '%s\n' "$OUT"; else printf '%s (%s files, %s functions)\n' "$OUT" "${COUNTS% *}" "${COUNTS#* }"; fi
  fi
done
exit $RC
