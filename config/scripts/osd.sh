#!/usr/bin/env bash
# SHADOWX // NOIR — volume & brightness OSD.
# Shows a percentage popup ONLY while the value is actually changing,
# then it disappears on its own (like other OSes).
set -u

TAG_V="shadowx-osd-vol"
TAG_B="shadowx-osd-bri"
OSD_MS=1500          # popup lifetime after the last change (ms)

vol_now() {
  pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | grep -o '[0-9]\+%' | head -1 | tr -d '%'
}

show_vol() {
  local v sig
  if pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null | grep -q 'yes'; then
    sig="M"
    [[ "${LAST_V:-}" == "$sig" ]] && return 0
    LAST_V=$sig
    dunstify -t "$OSD_MS" -h string:x-dunst-stack-tag:"$TAG_V" \
      -h string:highlight:'#cc1515' -h int:value:0 "VOL" "MUTE"
  else
    v=$(vol_now); v=${v:-0}
    [[ "${LAST_V:-}" == "$v" ]] && return 0   # only pop when the value changed
    LAST_V=$v
    dunstify -t "$OSD_MS" -h string:x-dunst-stack-tag:"$TAG_V" \
      -h string:highlight:'#cc1515' -h int:value:$v "VOL" "$v%"
  fi
}

show_bri() {
  local v
  v=$(brightnessctl -m 2>/dev/null | cut -d, -f4 | tr -d '%')
  v=${v:-0}
  [[ "${LAST_B:-}" == "$v" ]] && return 0     # only pop when the value changed
  LAST_B=$v
  dunstify -t "$OSD_MS" -h string:x-dunst-stack-tag:"$TAG_B" \
    -h string:highlight:'#cc1515' -h int:value:$v "BRT" "$v%"
}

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
