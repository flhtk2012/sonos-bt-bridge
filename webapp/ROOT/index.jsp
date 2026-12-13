<%@ page contentType="text/html;charset=UTF-8" language="java" isELIgnored="true" %>
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Sonos Speakers</title>
  <link rel="manifest" href="manifest.json" />
  <link rel="icon" type="image/svg+xml" href="icon.svg" />
  <link rel="apple-touch-icon" sizes="180x180" href="icon-180.png" />
  <meta name="theme-color" content="#0f172a" />
  <meta name="apple-mobile-web-app-capable" content="yes" />
  <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent" />
  <meta name="apple-mobile-web-app-title" content="Sonos BT" />
  <style>
    body { font-family: system-ui, sans-serif; background: #0f172a; color: #f8fafc; margin: 0; padding: 20px; }
    .wrap { max-width: 560px; margin: 0 auto; }
    nav { display: flex; gap: 12px; margin-bottom: 18px; }
    nav a { color: #94a3b8; text-decoration: none; padding: 9px 16px; border-radius: 8px; background: #1e293b; font-weight: 600; }
    nav a.active { background: #0284c7; color: #fff; }
    .card { background: #1e293b; border-radius: 14px; padding: 18px; margin-bottom: 16px; }
    .row { display: flex; justify-content: space-between; align-items: center; margin: 10px 0; gap: 8px; }
    .badge { padding: 4px 10px; border-radius: 999px; font-size: 0.82rem; font-weight: 600; }
    .on { background: #166534; color: #bbf7d0; }
    .paused { background: #854d0e; color: #fef08a; }
    .off { background: #334155; color: #cbd5e1; }
    input[type=range] { width: 100%; accent-color: #38bdf8; }
    button { background: #0284c7; color: #fff; border: none; padding: 8px 14px; border-radius: 8px; font-weight: 600; cursor: pointer; }
    button.playbtn { background: #16a34a; min-width: 96px; }
    button.pausebtn { background: #d97706; min-width: 96px; }
    button.save { background: #16a34a; width: 100%; margin-top: 10px; padding: 10px; }
    details { margin-top: 4px; }
    summary { cursor: pointer; color: #38bdf8; font-weight: 600; padding: 4px 0; }
    .ver { text-align: right; color: #64748b; font-size: 0.78rem; margin-top: 8px; }
  </style>
</head>
<body>
<div class="wrap">
  <nav>
    <a href="index.jsp" class="active">Sonos Speakers</a>
    <a href="setup.jsp">Bluetooth</a>
  </nav>

  <div id="audioWarnBanner" class="card" style="display:none;background:#78350f;border:1px solid #f59e0b;color:#fef3c7;font-size:0.88rem;">
    ⚠️ <strong>Media Audio Inactive:</strong> <span id="audioWarnText"></span>
  </div>


  <div class="card">
    <div class="row">
      <strong>Active Speakers &amp; Volume</strong>
      <div style="display:flex;align-items:center;gap:8px;">
        <span id="statusBadge" class="badge off">Idle</span>
        <button id="playPauseBtn" class="playbtn" onclick="apiPost({action:'play_pause'})">&#9654; Play</button>
      </div>
    </div>
    <div id="roomList" style="color:#94a3b8;font-size:0.9rem;">Loading speakers...</div>
  </div>

  <div class="card">
    <details id="discoverPanel">
      <summary>+ Add / Scan Speakers</summary>
      <div class="row" style="margin-top:12px;">
        <span style="color:#94a3b8;font-size:0.88rem;">Discover Sonos players on your network</span>
        <button id="scanBtn" onclick="scanSonos()">Scan Network</button>
      </div>
      <div id="scanResults"></div>
      <button id="saveScanBtn" class="save" style="display:none;" onclick="saveScannedRooms()">Save Selected Speakers</button>
    </details>
  </div>

  
  <div class="card">
    <details>
      <summary>Quick Access &amp; Phone Shortcut</summary>
      <div style="margin-top:10px;font-size:0.88rem;color:#cbd5e1;">
        <div class="row">
          <span>Local Address:</span>
          <a id="webUrlLink" href="#" style="color:#38bdf8;font-weight:600;text-decoration:none;">Loading...</a>
        </div>
        <div class="row">
          <span>Direct IP:</span>
          <a id="lanUrlLink" href="#" style="color:#94a3b8;text-decoration:none;">Loading...</a>
        </div>
        <div style="display:flex;gap:8px;margin-top:8px;">
          <button type="button" onclick="copyBridgeUrl()" style="flex:1;">Copy Link</button>
        </div>
        <div id="copyMsg" style="color:#4ade80;font-size:0.8rem;margin-top:6px;display:none;">Link copied!</div>
        <div style="color:#94a3b8;font-size:0.78rem;margin-top:8px;">Tip: Open on your phone and tap <strong>Add to Home Screen</strong> for a full-screen <strong>Sonos BT</strong> app icon.</div>
      </div>
    </details>
  </div>

  <div class="ver" id="verLabel"></div>
</div>

<script>
const API = `${window.location.protocol}//${window.location.hostname}:8095/api`;
let savedRooms = {};
let discoveredRooms = [];

async function apiPost(payload) {
  await fetch(`${API}/control`, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify(payload)
  });
  refresh();
}

function renderActiveRooms(rooms) {
  const keys = Object.keys(rooms || {});
  const el = document.getElementById('roomList');
  if (!keys.length) {
    el.innerHTML = 'No speakers configured yet. Expand <b>+ Add / Scan Speakers</b> below.';
    document.getElementById('discoverPanel').open = true;
    return;
  }
  el.innerHTML = keys.map(ip => {
    const r = rooms[ip];
    return `
      <div style="margin-top:14px;border-top:1px solid #334155;padding-top:12px;">
        <div class="row">
          <label><input type="checkbox" ${r.enabled ? 'checked' : ''} onchange="apiPost({action:'room',ip:'${ip}',enabled:this.checked})" /> <b>${r.name}</b></label>
          <span id="vol_${ip}">${r.volume}%</span>
        </div>
        <input type="range" min="0" max="100" value="${r.volume}"
          oninput="document.getElementById('vol_${ip}').innerText=this.value+'%'"
          onchange="apiPost({action:'room',ip:'${ip}',volume:this.value})" />
      </div>`;
  }).join('');
}

async function scanSonos() {
  const btn = document.getElementById('scanBtn');
  btn.innerText = 'Scanning...';
  const res = await fetch(`${API}/discover`);
  const d = await res.json();
  const wl = document.getElementById('webUrlLink');
  const ll = document.getElementById('lanUrlLink');
  if (wl) {
    const u = d.web_url || `${window.location.protocol}//${window.location.host}`;
    wl.href = u; wl.innerText = u;
  }
  if (ll) {
    const lu = d.lan_url || `${window.location.protocol}//${window.location.host}`;
    ll.href = lu; ll.innerText = lu;
  }

  const wb = document.getElementById('audioWarnBanner');
  const wt = document.getElementById('audioWarnText');
  if (wb && wt) {
    if (d.device && d.device.connected && d.device.audio_ready === false) {
      wt.innerText = `${d.device.name} is connected without Media Audio. On your phone's Bluetooth settings for this bridge, turn Audio (Media) ON and Calls (Phone) OFF.`;
      wb.style.display = 'block';
    } else {
      wb.style.display = 'none';
    }
  }

  discoveredRooms = d.speakers || [];
  const box = document.getElementById('scanResults');
  if (!discoveredRooms.length) {
    box.innerHTML = '<div style="color:#94a3b8;margin-top:8px;">No Sonos speakers found.</div>';
  } else {
    box.innerHTML = discoveredRooms.map(s => {
      const prev = savedRooms[s.ip];
      const chk = prev ? prev.enabled : true;
      return `<div class="row" style="border-top:1px solid #334155;padding-top:8px;">
        <label><input type="checkbox" class="scanChk" data-ip="${s.ip}" data-name="${s.name}" ${chk ? 'checked' : ''} /> <b>${s.name}</b></label>
        <span style="color:#64748b;font-size:0.82rem;">${s.model}</span>
      </div>`;
    }).join('');
    document.getElementById('saveScanBtn').style.display = 'block';
  }
  btn.innerText = 'Scan Network';
}

async function saveScannedRooms() {
  const updated = {};
  document.querySelectorAll('.scanChk').forEach(chk => {
    const ip = chk.dataset.ip;
    const prev = savedRooms[ip] || { volume: 35 };
    updated[ip] = { ip: ip, name: chk.dataset.name, enabled: chk.checked, volume: prev.volume };
  });
  await apiPost({ action: 'save_setup', rooms: updated });
  document.getElementById('discoverPanel').open = false;
}

async function refresh() {
  const res = await fetch(`${API}/status`);
  const d = await res.json();
  if (d.version) {
    const v = d.version.startsWith('v') ? d.version : `v${d.version}`;
    document.getElementById('verLabel').innerText = `Version ${v}`;
  }
  savedRooms = d.config.rooms || {};
  const badge = document.getElementById('statusBadge');
  const ppBtn = document.getElementById('playPauseBtn');
  const st = d.sonos_state || (d.state.playing ? 'PLAYING' : 'STOPPED');
  if (st === 'PLAYING') {
    badge.className = 'badge on';
    badge.innerText = d.device ? `Playing: ${d.device.name}` : 'Playing';
    ppBtn.className = 'pausebtn';
    ppBtn.innerHTML = '&#10074;&#10074; Pause';
  } else if (st === 'PAUSED_PLAYBACK') {
    badge.className = 'badge paused';
    badge.innerText = 'Paused';
    ppBtn.className = 'playbtn';
    ppBtn.innerHTML = '&#9654; Play';
  } else {
    badge.className = 'badge off';
    badge.innerText = 'Idle';
    ppBtn.className = 'playbtn';
    ppBtn.innerHTML = '&#9654; Play';
  }
  if (!document.querySelector('input[type=range]:active')) {
    renderActiveRooms(savedRooms);
  }
}

function copyBridgeUrl() {
  const wl = document.getElementById('webUrlLink');
  if (!wl) return;
  navigator.clipboard?.writeText(wl.innerText);
  const m = document.getElementById('copyMsg');
  if (m) { m.style.display = 'block'; setTimeout(() => m.style.display = 'none', 2000); }
}

refresh();
setInterval(refresh, 3000);
</script>
</body>
</html>
