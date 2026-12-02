import os, sys, json, time, signal, socket, threading, subprocess

os.environ["DBUS_SYSTEM_BUS_ADDRESS"] = "unix:path=/run/dbus/system_bus_socket"
os.environ["PULSE_RUNTIME_PATH"] = "/var/run/pulse"

import dbus, dbus.service, dbus.mainloop.glib
from gi.repository import GLib
from flask import Flask, jsonify, request, Response
import soco

CONFIG_PATH = "/data/config/settings.json"

BRIDGE_HOSTNAME = os.getenv("BRIDGE_HOSTNAME", "sonos-bridge")
BT_ADAPTER = os.getenv("BT_ADAPTER", "hci0")
ADAPTER_PATH = f"/org/bluez/{BT_ADAPTER}"
STREAM_PORT = int(os.getenv("STREAM_PORT", "8095"))
TOMCAT_PORT = int(os.getenv("TOMCAT_PORT", "8088"))
DEFAULT_IP = os.getenv("SONOS_DEFAULT_IP", "")
DEFAULT_NAME = os.getenv("SONOS_DEFAULT_NAME", "Default Sonos")
DEFAULT_VOL = int(os.getenv("DEFAULT_VOLUME", "35"))
BOOT_POWER = os.getenv("BT_BOOT_POWER", "false").lower() == "true"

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
            "sink_properties=device.description=SonosVirtualSink"
        ], check=False)
    subprocess.run(["pactl", "set-default-sink", "SonosVirtualSink"], check=False)
    mods = subprocess.run(["pactl", "list", "short", "modules"], capture_output=True, text=True).stdout
    if "module-bluetooth-discover" not in mods:
        subprocess.run(["pactl", "load-module", "module-bluetooth-discover"], check=False)


def load_config():
    if os.path.exists(CONFIG_PATH):
        try:
            with open(CONFIG_PATH, "r") as f:
                return json.load(f)
        except Exception:
            pass
    rooms = {}
    if DEFAULT_IP:
        rooms[DEFAULT_IP] = {
            "name": DEFAULT_NAME,
            "ip": DEFAULT_IP,
            "enabled": True,
            "volume": DEFAULT_VOL,
        }
    cfg = {"hostname": BRIDGE_HOSTNAME, "guest_pairing": True, "rooms": rooms}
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
        if not CFG.get("guest_pairing", True):
            raise dbus.exceptions.DBusException(
                "org.bluez.Error.Rejected", "Guest pairing disabled"
            )
        props = dbus.Interface(
            dbus.SystemBus().get_object("org.bluez", device),
            "org.freedesktop.DBus.Properties",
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
            connected = info
    return connected, saved


def apply_sonos_playback(start=True):
    rooms = CFG.get("rooms", {})
    active = [r for r in rooms.values() if r.get("enabled")]
    if not active or not start:
        for r in rooms.values():
            try:
                soco.SoCo(r["ip"]).stop()
            except Exception:
                pass
        STATE["playing"] = False
        return
    lan_ip = get_lan_ip(active[0]["ip"])
    coord = soco.SoCo(active[0]["ip"]).group.coordinator
    for r in active:
        spk = soco.SoCo(r["ip"])
        if spk.ip_address != coord.ip_address:
            try:
                spk.join(coord)
            except Exception:
                pass
        spk.mute = False
        spk.volume = int(r.get("volume", DEFAULT_VOL))
    coord.play_uri(
        f"x-rincon-mp3radio://{lan_ip}:{STREAM_PORT}/bt.mp3",
        title=CFG.get("hostname", BRIDGE_HOSTNAME),
    )
    STATE["playing"] = True


def on_bt_properties_changed(interface, changed, invalidated, path=None):
    if interface != "org.bluez.Device1" or "Connected" not in changed:
        return
    is_conn = bool(changed["Connected"])
    try:
        connected, _ = get_bt_devices()
        if is_conn and connected and not STATE["playing"]:
            apply_sonos_playback(True)
        elif not is_conn and not connected and STATE["playing"]:
            apply_sonos_playback(False)
    except Exception as e:
        print("D-Bus event handler error:", e, flush=True)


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
    mainloop = GLib.MainLoop()
    mainloop.run()


app = Flask(__name__)


@app.after_request
def add_cors(resp):
    resp.headers["Access-Control-Allow-Origin"] = "*"
    resp.headers["Access-Control-Allow-Headers"] = "Content-Type"
    return resp


@app.route("/api/health")
def api_health():
    return jsonify({"status": "ok"})


@app.route("/bt.mp3")
def stream_mp3():
    def generate():
        cmd = [
            "ffmpeg", "-loglevel", "error", "-f", "pulse",
            "-i", "SonosVirtualSink.monitor",
            "-ac", "2", "-ar", "44100", "-b:a", "192k", "-f", "mp3", "pipe:1",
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

    return Response(
        generate(),
        mimetype="audio/mpeg",
        headers={"Cache-Control": "no-cache"},
    )


@app.route("/api/status")
def api_status():
    try:
        ap = dbus.Interface(
            dbus.SystemBus().get_object("org.bluez", ADAPTER_PATH),
            "org.freedesktop.DBus.Properties",
        )
        STATE["powered"] = bool(ap.Get("org.bluez.Adapter1", "Powered"))
    except Exception:
        STATE["powered"] = False
    connected, saved = get_bt_devices()
    first_ip = next(iter(CFG.get("rooms", {})), "8.8.8.8")
    lan_ip = get_lan_ip(first_ip)
    return jsonify({
        "device": connected,
        "saved_devices": saved,
        "config": CFG,
        "state": STATE,
        "adapter": BT_ADAPTER,
        "lan_ip": lan_ip,
        "mdns_url": f"http://{CFG.get('hostname', BRIDGE_HOSTNAME)}.local:{TOMCAT_PORT}/",
        "ip_url": f"http://{lan_ip}:{TOMCAT_PORT}/",
    })
@app.route("/api/discover")
def api_discover():
    found = []
    zones = soco.discover(timeout=4) or set()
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
            adapter = dbus.Interface(
                dbus.SystemBus().get_object("org.bluez", ADAPTER_PATH),
                "org.bluez.Adapter1",
            )
            adapter.RemoveDevice(dbus.ObjectPath(path))
    elif action == "toggle_guest":
        CFG["guest_pairing"] = bool(data.get("enabled", True))
        save_config()
        if STATE["powered"]:
            configure_adapter(True)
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
        if "rooms" in data:
            CFG["rooms"] = data["rooms"]
        save_config()
        if STATE["powered"]:
            configure_adapter(True)
        if STATE["playing"]:
            apply_sonos_playback(True)
    if STATE["playing"] and action == "room":
        apply_sonos_playback(True)
    return jsonify({"status": "ok"})


@app.route("/api/config", methods=["POST"])
def api_config():
    data = request.json or {}
    if "hostname" in data and data["hostname"].strip():
        CFG["hostname"] = data["hostname"].strip()
    if "rooms" in data:
        CFG["rooms"] = data["rooms"]
    save_config()
    
    if STATE["powered"]:
        configure_adapter(True)
    if STATE["playing"]:
        apply_sonos_playback(True)
    return jsonify({"status": "ok"})


if __name__ == "__main__":
    setup_pulseaudio()
    threading.Thread(target=start_dbus_loop, daemon=True).start()
    app.run(host="0.0.0.0", port=STREAM_PORT, threaded=True)