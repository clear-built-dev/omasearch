# Omasearch (`clearbuilt.omasearch`)

A fast, native Alfred + Raycast-inspired search palette and top-bar widget for [Omarchy](https://omarchy.org), running directly inside `omarchy-shell`.

![Omasearch unified search showing folder results, live Omarchy menu actions with breadcrumbs, and checked state](preview.png)

> **Note:** `clearbuilt.omasearch` is an independent unified-search plugin and is not affiliated with `io.github.5h3rd1l.omasearch` (*omaSearch*, an AI chat overlay).

## Highlights

- **Unified search:** Apps, open Hyprland windows, files & folders, live Omarchy menu actions, calculator expressions, and web searches from one bar.
- **Smart app focusing:** `Enter` focuses an already-running Hyprland window; `Shift+Enter` opens a new instance.
- **File & folder search:** Live `$HOME` search with `fd`, plus whole-system fallback with `plocate` (preserving folder detection and skipping stale deleted entries).
- **Path browser:** Start with `/` or `~/` to browse directories, with `Tab` autocompleting into folders.
- **Content search (`rg`):** Prefix with `? ` to search file contents across `$HOME`. Opening a match jumps straight to the matching line in supported editors (`nvim`, `vim`, `vi`, `nano`, `micro`, `hx`, `helix`, `zed`, `subl`, `code`/`code-oss`/`codium`/`cursor`/`windsurf`, `emacs`).
- **Calculator & conversions:** Inline math, units, and currency via `qalc`, plus instant date/epoch queries (`now to unix`, `unix 1700000000`, `7 days from now`). Type `=` alone to browse calculation history.
- **Live Omarchy menu integration:** Indexes default and user `omarchy-menu.jsonc` actions with parallelized `when:`/`checked:`/`disabled:` guards (cached briefly for instant reopen), `✓` states, and confirmation dialogs for destructive system/window actions.
- **Quick Omarchy tools:** Built-in jumps for Clipboard History, Emoji & Symbols, Theme Switcher, Background Switcher, and Omarchy Menu.
- **Learned ranking & history:** Tracks frecency, learned query-to-item pins, and search history (`Up` on an empty bar).
- **Contextual Action Drawer:** Press `Tab` or `Ctrl+K` for secondary actions (Reveal in Folio, Open in Editor, Open Terminal Here, Copy Path/Command/URL, Close Window, etc.).
- **Top-bar widget:** Ships an optional `bar-widget` (`󰍉`) that toggles Omasearch on click and follows your active Omarchy theme.

| Inline Calculator (`=`) | Contextual Action Drawer (`Tab` / `Ctrl+K`) |
| :---: | :---: |
| ![Omasearch inline currency conversion using qalc](docs/calc.png) | ![Omasearch contextual action drawer for a menu action](docs/actions.png) |

## Installation

Installing does **not** modify any of your Hyprland or Omarchy config files automatically.

1. Add and enable the plugin:

   ```bash
   omarchy plugin add https://github.com/clear-built-dev/omasearch --enable
   ```

2. *(Optional)* Bind a hotkey in `~/.config/hypr/bindings.lua` (`Super+P` is unbound in default Omarchy):

   ```lua
   o.bind("SUPER + P", "Omasearch", { panel = "clearbuilt.omasearch" })
   ```

3. *(Optional)* Keep the palette instant and blurred under translucent themes in `~/.config/hypr/looknfeel.lua`:

   ```lua
   hl.layer_rule({
     match = { namespace = "^clearbuilt-omasearch$" },
     no_anim = true,
     animation = "none",
     blur = true,
     ignore_alpha = 0.3,
   })
   ```

4. Reload Hyprland (and restart the shell if you added the bar widget for the first time):

   ```bash
   hyprctl reload
   omarchy restart shell
   ```

## Usage

### Search Prefixes

| Prefix | Mode |
| --- | --- |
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
| --- | --- |
| `Enter` | Open / Focus running app / Copy calculation |
| `Shift + Enter` | Open a new instance of an app |
| `Alt + Enter` | Quick secondary action (Reveal in Folio, Open Terminal Here, Run in Background, Copy Equation) |
| `Tab` / `Ctrl + K` | Open Action Drawer (`Tab` autocompletes folders in path mode) |
| `Ctrl + 1`..`9` | Activate result 1–9 immediately |
| `Ctrl + C` / `Ctrl + Shift + C` | Copy primary path, result, URL, or command (or the selected action target inside the Action Drawer) and dismiss |
| `Up` / `Down` / `Ctrl + P` / `Ctrl + N` | Navigate results (`Up` when empty recalls history; `Down` when empty shows suggestions) |
| `Esc` | Close drawer / Clear query / Dismiss |

## Removal

1. Remove the plugin:

   ```bash
   omarchy plugin remove clearbuilt.omasearch
   ```

2. Remove the optional snippets you added to `~/.config/hypr/bindings.lua` and `~/.config/hypr/looknfeel.lua`, then reload Hyprland:

   ```bash
   hyprctl reload
   ```

3. *(Optional)* Delete saved frecency, learned pins, and search/calc history:

   ```bash
   rm -f ~/.local/state/omarchy/clearbuilt-omasearch-state.json
   ```

## External Dependencies

Uses standard Omarchy desktop tools:

- **Core:** `omarchy-shell`, `hyprctl` (window switching/focus), `wl-copy` (clipboard), `python3` (atomic `0600` state writes)
- **Search & calc:** `fd`, `plocate`, `rg`, `qalc`
- **Launchers:** `folio`, `xdg-open`, `omarchy-launch-editor`, `omarchy-launch-browser`, `omarchy-launch-tui`, `xdg-terminal-exec`

## Data & Security Notes

- **Local state only:** Frecency, learned query pins, search history, and calculation history are stored in `~/.local/state/omarchy/clearbuilt-omasearch-state.json` via randomized temp files (`0600`) and atomic rename. State is handed to the writer over stdin, so history never appears in process listings. No telemetry or background network calls.
- **Plain-text rendering:** All displayed QML `Text` elements use `textFormat: Text.PlainText` so untrusted filenames, window titles, or snippets cannot trigger rich-text parsing.
- **Shell execution:** Runs `bash` only for Omarchy's own `omarchy-menu.jsonc` `when:`/`checked:`/`disabled:` guards, user-typed `> ` commands, `plocate` directory checks, and jumping to a matching line in the configured editor. Destructive window/system actions prompt for confirmation first.

## Development & Tests

```bash
node --test tests/omasearch.test.js
omarchy plugin validate .
omarchy agent look plugin .
```

## Marketplace Submission Metadata

Suggested values for [`omacom/omarchy-plugin-marketplace`](https://github.com/omacom/omarchy-plugin-marketplace):

- **Title:** `[Plugin]: Omasearch`
- **Repository URL:** `https://github.com/clear-built-dev/omasearch`
- **Plugin ID:** `clearbuilt.omasearch`
- **Category:** `Productivity`
- **Tags:** `launcher`, `bar`, `quickshell`
- **Maintainer note:** Distinct from `io.github.5h3rd1l.omasearch` (*omaSearch*); provides unified local search, live Omarchy menu actions, calculator, and an optional bar widget. No user config files are modified on install; keybind and blur layer rule are optional.

## License

MIT — see [LICENSE](LICENSE).
