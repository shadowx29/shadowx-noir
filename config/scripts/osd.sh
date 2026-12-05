#!/usr/bin/env bash
# SHADOWX // NOIR — volume & brightness OSD.
# A vertical LCD bar on the right edge appears while the value is actually
# changing, and disappears 2s after the last change (the bar itself is the
# level indicator — no popup, no text).
set -u

STAMP="${XDG_RUNTIME_DIR:-/tmp}/shadowx-osd.stamp"
LCD_CFG="$HOME/.config/waybar/lcd/config.json"
LCD_CSS="$HOME/.config/waybar/lcd/style.css"
IDLE_MS=2000          # bar lifetime after the last change (ms)

vol_now() {
  pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | grep -o '[0-9]\+%' | head -1 | tr -d '%'
}

# refresh the idle timer; start the bar if it is not up yet
poke() {
  date +%s%3N > "$STAMP"
  if ! pgrep -f 'lcd/config[.]json' >/dev/null 2>&1; then
    waybar -c "$LCD_CFG" -s "$LCD_CSS" -b shadowx-lcd \
      >>/tmp/opencode/lcd-waybar.log 2>&1 &
  fi
}

show_vol() {
  local v sig
  if pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null | grep -q 'yes'; then
    sig="M"
    [[ "${LAST_V:-}" == "$sig" ]] && return 0
    LAST_V=$sig
    poke
  else
    v=$(vol_now); v=${v:-0}
    [[ "${LAST_V:-}" == "$v" ]] && return 0   # only pop on a real change
    LAST_V=$v
    poke
  fi
}

show_bri() {
  local v
  v=$(brightnessctl -m 2>/dev/null | cut -d, -f4 | tr -d '%')
  v=${v:-0}
  [[ "${LAST_B:-}" == "$v" ]] && return 0     # only pop on a real change
  LAST_B=$v
  poke
}

# hide the bar IDLE_MS after the last change
(
  while :; do
    if [[ -f "$STAMP" ]]; then
      last=$(cat "$STAMP" 2>/dev/null || echo 0)
      now=$(date +%s%3N)
      if (( now - last >= IDLE_MS )); then
        rm -f "$STAMP"          # take the timer first — a poke landing now
        pkill -f 'lcd/config[.]json' 2>/dev/null
        # ...keeps the stamp; if so, the bar must come back up
        [[ -f "$STAMP" ]] && poke
      fi
    fi
    sleep 0.3
  done
) &

# ── volume: real sink events only ('on sink', NOT 'on sink-input') ─
(
  last=0
  pactl subscribe 2>/dev/null | while read -r line; do
    case "$line" in
      *"on sink #"*)
        now=$(date +%s%3N)
        if (( now - last >= 80 )); then
          last=$now
          show_vol
        fi ;;
    esac
  done
) &

# ── brightness: poll (no event stream available), pop on change only ─
(
  last=$(brightnessctl -m 2>/dev/null | cut -d, -f4)
  while :; do
    cur=$(brightnessctl -m 2>/dev/null | cut -d, -f4)
    if [[ -n "$cur" && "$cur" != "$last" ]]; then
      last=$cur
      show_bri
    fi
    sleep 0.35
  done
) &

wait
