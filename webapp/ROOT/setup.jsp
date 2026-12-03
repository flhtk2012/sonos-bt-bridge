<%@ page contentType="text/html;charset=UTF-8" language="java" isELIgnored="true" %>
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Bluetooth Controls</title>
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
  </style>
</head>
<body>
<div class="wrap">
  <nav>
    <a href="index.jsp">Sonos Speakers</a>
    <a href="setup.jsp" class="active">Bluetooth</a>
  </nav>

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
    <strong>Saved Phones</strong>
    <div id="savedList" style="margin-top:10px;color:#94a3b8;font-size:0.9rem;">Loading saved phones...</div>
  </div>
</div>

<script>
const API = `${window.location.protocol}//${window.location.hostname}:8095/api`;
let namesLoaded = false;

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

function renderSavedDevices(devs) {
  const el = document.getElementById('savedList');
  if (!devs || !devs.length) {
    el.innerText = 'No saved phones yet.';
    return;
  }
  el.innerHTML = devs.map(dv => `
    <div class="row" style="border-bottom:1px solid #334155;padding:8px 0;">
      <span><b>${dv.name}</b></span>
      <button class="danger" onclick="apiPost({action:'forget_device',path:'${dv.path}'})">Forget</button>
    </div>
  `).join('');
}

async function refresh() {
  const res = await fetch(`${API}/status`);
  const d = await res.json();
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
refresh();
setInterval(refresh, 3000);
</script>
</body>
</html>
