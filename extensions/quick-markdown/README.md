# Quick Markdown

Pick a top-level Markdown file from the current folder and open it in the cmux
Markdown viewer.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- quick-markdown
```

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- --uninstall quick-markdown
```

## What it installs

- **Script:** `~/.config/cmux/scripts/cmux-markdown-pick.sh`
- **Action** (merged into `~/.config/cmux/cmux.json`):

  ```jsonc
  "open-markdown-file": {
    "type": "command",
    "title": "Open Markdown File…",
    "command": "~/.config/cmux/scripts/cmux-markdown-pick.sh",
    "target": "newTabInCurrentPane",
    "palette": true,
    "shortcut": "cmd+'"
  }
  ```

## Usage

From a cmux terminal in a folder that contains top-level `.md`/`.markdown`
files: press **Cmd+'**, or open the Command Palette (**Cmd+Shift+P**) and run
**Open Markdown File…**.

The picker opens the selected file with `cmux markdown open <file> --focus true`,
then closes its own picker surface.

## Dependencies

- **Required:** `cmux`, `bash`, `find`
- **Optional:** `fzf` (falls back to a Bash `select` menu when missing)
