#!/bin/bash
# Script para automatizar la conexión GlobalProtect UCM
# Dependencias: notify-send, openconnect, gp-saml-gui

GATEWAY="galeria.ucm.es"

# Si existe una conexión a VPN previa se para su ejecución; en caso contrario se inicia una nueva
if pgrep -x "openconnect" >/dev/null; then
  pkexec pkill -SIGINT openconnect
  notify-send "VPN UCM" "Conexión con ${GATEWAY} detenida"
  exit 0
fi

# Solicitamos la conexión de tipo SAML delegando pkexec + openconnect directamente
# a gp-saml-gui (pasa la cookie por stdin sin eval ni exposición en ps).
if gp-saml-gui --gateway --pkexec-openconnect "$GATEWAY" -- --background; then
  if pgrep -x "openconnect" >/dev/null; then
    notify-send "VPN UCM" "Autenticación exitosa. Conexión con ${GATEWAY} establecida correctamente."
  else
    notify-send "VPN UCM" "Error al intentar establecer conexión con ${GATEWAY}."
    exit 1
  fi
else
  notify-send "VPN UCM" "Error al intentar conseguir el token de autenticación o al elevar privilegios."
  exit 1
fi
