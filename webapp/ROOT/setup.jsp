<%@ page contentType="text/html;charset=UTF-8" language="java" isELIgnored="true" %>
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Bluetooth Controls</title>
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
    .row { display: flex; justify-content: space-between; align-items: center; margin: 10px 0; }
    .badge { padding: 4px 10px; border-radius: 999px; font-size: 0.82rem; font-weight: 600; }
    .on { background: #166534; color: #bbf7d0; }
    .off { background: #334155; color: #cbd5e1; }
    input[type=text] { background: #0f172a; color: #fff; border: 1px solid #334155; padding: 8px 12px; border-radius: 8px; width: 55%; }
    button { background: #0284c7; color: #fff; border: none; padding: 8px 14px; border-radius: 8px; font-weight: 600; cursor: pointer; }
    button.save { background: #16a34a; width: 100%; margin-top: 10px; padding: 10px; }
    button.danger { background: #ef4444; padding: 6px 10px; font-size: 0.82rem; }
    button.danger:disabled { background: #475569; color: #94a3b8; cursor: not-allowed; }
    .phone-grid { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 8px; margin-top: 10px; }
    .phone-chip { display: flex; align-items: center; background: #0f172a; border: 1px solid #334155; border-radius: 8px; padding: 7px 8px; font-size: 0.82rem; gap: 6px; cursor: pointer; }
    .phone-chip input[type=checkbox] { accent-color: #ef4444; flex-shrink: 0; margin: 0; }
    .phone-chip span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-weight: 600; }
    .ver { text-align: right; color: #64748b; font-size: 0.78rem; margin-top: 8px; }
  </style>
</head>
<body>
<div class="wrap">
  <nav>
    <a href="index.jsp">Sonos Speakers</a>
    <a href="setup.jsp" class="active">Bluetooth</a>
  </nav>

  <div id="audioWarnBanner" class="card" style="display:none;background:#78350f;border:1px solid #f59e0b;color:#fef3c7;font-size:0.88rem;">
    ⚠️ <strong>Media Audio Inactive:</strong> <span id="audioWarnText"></span>
  </div>


  <div class="card">
    <div class="row">
      <strong>Bluetooth Radio</strong>
      <span id="btBadge" class="badge off">Radio Off</span>
    </div>
    <div class="row">
      <span>Bluetooth Radio Power</span>
      <input type="checkbox" id="powerToggle" onchange="apiPost({action:'power',enabled:this.checked})" />
    </div>
    <div class="row">
      <span>Guest Pairing Mode</span>
      <input type="checkbox" id="guestToggle" onchange="apiPost({action:'toggle_guest',enabled:this.checked})" />
    </div>
    <div class="row" id="activeRow" style="display:none;border-top:1px solid #334155;padding-top:10px;">
      <span id="activeName">Connected</span>
      <button class="danger" onclick="apiPost({action:'disconnect'})">Disconnect</button>
    </div>
  </div>

  <div class="card">
    <strong>Device &amp; Web Names</strong>
    <div class="row" style="margin-top:12px;">
      <span>Bluetooth Name</span>
      <input type="text" id="hostInput" placeholder="sonos-bridge" />
    </div>
    <div class="row">
      <span>Web mDNS Name (.local)</span>
      <input type="text" id="webHostInput" placeholder="sonos" />
    </div>
    <button class="save" onclick="saveNames()">Save Names</button>
  </div>

  <div class="card">
    <div class="row" style="margin-top:0;">
      <strong>Saved Phones</strong>
      <button id="forgetBtn" class="danger" disabled onclick="forgetSelected()">Forget Selected</button>
    </div>
    <div id="savedList" style="margin-top:8px;color:#94a3b8;font-size:0.9rem;">Loading saved phones...</div>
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
let namesLoaded = false;
const selectedPaths = new Set();

async function apiPost(payload) {
  await fetch(`${API}/control`, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify(payload)
  });
  refresh();
}

async function saveNames() {
  await apiPost({
    action: 'save_setup',
    hostname: document.getElementById('hostInput').value,
    web_hostname: document.getElementById('webHostInput').value
  });
  alert('Saved! Bluetooth and .local names updated.');
}

function toggleSelect(path, checked) {
  if (checked) {
    selectedPaths.add(path);
  } else {
    selectedPaths.delete(path);
  }
  updateForgetBtn();
}

let radioPowered = false;
function updateForgetBtn() {
  const btn = document.getElementById('forgetBtn');
  const count = selectedPaths.size;
  if (!radioPowered) {
    btn.disabled = true;
    btn.innerText = 'Turn Radio ON to Forget';
    return;
  }
  btn.disabled = count === 0;
  btn.innerText = count > 0 ? `Forget Selected (${count})` : 'Forget Selected';
}

async function forgetSelected() {
  const paths = Array.from(selectedPaths);
  for (const path of paths) {
    await fetch(`${API}/control`, {
      method: 'POST',
      headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({ action: 'forget_device', path })
    });
    selectedPaths.delete(path);
  }
  updateForgetBtn();
  refresh();
}

function renderSavedDevices(devs) {
  const el = document.getElementById('savedList');
  const validPaths = new Set((devs || []).map(dv => dv.path));
  for (const p of Array.from(selectedPaths)) {
    if (!validPaths.has(p)) selectedPaths.delete(p);
  }
  updateForgetBtn();
  if (!devs || !devs.length) {
    el.className = '';
    el.innerText = 'No saved phones yet.';
    return;
  }
  el.className = 'phone-grid';
  el.innerHTML = devs.map(dv => `
    <label class="phone-chip" title="${dv.name}">
      <input type="checkbox" ${selectedPaths.has(dv.path) ? 'checked' : ''} onchange="toggleSelect('${dv.path}', this.checked)" />
      <span>${dv.name}</span>
    </label>
  `).join('');
}

async function refresh() {
  const res = await fetch(`${API}/status`);
  const d = await res.json(); radioPowered = !!(d.state && d.state.powered); updateForgetBtn();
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

  if (d.version) {
    const v = d.version.startsWith('v') ? d.version : `v${d.version}`;
    document.getElementById('verLabel').innerText = `Version ${v}`;
  }
  document.getElementById('powerToggle').checked = d.state.powered;
  document.getElementById('guestToggle').checked = d.config.guest_pairing;
  if (!namesLoaded) {
    document.getElementById('hostInput').value = d.config.hostname || 'sonos-bridge';
    document.getElementById('webHostInput').value = d.config.web_hostname || 'sonos';
    namesLoaded = true;
  }
  const badge = document.getElementById('btBadge');
  const activeRow = document.getElementById('activeRow');
  if (d.device) {
    badge.className = 'badge on';
    badge.innerText = `Connected: ${d.device.name}`;
    activeRow.style.display = 'flex';
    document.getElementById('activeName').innerText = d.device.name;
  } else if (d.state.powered) {
    badge.className = 'badge on';
    badge.innerText = 'Ready to Pair';
    activeRow.style.display = 'none';
  } else {
    badge.className = 'badge off';
    badge.innerText = 'Radio Off';
    activeRow.style.display = 'none';
  }
  renderSavedDevices(d.saved_devices);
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
