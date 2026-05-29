# Edit File

Pick a top-level file from the current folder and open it in cmux's **built-in
editable editor** via `cmux open` (press **Cmd+S** to save).

This is the in-app counterpart to [edit-markdown](../edit-markdown/): non-markdown
text files open in cmux's editable file-preview panel, no external editor needed.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- edit-file
```

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- --uninstall edit-file
```

## What it installs

- **Script:** `~/.config/cmux/scripts/cmux-file-edit.sh`
- **Action** `edit-file` → Command Palette entry **Edit File…**, bound to **Cmd+E**.
- **Shortcut change:** unbinds the built-in **Use Selection for Find** (default
  Cmd+E) so the key is free. Uninstalling restores it.

The file opens with the editor focused (`cmux open … --focus true`), so arrow
keys and typing work immediately — unlike clicking a file in the Files sidebar,
which leaves keyboard focus on the explorer.

## Notes

- Markdown (`.md`/`.markdown`/`.mdx`) is excluded from the list: `cmux open`
  routes those to the **read-only** viewer. Use `quick-markdown` (view) or
  `edit-markdown` (edit in `$EDITOR`) for Markdown.
- Binary types (images, PDFs) would open in cmux's preview rather than the text
  editor — this picker focuses on editable text files.

## Dependencies

- **Required:** `cmux`, `bash`, `find`
- **Optional:** `fzf` (falls back to a Bash `select` menu)
