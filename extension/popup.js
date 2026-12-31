const el = id => document.getElementById(id);

let activeUrl = null;
let activeHost = "";

function baseUrl() {
  const p = Number(el("portInput").value) || 8080;
  return `http://127.0.0.1:${p}`;
}

function showMsg(ok, text) {
  const m = el("msg");
  m.className = ok ? "msg" : "msg err";
  m.textContent = text;
}

async function refreshStatus() {
  const pill = el("statusPill");
  const meta = el("statusMeta");
  try {
    const r = await fetch(`${baseUrl()}/api/status`);
    const st = await r.json();
    pill.textContent = "online";
    pill.className = "pill online";
    const caLabel = st.ca_cert_trusted ? "CA confiado" : (st.ca_cert_generated ? "CA pendente" : "CA ausente");
    meta.textContent = `${st.captured_count} capturas · ${st.workers} workers · ${caLabel}`;
  } catch (_) {
    pill.textContent = "offline";
    pill.className = "pill offline";
    meta.textContent = "Inicie blood_proxy.exe para conectar.";
  }
}

async function loadActiveTab() {
  try {
    const tabs = await chrome.tabs.query({ active: true, currentWindow: true });
    if (tabs.length && tabs[0].url) {
      activeUrl = new URL(tabs[0].url);
      activeHost = activeUrl.hostname || "";
      el("activeHost").textContent = activeHost || tabs[0].url;
    }
  } catch (_) {
    el("activeHost").textContent = "(sem acesso a aba)";
  }
}

el("portInput").addEventListener("change", refreshStatus);

el("btnOpenPortal").addEventListener("click", () => {
  chrome.tabs.create({ url: `${baseUrl()}/` });
});

el("btnFilterPortal").addEventListener("click", () => {
  if (!activeHost) {
    showMsg(false, "Nenhum host ativo.");
    return;
  }
  chrome.tabs.create({ url: `${baseUrl()}/#traffic?host=${encodeURIComponent(activeHost)}` });
});

el("btnCopyMitm").addEventListener("click", async () => {
  if (!activeHost) {
    showMsg(false, "Nenhum host ativo.");
    return;
  }
  const expr = `~d ${activeHost}`;
  try {
    await navigator.clipboard.writeText(expr);
    showMsg(true, `Copiado: ${expr}`);
  } catch (_) {
    showMsg(true, expr);
  }
});

el("btnSendTab").addEventListener("click", async () => {
  if (!activeUrl || !activeHost) {
    showMsg(false, "Aba sem URL HTTP/HTTPS valida.");
    return;
  }
  const port = activeUrl.port ? Number(activeUrl.port) : (activeUrl.protocol === "https:" ? 443 : 80);
  const target = (activeUrl.pathname || "/") + (activeUrl.search || "");
  const rawReq = `GET ${activeUrl.href} HTTP/1.1\r\nHost: ${activeHost}\r\nUser-Agent: blood_proxy-extension/0.1\r\n\r\n`;
  const payload = {
    method: "GET",
    host: activeHost,
    port,
    target,
    status: 0,
    req_bytes: rawReq.length,
    resp_bytes: 0,
    is_binary: false,
    decoded_chunked: false,
    raw_request: rawReq,
    raw_response: "Registrado manualmente pela extensao blood_proxy Companion.",
  };
  try {
    const r = await fetch(`${baseUrl()}/api/ingest`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    const j = await r.json();
    showMsg(j.ok, j.ok ? `Enviado ao historico (#${j.id})` : j.message);
    refreshStatus();
  } catch (_) {
    showMsg(false, "Portal offline.");
  }
});

el("btnDecode").addEventListener("click", () => {
  const op = el("op").value;
  const v = el("decIn").value;
  let out = "";
  try {
    if (op === "b64e") out = btoa(unescape(encodeURIComponent(v)));
    else if (op === "b64d") out = decodeURIComponent(escape(atob(v.trim())));
    else if (op === "hexe") out = Array.from(new TextEncoder().encode(v)).map(b => b.toString(16).padStart(2, "0")).join("");
    else if (op === "hexd") {
      const h = v.trim();
      const bs = new Uint8Array(h.length / 2);
      for (let i = 0; i < bs.length; i++) bs[i] = parseInt(h.slice(i * 2, i * 2 + 2), 16);
      out = new TextDecoder().decode(bs);
    } else if (op === "urle") out = encodeURIComponent(v);
    else if (op === "urld") out = decodeURIComponent(v);
  } catch (e) {
    out = `Erro: ${e.message}`;
  }
  el("decOut").value = out;
});

loadActiveTab();
refreshStatus();
