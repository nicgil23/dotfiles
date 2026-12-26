#!/bin/bash

# Una sola llamada D-Bus a playerctl para obtener reproductor + pista
raw=$(playerctl metadata --format '{{playerName}}|{{title}} - {{artist}}' 2>/dev/null)
if [ -z "$raw" ]; then
  echo ""
  exit 0
fi

player="${raw%%|*}"
song="${raw#*|}"

case "$player" in
"spotify")
  icon=""
  ;;
"firefox" | "chromium" | "brave" | "chrome")
  icon=""
  ;;
*)
  icon=""
  ;;
esac

echo "$icon  $song"
