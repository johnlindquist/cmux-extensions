#!/usr/bin/env bash
# cmux-markdown-pick.sh
#
# A shareable cmux "extension": pick a markdown file from the root of the
# current folder, then open it in a cmux markdown viewer panel via
# `cmux markdown open <file>`.
#
# Wired into the Command Palette (Cmd+Shift+P) by an `actions` entry in
# cmux.json. Prefers `fzf` for a fuzzy picker; falls back to a numbered
# menu when fzf is not installed.
#
# To share: copy this file + the matching "actions" block in cmux.json.
set -euo pipefail

# Collect top-level *.md / *.markdown files in the current directory, sorted.
# `read -r` keeps spaces in filenames intact (only literal newlines would break,
# which is vanishingly rare for markdown files).
files=()
while IFS= read -r f; do
  files+=("${f#./}")
done < <(find . -maxdepth 1 -type f \( -iname '*.md' -o -iname '*.markdown' \) | LC_ALL=C sort)

# Close this picker terminal surface (if we're running inside one) so it does
# not linger after we're done. cmux injects CMUX_SURFACE_ID into every surface.
close_self() {
  if [ -n "${CMUX_SURFACE_ID:-}" ]; then
    cmux close-surface --surface "$CMUX_SURFACE_ID" >/dev/null 2>&1 || true
  fi
}

if [ "${#files[@]}" -eq 0 ]; then
  echo "No markdown files found in $(pwd)"
  exit 0
fi

sel=""
if command -v fzf >/dev/null 2>&1; then
  # `|| true` so pressing Esc (fzf exits non-zero) doesn't trip `set -e`.
  sel="$(printf '%s\n' "${files[@]}" \
    | fzf --prompt='Open markdown ▸ ' --height=40% --reverse --border --no-multi)" || true
else
  echo "Select a markdown file to open:"
  PS3="▸ "
  select choice in "${files[@]}"; do
    if [ -n "${choice:-}" ]; then sel="$choice"; break; fi
  done
fi

if [ -z "${sel:-}" ]; then
  echo "No file selected."
  close_self
  exit 0
fi

echo "Opening: $sel"
cmux markdown open "$sel" --focus true

# The viewer is its own panel; dismiss this picker terminal so it doesn't stick around.
close_self
