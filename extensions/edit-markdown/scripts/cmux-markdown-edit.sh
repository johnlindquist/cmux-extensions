#!/usr/bin/env bash
# cmux-markdown-edit.sh
#
# Pick a top-level Markdown file from the current folder and open it for EDITING
# in your $EDITOR (the editable sibling of quick-markdown, which only views).
#
# - Terminal editors (vim/nvim/nano/...) take over this tab so you edit in place.
# - GUI editors (zed/code/cursor/...) are launched detached and the picker tab
#   dismisses itself.
#
# Why $EDITOR and not cmux's in-app editor? cmux's `cmux open` always routes
# Markdown to the read-only viewer; there is no CLI to open a .md file in the
# in-app editable text panel. So we honor your $EDITOR for true editing.
#
# Prefers fzf; falls back to Bash select.
set -euo pipefail

close_self() {
  if [ -n "${CMUX_SURFACE_ID:-}" ]; then
    cmux close-surface --surface "$CMUX_SURFACE_ID" >/dev/null 2>&1 || true
  fi
}

# Move this picker surface into a new pane to the RIGHT of the active pane so it
# never stacks as a tab in the active pane. A terminal editor then runs in this
# right pane; a GUI editor launches externally and this pane closes.
move_self_right() {
  if [ -n "${CMUX_SURFACE_ID:-}" ]; then
    cmux split-off --surface "$CMUX_SURFACE_ID" right --focus true >/dev/null 2>&1 || true
  fi
}

move_self_right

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
  sel="$(
    printf '%s\n' "${files[@]}" \
      | fzf --prompt='Edit markdown ▸ ' --height=40% --reverse --border --no-multi
  )" || true
else
  echo "Select a markdown file to edit:"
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

ED="${VISUAL:-${EDITOR:-vi}}"
base="$(basename "${ED%% *}")"
case "$base" in
  vi|vim|nvim|nano|emacs|emacsclient|helix|hx|micro|kak|ne|joe|ed)
    # Terminal editor: replace this shell so you edit right in the tab.
    echo "Editing: $sel"
    exec ${ED} "$sel"
    ;;
  *)
    # Assume a GUI/detaching editor (zed, code, cursor, subl, ...).
    echo "Opening $sel in $base"
    ${ED} "$sel" >/dev/null 2>&1 &
    close_self
    ;;
esac
