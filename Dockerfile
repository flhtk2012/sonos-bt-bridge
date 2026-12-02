ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    python3 \
    python3-pip \
    python3-dbus \
    python3-gi \
    bluez \
    bluez-alsa-utils \
    pulseaudio \
    pulseaudio-module-bluetooth \
    ffmpeg \
    avahi-daemon \
    dbus \
    curl \
    wget \
    gosu \
    libncurses6 \
    && rm -rf /var/lib/apt/lists/*

# Install Apache Tomcat 10
ENV CATALINA_HOME=/opt/tomcat
ENV TOMCAT_VERSION=10.1.34
RUN mkdir -p $CATALINA_HOME && \
    wget -qO- "https://apache.org{TOMCAT_VERSION}/bin/apache-tomcat-${TOMCAT_VERSION}.tar.gz" \
    | tar -xz --strip-components=1 -C $CATALINA_HOME && \
    rm -rf $CATALINA_HOME/webapps/*

# Install Python dependencies
RUN pip3 install --no-cache-dir flask flask-cors soco

# Create non-root user matching OMV defaults
RUN groupadd -g 100 -f users && \
    useradd -u 1000 -g 100 -M -s /bin/bash dockeruser || true

# Copy application files
COPY webapp/ROOT $CATALINA_HOME/webapps/ROOT
COPY src/ /app/
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 8088 8095

ENTRYPOINT ["/entrypoint.sh"]
