#!/usr/bin/env bash
# cmux-file-edit.sh
#
# Pick a top-level file from the current folder and open it in cmux's built-in
# editable editor via `cmux open` (Cmd+S saves). This is the in-app counterpart
# to edit-markdown: `cmux open` opens non-markdown text files in cmux's editable
# file-preview panel.
#
# Markdown files are intentionally excluded here because `cmux open` routes them
# to the READ-ONLY markdown viewer — use the quick-markdown / edit-markdown
# extensions for those.
#
# Prefers fzf; falls back to Bash select.
set -euo pipefail

close_self() {
  if [ -n "${CMUX_SURFACE_ID:-}" ]; then
    cmux close-surface --surface "$CMUX_SURFACE_ID" >/dev/null 2>&1 || true
  fi
}

# Move this picker surface into a new pane to the RIGHT of the active pane, so
# the editor opens in a side pane instead of stacking tabs in the active pane.
move_self_right() {
  if [ -n "${CMUX_SURFACE_ID:-}" ]; then
    cmux split-off --surface "$CMUX_SURFACE_ID" right --focus true >/dev/null 2>&1 || true
  fi
}

move_self_right

# Top-level regular files (including dotfiles like .env), excluding markdown.
files=()
while IFS= read -r f; do
  files+=("${f#./}")
done < <(
  find . -maxdepth 1 -type f \
    ! -iname '*.md' ! -iname '*.markdown' ! -iname '*.mdx' \
    | LC_ALL=C sort
)

if [ "${#files[@]}" -eq 0 ]; then
  echo "No files found in $(pwd)"
  close_self
  exit 0
fi

sel=""
if command -v fzf >/dev/null 2>&1; then
  sel="$(
    printf '%s\n' "${files[@]}" \
      | fzf --prompt='Edit file ▸ ' --height=40% --reverse --border --no-multi
  )" || true
else
  echo "Select a file to edit:"
  PS3="▸ "
  select choice in "${files[@]}"; do
    if [ -n "${choice:-}" ]; then
      sel="$choice"
      break
    fi
  done
fi

if [ -z "${sel:-}" ]; then
  echo "No file selected."
  close_self
  exit 0
fi

echo "Opening: $sel"
# Opens in cmux's editable in-app editor (text files) as a tab in THIS (right)
# pane; Cmd+S saves. Then dismiss the picker so the editor is left alone.
cmux open "$sel" --surface "$CMUX_SURFACE_ID" --focus true
close_self
