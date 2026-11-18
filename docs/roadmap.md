# chadwm roadmap — from patched dwm to a modern Wayland desktop

Companion to [`desktop-integration-audit.md`](desktop-integration-audit.md)
(item IDs like **A1**/**B2** refer to it). Written 2026-11-02.

## Goal

A tiling desktop that behaves like GNOME does *as a desktop*: a proper
session, portals, polkit, keyring, notifications, lock/idle/power through
logind, consistent theming, hotplug that just works. Keep chadwm's workflow
(tags, layouts, tabs, swallow, previews). End state: a Wayland compositor
with no root-window tricks and no app-name special cases.

## Guiding principles

1. **Standards over special cases.** If a behaviour needs an app name in
   `config.h`, the protocol support is missing (EWMH/ICCCM now, Wayland
   protocols later).
2. **The WM manages windows; the session manages processes.** No daemons are
   started from the WM or from `.xinitrc`. systemd user units own them.
3. **Make it backend-agnostic before porting.** Everything outside the WM
   (bar, launcher, IPC clients, theme, session) should be identical on X11 and
   Wayland, so the backend swap only touches the core.
4. **Runtime config, one source of truth.** No rebuild to change a colour or
   a keybind.
5. **Every phase leaves a working daily driver.** Nothing lands that breaks
   login.

---

## Phase 0 — Get it running on Fedora

- [x] pkg-config build, dnf-based update counter, POSIX shell scripts (audit Part 1).
- [ ] `dnf install` build deps + `xorg-x11-server-Xorg` + runtime tools.
- [ ] Confirm whether GDM 50 still lists X11 sessions. If not, use `startx` from a TTY or LightDM until Phase 4.
- [ ] Nerd font into `~/.local/share/fonts`.
- [ ] Apply the rest of `docs/dwm-6.5-parity.patch` (sigaction SIGCHLD, Makefile), then archive `docs/*.patch`, `patches/` and the top-level `.diff` (B8).
- [ ] Switch the default build to `-O2` and keep a `make debug` target.

## Phase 1 — Session and services (X11, no WM-core changes)

Fixes A1, A2, A3, A4, A5, A7, A10, A11, B10 (partially).

- `chadwm-session` launcher script:
  - exports `XDG_CURRENT_DESKTOP=chadwm`, `XDG_SESSION_DESKTOP=chadwm`, `_JAVA_AWT_WM_NONREPARENTING=1`;
  - `dbus-update-activation-environment --systemd --all`;
  - `systemctl --user start --wait chadwm-session.target` (the WM itself runs as `chadwm.service`, `Type=simple`, `ExitType=cgroup`). On logout the target stops and every service stops with it.
- User units, each `PartOf=graphical-session.target`:
  `chadwm-bar`, `polkit-agent`, `dunst` (or `mako` later), `picom`,
  `xsettingsd`, `xss-lock` (+ locker), `wallpaper`, `nm-applet`,
  `keepassxc`, `nextcloud`, clipboard manager.
- XDG autostart via `systemd-xdg-autostart-generator`. Third-party autostart entries then just work, and `.xinitrc` becomes `exec chadwm-session`.
- `contrib/chadwm.desktop` → `Exec=chadwm-session`. Install it from the Makefile, along with `chadwm-portals.conf` (gtk backend) and the unit files.
- `gnome-keyring` via PAM (`pam_gnome_keyring.so` in the DM/login stack) with secrets + ssh components.
- Lock/idle/sleep: `xss-lock -l -- <locker>` so logind's Lock and PrepareForSleep both lock the screen.
- Power: rewrite the power menu to call `loginctl terminate-session`/`systemctl` actions through the session. Install `power-profiles-daemon`.
- One hotkey owner for media keys: move them into the WM config (or sxhkd), not both. Volume via `wpctl`, brightness via `brightnessctl`, with OSD through notification hints.

**Exit criteria:** logging in from GDM/LightDM *or* `startx` gives an identical session. `loginctl lock-session` locks. Closing the lid locks before suspend. Flatpak file chooser and screen-share portals work. Logout leaves no stray processes (`systemctl --user list-units` is clean).

## Phase 2 — IPC and status, backend-agnostic (small WM-core changes)

Fixes B1, B2, B3, A9.

- **IPC socket** at `$XDG_RUNTIME_DIR/chadwm/ipc.sock` with newline-delimited JSON:
  - `{"cmd":"view","tags":4}` → `{"ok":true}` or `{"ok":false,"error":"…"}`
  - `{"subscribe":["tags","focus","layout","monitors"]}` → event stream.
  - Hook it into the X event loop with `select()`/`poll()` on both the X fd and the socket.
- `chadwmctl` CLI replaces `dwmc`. `workspace-menu.sh` is rewritten against `chadwmctl` (or deleted). The `fsignal:` parser and `signals[]` are removed.
- **The bar becomes a separate program.** Either an external bar (polybar now, waybar later, both speak "dwm-ish" via a custom module over the IPC) or keep the built-in bar but feed it from the event stream rather than root `WM_NAME`. The recommended choice is external, because waybar works on Wayland unchanged and brings an SNI tray, PipeWire, NetworkManager, upower and backlight modules for free. That deletes `bar.sh`, the `^c^` markup parser, and the XEmbed tray code.
- Publish `_NET_WM_STRUT_PARTIAL` support first (Phase 3 item), so an external bar can reserve space.

**Exit criteria:** nothing writes the root window name. `chadwmctl subscribe` streams events. The bar costs ~0 forks per second.

## Phase 3 — Standards compliance and removing hacks (X11 WM core)

Fixes A8, A12, B4, B5, B6, B7, B9.

1. **Refactor for maintainability first** (makes everything else smaller):
   extract `dwm.h` (types, globals, prototypes), compile `layouts/*.c`,
   `preview.c`, `swallow.c`, `systray.c`, `ipc.c` and `ewmh.c` as separate
   translation units, and delete `functions.h` and the `.clangd` stopgap.
2. **Runtime config:** a TOML/INI file (`~/.config/chadwm/config`) for keybinds, rules, gaps and colours, reloaded on `chadwmctl reload`. `config.h` keeps only defaults.
3. **One theme source:** `~/.config/chadwm/theme.toml` → WM colours (runtime), bar CSS, rofi `.rasi`, GTK/Qt via xsettingsd plus `gsettings set org.gnome.desktop.interface color-scheme`. Light/dark switch with one command.
4. **EWMH:** struts/workarea, full window-type handling (dock/notification/splash/utility unmanaged or floating), full `_NET_WM_STATE` list read as an array (fixes the `getatomprop` FIXME), `_NET_WM_DESKTOP`, `_NET_CLOSE_WINDOW`, `_NET_WM_MOVERESIZE` (CSD drag), `_NET_FRAME_EXTENTS`, Motif hints, a correct `_NET_SUPPORTED`, WM name `chadwm`.
5. **Focus policy as a rule, not hard-coded strings:** add a `may_activate` column to `rules[]` (Firefox, rofi, KeePassXC = 1; default 0, which only marks the window urgent), and drop the two `activatewindow_*trust` strings. Optionally add `_NET_WM_USER_TIME` checks so even allowed apps can't take focus while you're typing elsewhere.
6. **Previews:** use XComposite pixmaps, no `XGrabServer`, no modal sub-loop, no full-screen Imlib grab on every tag switch.
7. **riodraw:** run `slop` asynchronously (fd in the poll set) and fix the uninitialised buffer.
8. **Monitor profiles:** handle RandR events directly, and add per-output config (scale, position, primary) plus autorandr-style profile matching.
9. Remove the remaining hacks in B9 (move-offscreen-on-map, root-mask juggling in `hide`, unbounded hidden stack, signal handlers).

**Exit criteria:** app names only appear in `rules[]`/runtime rules, not in special-case code. GTK4/libadwaita windows drag and resize. An external bar reserves space. Docking/undocking restores layouts. The code compiles warning-free with `-Wall -Wextra`.

## Phase 4 — Wayland backend

Fixes everything that is X11-only (root window, XEmbed, Xinerama, Imlib screen grabs).

### Choosing a base

The plan is to **fork a polished, established compositor and change it to
your workflow and keymaps**, rather than build on dwl. dwl is small, but it
has the same patch-pile culture as dwm, which is the thing this project is
moving away from.

| Option | Pros | Cons |
|---|---|---|
| **river** (Zig, wlroots) | Closest model to chadwm: tags are bitmasks exactly like dwm, and layouts are separate "layout generator" programs talking to it over a protocol (`rivertile` is the stock one). All config is runtime (`riverctl` from an init script), with no rebuilds. Newer river versions move window-management policy out into a separate client over its own protocol (check the current release status), so a lot of chadwm's behaviour could live in *your* program without forking the compositor at all. | Zig, a new language for you. Smaller user base than sway. No built-in bar (use waybar). |
| **sway** (C, wlroots) | The most polished and widely used wlroots compositor. Mature session and portal integration, i3 IPC (`swaymsg`) that waybar and many tools already speak, and a large ecosystem. Same language as chadwm. | Manual tiling with an i3 tree, not dwm-style master/stack. Named workspaces instead of tags (a window can't be on two workspaces). Adding tags and dynamic layouts means changing its core data model, which is a deep fork that's hard to rebase on upstream. |
| **dwl** (C, wlroots) | Direct 1:1 map from dwm concepts. | Feature work happens as `.patch` files that conflict with each other, the same problem as `docs/*.patch` and `patches/` today (B8). |
| **Smithay (Rust)** (niri/cosmic-comp lineage) | Memory safety, a modern codebase, strong protocol support. | Full rewrite in a new language. Smaller ecosystem for this style of WM. |

**Recommendation: river first, sway as the fallback.** river already has
the tag and layout model you use, so most of the work is a layout generator
(master/stack, deck, monocle, grid, tatami, …), keymaps and rules in an init
script, and possibly a window-management client for the behaviour river
doesn't have (swallow, focus policy). That can probably be done *without* a
hard fork, so you can keep taking upstream releases. Choose sway if you'd rather
stay in C and can live with workspaces instead of tags, or are willing to
maintain a deeper fork.

Either way, what carries over from the X11 work is **the config, theme and
IPC schema, plus the list of behaviours you want**, not the C core. So keep
Phase 3 to what makes daily X11 use bearable (EWMH, focus policy, runtime
config). Don't spend effort polishing `dwm.c` internals that will be thrown away.
Both compositors run X11 apps through **XWayland**. LTspice (Wine) and Zoom
will still be X11 clients there, so the focus policy from Phase 3 must be
written again as compositor rules or a WM-client rule.

### Protocol checklist (Wayland equivalent of the EWMH work)

- Core: `xdg-shell`, `xdg-decoration` (prefer server-side, so borders stay yours), `wp-viewporter`, `fractional-scale-v1`, `wp-cursor-shape`, `presentation-time`, `linux-dmabuf`, `wp-tearing-control` (games), `wp-content-type`.
- Shell: `wlr-layer-shell` (bar, notifications, wallpaper, launcher, lock), `ext-foreign-toplevel-list` + `wlr-foreign-toplevel-management` (task lists, `restorewin`), `ext-workspace` (tags → bar pagers).
- Session: `ext-session-lock` (screen lock), `ext-idle-notify` + `idle-inhibit` (replaces xautolock/caffeine), `xdg-activation` (activation tokens tied to user input. This handles well-behaved native Wayland apps. The B4 allowlist is still needed for Firefox/rofi/KeePassXC policy and for XWayland apps like LTspice and Zoom).
- Output: `wlr-output-management` (kanshi profiles = A12), `wlr-output-power-management`, `wlr-gamma-control` (or `ext-*` successor) for night light.
- Capture: `ext-image-copy-capture` / `screencopy` + `xdg-desktop-portal-wlr` (screenshots, OBS, browser screen share). Use the same buffers for tag and window previews (B5), with no screen scraping.
- Input: `pointer-constraints`, `relative-pointer`, `virtual-keyboard`, `input-method`, `text-input` (IME), `keyboard-shortcuts-inhibit`, tablet-v2 (your Wacom; replaces `xsetwacom`).
- Clipboard: `wlr-data-control` / `ext-data-control` (clipboard managers).

### Replacements for the X11-side tools

| X11 now | Wayland |
|---|---|
| `xsetroot` status / fsignal | IPC socket (unchanged since Phase 2) |
| built-in bar + XEmbed tray | waybar (SNI tray) |
| dunst | dunst (has Wayland support) or mako |
| picom | none (the compositor composites) |
| feh / `.fehbg` | swaybg or wpaperd (layer-shell) |
| xautolock / xss-lock + locker | swayidle + swaylock (session-lock) or hypridle/hyprlock |
| redshift | gammastep / wlsunset |
| rofi | rofi (Wayland is supported since 2.0 upstream) or fuzzel |
| maim + xclip | grim + slurp + wl-copy |
| slop (riodraw) | slurp, or compositor-native interactive draw |
| sxhkd / setxkbmap | compositor keybinds + xkb options in config |
| autorandr | kanshi or built-in output profiles |
| xsetwacom | tablet-v2 + libinput config in compositor |
| xsettingsd | still useful for XWayland apps. Native GTK reads gsettings, and portals carry the settings |
| portal: gtk | portal: wlr (screencast/screenshot) + gtk (file chooser) |

### Migration path

1. Set up the river (or sway) fork/config alongside `chadwm`, using the same theme file and equivalent keymaps. Map `chadwmctl` commands onto `riverctl`/`swaymsg` so scripts like the rofi menus keep working.
2. Add a second session entry, `chadwm-wayland.desktop` in `wayland-sessions`. GDM supports these natively, which also removes the Phase 0 GDM/X11 problem.
3. Dogfood with X11 as the fallback session. Track gaps in an issue list.
4. Once you've daily-driven it for ~1 month without falling back, freeze the X11 backend (bug fixes only) and eventually remove it.

**Exit criteria:** daily use on Wayland with lock, idle, screen share, IME, Wacom,
mixed-DPI monitors, Flatpaks and XWayland games all working. No X11 session needed.

## Phase 5 — Polish ("feels like GNOME")

- Overview mode (all tags with live thumbnails) built on the capture buffers. This replaces both preview patches.
- Keybinding cheat-sheet overlay generated from config.
- Settings: a small GUI or TUI that edits the config/theme files, and `chadwmctl` for scripting.
- Animations (optional): open/close/tag-switch transitions in the scene graph.
- Accessibility: AT-SPI-friendly focus behaviour, large-cursor/zoom support, a high-contrast theme.
- Packaging: an RPM spec / COPR repo for chadwm, the session files and the unit files, so a fresh Fedora install is one `dnf install`.

---

## Dependency order at a glance

```
Phase 0 (Fedora build)
   └─► Phase 1 (session/services) ──┐
   └─► Phase 2 (IPC + external bar) ┼─► Phase 3 (refactor, EWMH, runtime config)
                                    │        └─► Phase 4 (wlroots compositor)
                                    │                 └─► Phase 5 (polish)
```

Phases 1 and 2 are independent and can be done in either order or
interleaved. Phase 3's refactor step (3.1) is the gate for Phase 4.
