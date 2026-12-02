#!/bin/sh
set -e

PUID=${PUID:-1000}
PGID=${PGID:-100}
BRIDGE_HOSTNAME=${BRIDGE_HOSTNAME:-sonos-bridge}

groupmod -o -g "$PGID" users 2>/dev/null || true
usermod -o -u "$PUID" -g "$PGID" dockeruser 2>/dev/null || true

mkdir -p /data/config /var/lib/bluetooth /var/run/dbus
chown -R "$PUID:$PGID" /data/config /app /opt/tomcat

BT_PID=""
if [ ! -S /var/run/dbus/system_bus_socket ]; then
  hostname "$BRIDGE_HOSTNAME" 2>/dev/null || true
  rm -f /var/run/dbus/pid
  dbus-daemon --system --fork
  avahi-daemon --daemonize --no-chroot || true
  bluetoothd --nodetach &
  BT_PID=$!
fi

/opt/tomcat/bin/catalina.sh start

trap 'kill -TERM $BT_PID $PY_PID 2>/dev/null; /opt/tomcat/bin/catalina.sh stop 2>/dev/null; exit 0' TERM INT

python3 /app/main.py &
PY_PID=$!

wait $PY_PID
