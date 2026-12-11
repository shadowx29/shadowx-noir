#!/usr/bin/env bash
# SHADOWX // NOIR — volume & brightness OSD.
# The percentage popup appears ONLY on a real change (volume value, mute
# state or brightness) and disappears 2s after the last change. Stray sink
# events (apps starting/stopping playback) and failed reads never pop.
set -u

# Single instance only — duplicate watchers pop the same notification many times.
exec 9>"$XDG_RUNTIME_DIR/shadowx-osd.lock" 2>/dev/null || exec 9>/tmp/shadowx-osd.lock
flock -n 9 || exit 0

TAG_V="shadowx-osd-vol"
TAG_B="shadowx-osd-bri"
OSD_MS=2000          # popup lifetime after the last change (ms)

vol_now() {
  pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | grep -o '[0-9]\+%' | head -1 | tr -d '%'
}

bri_now() {
  brightnessctl -m 2>/dev/null | cut -d, -f4 | tr -d '%'
}

muted_now() {
  pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null | grep -q 'yes' && echo M || echo -
}

pop() {   # $1=tag $2=value-hint $3=title $4=body
  dunstify -t "$OSD_MS" -h string:x-dunst-stack-tag:"$1" \
    -h string:highlight:'#cc1515' "$3" "$4"
}

# ── guards start from the REAL current state — the first stray event
#    after login must not pop anything ─
LAST_M=$(muted_now)
LAST_V=$(vol_now); [[ -z "$LAST_V" ]] && LAST_V="__init"
LAST_B=$(bri_now); [[ -z "$LAST_B" ]] && LAST_B="__init"

show_vol() {
  local m v
  m=$(muted_now)
  v=$(vol_now)
  if [[ "$m" != "$LAST_M" ]]; then          # mute state actually changed
    LAST_M=$m
    if [[ "$m" == "M" ]]; then
      [[ -n "$v" ]] && LAST_V=$v
      pop "$TAG_V" 0 "VOL" "MUTE"
    else                                     # unmuted → show the level
      [[ -n "$v" ]] || return 0
      LAST_V=$v
      pop "$TAG_V" "$v" "VOL" "$v%"
    fi
    return 0
  fi
  [[ -z "$v" ]] && return 0                  # read failed → never pop
  [[ "$LAST_V" == "__init" ]] && { LAST_V=$v; return 0; }  # adopt silently
  [[ "$LAST_V" == "$v" ]] && return 0        # unchanged → no pop
  LAST_V=$v
  pop "$TAG_V" "$v" "VOL" "$v%"
}

show_bri() {
  local v
  v=$(bri_now)
  [[ -z "$v" ]] && return 0                  # read failed → never pop
  [[ "$LAST_B" == "__init" ]] && { LAST_B=$v; return 0; }  # adopt silently
  [[ "$LAST_B" == "$v" ]] && return 0        # unchanged → no pop
  LAST_B=$v
  pop "$TAG_B" "$v" "BRT" "$v%"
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
  last=$(bri_now)
  [[ -z "$last" ]] && last="__init"
  while :; do
    cur=$(bri_now)
    if [[ -n "$cur" && "$cur" != "$last" ]]; then
      last=$cur
      show_bri
    fi
    sleep 0.35
  done
) &

wait
