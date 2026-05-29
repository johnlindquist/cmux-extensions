# Edit Markdown

Pick a top-level Markdown file from the current folder and open it for **editing**
in your `$EDITOR`. The editable companion to
[quick-markdown](../quick-markdown/) (which opens the read-only viewer).

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- edit-markdown
```

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- --uninstall edit-markdown
```

## What it installs

- **Script:** `~/.config/cmux/scripts/cmux-markdown-edit.sh`
- **Action** `edit-markdown-file` → Command Palette entry + **Cmd+Shift+'**.

## Behavior

- **Terminal editors** (`vim`, `nvim`, `nano`, `helix`, …): the picked file
  opens right in the new tab; the tab stays until you quit the editor.
- **GUI editors** (`zed`, `code`, `cursor`, `subl`, …): the file opens in your
  editor app and the picker tab dismisses itself.

Set your editor with `$VISUAL`/`$EDITOR` (defaults to `vi`).

## Why not cmux's in-app editor?

cmux's `cmux open` always routes Markdown to the **read-only** viewer; there is
no CLI to open a `.md` file in cmux's in-app editable text panel. So this
extension honors your `$EDITOR` for true editing. (For non-Markdown text files,
`cmux open <file>` *does* open cmux's editable in-app editor — a good basis for
a future `edit-file` extension.)

## Dependencies

- **Required:** `cmux`, `bash`, `find`
- **Optional:** `fzf` (falls back to a Bash `select` menu)
