#!/bin/bash
# ==============================================================================
# Captive Portal Detector & Login Notifier
# ==============================================================================
# Detecta automáticamente redes Wi-Fi que requieren autenticación web (como UCM)
# y envía una notificación interactiva con Nandoroid para abrir el portal en el
# navegador por defecto (xdg-open).
# ==============================================================================

PROBE_URLS=(
    "http://detectportal.firefox.com/canonical.html"
    "http://ping.archlinux.org/nm-check.txt"
    "http://connectivity-check.ubuntu.com"
)

# Estado interno
NOTIFIED_SSID=""
LAST_CHECK_TS=0
PORTAL_URL_CACHE="/tmp/captive_portal_last_url"

get_active_ssid() {
    local ssid
    ssid=$(nmcli -t -f active,ssid dev wifi 2>/dev/null | grep '^yes:' | cut -d: -f2 | head -n 1)
    if [ -z "$ssid" ]; then
        ssid=$(nmcli -t -f active,name,type connection show --active 2>/dev/null | grep ':802-11-wireless' | cut -d: -f2 | head -n 1)
    fi
    echo "${ssid:-Wi-Fi}"
}

get_portal_login_url() {
    # Reutilizar la última cabecera Location detectada si tiene menos de 30s
    if [ -s "$PORTAL_URL_CACHE" ]; then
        local cache_mtime now
        cache_mtime=$(stat -c '%Y' "$PORTAL_URL_CACHE" 2>/dev/null || echo 0)
        now=$(date +%s)
        if (( now - cache_mtime < 30 )); then
            local cached_url
            read -r cached_url < "$PORTAL_URL_CACHE"
            if [ -n "$cached_url" ]; then
                echo "$cached_url"
                return 0
            fi
        fi
    fi

    local redirect_url=""
    for probe in "${PROBE_URLS[@]}"; do
        redirect_url=$(curl -s -I -m 3 "$probe" 2>/dev/null | grep -i "^location:" | awk '{print $2}' | tr -d '\r\n')
        if [ -n "$redirect_url" ]; then
            printf '%s\n' "$redirect_url" > "$PORTAL_URL_CACHE"
            echo "$redirect_url"
            return 0
        fi
    done

    # Fallback: abrir una petición HTTP pura no-cifrada (neverssl.com).
    echo "http://neverssl.com"
}

check_connectivity_state() {
    # 1. Comprobación nativa de NetworkManager
    local nm_state
    nm_state=$(nmcli networking connectivity check 2>/dev/null)
    if [ "$nm_state" = "portal" ]; then
        echo "portal"
        return 0
    fi

    # 2. Comprobación HTTP en caso de que NetworkManager aún no haya actualizado el estado
    local ff_raw ff_headers ff_code ff_body ff_loc
    ff_raw=$(curl -s -D - -m 3 -w "\n%{http_code}" "http://detectportal.firefox.com/success.txt" 2>/dev/null)
    ff_code=$(printf '%s\n' "$ff_raw" | tail -n 1)
    ff_headers=$(printf '%s\n' "$ff_raw" | sed '/^\r\{0,1\}$/q')
    ff_body=$(printf '%s\n' "$ff_raw" | sed '1,/^\r\{0,1\}$/d' | sed '$d' | tr -d '\r\n')

    if [[ "$ff_code" =~ ^(301|302|303|307|308)$ ]]; then
        ff_loc=$(printf '%s\n' "$ff_headers" | grep -i "^location:" | head -n 1 | awk '{print $2}' | tr -d '\r\n')
        [ -n "$ff_loc" ] && printf '%s\n' "$ff_loc" > "$PORTAL_URL_CACHE"
        echo "portal"
        return 0
    elif [ "$ff_code" = "200" ] && [ "$ff_body" = "success" ]; then
        rm -f "$PORTAL_URL_CACHE"
        echo "full"
        return 0
    elif [ "$ff_code" = "200" ] && [ -n "$ff_body" ]; then
        echo "portal"
        return 0
    fi

    # Cortocircuito: si NM indica conectividad plena, evitar sondas redundantes a Arch/Ubuntu
    if [ "$nm_state" = "full" ]; then
        rm -f "$PORTAL_URL_CACHE"
        echo "full"
        return 0
    fi

    for probe in "${PROBE_URLS[@]:1}"; do
        local p_headers p_code p_loc
        p_headers=$(curl -s -I -m 3 "$probe" 2>/dev/null)
        p_code=$(printf '%s\n' "$p_headers" | head -n 1 | awk '{print $2}')
        if [[ "$p_code" =~ ^(301|302|303|307|308)$ ]]; then
            p_loc=$(printf '%s\n' "$p_headers" | grep -i "^location:" | head -n 1 | awk '{print $2}' | tr -d '\r\n')
            [ -n "$p_loc" ] && printf '%s\n' "$p_loc" > "$PORTAL_URL_CACHE"
            echo "portal"
            return 0
        fi
    done

    if [ "$nm_state" = "limited" ]; then
        echo "limited"
        return 0
    else
        echo "none"
        return 0
    fi
}

send_portal_notification() {
    local ssid="$1"
    local login_url="$2"

    local action
    action=$(notify-send -a "NetworkManager" \
                         -i network-wireless-signal-good-symbolic \
                         -u normal \
                         -A "login=Iniciar sesión" \
                         "Inicio de sesión requerido" \
                         "La red '${ssid}' requiere iniciar sesión para acceder a internet.")

    if [ "$action" = "login" ] || [ "$action" = "0" ]; then
        xdg-open "$login_url" >/dev/null 2>&1 &
    fi
}

handle_portal_detection() {
    local ssid
    ssid=$(get_active_ssid)
    if [ "$NOTIFIED_SSID" = "$ssid" ]; then
        return 0
    fi

    local login_url
    login_url=$(get_portal_login_url)
    NOTIFIED_SSID="$ssid"
    # Ejecutar en segundo plano para no bloquear el monitor
    send_portal_notification "$ssid" "$login_url" &
}

run_daemon() {
    echo "Iniciando monitor de portal cautivo..."
    
    # Comprobación inicial al arrancar
    local initial_state
    initial_state=$(check_connectivity_state)
    if [ "$initial_state" = "portal" ]; then
        handle_portal_detection
    fi

    # Escuchar eventos de cambio en NetworkManager (con debounce de 5s)
    nmcli monitor 2>/dev/null | while read -r line; do
        if [[ "$line" =~ (Connectivity\ is\ now\ \'portal\'|in\ the\ \'connected\'\ state|connected) ]]; then
            local now
            now=$(date +%s)
            if (( now - LAST_CHECK_TS < 5 )); then
                continue
            fi
            LAST_CHECK_TS=$now
            sleep 2 # Pequeño margen para asignación DHCP/enrutamiento
            local state
            state=$(check_connectivity_state)
            if [ "$state" = "portal" ]; then
                handle_portal_detection
            elif [ "$state" = "full" ]; then
                NOTIFIED_SSID=""
            fi
        elif [[ "$line" =~ (Connectivity\ is\ now\ \'full\'|disconnected) ]]; then
            local current_state
            current_state=$(nmcli networking connectivity check 2>/dev/null)
            if [ "$current_state" = "full" ] || [ "$current_state" = "none" ]; then
                NOTIFIED_SSID=""
                rm -f "$PORTAL_URL_CACHE"
            fi
        fi
    done
}

case "$1" in
    daemon)
        run_daemon
        ;;
    check)
        state=$(check_connectivity_state)
        ssid=$(get_active_ssid)
        echo "Estado de conectividad: $state (Red: $ssid)"
        if [ "$state" = "portal" ]; then
            echo "Portal cautivo detectado. Enviando notificación..."
            url=$(get_portal_login_url)
            send_portal_notification "$ssid" "$url"
        fi
        ;;
    test)
        echo "Simulando detección de portal cautivo para la red 'UCM-WiFi'..."
        url=$(get_portal_login_url)
        send_portal_notification "UCM-WiFi" "$url"
        ;;
    open)
        url=$(get_portal_login_url)
        echo "Abriendo URL de portal ($url) en el navegador por defecto..."
        xdg-open "$url" >/dev/null 2>&1 &
        ;;
    *)
        echo "Uso: $0 {daemon|check|test|open}"
        exit 1
        ;;
esac
