#!/bin/bash
set -e

PUID="${PUID:-1000}"
PGID="${PGID:-100}"
BRIDGE_HOSTNAME="${BRIDGE_HOSTNAME:-sonos-bridge}"
TOMCAT_PORT="${TOMCAT_PORT:-8088}"

groupmod -o -g "${PGID}" users 2>/dev/null || true
usermod -o -u "${PUID}" -g "${PGID}" dockeruser 2>/dev/null || true

mkdir -p /data/config /var/lib/bluetooth /run/dbus /var/run/avahi-daemon
chown -R "${PUID}:${PGID}" /data/config /opt/tomcat-base /opt/sonos-bridge
chmod 755 /data/config

cat << 'EOF' > /etc/dbus-1/system.d/sonos-bridge.conf
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
 "http://freedesktop.org">
<busconfig>
  <policy user="dockeruser">
    <allow own="org.bluez"/>
    <allow send_destination="org.bluez"/>
    <allow send_interface="org.bluez.Agent1"/>
    <allow send_interface="org.bluez.MediaEndpoint1"/>
    <allow send_interface="org.bluez.MediaPlayer1"/>
    <allow send_interface="org.bluez.Profile1"/>
    <allow send_interface="org.freedesktop.DBus.ObjectManager"/>
    <allow send_interface="org.freedesktop.DBus.Properties"/>
  </policy>
</busconfig>
EOF

rm -f /run/dbus/pid /var/run/avahi-daemon/pid
dbus-daemon --system --fork
sleep 1
/usr/libexec/bluetooth/bluetoothd --experimental &
sleep 2

if ! pgrep -x avahi-daemon >/dev/null 2>&1; then
  sed -i "s/#host-name=.*/host-name=${BRIDGE_HOSTNAME}/" /etc/avahi/avahi-daemon.conf || true
  avahi-daemon --daemonize --no-chroot || true
fi

sed -i "s/port=\"8080\"/port=\"${TOMCAT_PORT}\"/g" /opt/tomcat-base/conf/server.xml

exec gosu "${PUID}:${PGID}" bash -c '
  export HOME=/home/dockeruser
  export CATALINA_HOME=/usr/share/tomcat10
  export CATALINA_BASE=/opt/tomcat-base
  pulseaudio --start --exit-idle-time=-1
  pactl load-module module-bluetooth-policy || true
  pactl load-module module-bluetooth-discover || true
  pactl load-module module-null-sink sink_name=SonosVirtualSink sink_properties=device.description=Sonos_Bridge
  pactl set-default-sink SonosVirtualSink
  /usr/share/tomcat10/bin/catalina.sh start
  exec python3 /opt/sonos-bridge/src/main.py
'