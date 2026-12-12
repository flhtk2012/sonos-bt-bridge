# sono-bt-bridge

Multi-architecture Bluetooth-to-Sonos audio bridge with an Apache Tomcat web interface (`:8088`) and Python streaming/control backend (`:8095`), engineered for **OpenMediaVault (OMV) + Portainer** Raspberry Pi nodes.

## Features
- **Zero Host OS Modifications:** Deploys exclusively as a Portainer Stack using your existing OMV-created `dockeruser` (`PUID`/`PGID`).
- **Two-Page Tomcat Web UI (`http://sonos-bridge.local`):**
  - **User Controls (`index.jsp`):** Toggle Bluetooth radio power on/off on demand, view connected phone status, disconnect active devices, toggle guest pairing, and control discovered Sonos speaker selection and audio volume.
  - **House & Sonos Setup (`setup.jsp`):** Auto-discover Sonos speakers (`1` to `N`) on any local subnet, customize the Bluetooth/mDNS hostname, and manage or forget saved Bluetooth phones.
- **Persistent State Across Rebuilds & Sites:** Stores house room settings (`config/`) and BlueZ paired phone link keys (`bluetooth/`) cleanly on external OMV storage.
- **Multi-Arch Container Image:** Built automatically via GitHub Actions for `linux/arm64`, `linux/arm/v7`, and `linux/amd64` at `ghcr.io/flhtk2012/sonos-bt-bridge`.

---

## Repository Structure
```text
sono-bt-bridge/
├── .github/
│   └── workflows/
│       └── build.yml          # Multi-arch build & publish to ghcr.io
├── src/
│   └── main.py                # Event-driven BlueZ D-Bus + Sonos + MP3 stream API
├── webapp/
│   └── ROOT/
│       ├── index.jsp          # User Controls web page
│       └── setup.jsp          # House & Sonos Discovery web page
├── .dockerignore              # Excludes local files/secrets from Docker image
├── .gitignore                 # Excludes site *.env files from Git
├── .env.example               # Parameterized environment template
├── Dockerfile                 # Multi-arch container image definition
├── docker-compose.yml         # Portainer Stack template
├── entrypoint.sh              # Non-root dockeruser privilege drop & service launcher
└── README.md                  # Deployment & backup documentation
```

---

## Portainer Deployment Guide

### 1. Prepare Your Site `.env` File Locally
Copy `.env.example` to a site-specific file on your workstation (e.g., `site1.env`, `site1.env`, `site1.env`, `site1.env` — automatically ignored by `.gitignore`) and fill in your site's values:

```env
IMAGE_TAG=latest
TZ=America/New_York
PUID=1000
PGID=100
APP_FOLDER=/srv/dev-disk-by-uuid-REPLACE-WITH-SITE-DISK-UUID/docker_folders/appdata/sonos-bridge
BRIDGE_HOSTNAME=sonos-bridge
TOMCAT_PORT=8088
STREAM_PORT=8095
SONOS_DEFAULT_IP=
SONOS_DEFAULT_NAME=Default Sonos
DEFAULT_VOLUME=20
BT_IDLE_TIMEOUT_MIN=15
BT_BOOT_POWER=false
```

> **Note:** Ensure `APP_FOLDER` points to your external `/srv/dev-disk-by-uuid-.../docker_folders/appdata/` drive (never the OS root `/`) and `PUID`/`PGID` match your existing OMV-created `dockeruser`.

### 2. Deploy the Stack in Portainer
1. Open **Portainer** and select your target Raspberry Pi endpoint.
2. Navigate to **Stacks → Add stack** and name the stack **`sonos-bridge`**.
3. Paste the contents of `docker-compose.yml` into the **Web editor**.
4. Under **Environment variables**, click **Load variables from .env file** and select your site's `.env` file.
5. Click **Deploy the stack**.

---

## Accessing & Configuring the Bridge
- **User Controls:** `http://sonos-bridge.local` (or `http://<PI-LAN-IP>:8088/`)
- **House & Sonos Setup:** `http://sonos-bridge.localsetup.jsp`
- **Sonos MP3 Stream Endpoint:** `http://<PI-LAN-IP>:8095/bt.mp3`

### First-Time Setup at a New Site
1. Open **`http://sonos-bridge.localsetup.jsp`**.
2. Click **Scan Network** to discover all Sonos speakers on that house's local subnet.
3. Check the rooms you want enabled (if only 1 speaker exists on the network, it defaults to checked) and click **Save House Configuration**.
4. Switch to **User Controls**, toggle **Bluetooth Radio Power** ON, pair your phone to **`sonos-bridge`**, and play audio.

---

## Backup & Restore
All persistent state resides in two directories under `${APP_FOLDER}` on your external OMV drive:
- `${APP_FOLDER}/config/settings.json` — House hostname, enabled Sonos rooms, and room volume presets.
- `${APP_FOLDER}/bluetooth/` — BlueZ paired device link keys and trust records.

Standard nightly `rsync` backups of `${APP_FOLDER}` capture 100% of application state. To restore, stop the stack in Portainer, restore `config/` and `bluetooth/` under `${APP_FOLDER}`, and start the stack.
