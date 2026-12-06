#!/bin/bash
# ═══════════════════════════════════════════════════════════
#  SHADOWX // NOIR — login page-cache warm-up
# ═══════════════════════════════════════════════════════════
# Pre-reads everything an app launch touches on disk (ELF binaries, shared libs,
# icon/font/mime/schema caches) into RAM, so launches after boot never block on
# the NVMe. Critical during I/O storms (journald floods, browser sync) when
# PSI io avg10 sits at 90%+ and a cold launch takes 13s+ instead of ~0.5s.
#
# Hooked from hyprland.lua at hyprland.start. Runs at nice 19, best-effort,
# silent. Nothing here is fatal if it fails.

# re-exec at idle priority so we never compete with the launches we're helping
if [ "${WARM_NICED:-0}" != 1 ]; then
  exec nice -n 19 env WARM_NICED=1 "$0" "$@"
fi

export LC_ALL=C
LOG="$HOME/.cache/shadowx-warm-cache.log"
LIST="$(mktemp)"
START=$(date +%s%3N)

# ── everyday apps + their shared libraries ───────────────────
for b in thunar nautilus rofi xclock xfce4-taskmanager \
         xfce4-power-manager-settings xfce4-notifyd btop htop \
         nm-applet nm-connection-editor dunst waybar pavucontrol \
         gedit mousepad; do
  p=$(command -v "$b" 2>/dev/null) || continue
  echo "$p" >> "$LIST"
  ldd "$p" 2>/dev/null | awk '{for(i=1;i<=NF;i++) if (index($i,"/")==1) print $i}' >> "$LIST"
done

# ghostty is a classic snap: /snap/bin/* is a snap-confine wrapper, not the ELF
G="/snap/ghostty/current/bin/ghostty"
if [ -x "$G" ]; then
  echo "$G" >> "$LIST"
  ldd "$G" 2>/dev/null | awk '{for(i=1;i<=NF;i++) if (index($i,"/")==1) print $i}' >> "$LIST"
fi

# brave / spotify: heavy Electron-ish beasts, biggest cold-start penalty
for b in /opt/brave.com/brave/brave /usr/share/spotify/spotify; do
  [ -f "$b" ] || continue
  echo "$b" >> "$LIST"
  ldd "$b" 2>/dev/null | awk '{for(i=1;i<=NF;i++) if (index($i,"/")==1) print $i}' >> "$LIST"
done
# spotify dlopens its bundled libs from its own directory
for f in /usr/share/spotify/*.so*; do [ -f "$f" ] && echo "$f" >> "$LIST"; done

# ── desktop caches (icon theme, fonts, mime, glib schemas) ───
for f in /var/cache/fontconfig/* \
         "$HOME/.cache/fontconfig"/* \
         /usr/share/mime/mime.cache \
         "$HOME/.local/share/mime/mime.cache" \
         /usr/share/glib-2.0/schemas/gschemas.compiled; do
  [ -f "$f" ] && echo "$f" >> "$LIST"
done
find /usr/share/icons "$HOME/.local/share/icons" "$HOME/.cache" \
     -maxdepth 3 -name icon-theme.cache -type f 2>/dev/null >> "$LIST"

# the fonts every app actually resolves to (sans/serif/mono/emoji)
for q in sans serif mono emoji; do
  fc-match -f '%{file}\n' "$q" 2>/dev/null
done >> "$LIST"

# ── read it all into page cache ──────────────────────────────
sort -u "$LIST" | while IFS= read -r f; do
  [ -f "$f" ] && [ -r "$f" ] && printf '%s\0' "$f"
done > "$LIST.0"

xargs -0 -r cat < "$LIST.0" >/dev/null 2>&1

N=$(tr -cd '\0' < "$LIST.0" | wc -c)
BYTES=$(xargs -0 -r du -cb < "$LIST.0" 2>/dev/null | tail -1 | cut -f1)
END=$(date +%s%3N)
echo "$(date '+%F %T')  files=$N  bytes=${BYTES:-?}  ms=$((END-START))" >> "$LOG"
rm -f "$LIST" "$LIST.0"
