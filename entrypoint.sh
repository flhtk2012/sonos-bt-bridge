#!/bin/sh
set -e

PUID=${PUID:-1000}
PGID=${PGID:-100}
BRIDGE_HOSTNAME=${BRIDGE_HOSTNAME:-sonos-bridge}

# Align internal dockeruser UID/GID with OMV host user
groupmod -o -g "$PGID" users 2>/dev/null || true
usermod -o -u "$PUID" -g "$PGID" dockeruser 2>/dev/null || true

# Ensure persistent directories exist and are owned by dockeruser
mkdir -p /data/config /var/lib/bluetooth /var/run/dbus /var/run/avahi-daemon
chown -R "$PUID:$PGID" /data/config /app /opt/tomcat

# Configure container hostname for mDNS & BlueZ
hostname "$BRIDGE_HOSTNAME" 2>/dev/null || true

# Start system D-Bus
rm -f /var/run/dbus/pid
dbus-daemon --system --fork

# Start Avahi mDNS daemon for <hostname>.local discovery
if [ -f /etc/avahi/avahi-daemon.conf ]; then
  sed -i "s/^#*host-name=.*/host-name=${BRIDGE_HOSTNAME}/" /etc/avahi/avahi-daemon.conf
fi
avahi-daemon --daemonize --no-chroot || true

# Start BlueZ Bluetooth daemon
bluetoothd --nodetach &
BT_PID=$!

# Start Apache Tomcat as non-root dockeruser
gosu dockeruser /opt/tomcat/bin/catalina.sh start

# Trap SIGTERM/SIGINT for clean container shutdown
trap 'kill -TERM $BT_PID $PY_PID 2>/dev/null; /opt/tomcat/bin/catalina.sh stop 2>/dev/null; exit 0' TERM INT

# Start Python audio & control service as non-root dockeruser
gosu dockeruser python3 /app/main.py &
PY_PID=$!

wait $PY_PID
