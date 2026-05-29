# cmux extensions

Shareable extensions for [cmux](https://github.com/manaflow-ai/cmux).

An extension is a small package that can install:

- shell scripts into `~/.config/cmux/scripts/`
- managed `actions` entries into `~/.config/cmux/cmux.json`
- optional managed `shortcuts.bindings` entries
- a post-install reload command, usually `cmux reload-config`

## Install Quick Markdown

```bash
curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- quick-markdown
```

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- --uninstall quick-markdown
```

## Safety model

The installer **preserves** your `cmux.json` comments and unrelated settings. It
does not round-trip the file through a JSON formatter. Instead it inserts or
removes small marker-comment blocks that it owns:

```jsonc
// cmux-extension:quick-markdown actions begin
"open-markdown-file": {
  "type": "command",
  "command": "~/.config/cmux/scripts/cmux-markdown-pick.sh"
},
// cmux-extension:quick-markdown actions end
```

Before every edit it creates a timestamped backup under
`~/.config/cmux/backups/`. After every edit it runs
`cmux config doctor --path ~/.config/cmux/cmux.json`. If validation fails — or
if `cmux reload-config` fails — the installer restores the backup. It also
refuses to install when a target action id already exists *outside* its managed
block, so it can never clobber an action you authored yourself.

Re-running install is the **update** path: it replaces its own managed block and
owned scripts in place.

## Repository layout

```
cmux-extensions/
├── README.md
├── install.sh                       # one-line curl|bash installer
├── libexec/
│   └── cmux-jsonc-merge.pl           # comment-preserving JSONC marker merger
├── registry/
│   └── index.tsv                     # name/alias -> extension path resolver
├── schemas/
│   └── extension-manifest.schema.json
└── extensions/
    └── <extension-id>/
        ├── extension.json            # strict-JSON manifest
        ├── README.md
        ├── config/
        │   ├── actions.jsonc         # merged into actions
        │   └── shortcuts.bindings.jsonc   # optional, merged into shortcuts.bindings
        └── scripts/
            └── ...                   # copied into ~/.config/cmux/scripts
```

## Adding an extension

1. Create `extensions/<id>/extension.json` (validate against
   `schemas/extension-manifest.schema.json`).
2. Add `extensions/<id>/config/actions.jsonc` (and/or `shortcuts.bindings.jsonc`).
3. Add `extensions/<id>/scripts/...`.
4. Add a tab-separated row to `registry/index.tsv`.
5. Add `extensions/<id>/README.md`.

Action ids should be stable and globally unique. Prefer namespacing new actions
as `my-extension.some-action`.

## Custom action shortcuts (cmux gotcha)

cmux only registers a custom action's `shortcut` when the action comes from a
config **file** (it needs an `actionSourcePath`). That is why this installer
writes the action into your real `~/.config/cmux/cmux.json` rather than keeping
it as an external snippet. Custom-action keybindings live in
`actions.<id>.shortcut`, **not** in top-level `shortcuts.bindings` (which only
accepts cmux's built-in shortcut action ids).

## Environment overrides

```bash
# Install from a different repo or branch
CMUX_EXTENSIONS_REPO=johnlindquist/cmux-extensions \
CMUX_EXTENSIONS_REF=my-branch \
  ./install.sh quick-markdown

# Install into a different config file (used by the test suite)
CMUX_CONFIG_FILE="$HOME/.config/cmux/cmux.json" ./install.sh quick-markdown

# Install scripts into a different directory
CMUX_SCRIPTS_DIR="$HOME/.config/cmux/scripts" ./install.sh quick-markdown
```

## Dependency policy

- **Required:** `bash`, `curl`, `/usr/bin/perl`, `cmux`
- **Optional:** extension-specific tools such as `fzf`

No `jq`. No Node. No Python. The merger uses only core Perl (always present on
macOS) so it can preserve JSONC comments without a binary-distribution problem.
Extensions should degrade gracefully when optional tools are missing.
