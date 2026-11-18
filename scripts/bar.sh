#!/bin/sh

# ^c$var^ = fg color
# ^b$var^ = bg color

interval=0

# load colors
. ~/.config/chadwm/scripts/bar_themes/gruvchad

cpu() {
  cpu_val=$(grep -o "^[^ ]*" /proc/loadavg)

  printf "^c$black^ ^b$green^ CPU"
  printf "^c$white^ ^b$grey^ $cpu_val"
}

pkg_updates() {
  # Fedora (dnf5). Counts "name.arch  version  repo" rows; headers are skipped.
  updates=$({ timeout 60 dnf -q check-upgrade 2>/dev/null || true; } |
    awk 'NF == 3 && $1 ~ /\./ { n++ } END { print n + 0 }')
  # updates=$({ timeout 20 checkupdates 2>/dev/null || true; } | wc -l) # arch
  # updates=$({ timeout 20 doas xbps-install -un 2>/dev/null || true; } | wc -l) # void
  # updates=$({ timeout 20 aptitude search '~U' 2>/dev/null || true; } | wc -l)  # apt (ubuntu, debian etc)

  if [ "${updates:-0}" -eq 0 ]; then
    printf "  ^c$green^    Fully Updated"
  else
    printf "  ^c$green^    $updates"" updates"
  fi
}

battery() {
  # first battery the kernel exposes (BAT0 on some laptops, BAT1 on others)
  for bat in /sys/class/power_supply/BAT*; do
    [ -r "$bat/capacity" ] || continue
    printf "^c$blue^   $(cat "$bat/capacity")"
    return
  done
}

brightness() {
  printf "^c$red^   "
  # perceptual 0-100 (gamma 2.2), the same scale ~/scripts/screenlight.sh uses,
  # so the bar and the brightness notification show the same number. The old
  # version printed the raw sysfs value (e.g. "3" out of 65535).
  for bl in /sys/class/backlight/*; do
    [ -r "$bl/brightness" ] || continue
    pct=$(awk -v r="$(cat "$bl/brightness")" -v m="$(cat "$bl/max_brightness")" \
      'BEGIN { print int(100 * (r / m) ^ (1 / 2.2) + 0.5) }')
    printf "^c$red^%s" "$pct"
    return
  done
}

mem() {
  printf "^c$blue^^b$black^  "
  printf "^c$blue^ $(free -h | awk '/^Mem/ { print $3 }' | sed s/i//g)"
}

wlan() {
	case "$(cat /sys/class/net/wl*/operstate 2>/dev/null)" in
	up) printf "^c$black^ ^b$blue^ 󰤨 ^d^%s" " ^c$blue^Connected" ;;
	down) printf "^c$black^ ^b$blue^ 󰤭 ^d^%s" " ^c$blue^Disconnected" ;;
	esac
}

clock() {
	printf "^c$black^ ^b$darkblue^ 󱑆 "
	printf "^c$black^^b$blue^ $(date '+%I:%M')  "
}

while true; do

  [ $interval = 0 ] || [ $(($interval % 3600)) = 0 ] && updates=$(pkg_updates)
  interval=$((interval + 1))

  sleep 1 && xsetroot -name "$updates $(battery) $(brightness) $(cpu) $(mem) $(wlan) $(clock)"
done
