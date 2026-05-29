#!/usr/bin/env bash
# cmux-lazygit.sh
#
# Open lazygit in a NEW PANE to the right of the active pane. cmux command
# actions can only spawn a new tab in the current pane, so this wrapper splits
# its own surface out to the right, then becomes lazygit.
set -euo pipefail

if [ -n "${CMUX_SURFACE_ID:-}" ]; then
  cmux split-off --surface "$CMUX_SURFACE_ID" right --focus true >/dev/null 2>&1 || true
fi

exec lazygit "$@"
