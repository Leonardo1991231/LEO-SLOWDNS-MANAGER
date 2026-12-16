#!/usr/bin/env bash
set -Eeuo pipefail

APP="LEO-SLOWDNS-MANAGER"
BASE="/opt/leo-slowdns"
BIN="$BASE/bin/dnstt-server"
CFG="$BASE/slowdns.env"
KEY="$BASE/server.key"
PUB="$BASE/server.pub"
SERVICE="/etc/systemd/system/leo-slowdns.service"
MANAGER="$BASE/manager.sh"
CMD="/usr/local/bin/leo-slowdns"
VERSION="v1.20260501.0"
MODULE="www.bamsoftware.com/git/dnstt.git/dnstt-server"
GO_VERSION="1.27.5"
GO_SHA_AMD64="174b28eaedab04ef98bf14ee72d24122d14f66fcde618c76028b61d9f88fff91"
GO_SHA_ARM64="6646f0fca41f88090aef3ebbfc2b93a80b33c329f16f8a140302809eea0ebbdb"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
say(){ echo -e "${CYAN}[$APP]${NC} $*"; }
ok(){ echo -e "${GREEN}[OK]${NC} $*"; }
warn(){ echo -e "${YELLOW}[AVISO]${NC} $*"; }
die(){ echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }
require_root(){ [[ "${EUID}" -eq 0 ]] || die "Ejecutá como root: sudo bash install.sh"; }

check_os(){
  [[ -r /etc/os-release ]] || die "No se pudo identificar la distribución."
  . /etc/os-release
  case "${ID:-}" in ubuntu|debian) ;; *) die "Sistema no soportado oficialmente: ${ID:-desconocido}. Se requiere Ubuntu/Debian."; esac
  command -v systemctl >/dev/null || die "Este VPS necesita systemd."
  [[ "$(uname -m)" == "x86_64" || "$(uname -m)" == "aarch64" ]] || die "Arquitectura no soportada: $(uname -m)"
}

deps(){
  say "Instalando dependencias básicas..."
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates curl git iproute2 dnsutils
}

install_go(){
  local arch current=""
  arch="$(uname -m)"
  if command -v go >/dev/null 2>&1; then
    current="$(go version 2>/dev/null | awk '{print $3}' | sed 's/^go//')"
  fi
  if [[ -x /usr/local/go/bin/go ]]; then
    current="$(/usr/local/go/bin/go version | awk '{print $3}' | sed 's/^go//')"
  fi

  if [[ -n "$current" ]] && [[ "$(printf '%s\n' "$GO_VERSION" "$current" | sort -V | tail -n1)" == "$current" ]]; then
    export PATH="/usr/local/go/bin:$PATH"
    ok "Go $current ya está disponible."
    return
  fi

  say "Instalando Go oficial $GO_VERSION..."
  local file sha
  case "$arch" in
    x86_64) file="go${GO_VERSION}.linux-amd64.tar.gz"; sha="$GO_SHA_AMD64" ;;
    aarch64) file="go${GO_VERSION}.linux-arm64.tar.gz"; sha="$GO_SHA_ARM64" ;;
    *) die "Arquitectura no soportada para Go: $arch" ;;
  esac

  local tmp
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' RETURN
  curl -fL "https://go.dev/dl/$file" -o "$tmp/$file"
  echo "$sha  $tmp/$file" | sha256sum -c - || die "Falló la verificación SHA256 de Go."
  if [[ -d /usr/local/go ]]; then
    mv /usr/local/go "/usr/local/go.backup.$(date +%Y%m%d%H%M%S)"
  fi
  tar -C /usr/local -xzf "$tmp/$file"
  cat > /etc/profile.d/go.sh <<'EOF'
export PATH=/usr/local/go/bin:$PATH
EOF
  chmod 0644 /etc/profile.d/go.sh
  export PATH="/usr/local/go/bin:$PATH"
  go version
}

validate_domain(){
  [[ "$1" =~ ^([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}$ ]] || die "Dominio inválido. Ingresá un nombre completo, por ejemplo dns.tudominio.com."
}

build_binary(){
  say "Compilando DNSTT oficial ($VERSION)..."
  install -d -m 0755 "$BASE/bin"
  GOBIN="$BASE/bin" go install "${MODULE}@${VERSION}"
  [[ -x "$BIN" ]] || die "No se generó el ejecutable $BIN"
  ok "DNSTT compilado correctamente."
}

make_user(){
  if ! id dnstt >/dev/null 2>&1; then
    useradd --system --home-dir "$BASE" --shell /usr/sbin/nologin dnstt
  fi
  install -d -o root -g dnstt -m 0750 "$BASE"
  install -d -o root -g root -m 0755 "$BASE/bin"
  chown root:root "$BIN"
  chmod 0755 "$BIN"
}

read_config(){
  if [[ -f "$CFG" ]]; then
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
  chmod 0640 "$CFG"
  chown root:dnstt "$CFG"
}

generate_keys(){
  if [[ ! -s "$KEY" || ! -s "$PUB" ]]; then
    say "Generando claves exclusivas para esta VPS..."
    "$BIN" -gen-key -privkey-file "$KEY" -pubkey-file "$PUB"
  else
    ok "Se conservan las claves existentes."
  fi
  chown root:dnstt "$KEY"
  chmod 0640 "$KEY"
  chown root:root "$PUB"
  chmod 0644 "$PUB"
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

install_manager_command(){
  install -m 0755 "$0" "$MANAGER"
  cat > "$CMD" <<EOF
#!/usr/bin/env bash
exec bash "$MANAGER" "\$@"
EOF
  chmod 0755 "$CMD"
}

configure_firewall(){
  warn "No se modificaron reglas de firewall automáticamente."
  echo "Permití UDP/53 en el firewall del VPS y en el panel del proveedor, si corresponde."
  echo "No se tocaron reglas iptables/nftables, SSH, DNS del sistema ni otros servicios."
}

install_service(){
  require_root
  check_os
  deps
  install_go
  read_config
  echo
  read -rp "Dominio DNS delegado (ej. dns.tudominio.com): " input_domain
  SLOWDNS_DOMAIN="${input_domain:-${SLOWDNS_DOMAIN:-}}"
  validate_domain "$SLOWDNS_DOMAIN"

  read -rp "Dirección de escucha UDP [${SLOWDNS_LISTEN}]: " v
  SLOWDNS_LISTEN="${v:-$SLOWDNS_LISTEN}"
  [[ "$SLOWDNS_LISTEN" =~ ^(:[0-9]{1,5}|[0-9.]+:[0-9]{1,5}|\[[0-9a-fA-F:]+\]:[0-9]{1,5})$ ]] || die "Dirección de escucha inválida."
  local port="${SLOWDNS_LISTEN##*:}"
  (( port >= 1 && port <= 65535 )) || die "Puerto UDP fuera de rango."

  read -rp "Destino TCP (SSH) [${SLOWDNS_UPSTREAM}]: " v
  SLOWDNS_UPSTREAM="${v:-$SLOWDNS_UPSTREAM}"
  [[ "$SLOWDNS_UPSTREAM" =~ ^([A-Za-z0-9.-]+|\[[0-9a-fA-F:]+\]):[0-9]{1,5}$ ]] || die "Destino TCP inválido."

  if command -v ss >/dev/null 2>&1 && ss -Hlun "sport = :$port" | grep -q .; then
    die "El puerto UDP $port ya está ocupado. No se modificó ningún servicio."
  fi

  install -d -m 0750 "$BASE"
  build_binary
  make_user
  write_config
  generate_keys
  write_service
  install_manager_command
  configure_firewall

  ok "Instalación terminada."
  echo
  echo "Dominio de túnel: $SLOWDNS_DOMAIN"
  echo "Escucha: $SLOWDNS_LISTEN/UDP"
  echo "Destino TCP: $SLOWDNS_UPSTREAM"
  echo "Clave pública (compartible con el cliente):"
  cat "$PUB"
  echo
  warn "No compartas la clave privada: $KEY"
  warn "Configurá los registros DNS y permití UDP/$port en el firewall del proveedor."
}

status(){ systemctl status leo-slowdns --no-pager -l || true; }
logs(){ journalctl -u leo-slowdns -f; }
show_key(){ [[ -s "$PUB" ]] && cat "$PUB" || warn "Todavía no existe server.pub."; }
restart(){ systemctl restart leo-slowdns && ok "Servicio reiniciado."; }

uninstall(){
  require_root
  read -rp "¿Desinstalar el servicio? Se conservarán claves, configuración y binario en $BASE. [s/N]: " a
  [[ "$a" =~ ^[sS]$ ]] || return
  systemctl disable --now leo-slowdns 2>/dev/null || true
  rm -f "$SERVICE" "$CMD"
  systemctl daemon-reload
  ok "Servicio y comando de menú eliminados. Los datos permanecen en $BASE."
}

menu(){
  while true; do
    echo
    echo -e "${CYAN}========== $APP ==========${NC}"
    echo "1) Instalar / configurar DNSTT"
    echo "2) Estado del servicio"
    echo "3) Ver registros en vivo"
    echo "4) Mostrar clave pública"
    echo "5) Reiniciar servicio"
    echo "6) Desinstalar servicio (conservar datos)"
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
