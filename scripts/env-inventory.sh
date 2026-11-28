#!/usr/bin/env bash
# List .env-style files under the given roots with variable NAMES only (never values),
# mark each variable as plaintext or op:// reference, and show names used in several files.
# usage: env-inventory.sh [root ...]   (default: current directory)
set -uo pipefail
[[ $# -eq 0 ]] && set -- .

tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT

find "$@" \( -name node_modules -o -name .git -o -name .venv -o -name venv -o -name vendor \) -prune -o \
     -type f \( -name '.env' -o -name '.env.*' -o -name '*.env' -o -name '.envrc' \) -print 2>/dev/null |
sort | while IFS= read -r f; do
  kind=""
  case "$f" in *.example|*.sample|*.template|*.tpl|*.dist) kind=" (template)";; esac
  git_state=""
  dir="$(dirname "$f")"
  if git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    if git -C "$dir" ls-files --error-unmatch "$(basename "$f")" >/dev/null 2>&1; then
      git_state=" [TRACKED IN GIT]"
    elif ! git -C "$dir" check-ignore -q "$(basename "$f")"; then
      git_state=" [not gitignored]"
    fi
  fi
  echo "$f$kind$git_state"
  grep -E '^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=' "$f" | while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"; line="${line#export }"
    name="${line%%=*}" val="${line#*=}"
    val="${val#\"}"; val="${val#\'}"
    if   [[ -z "$val" ]];         then t="empty"
    elif [[ "$val" == op://* ]];  then t="op-ref"
    else                               t="PLAINTEXT"
    fi
    printf '    %-40s %s\n' "$name" "$t"
    [[ "$t" == PLAINTEXT ]] && printf '%s\t%s\n' "$name" "$f" >> "$tmp"
  done
done

echo
echo "Plaintext names found in more than one file (candidates for one shared 1Password item):"
cut -f1 "$tmp" | sort | uniq -c | awk '$1 > 1 {print "    " $2 " (" $1 " files)"}'
