import os, sys, json, time, signal, socket, threading, subprocess

os.environ["DBUS_SYSTEM_BUS_ADDRESS"] = "unix:path=/run/dbus/system_bus_socket"
os.environ["PULSE_RUNTIME_PATH"] = "/var/run/pulse"

import dbus, dbus.service, dbus.mainloop.glib
from gi.repository import GLib
from flask import Flask, jsonify, request, Response
from flask_cors import CORS

import soco

CONFIG_PATH = "/data/config/settings.json"

BRIDGE_HOSTNAME = os.getenv("BRIDGE_HOSTNAME", "sonos-bridge")
BT_ADAPTER = os.getenv("BT_ADAPTER", "hci0")
ADAPTER_PATH = f"/org/bluez/{BT_ADAPTER}"
STREAM_PORT = int(os.getenv("STREAM_PORT", "8095"))
TOMCAT_PORT = int(os.getenv("TOMCAT_PORT", "8088"))
DEFAULT_VOL = int(os.getenv("DEFAULT_VOLUME", "20"))
BOOT_POWER = os.getenv("BT_BOOT_POWER", "false").lower() == "true"
APP_VERSION = os.environ.get("APP_VERSION", "dev")
IDLE_TIMEOUT_SEC = int(os.getenv("BT_IDLE_TIMEOUT_MIN", "15")) * 60


mainloop = None


def graceful_shutdown(signum, frame):
    print(f"Received signal {signum}, stopping Sonos playback...", flush=True)
    try:
        apply_sonos_playback(False)
    except Exception:
        pass
    if mainloop and mainloop.is_running():
        mainloop.quit()
    sys.exit(0)


signal.signal(signal.SIGTERM, graceful_shutdown)
signal.signal(signal.SIGINT, graceful_shutdown)


def setup_pulseaudio():
    subprocess.run(["pulseaudio", "--system", "--daemonize", "--disallow-exit", "--exit-idle-time=-1"], check=False)
    time.sleep(1)
    sinks = subprocess.run(["pactl", "list", "short", "sinks"], capture_output=True, text=True).stdout
    if "SonosVirtualSink" not in sinks:
        subprocess.run([
            "pactl", "load-module", "module-null-sink",
            "sink_name=SonosVirtualSink",
            "rate=44100",
            "sink_properties=device.description=SonosVirtualSink"
        ], check=False)
    subprocess.run(["pactl", "set-default-sink", "SonosVirtualSink"], check=False)
    mods = subprocess.run(["pactl", "list", "short", "modules"], capture_output=True, text=True).stdout
    if "module-bluetooth-discover" not in mods:
        subprocess.run(["pactl", "load-module", "module-bluetooth-discover", "headset=ofono"], check=False)
    if "module-bluetooth-policy" not in mods:
        subprocess.run(["pactl", "load-module", "module-bluetooth-policy"], check=False)



def load_config():
    if os.path.exists(CONFIG_PATH):
        try:
            with open(CONFIG_PATH, "r") as f:
                cfg = json.load(f)
            if BRIDGE_HOSTNAME and cfg.get("hostname") != BRIDGE_HOSTNAME:
                cfg["hostname"] = BRIDGE_HOSTNAME
                cfg.pop("web_hostname", None)
                save_config(cfg)
            return cfg
        except Exception:
            pass
    cfg = {"hostname": BRIDGE_HOSTNAME, "guest_pairing": True, "rooms": {}}
    save_config(cfg)
    return cfg


def save_config(cfg=None):
    target = cfg if cfg is not None else CFG
    os.makedirs(os.path.dirname(CONFIG_PATH), exist_ok=True)
    with open(CONFIG_PATH, "w") as f:
        json.dump(target, f, indent=2)
    try:
        os.chmod(CONFIG_PATH, 0o644)
    except Exception:
        pass


CFG = load_config()
STATE = {"powered": BOOT_POWER, "playing": False}


def get_lan_ip(target_ip="8.8.8.8"):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect((target_ip, 1400))
        return s.getsockname()[0]
    except Exception:
        return "127.0.0.1"
    finally:
        s.close()


AGENT_PATH = "/org/bluez/ContainerAgent"


class AutoPairAgent(dbus.service.Object):
    def _trust(self, device):
        props = dbus.Interface(
            dbus.SystemBus().get_object("org.bluez", device),
            "org.freedesktop.DBus.Properties",
        )
        is_paired = False
        try:
            is_paired = bool(props.Get("org.bluez.Device1", "Paired"))
        except Exception:
            pass
        if not is_paired and not CFG.get("guest_pairing", True):
            raise dbus.exceptions.DBusException(
                "org.bluez.Error.Rejected", "Guest pairing disabled"
            )
        props.Set("org.bluez.Device1", "Trusted", dbus.Boolean(True))

    @dbus.service.method("org.bluez.Agent1", in_signature="os", out_signature="")
    def AuthorizeService(self, device, uuid):
        self._trust(device)

    @dbus.service.method("org.bluez.Agent1", in_signature="ou", out_signature="")
    def RequestConfirmation(self, device, passkey):
        self._trust(device)

    @dbus.service.method("org.bluez.Agent1", in_signature="o", out_signature="")
    def RequestAuthorization(self, device):
        self._trust(device)
AVAHI_PROCS = []


def publish_mdns():
    global AVAHI_PROCS
    for p in AVAHI_PROCS:
        try:
            p.terminate()
            p.wait(timeout=2)
        except Exception:
            pass
    AVAHI_PROCS = []
    lan_ip = get_lan_ip()
    web_host = CFG.get("web_hostname", "sonos").strip() or "sonos"
    bt_name = CFG.get("hostname", BRIDGE_HOSTNAME).strip() or BRIDGE_HOSTNAME
    try:
        AVAHI_PROCS.append(
            subprocess.Popen(["avahi-publish", "-a", "-R", f"{web_host}.local", lan_ip])
        )
        AVAHI_PROCS.append(
            subprocess.Popen([
                "avahi-publish", "-s", bt_name, "_http._tcp",
                str(TOMCAT_PORT), "path=/"
            ])
        )
    except Exception as e:
        print("Avahi publish note:", e, flush=True)

def configure_adapter(power_on):
    bus = dbus.SystemBus()
    ap = dbus.Interface(
        bus.get_object("org.bluez", ADAPTER_PATH),
        "org.freedesktop.DBus.Properties",
    )
    ap.Set("org.bluez.Adapter1", "Alias", dbus.String(CFG.get("hostname", BRIDGE_HOSTNAME)))
    ap.Set("org.bluez.Adapter1", "Powered", dbus.Boolean(power_on))
    if power_on:
        ap.Set("org.bluez.Adapter1", "DiscoverableTimeout", dbus.UInt32(0))
        ap.Set("org.bluez.Adapter1", "PairableTimeout", dbus.UInt32(0))
        ap.Set("org.bluez.Adapter1", "Discoverable", dbus.Boolean(CFG.get("guest_pairing", True)))
        ap.Set("org.bluez.Adapter1", "Pairable", dbus.Boolean(True))
    STATE["powered"] = power_on


def get_bt_devices():

    bus = dbus.SystemBus()
    objs = dbus.Interface(
        bus.get_object("org.bluez", "/"),
        "org.freedesktop.DBus.ObjectManager",
    ).GetManagedObjects()
    saved, connected = [], None
    prefix = ADAPTER_PATH + "/dev_"
    for path, ifaces in objs.items():
        if not str(path).startswith(prefix):
            continue
        dev = ifaces.get("org.bluez.Device1")
        if not dev:
            continue
        info = {
            "path": str(path),
            "name": str(dev.get("Alias", dev.get("Name", "Unknown Device"))),
            "mac": str(dev.get("Address", "")),
            "paired": bool(dev.get("Paired", False)),
            "connected": bool(dev.get("Connected", False)),
        }
        if info["paired"] or info["connected"]:
            saved.append(info)
        if info["connected"]:
            srcs = subprocess.run(["pactl", "list", "short", "sources"], capture_output=True, text=True).stdout
            info["audio_ready"] = ("bluez_source." in srcs)
            connected = info
    return connected, saved


def apply_sonos_playback(start=True, clear_uri=False):
    rooms = CFG.get("rooms", {})
    active = [r for r in rooms.values() if r.get("enabled")]
    inactive = [r for r in rooms.values() if not r.get("enabled")]
    for r in inactive:
        try:
            spk = soco.SoCo(r["ip"])
            spk.unjoin()
            spk.stop()
        except Exception:
            pass
    if not active or not start:
        for r in active:
            try:
                spk = soco.SoCo(r["ip"])
                spk.stop()
                if clear_uri:
                    spk.group.coordinator.avTransport.SetAVTransportURI(
                        [("InstanceID", 0), ("CurrentURI", ""), ("CurrentURIMetaData", "")]
                    )
            except Exception:
                pass
        STATE["playing"] = False
        return
    lan_ip = get_lan_ip(active[0]["ip"])
    stream_url = f"x-rincon-mp3radio://{lan_ip}:{STREAM_PORT}/bt.mp3"
    coord = None
    for r in active:
        try:
            c = soco.SoCo(r["ip"]).group.coordinator
            if c.ip_address in {x["ip"] for x in active}:
                info = c.get_current_track_info()
                t_state = c.get_current_transport_info().get("current_transport_state", "")
                if stream_url in info.get("uri", "") and t_state == "PLAYING":
                    coord = c
                    break
        except Exception:
            pass
    need_play = coord is None
    if coord is None:
        coord = soco.SoCo(active[0]["ip"])
        try:
            coord.unjoin()
        except Exception:
            pass
    for r in active:
        try:
            spk = soco.SoCo(r["ip"])
            if spk.ip_address != coord.ip_address and spk.group.coordinator.ip_address != coord.ip_address:
                spk.join(coord)
            spk.mute = False
            spk.volume = int(r.get("volume", DEFAULT_VOL))
        except Exception:
            pass
    if need_play:
        coord.play_uri(stream_url, title=CFG.get("hostname", BRIDGE_HOSTNAME))
    STATE["playing"] = True


def route_bt_audio(force=False):
    mods = subprocess.run(["pactl", "list", "short", "modules"], capture_output=True, text=True).stdout
    has_loopback = any("module-loopback" in line for line in mods.splitlines())
    if has_loopback and not force:
        return
    if force:
        for line in mods.splitlines():
            if "module-loopback" in line:
                subprocess.run(["pactl", "unload-module", line.split()[0]], check=False)
    bt_src = None
    for _ in range(16):
        sources = subprocess.run(["pactl", "list", "short", "sources"], capture_output=True, text=True).stdout
        for line in sources.splitlines():
            parts = line.split()
            if len(parts) >= 2 and parts[1].startswith("bluez_source."):
                bt_src = parts[1]
                break
        if bt_src:
            break
        time.sleep(0.5)
    if bt_src:
        subprocess.run(["pactl", "set-source-mute", bt_src, "0"], check=False)
        subprocess.run(["pactl", "set-source-volume", bt_src, "100%"], check=False)
        subprocess.run([
            "pactl", "load-module", "module-loopback",
            f"source={bt_src}",
            "sink=SonosVirtualSink",
            "rate=44100",
            "latency_msec=200",
            "max_latency_msec=500",
            "adjust_time=0",
        ], check=False)


def disconnect_other_devices(keep_path=None):
    bus = dbus.SystemBus()
    objs = dbus.Interface(
        bus.get_object("org.bluez", "/"),
        "org.freedesktop.DBus.ObjectManager",
    ).GetManagedObjects()
    prefix = ADAPTER_PATH + "/dev_"
    for path, ifaces in objs.items():
        p = str(path)
        if not p.startswith(prefix) or (keep_path and p == str(keep_path)):
            continue
        dev = ifaces.get("org.bluez.Device1")
        if dev and bool(dev.get("Connected", False)):
            try:
                dbus.Interface(
                    bus.get_object("org.bluez", p),
                    "org.bluez.Device1",
                ).Disconnect()
            except Exception:
                pass


def on_bt_properties_changed(interface, changed, invalidated, path=None):
    if interface != "org.bluez.Device1" or "Connected" not in changed:
        return
    if path and not str(path).startswith(ADAPTER_PATH + "/dev_"):
        return
    is_conn = bool(changed["Connected"])
    try:
        if is_conn:
            disconnect_other_devices(keep_path=path)
            route_bt_audio(force=True)
            apply_sonos_playback(True)
        else:
            connected, _ = get_bt_devices()
            if not connected and STATE["playing"]:
                apply_sonos_playback(False)
    except Exception as e:
        print("D-Bus event handler error:", e, flush=True)


def bt_watchdog_loop():
    idle_since = None
    was_running = False
    had_bt_session = False
    while True:
        time.sleep(5)
        try:
            connected, _ = get_bt_devices()
            if not connected:
                idle_since = None
                was_running = False
                if had_bt_session:
                    apply_sonos_playback(False, clear_uri=True)
                    had_bt_session = False
                continue
            had_bt_session = True
            sources = subprocess.run(
                ["pactl", "list", "short", "sources"],
                capture_output=True, text=True
            ).stdout
            if any("bluez_source." in line for line in sources.splitlines()):
                route_bt_audio()
            bt_running = any(
                "bluez_source." in line and "RUNNING" in line
                for line in sources.splitlines()
            )
            if bt_running:
                idle_since = None
                if not was_running:
                    route_bt_audio()
                    apply_sonos_playback(True)
                was_running = True
            else:
                was_running = False
                if idle_since is None:
                    idle_since = time.time()
                elapsed = time.time() - idle_since
                if elapsed >= 30 and STATE["playing"]:
                    apply_sonos_playback(False)
                if IDLE_TIMEOUT_SEC > 0 and elapsed >= IDLE_TIMEOUT_SEC:
                    print(f"Auto-disconnecting idle BT device: {connected['name']}", flush=True)
                    disconnect_other_devices()
                    apply_sonos_playback(False, clear_uri=True)
                    had_bt_session = False
                    idle_since = None
        except Exception:
            pass


def start_dbus_loop():
    global mainloop
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    for _ in range(15):
        try:
            configure_adapter(BOOT_POWER)
            break
        except Exception:
            time.sleep(1)
    AutoPairAgent(bus, AGENT_PATH)
    mgr = dbus.Interface(
        bus.get_object("org.bluez", "/org/bluez"),
        "org.bluez.AgentManager1",
    )
    mgr.RegisterAgent(AGENT_PATH, "NoInputNoOutput")
    mgr.RequestDefaultAgent(AGENT_PATH)
    bus.add_signal_receiver(
        on_bt_properties_changed,
        dbus_interface="org.freedesktop.DBus.Properties",
        signal_name="PropertiesChanged",
        path_keyword="path",
    )
    connected, _ = get_bt_devices()
    if connected:
        route_bt_audio()
        if not STATE["playing"]:
            apply_sonos_playback(True)
    mainloop = GLib.MainLoop()
    mainloop.run()


app = Flask(__name__)
CORS(app)

@app.route("/bt.mp3")
@app.route("/stream.mp3")
def stream_mp3():
    def generate():
        cmd = [
            "ffmpeg", "-hide_banner", "-loglevel", "error",
            "-f", "pulse", "-i", "SonosVirtualSink.monitor",
            "-ac", "2", "-ar", "44100", "-b:a", "192k",
            "-flush_packets", "1",
            "-f", "mp3", "pipe:1"
        ]
        proc = subprocess.Popen(cmd, stdout=subprocess.PIPE)
        try:
            while True:
                chunk = proc.stdout.read(4096)
                if not chunk:
                    break
                yield chunk
        finally:
            proc.terminate()
            proc.wait()

    return Response(generate(), mimetype="audio/mpeg")


@app.route("/api/status")
def api_status():
    connected, saved = get_bt_devices()
    sonos_state = "STOPPED"
    active = [r for r in CFG.get("rooms", {}).values() if r.get("enabled")]
    for r in active:
        try:
            st = soco.SoCo(r["ip"]).get_current_transport_info().get("current_transport_state", "STOPPED")
            if st in ("PLAYING", "PAUSED_PLAYBACK", "TRANSITIONING"):
                sonos_state = st
                break
        except Exception:
            pass
    STATE["playing"] = sonos_state == "PLAYING"
    return jsonify({
        "version": APP_VERSION,
        "web_url": f"http://{CFG.get('hostname', BRIDGE_HOSTNAME)}.local" + (f":{TOMCAT_PORT}" if str(TOMCAT_PORT) != "80" else ""),
        "lan_url": f"http://{get_lan_ip()}" + (f":{TOMCAT_PORT}" if str(TOMCAT_PORT) != "80" else ""),
        "state": STATE,
        "sonos_state": sonos_state,
        "config": CFG,
        "device": connected,
        "saved_devices": saved,
    })
    
    
    
@app.route("/api/discover")
def api_discover():
    found = []
    zones = soco.discover(timeout=5, interface_addr=get_lan_ip()) or set()
    for z in sorted(zones, key=lambda s: s.player_name):
        found.append({
            "ip": z.ip_address,
            "name": z.player_name,
            "model": z.speaker_info.get("model_name", "Sonos"),
        })
    return jsonify({"speakers": found})



@app.route("/api/control", methods=["POST"])
def api_control():
    data = request.json or {}
    action = data.get("action")
    if action == "power":
        on = bool(data.get("enabled", True))
        if not on:
            apply_sonos_playback(False)
        configure_adapter(on)
    elif action == "disconnect":
        dev, _ = get_bt_devices()
        if dev:
            dbus.Interface(
                dbus.SystemBus().get_object("org.bluez", dev["path"]),
                "org.bluez.Device1",
            ).Disconnect()
    elif action == "forget_device":
        path = data.get("path")
        if path:
            bus = dbus.SystemBus()
            mac = ""
            try:
                dev_obj = bus.get_object("org.bluez", path)
                props = dbus.Interface(dev_obj, "org.freedesktop.DBus.Properties")
                mac = str(props.Get("org.bluez.Device1", "Address"))
                props.Set("org.bluez.Device1", "Trusted", dbus.Boolean(False))
                dbus.Interface(dev_obj, "org.bluez.Device1").Disconnect()
            except Exception:
                pass
            adapter_path = path.rsplit("/", 1)[0] if "/dev_" in path else ADAPTER_PATH
            try:
                adapter = dbus.Interface(
                    bus.get_object("org.bluez", adapter_path),
                    "org.bluez.Adapter1",
                )
                adapter.RemoveDevice(dbus.ObjectPath(path))
            except Exception as e:
                print("RemoveDevice D-Bus fallback:", e, flush=True)
                if mac:
                    subprocess.run(["bluetoothctl", "remove", mac], check=False)
    elif action == "toggle_guest":
        CFG["guest_pairing"] = bool(data.get("enabled", True))
        save_config()
        if STATE["powered"]:
            configure_adapter(True)
    elif action == "play_pause":
        active = [r for r in CFG.get("rooms", {}).values() if r.get("enabled")]
        if active:
            try:
                coord = soco.SoCo(active[0]["ip"]).group.coordinator
                st = coord.get_current_transport_info().get("current_transport_state", "STOPPED")
                if st == "PLAYING":
                    coord.pause()
                    STATE["playing"] = False
                else:
                    info = coord.get_current_track_info()
                    if "/bt.mp3" in info.get("uri", ""):
                        coord.play()
                        STATE["playing"] = True
                    else:
                        apply_sonos_playback(True)
            except Exception:
                apply_sonos_playback(True)
    elif action == "room":
        ip = data.get("ip")
        if ip in CFG["rooms"]:
            if "enabled" in data:
                CFG["rooms"][ip]["enabled"] = bool(data["enabled"])
            if "volume" in data:
                CFG["rooms"][ip]["volume"] = int(data["volume"])
                try:
                    soco.SoCo(ip).volume = CFG["rooms"][ip]["volume"]
                except Exception:
                    pass
            save_config()
    elif action == "save_setup":
        if "hostname" in data and data["hostname"].strip():
            CFG["hostname"] = data["hostname"].strip()
        if "web_hostname" in data and data["web_hostname"].strip():
            CFG["web_hostname"] = data["web_hostname"].strip()
        if "rooms" in data:
            CFG["rooms"] = data["rooms"]
        save_config()
        publish_mdns()
        if STATE["powered"]:
            configure_adapter(True)
        if STATE["playing"]:
            apply_sonos_playback(True)
    if STATE["playing"] and action == "room" and "enabled" in data:
        apply_sonos_playback(True)
    return jsonify({"status": "ok"})


if __name__ == "__main__":
    setup_pulseaudio()
    publish_mdns()
    threading.Thread(target=start_dbus_loop, daemon=True).start()
    threading.Thread(target=bt_watchdog_loop, daemon=True).start()
    app.run(host="0.0.0.0", port=STREAM_PORT, threaded=True)
