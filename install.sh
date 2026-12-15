#!/usr/bin/env bash
set -Eeuo pipefail

APP="LEO SLOWDNS MANAGER"
BASE="/opt/leo-slowdns"
BIN="$BASE/bin/dnstt-server"
CFG="$BASE/slowdns.env"
KEY="$BASE/server.key"
PUB="$BASE/server.pub"
SERVICE="/etc/systemd/system/leo-slowdns.service"
CMD="/usr/local/bin/leo-slowdns"
VERSION="v1.20260501.0"
MODULE="www.bamsoftware.com/git/dnstt.git/dnstt-server"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
say(){ echo -e "${CYAN}[$APP]${NC} $*"; }
ok(){ echo -e "${GREEN}[OK]${NC} $*"; }
warn(){ echo -e "${YELLOW}[AVISO]${NC} $*"; }
die(){ echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

require_root(){ [[ "${EUID}" -eq 0 ]] || die "Ejecutá como root: sudo bash install.sh"; }
check_os(){
  [[ -r /etc/os-release ]] || die "No se pudo identificar la distribución."
  . /etc/os-release
  case "${ID:-}" in ubuntu|debian) ;; *) warn "Probado para Ubuntu/Debian. Continuar bajo tu responsabilidad.";; esac
  command -v systemctl >/dev/null || die "Este VPS necesita systemd."
}
deps(){
  say "Instalando dependencias..."
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates curl git golang-go iproute2 dnsutils
}
architecture(){
  case "$(uname -m)" in x86_64|amd64) echo amd64;; aarch64|arm64) echo arm64;; *) die "Arquitectura no soportada: $(uname -m)";; esac
}
build_binary(){
  local arch; arch="$(architecture)"
  say "Compilando DNSTT oficial ($VERSION) para $arch..."
  install -d -m 0755 "$BASE/bin"
  GOBIN="$BASE/bin" go install "${MODULE}@${VERSION}"
  [[ -x "$BIN" ]] || die "No se generó el ejecutable $BIN"
  ok "DNSTT instalado."
}
make_user(){
  if ! id dnstt >/dev/null 2>&1; then
    useradd --system --home-dir "$BASE" --shell /usr/sbin/nologin dnstt
  fi
  install -d -o root -g dnstt -m 0750 "$BASE"
  install -d -o root -g root -m 0755 "$BASE/bin"
  chown root:root "$BIN"; chmod 0755 "$BIN"
}
read_config(){
  if [[ -f "$CFG" ]]; then
    # archivo creado por este instalador, con valores shell simples
    . "$CFG"
  else
    SLOWDNS_DOMAIN=""
    SLOWDNS_LISTEN=":53"
    SLOWDNS_UPSTREAM="127.0.0.1:22"
  fi
}
write_config(){
  umask 077
  cat > "$CFG" <<EOF
SLOWDNS_DOMAIN='$SLOWDNS_DOMAIN'
SLOWDNS_LISTEN='$SLOWDNS_LISTEN'
SLOWDNS_UPSTREAM='$SLOWDNS_UPSTREAM'
EOF
  chmod 0640 "$CFG"; chown root:dnstt "$CFG"
}
generate_keys(){
  if [[ ! -s "$KEY" || ! -s "$PUB" ]]; then
    say "Generando un par de claves nuevo..."
    "$BIN" -gen-key -privkey-file "$KEY" -pubkey-file "$PUB"
  else
    ok "Se conservan las claves existentes."
  fi
  chown root:dnstt "$KEY" "$PUB"
  chmod 0640 "$KEY"; chmod 0644 "$PUB"
}
write_service(){
  cat > "$SERVICE" <<EOF
[Unit]
Description=LEO SlowDNS (DNSTT) - SSH tunnel
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=dnstt
Group=dnstt
EnvironmentFile=$CFG
ExecStart=$BIN -udp \${SLOWDNS_LISTEN} -privkey-file $KEY \${SLOWDNS_DOMAIN} \${SLOWDNS_UPSTREAM}
Restart=on-failure
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=$BASE
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
LockPersonality=true

[Install]
WantedBy=multi-user.target
EOF
  chmod 0644 "$SERVICE"
  systemctl daemon-reload
  systemctl enable --now leo-slowdns.service
}
configure_firewall(){
  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
    ufw allow 53/udp || warn "No se pudo agregar regla UFW automáticamente."
  fi
  if command -v iptables >/dev/null 2>&1; then
    iptables -C INPUT -p udp --dport 53 -j ACCEPT 2>/dev/null || iptables -I INPUT -p udp --dport 53 -j ACCEPT
  fi
  if command -v ip6tables >/dev/null 2>&1; then
    ip6tables -C INPUT -p udp --dport 53 -j ACCEPT 2>/dev/null || ip6tables -I INPUT -p udp --dport 53 -j ACCEPT
  fi
  warn "También habilitá UDP/53 en el firewall del proveedor del VPS. Las reglas iptables pueden no persistir tras reiniciar."
}
install_service(){
  require_root; check_os; deps
  read_config
  echo
  if [[ -n "$SLOWDNS_DOMAIN" ]]; then
    read -rp "Dominio delegado SlowDNS [${SLOWDNS_DOMAIN}]: " v
    SLOWDNS_DOMAIN="${v:-$SLOWDNS_DOMAIN}"
  else
    read -rp "Dominio delegado SlowDNS (ej. dns.tudominio.com): " SLOWDNS_DOMAIN
  fi
  [[ -n "$SLOWDNS_DOMAIN" && "$SLOWDNS_DOMAIN" =~ ^[A-Za-z0-9.-]+$ ]] || die "Dominio inválido o vacío."
  read -rp "Dirección de escucha UDP [${SLOWDNS_LISTEN}]: " v; SLOWDNS_LISTEN="${v:-$SLOWDNS_LISTEN}"
  read -rp "Destino SSH [${SLOWDNS_UPSTREAM}]: " v; SLOWDNS_UPSTREAM="${v:-$SLOWDNS_UPSTREAM}"
  [[ "$SLOWDNS_UPSTREAM" =~ ^[A-Za-z0-9.:\[\]-]+$ ]] || die "Destino upstream inválido."
  install -d -m 0750 "$BASE"
  build_binary
  make_user
  write_config
  generate_keys
  configure_firewall
  write_service
  ok "Instalación terminada."
  echo
  echo "Dominio de túnel: $SLOWDNS_DOMAIN"
  echo "Escucha: $SLOWDNS_LISTEN/UDP"
  echo "Destino: $SLOWDNS_UPSTREAM"
  echo "Clave pública:"
  cat "$PUB"
  echo
  warn "Revisá los registros DNS y el firewall del proveedor antes de probar."
}
status(){ systemctl status leo-slowdns --no-pager -l || true; }
logs(){ journalctl -u leo-slowdns -f; }
show_key(){ [[ -s "$PUB" ]] && cat "$PUB" || warn "Todavía no existe server.pub."; }
restart(){ systemctl restart leo-slowdns && ok "Servicio reiniciado."; }
uninstall(){
  require_root
  read -rp "¿Desinstalar el servicio? Las claves/configuración se conservarán en $BASE. [s/N]: " a
  [[ "$a" =~ ^[sS]$ ]] || return
  systemctl disable --now leo-slowdns 2>/dev/null || true
  rm -f "$SERVICE" "$CMD"
  systemctl daemon-reload
  ok "Servicio eliminado. Se conservaron ejecutable, claves y configuración en $BASE."
}
menu(){
  while true; do
    echo
    echo -e "${CYAN}========== $APP ==========${NC}"
    echo "1) Instalar / configurar"
    echo "2) Estado del servicio"
    echo "3) Ver registros en vivo"
    echo "4) Mostrar clave pública"
    echo "5) Reiniciar servicio"
    echo "6) Desinstalar servicio (conservar claves)"
    echo "0) Salir"
    read -rp "Elegí una opción: " op
    case "$op" in
      1) install_service;;
      2) status;;
      3) logs;;
      4) show_key;;
      5) restart;;
      6) uninstall;;
      0) exit 0;;
      *) warn "Opción incorrecta.";;
    esac
  done
}
require_root
case "${1:-}" in
  --help|-h|help) echo "Uso: bash install.sh [install|status|logs|key|restart|uninstall]"; exit 0;;
  install) install_service;;
  status) status;;
  logs) logs;;
  key) show_key;;
  restart) restart;;
  uninstall) uninstall;;
  "") menu;;
  *) die "Opción desconocida. Usá --help.";;
esac
