#!/bin/sh
# chadwm session script.
#
# Started two ways, and should behave the same in both:
#   * display manager: /usr/share/xsessions/chadwm.desktop -> chadwm-session -> this file
#   * startx:          ~/.xinitrc -> exec ~/.config/chadwm/scripts/run.sh
#
# Everything started here is stopped again when chadwm exits (logout), so no
# tray apps / daemons are left running after the session ends.

CHADWM_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/chadwm"

# --- environment ------------------------------------------------------------
export XDG_CURRENT_DESKTOP=chadwm
export XDG_SESSION_DESKTOP=chadwm
export XDG_SESSION_TYPE=x11
# Java (AWT/Swing) renders grey windows under non-reparenting WMs. This replaces
# the old `wmname LG3D`, which never worked here: chadwm overwrites
# _NET_SUPPORTING_WM_CHECK in setup(), after wmname had already run.
export _JAVA_AWT_WM_NONREPARENTING=1
# Qt follows the GTK theme (and with it the dark preference).
export QT_QPA_PLATFORMTHEME=gtk3
# Desktop apps use the AMD iGPU (Mesa) only. Without this, glvnd loads NVIDIA's
# EGL vendor too (Firefox's media process does), which holds the dGPU open and
# keeps it from powering off. CUDA (ollama) doesn't go through EGL, so it can
# still wake the dGPU on demand. For a one-off app on the dGPU, unset this var.
export __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json

# Hand the X/session environment to systemd and D-Bus activated services
# (portals, notifications, keyring, ...). Under GDM, xinitrc.d already does the
# DISPLAY/XAUTHORITY part; under startx nothing does.
vars="DISPLAY XAUTHORITY XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP XDG_SESSION_TYPE _JAVA_AWT_WM_NONREPARENTING QT_QPA_PLATFORMTHEME __EGL_VENDOR_LIBRARY_FILENAMES"
if command -v dbus-update-activation-environment >/dev/null 2>&1; then
	dbus-update-activation-environment --systemd $vars
else
	systemctl --user import-environment $vars
fi

# Bring up graphical-session.target (via ~/.config/systemd/user/chadwm-session.target).
# xdg-desktop-portal refuses to start without it, and GTK4/libadwaita apps get
# the dark preference from the portal. Stopped again in stop_session.
systemctl --user start chadwm-session.target

# --- TEMP login-input diagnostic (remove when solved) ------------------------
PROBE_LOG="$HOME/.cache/chadwm-probe/login.log"
mark() { echo "--- $(date +%s.%N | cut -c1-14) run.sh: $*" >> "$PROBE_LOG"; }
if [ -x "$HOME/.cache/chadwm-probe/probe" ]; then
	echo "##### login $(date)" >> "$PROBE_LOG"
	"$HOME/.cache/chadwm-probe/probe" 60 >> "$PROBE_LOG" 2>&1 &
fi
mark "probe started"

# --- one-shot settings ------------------------------------------------------
# GDM merges ~/.Xresources itself; startx does not. Do it here so both match.
[ -r "$HOME/.Xresources" ] && xrdb -merge "$HOME/.Xresources"
setxkbmap -option caps:escape -option compose:ralt -option grab:debug # grab:debug TEMP
xsetwacom set "Wacom Intuos BT S Pad pad" Button 1 "key ctrl z" 2>/dev/null
brightnessctl -q set 1%
redshift -P -O 4500 >/dev/null 2>&1

# wallpaper: ~/.fehbg if it exists (chadwm also re-runs it on monitor changes),
# otherwise the *.current wallpaper. The fallback deliberately *writes* ~/.fehbg
# (no --no-fehbg) so chadwm has something to re-run on hotplug.
if [ -x "$HOME/.fehbg" ]; then
	"$HOME/.fehbg"
else
	feh --bg-fill "$HOME"/Pictures/Wallpapers/*.current
fi

mark "one-shots done"

# --- background services ----------------------------------------------------
# start a program in the background if it is installed; tracked as a job so it
# is stopped at logout
start() {
	command -v "$1" >/dev/null 2>&1 || return 0
	"$@" & # the job is the program itself, not a subshell, so kill reaches it
}

# like start, but restart the program if it crashes (SIGABRT, SIGBUS, SIGFPE,
# SIGSEGV). A normal exit, an error exit or a deliberate kill is left alone.
# The job is the supervising subshell, which passes logout's TERM on.
start_supervised() {
	command -v "$1" >/dev/null 2>&1 || return 0
	(
		child=
		trap '[ -n "$child" ] && kill "$child" 2>/dev/null; exit 0' HUP INT TERM
		while :; do
			"$@" &
			child=$!
			wait "$child"
			case $? in
			134 | 135 | 136 | 139) child=; sleep 1 ;;
			*) exit ;;
			esac
		done
	) &
}

if [ -x /usr/libexec/polkit-gnome-authentication-agent-1 ]; then
	/usr/libexec/polkit-gnome-authentication-agent-1 &
else
	start lxpolkit
fi

# XSETTINGS: hands GNOME's gsettings (GTK theme, fonts, icons, cursor) to GTK3
# apps, live. Started first so the apps below come up themed.
start /usr/libexec/gsd-xsettings
start dunst
start sxhkd
# picom can abort when the wallpaper is reset on monitor hotplug, so supervise it.
# not -b: keep it a child so it is stopped at logout
start_supervised picom --vsync
start xautolock -time 5 -locker "$HOME/scripts/lockscreen"
start "$HOME/scripts/lowbatteryremind.sh"
start caffeine
start nm-applet
start volctl
start unclutter
start keepassxc
# Nextcloud maps its tray menu (a Qt popup) at startup and holds a keyboard +
# pointer grab until it finishes loading: ~10-13s at login, during which no
# input reaches chadwm or anything else. -nograb is Qt's xcb option to never
# grab the keyboard/pointer, so the popup can no longer block input.
start nextcloud -nograb --background
"$CHADWM_DIR/scripts/bar.sh" &
mark "services launched"

# --- window manager ---------------------------------------------------------
stop_session() {
	trap - EXIT HUP INT TERM
	kill $(jobs -p) 2>/dev/null
	systemctl --user stop chadwm-session.target
}
trap stop_session EXIT
trap 'stop_session; exit 0' HUP INT TERM

# Not exec'd, so the traps above can clean up. Run in the background and
# `wait`, because sh defers traps until a *foreground* command returns: a TERM
# from the display manager is then handled immediately, and stop_session's
# kill also sends chadwm a TERM (which it handles as a clean quit).
# chadwm's in-place restart (Mod+Shift+r) re-execs inside the same process, so
# it does not end the session.
mark "starting chadwm"
chadwm &
wait $!
