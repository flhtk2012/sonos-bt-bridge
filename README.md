# sonos-bt-bridge

So I built this for docker running on a raspberry Pi 4b with OpenMediaVault NAS and a Portainer interface. I followed OMV Extras guidelines for fie structure but I think being a Docker container it can be addapted to just about anything that runs docker. I intially tested it on a raspberry pi 3b but it needed a Bluetooth dongle in order to perform. The 4b in OMV want on the internal BT setup without a hitch - so no additional hardware required. Being Bluetooth it is a little glitchly on first connect. It might actually take a few trys to connect to the host. It also gets choppy when you move further away from the host machine but it really seems to do a great job....and what do you want for free...right? 
Once it launches Apache Tomcat publishes a site http://sonos - but your phoone doesn't like http - so you'll need to use the ip address of the server running the container. Once you get to the index.jsp page - if you use the hamburger menu and select 'Install and create shortcut' - as long as your home screen isn't locked you can sace a shortcut to your LAN's hosted page for bridging to Sonos. It's pretty slick - but not necessary - you can just use the IP address to load the page again.
So the web app will scan your LAN and discover your SONOS speakers- you'll need to save the connection the first time you do it. The BT name it with brodcast is editble from this page as well. You'll need to toggle the BT radio on before attempting to connect. Once connected to your SONOS system you can stream whatever you like from your phone (or other device) to the SONOS speakers. So spotify - apple music, whatever you can play on your phone you can now steam via WiFi to your SONOS.-- Prety cool huh.
Like I said I built this for a OMV NAS running on a raspberry pi with $0 extra spent for hardware. I hope you enjoy. 

Multi-architecture Bluetooth-to-Sonos audio bridge with a Tomcat web interface (`:80`) and Python streaming/control backend (`:8095`). Built for **any modern Linux Docker host** with Bluetooth hardware and D-Bus—including **Raspberry Pi OS**, **OpenMediaVault (OMV) + Portainer**, **Debian**, **Ubuntu**, and **x86_64 mini-PCs**.

## Key Features

- **Broad Linux & Hardware Compatibility:** Multi-arch Docker image (`linux/arm64`, `linux/arm/v7`, `linux/amd64`) runs on Raspberry Pi nodes or standard x86_64 Linux hosts with zero host OS audio hacks.
- **Full-Screen Phone Shortcut (PWA):** Includes a Web App Manifest and custom icons so iOS and Android users can tap **Add to Home Screen** for a standalone, one-tap app icon without browser bars.
- **Phone Home Screen App (PWA):** Includes a web manifest and custom icons so Android and iPhone users can pin **Sonos BT** directly to their Home Screen for one-tap, full-screen control without browser address bars.
- **Persistent Site State:** Saves house room settings (config/) and BlueZ paired device keys (luetooth/) on external NAS storage.

## Supported Platforms
Runs on any modern Linux Docker host (linux/arm64, linux/arm/v7, linux/amd64) with Bluetooth hardware and D-Bus—including Raspberry Pi OS, Debian, Ubuntu, and OpenMediaVault + Portainer.

## Portainer Deployment Guide
1. Copy .env.example to a site file (e.g., site1.env, site2.env — ignored by .gitignore) and set APP_FOLDER, BRIDGE_HOSTNAME=sonos, TOMCAT_PORT=80, and IMAGE_TAG=latest.
2. In Portainer, create a stack named sonos-bridge, paste docker-compose.yml, load your .env file, and deploy.
3. Open http://sonos.local (or http://<HOST-IP>/setup.jsp), click **Scan Network**, select your rooms, and save.

## Adding the Phone Home Screen Shortcut
1. Open http://sonos.local (or http://<HOST-IP>) in your mobile browser.
2. **iPhone (Safari):** Tap **Share** -> **Add to Home Screen** -> **Add**.
3. **Android (Chrome):** Tap **⋮** -> **Add to Home screen** -> **Add**.

## Backup & Restore
All persistent state resides in ${APP_FOLDER}/config/settings.json and ${APP_FOLDER}/bluetooth/. Standard backups of ${APP_FOLDER} capture 100% of your configuration and paired phones.
