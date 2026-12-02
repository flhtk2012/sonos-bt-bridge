<%@ page contentType="text/html;charset=UTF-8" language="java" isELIgnored="true" %>
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>SonosNetStreamer Setup</title>
  <style>
    body { font-family: system-ui, sans-serif; background: #0f172a; color: #f8fafc; margin: 0; padding: 20px; }
    .wrap { max-width: 560px; margin: 0 auto; }
    nav { display: flex; gap: 12px; margin-bottom: 18px; }
    nav a { color: #94a3b8; text-decoration: none; padding: 8px 14px; border-radius: 8px; background: #1e293b; font-weight: 600; }
    nav a.active { background: #0284c7; color: #fff; }
    .card { background: #1e293b; border-radius: 14px; padding: 18px; margin-bottom: 16px; }
    .row { display: flex; justify-content: space-between; align-items: center; margin: 10px 0; }
    input[type=text] { background: #0f172a; color: #fff; border: 1px solid #334155; padding: 8px 12px; border-radius: 8px; width: 60%; }
    button { background: #0284c7; color: #fff; border: none; padding: 8px 14px; border-radius: 8px; font-weight: 600; cursor: pointer; }
    button.save { background: #16a34a; width: 100%; margin-top: 12px; padding: 10px; }
    button.danger { background: #ef4444; padding: 6px 10px; font-size: 0.8rem; }
  </style>
</head>
<body>
<div class="wrap">
  <nav>
    <a href="index.jsp">User Controls</a>
    <a href="setup.jsp" class="active">House &amp; Sonos Setup</a>
  </nav>

  <div class="card">
    <strong>Bridge Identity &amp; LAN Access</strong>
    <div class="row" style="margin-top:12px;">
      <span>Bluetooth &amp; mDNS Name</span>
      <input type="text" id="hostInput" placeholder="sonos-bridge" />
    </div>
    <div style="font-size:0.85rem;color:#94a3b8;margin-top:8px;">
      mDNS URL: <b id="mdnsUrl" style="color:#38bdf8;">...</b><br/>
      Direct IP URL: <b id="ipUrl" style="color:#38bdf8;">...</b>
    </div>
  </div>

  <div class="card">
    <div class="row">
      <strong>Sonos Speakers on This Subnet</strong>
      <button onclick="scanSonos()" id="scanBtn">Scan Network</button>
    </div>
    <div id="foundList" style="margin-top:12px;color:#cbd5e1;">Loading saved speakers...</div>
    <button class="save" onclick="saveSetup()">Save House Configuration</button>
  </div>

  <div class="card">
    <strong>Saved Bluetooth Phones</strong>
    <div id="savedDevices" style="margin-top:10px;color:#94a3b8;">Loading paired devices...</div>
  </div>
</div>

<script>
const STREAM_PORT = "<%= System.getenv("STREAM_PORT") != null ? System.getenv("STREAM_PORT") : "8095" %>";
const DEFAULT_VOL = parseInt("<%= System.getenv("DEFAULT_VOLUME") != null ? System.getenv("DEFAULT_VOLUME") : "35" %>", 10);
const API = `http://${window.location.hostname}:${STREAM_PORT}/api`;
let currentRooms = {};

async function loadInitial() {
  const res = await fetch(`${API}/status`);
  const d = await res.json();
  document.getElementById('hostInput').value = d.config.hostname || 'sonos-bridge';
  document.getElementById('mdnsUrl').innerText = d.mdns_url;
  document.getElementById('ipUrl').innerText = d.ip_url;
  currentRooms = d.config.rooms || {};
  renderRooms(Object.values(currentRooms));
  renderDevices(d.saved_devices || []);
}

function renderRooms(speakers) {
  const el = document.getElementById('foundList');
  if (!Array.isArray(speakers) || speakers.length === 0) {
    el.innerHTML = 'No Sonos speakers found yet. Click <b>Scan Network</b>.';
    return;
  }
  const hasAnySaved = Object.keys(currentRooms).length > 0;
  el.innerHTML = speakers.map(s => {
    // If only 1 speaker exists on this network and nothing was saved yet, default it to enabled
    const defaultEnabled = (!hasAnySaved && speakers.length === 1);
    const saved = currentRooms[s.ip] || { enabled: defaultEnabled, volume: DEFAULT_VOL };
    return `
      <div class="row" style="border-bottom:1px solid #334155;padding:8px 0;">
        <label>
          <input type="checkbox" class="spkChk" data-ip="${s.ip}" data-name="${s.name}" ${saved.enabled ? 'checked' : ''} />
          <b>${s.name}</b>
        </label>
        <span style="color:#94a3b8;font-size:0.85rem;">${s.ip}</span>
      </div>`;
  }).join('');
}

function renderDevices(devs) {
  const el = document.getElementById('savedDevices');
  if (!Array.isArray(devs) || devs.length === 0) {
    el.innerHTML = 'No paired devices stored yet.';
    return;
  }
  el.innerHTML = devs.map(dv => `
    <div class="row" style="border-bottom:1px solid #334155;padding:8px 0;">
      <span><b>${dv.name}</b> <span style="color:#64748b;font-size:0.8rem;">(${dv.mac})</span></span>
      <button class="danger" onclick="forgetDevice('${dv.path}')">Forget</button>
    </div>
  `).join('');
}

async function forgetDevice(path) {
  await fetch(`${API}/control`, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({ action: 'forget_device', path: path })
  });
  loadInitial();
}

async function scanSonos() {
  const btn = document.getElementById('scanBtn');
  btn.innerText = 'Scanning...';
  const res = await fetch(`${API}/discover`);
  const d = await res.json();
  renderRooms(d.speakers || []);
  btn.innerText = 'Scan Network';
}

async function saveSetup() {
  const updated = {};
  document.querySelectorAll('.spkChk').forEach(chk => {
    const ip = chk.dataset.ip;
    const prev = currentRooms[ip] || { volume: DEFAULT_VOL };
    updated[ip] = { ip: ip, name: chk.dataset.name, enabled: chk.checked, volume: prev.volume };
  });
  await fetch(`${API}/control`, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({ action: 'save_setup', hostname: document.getElementById('hostInput').value, rooms: updated })
  });
  alert('Saved! Speaker configuration persisted.');
  loadInitial();
}
loadInitial();
</script>
</body>
</html>
