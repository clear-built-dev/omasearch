# Omasearch (`clearbuilt.omasearch`)

Unified Alfred + Raycast-inspired search palette and top-bar widget for [Omarchy](https://omarchy.org), running natively inside `omarchy-shell`.

## Features

- **Unified search:** Search apps, open Hyprland windows, files & folders, Omarchy menu actions, calculator expressions, and web searches from a single bar.
- **Smart app focusing:** Pressing `Enter` on an already-running app focuses its existing Hyprland window; `Shift+Enter` opens a new window.
- **File & folder search:** Live home search with `fd` plus whole-system fallback with `plocate` (preserving folder detection and skipping stale deleted entries).
- **Path browser:** Start with `/` or `~/` to browse directories, using `Tab` to autocomplete into folders.
- **File content search:** Prefix with `? ` to search file contents across `$HOME` with `rg`; opening a match jumps straight to the matching line in supported editors (`nvim`, `vim`, `vi`, `nano`, `micro`, `hx`, `helix`, `zed`, `subl`, `code`/`codium`/`cursor`, `emacs`).
- **Calculator & history:** Inline math, unit, and currency evaluation via `qalc` plus instant date/epoch queries (`now to unix`, `unix 1700000000`, `7 days from now`). Type `=` alone to browse recent calculations.
- **Live Omarchy menu integration:** Indexes Omarchy menu actions with live `when:` visibility and `✓` checked states, confirmation dialogs for destructive power/window actions, plus quick access to Clipboard History, Emoji & Symbols, Theme Switcher, Background Switcher, and Omarchy Menu.
- **Learned habits & history:** Tracks frecency, learned query-to-item pins, and search history (`Up` on an empty bar).
- **Contextual Action Drawer:** Press `Tab` or `Ctrl+K` for secondary actions (Reveal in Folio, Open in Editor, Open Terminal Here, Copy Path/Command/URL, Close Window, etc.).
- **Top-bar search icon:** Includes an optional `bar-widget` (`󰍉`) that toggles Omasearch on click and follows your active Omarchy theme.

## Installation

```bash
omarchy plugin add https://github.com/clear-built-dev/omasearch --enable
```

Add a keybinding in `~/.config/hypr/bindings.lua` (for example `Super+P`, which is unbound in default Omarchy):

```lua
o.bind("SUPER + P", "Omasearch", { panel = "clearbuilt.omasearch" })
```

Optional: add the instant + blurred layer rule in `~/.config/hypr/looknfeel.lua`:

```lua
hl.layer_rule({
  match = { namespace = "^clearbuilt-omasearch$" },
  no_anim = true,
  animation = "none",
  blur = true,
  ignore_alpha = 0.3,
})
```

Reload Hyprland (`hyprctl reload`) and, if you added the bar widget for the first time, restart the shell (`omarchy restart shell`).

## Prefixes & Shortcuts

### Search Prefixes

| Prefix | Mode |
|---|---|
| *(none)* | Unified search (calc, windows, apps, built-ins, Omarchy actions, files, URL/web fallback) |
| `' ` or `f ` | Files & folders only (`fd` + `plocate`) |
| `/` or `~/` | Path browser (`Tab` completes folders) |
| `w ` | Open Hyprland windows |
| `= ` | Calculator (`=` alone shows calculation history) |
| `? ` | File content search (`rg`) |
| `> ` | Run shell command (in terminal or background) |
| `g `, `ddg `, `gh `, `aw `, `yt ` | Search Google, DuckDuckGo, GitHub, Arch Wiki, or YouTube |

### Keyboard Controls

| Key | Action |
|---|---|
| `Enter` | Open / Focus running app / Copy calculation |
| `Shift + Enter` | Open a new instance of an app |
| `Alt + Enter` | Quick secondary action (Reveal in Folio, Open Terminal Here, Run in Background, Copy Equation) |
| `Tab` / `Ctrl + K` | Open Action Drawer (or autocomplete folder in path mode on `Tab`) |
| `Ctrl + 1`..`9` | Activate result 1–9 immediately |
| `Ctrl + C` / `Ctrl + Shift + C` | Copy primary path, result, URL, or command (or the selected action target inside the Action Drawer) and dismiss |
| `Up` / `Down` / `Ctrl + P` / `Ctrl + N` | Navigate results (`Up` when empty recalls search history; `Down` when empty shows suggestions) |
| `Esc` | Close drawer / Clear query / Dismiss |

## Requirements

Uses standard Omarchy tools (`omarchy-shell`, Hyprland `hyprctl`, `fd`, `plocate`, `qalc`, `rg`, `wl-copy`, `folio`, `xdg-open`, `python3`).

## Development & Tests

```bash
node --test tests/omasearch.test.js
omarchy plugin validate .
omarchy agent look plugin .
```

## License

MIT — see [LICENSE](LICENSE).
