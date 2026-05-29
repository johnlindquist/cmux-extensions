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
# Opens in a NEW PANE to the right of the active pane (it splits its own picker
# surface out first), so nothing stacks as tabs in the active pane.
set -euo pipefail

# cmux injects CMUX_SURFACE_ID into every surface; we use it to relocate and
# clean up this picker surface.
close_self() {
  if [ -n "${CMUX_SURFACE_ID:-}" ]; then
    cmux close-surface --surface "$CMUX_SURFACE_ID" >/dev/null 2>&1 || true
  fi
}

# Move this picker surface into a new pane to the RIGHT of the active pane.
# cmux command-actions can only spawn a new tab in the current pane, so we split
# ourselves out here to avoid stacking tabs in the active pane.
move_self_right() {
  if [ -n "${CMUX_SURFACE_ID:-}" ]; then
    cmux split-off --surface "$CMUX_SURFACE_ID" right --focus true >/dev/null 2>&1 || true
  fi
}

move_self_right

# Collect top-level *.md / *.markdown files in the current directory, sorted.
files=()
while IFS= read -r f; do
  files+=("${f#./}")
done < <(find . -maxdepth 1 -type f \( -iname '*.md' -o -iname '*.markdown' \) | LC_ALL=C sort)

if [ "${#files[@]}" -eq 0 ]; then
  echo "No markdown files found in $(pwd)"
  close_self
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
# Open the viewer relative to this (already right-side) picker surface, then
# dismiss the picker so the viewer is left alone in the right pane.
cmux markdown open "$sel" --surface "$CMUX_SURFACE_ID" --direction right --focus true
close_self
