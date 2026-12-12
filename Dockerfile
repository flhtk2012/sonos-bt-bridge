FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    openjdk-17-jre-headless \
    python3 python3-pip python3-dbus python3-gi \
    bluez pulseaudio pulseaudio-module-bluetooth \
    ffmpeg avahi-daemon avahi-utils dbus curl wget gosu libncurses6 ca-certificates \
    && rm -rf /var/lib/apt/lists/*


ENV CATALINA_HOME=/opt/tomcat
ENV TOMCAT_VER=10.1.34
ENV TOMCAT_HOST=archive.apache.org
ENV TOMCAT_PATH=dist/tomcat/tomcat-10

RUN mkdir -p $CATALINA_HOME && \
    wget -qO- "https://${TOMCAT_HOST}/${TOMCAT_PATH}/v${TOMCAT_VER}/bin/apache-tomcat-${TOMCAT_VER}.tar.gz" \
    | tar -xz --strip-components=1 -C $CATALINA_HOME && \
    rm -rf $CATALINA_HOME/webapps/*

RUN pip3 install --no-cache-dir --break-system-packages flask flask-cors soco

RUN groupadd -g 100 -f users && \
    useradd -u 1000 -g 100 -M -s /bin/bash dockeruser || true

COPY webapp/ROOT $CATALINA_HOME/webapps/ROOT
COPY src/ /app/
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 8088 8095

ARG APP_VERSION=1.3.0
ENV APP_VERSION=${APP_VERSION}

ENTRYPOINT ["/entrypoint.sh"]
