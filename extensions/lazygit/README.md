# lazygit

Open [lazygit](https://github.com/jesseduffield/lazygit) — a fast terminal UI
for git — in a new cmux tab.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- lazygit
```

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/johnlindquist/cmux-extensions/main/install.sh | bash -s -- --uninstall lazygit
```

## What it installs

- **Action** `open-lazygit` → runs `lazygit` in a new terminal tab in the
  current pane. Appears in the Command Palette and is bound to **Cmd+G**.
- **Shortcut change:** unbinds the built-in **Find Next** (default Cmd+G) so the
  key is free. Find-next is still available via **Cmd+F** then **Enter**.
  Uninstalling restores Find Next to Cmd+G.

## Dependencies

- **Required:** `cmux`, `lazygit` (`brew install lazygit`)
