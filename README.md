# LEO-SLOWDNS-MANAGER

Instalador en español para desplegar un servidor **DNSTT** (túnel DNS sobre UDP) que reenvía el tráfico hacia un destino TCP, normalmente SSH.

Este proyecto utiliza el servidor upstream de DNSTT de David Fifield, compilado desde el módulo Go y fijado a `v1.20260501.0`.

> Importante: DNSTT no es compatible automáticamente con todos los clientes que usan otros protocolos llamados “SlowDNS”. El dispositivo cliente debe usar un cliente compatible con DNSTT.

## Dominio propio por instalación

Cada usuario necesita su propio VPS y un dominio/subdominio bajo su control. Durante la instalación se solicita el dominio. Las claves se generan localmente en ese VPS; no se comparten entre instalaciones.

Valores predeterminados:
- Escucha: `:53` (UDP)
- Destino TCP: `127.0.0.1:22` (SSH)
- Configuración y claves: `/opt/leo-slowdns/`
- Servicio systemd: `leo-slowdns.service`
- Comando de administración: `leo-slowdns`

## Requisitos

- Ubuntu o Debian con systemd.
- VPS con arquitectura x86-64 o ARM64.
- Acceso root o sudo.
- Un dominio propio con capacidad de crear delegación DNS (NS).
- UDP/53 disponible, si se desea utilizar el puerto DNS estándar.

El instalador instala dependencias y, si hace falta, Go oficial 1.27.5. Verifica el archivo descargado mediante SHA256 antes de instalarlo.

## Instalación

En el VPS:

```bash
apt-get update
apt-get install -y curl
bash <(curl -fsSL https://raw.githubusercontent.com/Leonardo1991231/LEO-SLOWDNS-MANAGER/main/install.sh)
```

Elegí la opción `1` y completá:
- Dominio delegado, por ejemplo `dns.tudominio.com`.
- Dirección de escucha UDP, normalmente `:53`.
- Destino TCP, normalmente `127.0.0.1:22`.

El instalador no modifica automáticamente las reglas de firewall. Esto es intencional para no interferir con servicios existentes. Permití UDP/53 manualmente en el firewall del sistema o del proveedor, según corresponda.

## Configuración DNS

Ejemplo ilustrativo, suponiendo:
- Zona delegada: `dns.tudominio.com`
- Nameserver autoritativo: `ns.dns.tudominio.com`
- IP pública del VPS: `203.0.113.10`

En la zona DNS del dominio padre, creá:
1. Registro A para `ns.dns` apuntando a la IP pública del VPS.
2. Registro NS para `dns` apuntando a `ns.dns.tudominio.com`.

La delegación debe quedar publicada correctamente en DNS. No actives proxy HTTP/CDN para el registro del nameserver: debe resolver directamente a la IP del VPS. El ejemplo usa una IP reservada para documentación; reemplazala por la IP real de tu servidor.

Los nombres y la forma de crear la delegación pueden variar según el proveedor DNS. Si el proveedor no permite delegar subdominios mediante NS, este esquema no funcionará.

## Administración

```bash
leo-slowdns
leo-slowdns status
leo-slowdns logs
leo-slowdns key
leo-slowdns restart
leo-slowdns uninstall
```

También se puede ejecutar desde el archivo descargado con `bash install.sh status`, etc.

La desinstalación detiene y elimina el servicio y el comando de menú, pero conserva el binario, las claves y la configuración en `/opt/leo-slowdns`.

## Seguridad y compatibilidad

- `server.key` es la clave privada: nunca la compartas.
- `server.pub` es la clave pública que se configura en el cliente DNSTT.
- El instalador no cambia el puerto SSH, no sobrescribe `sshd_config`, no desactiva `systemd-resolved` y no inserta reglas iptables/nftables.
- Antes de instalar, asegurate de que el puerto UDP elegido esté libre.
- Habilitá el puerto UDP en el firewall del proveedor del VPS.
- El rendimiento depende de la red móvil, el resolver DNS y la configuración del cliente.

## Fuente

- DNSTT: https://www.bamsoftware.com/software/dnstt/
- Módulo Go: `www.bamsoftware.com/git/dnstt.git/dnstt-server`
- Versión fijada: `v1.20260501.0`
