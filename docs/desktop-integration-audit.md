# chadwm audit — Fedora port and desktop-integration gaps

Written 2026-11-02 on Fedora 44 Workstation (GDM 50, Wayland session).
Covers this repo (the `chadwm` submodule) plus the files it depends on
outside the repo, mainly `~/.dotfiles/general/.xinitrc`.

**Entry point:** originally `startx` → `~/.xinitrc` → `exec chadwm`.
`scripts/run.sh` now mirrors `.xinitrc` and is the session script for both
paths: GDM → `chadwm.desktop` → `chadwm-session` → `run.sh`, and (once
`.xinitrc` is changed to `exec ~/.config/chadwm/scripts/run.sh`) startx too.
It sets `XDG_CURRENT_DESKTOP`, exports the environment to systemd/D-Bus, and
stops everything it started at logout. That covers part of A1; the
supervision/systemd-unit part is still open.

Part 1 lists what was changed for Fedora. Part 2 lists what is still wrong
and was **not** fixed, ordered by how much each item hurts daily use.
The migration plan is in [`roadmap.md`](roadmap.md).

---

## Part 1 — Arch/distro-specific items (fixed)

| File | Problem | Fix |
|---|---|---|
| `config.mk` | Hard-coded `/usr/X11R6/{include,lib}` and `/usr/include/freetype2`, plus a hand-written `-l` list. These paths only work by accident, and a missing lib only shows up at link time. | Switched to `pkg-config` (`x11 x11-xcb xcb xcb-res xft xrender fontconfig freetype2 imlib2 xinerama`). The Fedora `dnf install` line is written in the file. |
| `scripts/bar.sh` | `checkupdates` comes from Arch's `pacman-contrib`. | Uses `dnf -q check-upgrade` and counts `name.arch ver repo` rows. The Arch, Void and apt lines stay as comments. |
| `scripts/bar.sh` | `pkg_updates` could never print "Fully Updated" because `wc -l` never returns an empty string. | Now compares the count with 0. |
| `scripts/bar.sh`, `scripts/bar_themes/*` | `#!/bin/dash`. Arch setups often have dash; Fedora does not install it by default. | `#!/bin/sh`. The script was already POSIX. |
| `scripts/fetch` | `xbps-query -l` (a Void leftover). | `rpm -qa`. |
| `scripts/run.sh` | Was unused and out of date: `xbacklight` (needs the intel xorg driver) and a `dwm` loop that launched the wrong binary. | Rewritten as the session script, matching `.xinitrc` with Fedora paths (see the entry-point note above). |

### Still needed on the Fedora machine (outside the repo)

1. **Build deps:** `sudo dnf install gcc make pkgconf-pkg-config libX11-devel libXft-devel libXinerama-devel libXrender-devel libxcb-devel imlib2-devel fontconfig-devel freetype-devel`
   None of these are installed yet, so I did **not** compile this change (`make -n` expands correctly).
2. **An X server.** `xorg-x11-server-Xorg` is **not installed**; only `xorg-x11-xinit` is. Install it.
3. **How to log in.** Fedora 43+ ships GNOME without an X11 session, and GDM 50 may no longer start
   Xorg sessions from `/usr/share/xsessions`. Check this first. If chadwm doesn't appear in GDM's list,
   the options are `startx` from a TTY (your current `.xinitrc` flow) or another display manager
   (LightDM or SDDM).
4. **Runtime tools from `config.h` and `.xinitrc`:** `xsetroot slop rofi kitty feh picom jq brightnessctl dunst sxhkd xautolock redshift network-manager-applet keepassxc xsetwacom`. Fedora packages all of them. `wmname`, `volctl`, `caffeine` and `eww` are not in Fedora's repos (use COPR, pip or cargo, or drop them).
5. **Fonts:** Fedora doesn't package "JetBrainsMono Nerd Font". Download it from the nerd-fonts releases page into `~/.local/share/fonts` and run `fc-cache -f`.
6. **`.xinitrc` distro bits:**
   - `lxpolkit` should become `/usr/libexec/polkit-gnome-authentication-agent-1` (`polkit-gnome`), or better, see §A3.
   - `xbacklight` should become `brightnessctl`.
   - A commented-out Arch path, `/usr/lib/polkit-gnome/...`, is still in the file.
7. **SELinux:** a binary in `/usr/local/bin` is fine. If you ever install into `$HOME`, `restorecon` it.

---

## Part 2 — What still needs fixing (not done, as requested)

The two main problems are (A) **chadwm is a window manager with a pile of
programs started around it, not a session**, and (B) **behaviour depends on
special cases instead of standards**. Each item lists where it is, why it
matters and what a proper fix looks like.

### A. Desktop integration (session, services, standards)

**A1. There is no real session. Everything is started from `.xinitrc` with `&`.**
`.xinitrc` starts about 15 daemons with `&`. None of them are supervised, none
are tied to the session's lifetime, and none restart after a crash.
`systemctl --user import-environment DISPLAY` imports only `DISPLAY`, so
`XAUTHORITY`, `DBUS_SESSION_BUS_ADDRESS`, `XDG_CURRENT_DESKTOP` and
`XDG_SESSION_TYPE` never reach systemd/D-Bus-activated services. That breaks
portals, the file chooser and notifications started by D-Bus.
*Partly fixed:* `chadwm.desktop` now runs `chadwm-session` → `run.sh`, which
sets the environment and cleans up at logout. Services are still plain
background jobs with no restart on crash.
→ *Remaining fix:* have `chadwm-session` set `XDG_CURRENT_DESKTOP=chadwm`,
run `dbus-update-activation-environment --systemd --all`, and start a
`chadwm-session.target` that `Wants=` per-component user units (bar, polkit,
notifications, compositor, …). Also honour XDG autostart (`~/.config/autostart`,
`/etc/xdg/autostart`), for example with `systemd-xdg-autostart-generator`, which
works once `XDG_CURRENT_DESKTOP` is set. Both the `.desktop` file and `startx`
should call this wrapper.

**A2. No screen-locking or idle integration with logind.**
`xautolock -time 5 -locker ~/scripts/lockscreen` doesn't know about
suspend, so the screen isn't locked before sleep, `loginctl lock-session` does
nothing, and idle inhibitors (video players, `caffeine`) only work through
X screensaver hacks. → Use `xss-lock` with logind's `Lock`/`PrepareForSleep`
signals, or have the session manager do it (see roadmap phase 1).

**A3. Polkit, keyring and secrets are handled ad hoc.**
`lxpolkit` (LXDE) runs with nothing else from LXDE around it. There's no
`gnome-keyring-daemon`/`ssh-agent` wiring, so apps that use libsecret either
prompt every time or fall back to plaintext. → Make it a user unit
(`polkit-gnome` or `polkit-kde-agent`), and start `gnome-keyring` with
PAM + `--components=secrets,ssh`.

**A4. No XDG Desktop Portal setup.**
Flatpaks, Firefox and Electron apps use portals for file choosers, screenshots and
screen sharing. Nothing sets `XDG_CURRENT_DESKTOP` or ships a `chadwm-portals.conf`,
so the portal picks a backend at random or uses none.
→ Ship `/usr/share/xdg-desktop-portal/chadwm-portals.conf` (gtk backend for
X11, wlr/gnome backend later).

**A5. No settings daemon (XSETTINGS): theme, cursor, fonts and DPI are fragmented.**
`.Xresources` sets Xft hinting but `xrdb merge` is commented out everywhere,
so Xft settings may not apply at all. GTK/Qt apps get no theme, icon theme,
cursor size, dark-mode preference or font scaling from the WM. The WM font
and bar height are fixed in pixels (`fonts[]`, `vertpadbar`, `ICONSIZE 19`) and
there's no DPI or monitor-scale awareness.
→ Run `xsettingsd` (or `gsd-xsettings`) as a session unit, generated from one
theme source (see B6), and read `Xft.dpi` in the WM to scale the bar.

**A6. Media/brightness/volume keys are dead.**
The XF86 bindings in `config.h` are commented out and point to
`/home/bear/.dwm/*.sh`, a hard-coded path that doesn't exist. `sxhkd` covers part
of this, so keys are defined in two places. → Pick one hotkey owner. Use
`wpctl`/`pactl` (PipeWire) and `brightnessctl`, and show on-screen feedback through
notifications.

**A7. Wallpaper is restored with `system("$HOME/.fehbg &")` inside the WM.**
`dwm.c:1014` runs a shell from the X event handler on every monitor change,
`~/.fehbg` doesn't exist on this machine, and `.xinitrc` *also* runs both
`~/.fehbg` and `feh --bg-fill`. → The WM should only send a "screen layout changed"
event (hook or IPC). A wallpaper service redraws in response.

**A8. Incomplete EWMH support, so panels, docks, notifications and pagers misbehave.**
Not implemented:
- `_NET_WM_STRUT` / `_NET_WM_STRUT_PARTIAL` and `_NET_WORKAREA`: external bars (eww, polybar) and docks overlap windows.
- `_NET_WM_WINDOW_TYPE` beyond `DIALOG`: `DOCK`, `NOTIFICATION`, `SPLASH`, `UTILITY`, `TOOLBAR` and `DESKTOP` are all tiled as normal clients.
- `_NET_WM_STATE` beyond `FULLSCREEN`: no `DEMANDS_ATTENTION`, `ABOVE`, `STICKY`, `HIDDEN`, `MODAL` or `SKIP_TASKBAR`.
- `_NET_CLOSE_WINDOW`, `_NET_MOVERESIZE_WINDOW`, `_NET_WM_MOVERESIZE` (client-side-decoration drag/resize in GTK4 and libadwaita apps), `_NET_REQUEST_FRAME_EXTENTS` and `_NET_FRAME_EXTENTS`.
- `_NET_WM_DESKTOP`: the WM uses a private `_NET_CLIENT_INFO` instead, so pagers and `wmctrl` can't tell which desktop a window is on.
- `_NET_CURRENT_DESKTOP` is just the highest set tag bit (`updatecurrentdesktop`), which is wrong when several tags are viewed.
- `_NET_SUPPORTED` advertises the *whole* `net_atom[]` array, including systray atoms that aren't EWMH hints.
- Motif hints (`_MOTIF_WM_HINTS`) are ignored, so CSD apps get a border anyway.
- `_NET_SUPPORTING_WM_CHECK` names the WM `"dwm"`. Java needs `wmname LG3D`, which `.xinitrc` runs twice. The real fix is `_JAVA_AWT_WM_NONREPARENTING=1` in the session environment.

**A9. The systray is the old XEmbed protocol only.**
Many modern apps (Electron, Qt6, Nextcloud, KeePassXC) prefer the
StatusNotifierItem/AppIndicator D-Bus protocol. That's why the tray needs
`nm-applet`/`volctl` workarounds. There's also a `FIXME not sure if I have to send
these events` in the XEmbed code (`dwm.c:936`). → Use an SNI host (in the bar, see B1)
and drop XEmbed later.

**A10. Clipboard, screenshots and screen recording have no single owner.**
The `maim`/`xclip` bindings are commented out. There's no clipboard manager
(clipboard contents die with the source app). → Pick one tool per job and start
it as a unit.

**A11. Power and logout.**
`Mod+Shift+q` runs a rofi script from another repo (`~/.config/rofi/scripts/powermenu_t3`)
that calls `systemctl poweroff` directly. There's no clean session logout path
(the WM catches SIGTERM, but nothing stops the session's services). No lid,
low-battery or power-profile policy exists beyond `~/scripts/lowbatteryremind.sh`.
→ Logout should stop `chadwm-session.target`. Use `power-profiles-daemon` and
logind's `HandleLidSwitch`.

**A12. Monitor hotplug.**
`configurenotify` has an upstream `TODO: updategeom handling sucks`. The git log
shows several "fix the multiple monitor bug" commits. There's no profile handling
(autorandr/kanshi-style), so layouts aren't restored when a dock is plugged in.

### B. Hacks and special cases

**B1. The status bar works by polling `xsetroot -name` once a second.**
`scripts/bar.sh` forks about 10 processes every second (`cat`, `free`, `awk`, `sed`,
`date`, `grep`), and runs `dnf` every hour inside the same loop. The WM parses
`^c#hex^`-style markup out of `WM_NAME` on the root window. The `.xinitrc` comment
`#FIX: move to the amberwm patch` shows this is already a known problem.
→ Use event-driven sources (upower, NetworkManager, PipeWire over D-Bus, inotify on
backlight) feeding a structured format (i3bar JSON, or a real bar such as waybar later).

**B2. IPC is "write to the root window title" (`fsignal:` / dwmc).**
`dwmc`, `workspace-menu.sh` and `config.h`'s `signals[]` all send commands by setting
the root `WM_NAME`. That's the same property the status bar writes every second,
so commands and status updates race and one can overwrite the other. Commands get
no reply, no errors and no events. Arguments are parsed with `sscanf` into a
256-byte buffer. → Use a Unix socket (`$XDG_RUNTIME_DIR/chadwm/ipc.sock`) with JSON
request/reply plus an event subscription. This is also the API you'll need on
Wayland, where there's no root window.

**B3. `scripts/workspace-menu.sh` (untracked) talks to an API that doesn't exist.**
It reads `$XDG_RUNTIME_DIR/chadwm/workspaces.json` and sends `workspace_switch`,
`workspace_send`, `workspace_carry`, `workspace_add`, `workspace_remove` and
`workspace_new`. None of these are in `dwm.c` or `signals[]`. Either finish it on
top of B2 or remove it.

**B4. Focus-stealing policy is hard-coded strings instead of a rule.**
*Intent (from you):* only **Firefox, rofi and KeePassXC** should be allowed
to take focus. LTspice under Wine sends broken activation requests, and
**Zoom** misbehaves in the same way, so a generic "honour `_NET_ACTIVE_WINDOW`"
policy, or even GNOME-style user-time checks, isn't enough. An allowlist
is the right policy here. The problem is only how it's implemented:
- `config.h` has two single-substring settings, `activatewindow_selftrust = "keepassxc"`
  and `activatewindow_switchertrust = "rofi"`, matched with `strcasestr` in
  `windowclassis()`. A third app means a new setting and more code in
  `clientmessage`.
- **Firefox is not on the list right now**, so Firefox activation requests
  (e.g. a link clicked in another app) only mark it urgent. That contradicts
  the stated intent.
- Substring matching on class *or* instance is loose: `"rofi"` matches any class containing "rofi".

→ *Fix:* make it a per-app column in `rules[]` (e.g. `may_activate`), with
exact class matching, default 0 = mark urgent only. Firefox, rofi and
KeePassXC get 1. Adding Zoom's or LTspice's behaviour (e.g. "never even mark
urgent") becomes a rule edit, not code. On Wayland the same policy becomes
compositor rules (see roadmap Phase 4); `xdg-activation` only helps for
well-behaved native apps, and LTspice and Zoom will still be XWayland.

**B5. The tag preview grabs the whole root window into an Imlib image on every tag switch.**
`switchtag()` runs `imlib_copy_drawable_to_image` on the full screen size each
time you switch away from an occupied tag. The window is created with
`ParentRelative` and only works when there is no compositor. The new "preview all
windows" (`togglepreviewallwin`) runs its own modal event loop with
`XGrabServer`, unmaps every client, and takes snapshots with `XGetImage`. A lot of
the comments explain hangs that were fixed one at a time. → Both should use
XComposite named pixmaps (`XCompositeNameWindowPixmap`) and run under the main
event loop, or move to the compositor (Wayland makes this native).

**B6. Theming is copied into four places.**
`themes/*.h` (compiled in), `scripts/bar_themes/*`, `rofi/themes/*.rasi` and
`.Xresources` each define their own palette. `config.h` selects `gruvchad` and
`bar.sh` selects `gruvchad` separately, so they can drift apart. There's no
light/dark switching. → Use one palette file (TOML/JSON) that generates all of
these, read at runtime instead of compiled in.

**B7. All configuration is compiled in, and every change needs a rebuild and restart.**
`config.h` includes the theme and the layout functions, *defines functions*
(`setlayoutex`, `viewex`, …), and is `#include`d halfway through `dwm.c`. That's why
`.clangd` has the `-include dwm.c` stopgap. Layout `.c` files are also
`#include`d into `dwm.c` (`movestack.c`, `vanitygaps.c`, …), and `functions.h`
exists only to make their `static` declarations line up.
→ Split out a `dwm.h`, compile each module separately, and load keybinds, rules
and colours from a runtime config file.

**B8. Patches are applied by hand, and the renamed identifiers make every upstream patch need manual work.**
`docs/vanilla-dwm-name-map.md` exists only to hand-translate patches. The
`docs/*.patch` files are in mixed states: `latent-bug-fixes.patch` is already
applied; `dwm-6.5-parity.patch` is *half* applied (config.mk yes; Makefile
`options`/stray `)` and the `sigaction` SIGCHLD rewrite no). None of the three
patches `git apply` cleanly any more. `patches/` and `dwm-preview-*.diff` at the
top level are already merged. → Archive them, apply the rest of the 6.5 parity
patch, and stop tracking upstream dwm, since the roadmap leaves it behind anyway.

**B9. Smaller hacks found in the code:**
- `manage()` moves every new window to `x + 2*screen_w` ("some windows require this").
- `hide()` uses blackbox's trick of changing the root event mask during `XGrabServer` so it doesn't see its own UnmapNotify. The hidden-window stack is a fixed 100-entry array with no bounds check (`hidewin` does `++hidden_win_stack_top` without checking the limit).
- `riodraw()` runs `popen("slop ...")` *synchronously in the event loop*, so the WM freezes until the selection ends. It also `strcat`s into an **uninitialised** `strout[100]` (undefined behaviour) and builds a command with `strcat` into a 100-byte buffer.
- `updatetitle`: `/* hack to mark broken clients */`. Empty titles become `"broken"`.
- `getatomprop` FIXME (only reads the first atom), so a window with `_NET_WM_STATE` = `{MAXIMIZED, FULLSCREEN}` won't be seen as fullscreen.
- SIGCHLD is still the `signal()`-reinstalling handler, and `sighup`/`sigterm` use `signal()` rather than `sigaction`.
- Restart re-execs `argv[0]`, so it depends on `PATH` and loses all state except `_NET_CLIENT_INFO`.
- `{ MODKEY|ShiftMask, XK_0, tag, {.ui = ~0} }` is commented out with "this keybind causes crashes idk". `tag()` already masks with `TAGMASK`, so the crash is somewhere else, probably in code that assumes a client has exactly one tag (the preview, `restorewin` comparing `tags ==`, or pertag). It needs a reproduction case, not a commented-out binding.
- Two `ClkTabBar Button1` entries are duplicated in `buttons[]`. `ClkStatusText` spawns `st`, which isn't your terminal (kitty).
- `Mod+d` is bound twice (`incnmaster -1` *and* `setlayout deck`), so only one of them works.
- `-O0 -g` is the default `CFLAGS`, so your daily driver runs as a debug build.
- `Makefile`: stray `)` on `.PHONY`, `dist` references a `LICENSE` that isn't in the repo, and the man page is still `dwm.1`.
- Untracked build output (`chadwm`, `*.o`) sits next to the sources. That's fine because of `.gitignore`, but `make install` copies `dwmc` as well, and its sibling `workspace-menu.sh` is not installed.

**B10. Keybindings are spread over three places.**
`config.h` keys, `sxhkd` (from `.xinitrc`), and `setxkbmap` options in
`.xinitrc` ("keyboard shortcuts without recompiling"). There's no
discoverable list (GNOME's keyboard-shortcut overlay is the comparison).
→ Use one runtime keybinding file and a `Mod+/` cheat-sheet generated from it.

### C. Ranked short list (what to do first)

1. Session wrapper, systemd user target and environment import (A1). Most other integration items depend on it.
2. Socket IPC to replace `fsignal`/`xsetroot` (B2, B3). It removes the status/command race and is needed for Wayland.
3. EWMH completeness: struts/workarea, window types, `_NET_WM_STATE` list, `_NET_WM_DESKTOP`, `_NET_WM_MOVERESIZE` (A8).
4. Move the focus allowlist into `rules[]` and add Firefox to it (B4).
5. Portals, XSETTINGS and one theme source (A4, A5, B6).
6. Event-driven bar with SNI tray (B1, A9).
7. Lock, idle and power through logind (A2, A11).
8. Split out `dwm.h`, separate compilation, runtime config (B7). This is a prerequisite for the Wayland port.
