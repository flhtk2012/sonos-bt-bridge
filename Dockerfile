FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    bluez pulseaudio pulseaudio-module-bluetooth pulseaudio-utils \
    dbus avahi-daemon avahi-utils ffmpeg gosu \
    python3 python3-dbus python3-gi python3-pip \
    openjdk-17-jre-headless tomcat10 curl ca-certificates \
    && pip3 install --break-system-packages soco flask \
    && rm -rf /var/lib/apt/lists/*

RUN groupadd -f -g 100 users && \
    useradd -u 1000 -g 100 -m -s /bin/bash dockeruser && \
    usermod -aG bluetooth,audio dockeruser && \
    mkdir -p /opt/sonos-bridge /opt/tomcat-base/conf /opt/tomcat-base/logs /opt/tomcat-base/temp /opt/tomcat-base/webapps/ROOT /opt/tomcat-base/work /data/config && \
    cp -r /etc/tomcat10/* /opt/tomcat-base/conf/ && \
    chown -R 1000:100 /opt/sonos-bridge /opt/tomcat-base /data

COPY webapp/ROOT/ /opt/tomcat-base/webapps/ROOT/
COPY src/ /opt/sonos-bridge/src/
COPY entrypoint.sh /opt/sonos-bridge/entrypoint.sh
RUN chmod 755 /opt/sonos-bridge/entrypoint.sh && \
    chown -R 1000:100 /opt/sonos-bridge /opt/tomcat-base

STOPSIGNAL SIGTERM

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD curl -fsS "http://127.0.0.1:${STREAM_PORT:-8095}/api/health" && curl -fsS "http://127.0.0.1:${TOMCAT_PORT:-8088}/" >/dev/null || exit 1

ENTRYPOINT ["/opt/sonos-bridge/entrypoint.sh"]