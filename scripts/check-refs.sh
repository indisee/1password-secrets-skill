#!/usr/bin/env bash
# Resolve every op:// reference in a template and report, without revealing values:
#   NAME: ok (N chars, prefix ab…) [matches plain env | DIFFERS from plain env | not in plain env]
# usage: check-refs.sh <template> [plain-env-file]
set -uo pipefail

tpl="${1:?usage: check-refs.sh <template> [plain-env-file]}"
plain="${2:-}"
command -v op >/dev/null || { echo "op not installed: brew install --cask 1password-cli" >&2; exit 2; }
[[ -f "$tpl" ]] || { echo "no such file: $tpl" >&2; exit 2; }

plain_value() {  # value of KEY in the plain env file (quotes stripped)
  local v
  v="$(grep -E "^(export )?$1=" "$plain" | tail -1)" || return 1
  v="${v#*=}"; v="${v%\"}"; v="${v#\"}"; v="${v%\'}"; v="${v#\'}"
  printf '%s' "$v"
}

fail=0 n=0
while IFS= read -r line; do
  [[ "$line" =~ ^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]] || continue
  name="${BASH_REMATCH[2]}" ref="${BASH_REMATCH[3]}"
  ref="${ref%\"}"; ref="${ref#\"}"
  [[ "$ref" == op://* ]] || continue
  n=$((n + 1))
  if ! val="$(op read --no-newline "$ref" 2>/tmp/check-refs.$$)"; then
    echo "$name: FAILED ($(head -1 /tmp/check-refs.$$ | sed -E 's/^\[ERROR\] [0-9/: ]+//'))"
    fail=1; continue
  fi
  msg="$name: ok (${#val} chars, prefix ${val:0:4}…)"
  if [[ -n "$plain" ]]; then
    if pv="$(plain_value "$name")"; then
      [[ "$pv" == "$val" ]] && msg+=" matches plain env" || { msg+=" DIFFERS from plain env"; fail=1; }
    else
      msg+=" not in plain env"
    fi
  fi
  echo "$msg"
done < "$tpl"
rm -f /tmp/check-refs.$$
unset val pv

# a stray op:// outside a KEY=value line (e.g. in a comment) breaks `op inject`
if grep -nE 'op://' "$tpl" | grep -vE '^[0-9]+:[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=' >/dev/null; then
  echo "warning: op:// appears outside KEY=value lines (comments?); op inject will fail on it:" >&2
  grep -nE 'op://' "$tpl" | grep -vE '^[0-9]+:[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=' >&2
  fail=1
fi

[[ $n -eq 0 ]] && { echo "no op:// references found in $tpl" >&2; exit 1; }
exit $fail
