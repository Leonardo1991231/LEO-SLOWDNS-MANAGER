# LEO SLOWDNS MANAGER

Instalador en español para desplegar un servidor **DNSTT (DNS tunnel) hacia SSH** en Ubuntu/Debian con systemd. Utiliza el proyecto upstream de DNSTT de David Fifield, compilado desde su módulo Go y fijado a la versión `v1.20260501.0`.

> Este repositorio no incluye claves privadas ni binarios precompilados. Las claves se generan en el VPS durante la instalación.

## Dominio propio por usuario

Cada persona puede instalar el sistema en su propio VPS y escribir su propio dominio/subdominio durante la instalación. El instalador no obliga a usar un dominio de LEO ni comparte claves entre instalaciones.

El instalador solicita:
- Dominio delegado SlowDNS (obligatorio; por ejemplo `dns.tudominio.com`)
- Dirección de escucha UDP (por defecto `:53`)
- Destino SSH (por defecto `127.0.0.1:22`)

El instalador usa inicialmente:
- Escucha: `:53` (UDP)
- Destino TCP: `127.0.0.1:22`
- Configuración: `/opt/leo-slowdns/slowdns.env`
- Claves: `/opt/leo-slowdns/server.key` y `server.pub`
- Servicio: `leo-slowdns.service`

## DNS: registros necesarios

Cada usuario debe configurar estos registros en la zona DNS de su propio dominio. Ejemplo usando `dns.tudominio.com` como dominio de túnel y `ns.dns.tudominio.com` como nameserver:

1. Un registro **A** para `ns.dns` apuntando a la IPv4 pública del VPS.
2. Un registro **NS** para la zona delegada `dns` apuntando a `ns.dns.tudominio.com`.

Si el proveedor permite delegación en un panel separado, delegá `brazuca.cloud-cdn.store` al nameserver `ns.brazuca.cloud-cdn.store`. No actives proxy HTTP/CDN para el registro `ns`; debe resolver directamente a la IP del VPS. Si vas a usar IPv6, agregá también AAAA y verificá que el VPS tenga IPv6 funcional.

**Importante:** cada usuario debe controlar su dominio y confirmar que su proveedor permite crear delegación NS para el subdominio elegido. Los nombres exactos de los registros pueden variar según el panel DNS. Si no existe una delegación válida, el túnel no funcionará.

## Instalación

En Ubuntu 22.04/24.04 o Debian con systemd, copiá el repositorio al VPS y ejecutá:

```bash
git clone https://github.com/Leonardo1991231/LEO-SLOWDNS-MANAGER.git
cd LEO-SLOWDNS-MANAGER
chmod +x install.sh
sudo bash install.sh
```

Elegí `1`. Aceptá o modificá:
- Dominio: ingresá el subdominio delegado que controlás, por ejemplo `dns.tudominio.com`
- Escucha UDP: `:53`
- Destino SSH: `127.0.0.1:22`

También podés ejecutar directamente:

```bash
sudo bash install.sh install
```

## Comandos de administración

```bash
sudo bash install.sh status
sudo bash install.sh logs
sudo bash install.sh key
sudo bash install.sh restart
sudo bash install.sh uninstall
```

La desinstalación elimina el servicio, pero conserva las claves y la configuración en `/opt/leo-slowdns`.

## Firewall

Abrí **UDP 53** tanto en el firewall del sistema como en el firewall de red del proveedor del VPS. El instalador intenta agregar reglas UFW/iptables si están disponibles; revisá la persistencia de reglas luego de reiniciar. TCP/22 debe estar activo localmente para el destino SSH.

No cambies el puerto SSH ni sobrescribas `/etc/ssh/sshd_config`.

## Seguridad

- No compartas `server.key`: es la clave privada.
- Compartí únicamente `server.pub` con el cliente.
- El instalador crea un usuario de sistema `dnstt` y un servicio aislado de systemd.
- Si UDP/53 ya está ocupado por otro DNS, detenete y revisá qué servicio lo utiliza antes de continuar.
- Este proyecto configura el extremo servidor. El cliente Android/Windows necesita un cliente DNSTT compatible y su propia configuración.
- DNS sobre túnel puede tener limitaciones de velocidad, latencia y compatibilidad según el resolver/red móvil.

## Fuente y licencia

DNSTT upstream: https://www.bamsoftware.com/software/dnstt/  
Módulo Go utilizado: `www.bamsoftware.com/git/dnstt.git/dnstt-server`  
Versión fijada: `v1.20260501.0`  
El código upstream DNSTT se publica como dominio público/CC0. Este instalador es un proyecto de administración independiente.
