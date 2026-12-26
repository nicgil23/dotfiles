#!/usr/bin/env bash

# Definición de variables
LOCAL_PATH="$HOME/Documents/Obsidian"
REMOTE_PATH="Obsidian:Mi unidad/DriveSyncFiles/La Enciclopedia del Conocimiento Universal"
LOG_DIR="$HOME/.cache/rclone"
LOG_FILE="$LOG_DIR/obsidian-sync.log"
LOCK_FILE="$LOG_DIR/obsidian-sync.lock"

mkdir -p "$LOG_DIR"

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
    echo "Sincronización de Obsidian ya en curso." >&2
    exit 0
fi

# Rotar el log si supera 512 KB (conservar las últimas 500 líneas)
if [ -f "$LOG_FILE" ] && [ "$(stat -c%s "$LOG_FILE" 2>/dev/null || echo 0)" -gt 524288 ]; then
    tail -n 500 "$LOG_FILE" > "$LOG_FILE.tmp" && mv -f "$LOG_FILE.tmp" "$LOG_FILE"
fi

echo "=== Sincronización iniciada: $(date) ===" >> "$LOG_FILE"

# Ejecución de la sincronización con recuperación automática y expiración de bloqueos huérfanos
rclone bisync "$LOCAL_PATH" "$REMOTE_PATH" \
    --verbose \
    --conflict-resolve newer \
    --max-lock 15m \
    --contimeout 15s \
    --timeout 60s \
    --recover \
    --resilient >> "$LOG_FILE" 2>&1

STATUS=$?

echo "=== Sincronización finalizada con código $STATUS: $(date) ===" >> "$LOG_FILE"

# Captura del estado de salida
if [ $STATUS -eq 0 ]; then
    notify-send "Sincronización exitosa" "Obsidian se ha sincronizado correctamente con Google Drive." --icon=obsidian
else
    notify-send "Fallo en la sincronización" "Error al sincronizar Obsidian. Consulta el log en $LOG_FILE" --urgency=critical --icon=dialog-error
fi

exit $STATUS