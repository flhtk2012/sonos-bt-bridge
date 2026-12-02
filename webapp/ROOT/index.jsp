<%@ page contentType="text/html;charset=UTF-8" language="java" isELIgnored="true" %>
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>SonosNetStreamer Controls</title>
  <style>
    body { font-family: system-ui, sans-serif; background: #0f172a; color: #f8fafc; margin: 0; padding: 20px; }
    .wrap { max-width: 560px; margin: 0 auto; }
    nav { display: flex; gap: 12px; margin-bottom: 18px; }
    nav a { color: #94a3b8; text-decoration: none; padding: 8px 14px; border-radius: 8px; background: #1e293b; font-weight: 600; }
    nav a.active { background: #0284c7; color: #fff; }
    .card { background: #1e293b; border-radius: 14px; padding: 18px; margin-bottom: 16px; box-shadow: 0 4px 14px rgba(0,0,0,0.3); }
    .row { display: flex; justify-content: space-between; align-items: center; margin: 10px 0; }
    button { background: #ef4444; color: #fff; border: none; padding: 8px 14px; border-radius: 8px; font-weight: 600; cursor: pointer; }
    input[type=range] { width: 100%; accent-color: #38bdf8; }
    .badge { padding: 4px 10px; border-radius: 999px; font-size: 0.8rem; font-weight: 600; background: #334155; }
    .badge.on { background: #16a34a; }
    .badge.off { background: #64748b; }
  </style>
</head>
<body>
<div class="wrap">
  <nav>
    <a href="index.jsp" class="active">User Controls</a>
    <a href="setup.jsp">House &amp; Sonos Setup</a>
  </nav>

  <div class="card">
    <div class="row" style="border-bottom:1px solid #334155;padding-bottom:12px;">
      <span><strong>Bluetooth Radio Power</strong></span>
      <input type="checkbox" id="powerChk" onchange="cmd({action:'power',enabled:this.checked})" />
    </div>
    <div class="row">
      <strong>Status</strong>
      <span id="btBadge" class="badge off">Radio Off</span>
    </div>
    <div class="row">
      <span id="btDetail" style="color:#cbd5e1;font-size:0.9rem;">Turn Bluetooth Radio Power ON to begin</span>
      <button id="kickBtn" onclick="cmd({action:'disconnect'})" style="display:none;">Disconnect</button>
    </div>
    <div class="row" style="margin-top:14px;border-top:1px solid #334155;padding-top:12px;">
      <span>Allow Guest Pairing</span>
      <input type="checkbox" id="guestChk" onchange="cmd({action:'toggle_guest',enabled:this.checked})" />
    </div>
  </div>

  <div class="card">
    <strong>Sonos Speakers</strong>
    <div id="roomsList" style="margin-top:12px;color:#94a3b8;">Loading speakers...</div>
  </div>
</div>

<script>
const STREAM_PORT = "<%= System.getenv("STREAM_PORT") != null ? System.getenv("STREAM_PORT") : "8095" %>";
const API = `http://${window.location.hostname}:${STREAM_PORT}/api`;

async function cmd(payload) {
  await fetch(`${API}/control`, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify(payload)
  });
  refresh();
}

async function refresh() {
  try {
    const res = await fetch(`${API}/status`);
    const d = await res.json();
    const pwr = d.state.powered;
    document.getElementById('powerChk').checked = pwr;
    document.getElementById('guestChk').checked = d.config.guest_pairing;

    const badge = document.getElementById('btBadge');
    const detail = document.getElementById('btDetail');
    const kick = document.getElementById('kickBtn');

    if (!pwr) {
      badge.innerText = 'Radio Off';
      badge.className = 'badge off';
      detail.innerHTML = `Turn Bluetooth Radio Power ON to broadcast <b>${d.config.hostname}</b>`;
      kick.style.display = 'none';
    } else if (d.device) {
      badge.innerText = 'Connected';
      badge.className = 'badge on';
      detail.innerText = `${d.device.name} (${d.device.mac})`;
      kick.style.display = 'inline-block';
    } else {
      badge.innerText = 'Discoverable';
      badge.className = 'badge';
      detail.innerHTML = `Pair any phone to <b>${d.config.hostname}</b>`;
      kick.style.display = 'none';
    }

    const speakers = Object.values(d.config.rooms || {});
    const container = document.getElementById('roomsList');
    if (speakers.length === 0) {
      container.innerHTML = 'No Sonos speakers configured yet. Open <a href="setup.jsp" style="color:#38bdf8;">House &amp; Sonos Setup</a> to scan.';
      return;
    }

    container.innerHTML = speakers.map(s => {
      const safeId = s.ip.replace(/\./g, '_');
      return `
        <div style="margin-top:14px;">
          <div class="row">
            <label>
              <input type="checkbox" ${s.enabled ? 'checked' : ''} onchange="cmd({action:'room',ip:'${s.ip}',enabled:this.checked})" />
              <b>${s.name}</b> <span style="color:#64748b;font-size:0.8rem;">(${s.ip})</span>
            </label>
            <span id="vol_${safeId}">${s.volume}%</span>
          </div>
          <input type="range" min="0" max="80" value="${s.volume}"
            oninput="document.getElementById('vol_${safeId}').innerText=this.value+'%'"
            onchange="cmd({action:'room',ip:'${s.ip}',volume:this.value})" />
        </div>
      `;
    }).join('');
  } catch (e) {}
}
refresh();
setInterval(refresh, 3000);
</script>
</body>
</html>
