/*
  Console routing + Logs page
  The Service buttons POST to http://<host>:8081/service (svcctl-http.sh, started by S98svcctl).
  #info also polls /status.json (written by logkeeper.sh every 5 s) for the service status card.
  Routes: #info (default) / #update / #logs, shown by toggling [data-page] sections and the active sidebar link.
  Logs: /logs/index.json (written by logkeeper.sh) lists the files; /logs/<name> is served statically from /data/log.
  Download = plain link; View = last 64 KiB of the file (Range request, falls back to cutting the text locally).
  The helpers above the DOM marker are pure (tested by tests/test_logs_js.sh).
*/
const TAIL_BYTES = 64 * 1024;

function formatSize(bytes) {
  if (bytes < 1024) return `${bytes} B`;
  const units = ["KB", "MB", "GB"];
  let v = bytes / 1024, i = 0;
  while (v >= 1024 && i < units.length - 1) { v /= 1024; i++; }
  return `${v.toFixed(1)} ${units[i]}`;
}

// "ipc-2026-12-19.log" -> "2026-12-19"; undated (today's) files -> null
function parseDay(name) {
  const m = /-(\d{4}-\d{2}-\d{2})\.log$/.exec(name);
  return m ? m[1] : null;
}

function tailText(text, max) {
  return text.length > max ? text.slice(text.length - max) : text;
}

/* DOM */
(() => {
  const el = (id) => document.getElementById(id);
  const routes = ["info", "update", "logs"];
  let files = [];
  let timer = null;

  function fmtUptime(s) {
    const d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60);
    return (d ? `${d}d ` : "") + `${h}h ${m}m`;
  }

  function setService(key, svc) {
    const ok = !!(svc && svc.running);
    el("dot-" + key).className = "dot " + (ok ? "ok" : "bad");
    el("st-" + key).textContent = ok ? `Running (pid ${svc.pid})` : "Stopped";
  }

  async function loadStatus() {
    try {
      const r = await fetch("/status.json", { cache: "no-store" });
      if (!r.ok) throw new Error(r.status);
      const d = await r.json();
      setService("backend", d.services.riserbotd);
      setService("frontend", d.services.frontend);
      el("st-uptime").textContent = fmtUptime(d.uptime);
      el("st-load").textContent = d.load;
      const pct = d.data.total ? Math.round(d.data.used * 100 / d.data.total) : 0;
      el("st-disk").textContent = `${formatSize(d.data.used * 1024)} / ${formatSize(d.data.total * 1024)} (${pct}%)`;
      el("st-disk-bar").style.width = pct + "%";
      el("stat-note").textContent = "";
    } catch (e) {
      for (const k of ["backend", "frontend"]) { el("dot-" + k).className = "dot"; el("st-" + k).textContent = "Unknown"; }
      el("stat-note").textContent = "(status unavailable)";
    }
  }

  // Start / Stop / Restart both services through /root/riserbot.sh: the :8081 endpoint (svcctl-http.sh) runs it.
  const SVC_LABEL = { start: "Start", stop: "Stop", restart: "Restart" };
  let svcBusy = false;

  async function serviceAction(action) {
    if (svcBusy) return;
    if (action !== "start" && !confirm(`${SVC_LABEL[action]} the RiserBot backend and frontend? The touch screen UI will go away for a moment.`)) return;
    svcBusy = true;
    document.querySelectorAll("[data-action]").forEach((b) => { b.disabled = true; });
    el("svc-msg").textContent = `${SVC_LABEL[action]}...`;
    try {
      const r = await fetch(`http://${location.hostname}:8081/service?action=${action}`, { method: "POST" });
      if (r.status === 409) throw new Error("another command is still running");
      if (!r.ok) throw new Error("rejected (" + r.status + ")");
      el("svc-msg").textContent = `${SVC_LABEL[action]}: command sent, updating status...`;
      for (let i = 0; i < 8; i++) { await new Promise((ok) => setTimeout(ok, 2000)); await loadStatus(); }
      el("svc-msg").textContent = "";
    } catch (e) {
      el("svc-msg").textContent = `${SVC_LABEL[action]} failed: ${e.message === "Failed to fetch" ? "service control (port 8081) is not reachable" : e.message}`;
    }
    svcBusy = false;
    document.querySelectorAll("[data-action]").forEach((b) => { b.disabled = false; });
  }

  document.querySelectorAll("[data-action]").forEach((b) => b.addEventListener("click", () => serviceAction(b.dataset.action)));

  const nav = document.querySelector("nav");
  function setNav(open) {
    nav.classList.toggle("open", open);
    el("nav-toggle").setAttribute("aria-expanded", String(open));
  }
  el("nav-toggle").addEventListener("click", () => setNav(!nav.classList.contains("open")));

  const KEY = "sidebarCollapsed";
  let saved = null;
  try { saved = localStorage.getItem(KEY); } catch (e) {}
  nav.classList.toggle("collapsed", saved !== "0");  // collapsed by default
  el("side-toggle").addEventListener("click", () => {
    const c = nav.classList.toggle("collapsed");
    try { localStorage.setItem(KEY, c ? "1" : "0"); } catch (e) {}
  });

  function route() {
    setNav(false);
    const name = routes.includes(location.hash.slice(1)) ? location.hash.slice(1) : "info";
    document.querySelectorAll("[data-page]").forEach((p) => { p.hidden = p.dataset.page !== name; });
    document.querySelectorAll("nav a").forEach((a) => a.classList.toggle("active", a.dataset.route === name));
    clearInterval(timer);
    if (name === "logs") {
      loadIndex();
      timer = setInterval(loadIndex, 30000);
    } else if (name === "info") {
      loadStatus();
      timer = setInterval(loadStatus, 5000);
    }
  }

  function render() {
    const type = el("logfilter").value;
    const rows = files.filter((f) => !type || f.name.startsWith(type + "-") || f.name === type + ".log");
    el("logs-empty").hidden = rows.length > 0;
    el("logs-table").hidden = rows.length === 0;
    const body = el("logs-body");
    body.textContent = "";
    for (const f of rows) {
      const tr = body.insertRow();
      tr.insertCell().textContent = f.name;
      const sz = tr.insertCell(); sz.textContent = formatSize(f.size); sz.dataset.label = "Size";
      const dy = tr.insertCell(); dy.textContent = f.day; dy.dataset.label = "Date";
      const actions = tr.insertCell();
      actions.className = "act";
      const view = document.createElement("button");
      view.type = "button";
      view.className = "md3-btn md3-btn--outlined";
      view.textContent = "View";
      view.addEventListener("click", () => viewFile(f.name));
      const dl = document.createElement("a");
      dl.className = "md3-btn md3-btn--outlined";
      dl.textContent = "Download";
      dl.href = "/logs/" + encodeURIComponent(f.name);
      dl.download = f.name;
      dl.style.marginLeft = ".5rem";
      actions.append(view, dl);
    }
  }

  async function loadIndex() {
    try {
      const r = await fetch("/logs/index.json", { cache: "no-store" });
      if (!r.ok) throw new Error(r.status);
      files = (await r.json()).files || [];
    } catch (e) {
      files = [];
    }
    render();
  }

  async function viewFile(name) {
    el("logview-title").textContent = name;
    el("logview").textContent = "Loading...";
    try {
      const r = await fetch("/logs/" + encodeURIComponent(name), {
        cache: "no-store", headers: { Range: `bytes=-${TAIL_BYTES}` },
      });
      if (!r.ok) throw new Error(r.status);
      const text = tailText(await r.text(), TAIL_BYTES);
      el("logview").textContent = text || "(empty)";
      el("logview").scrollTop = el("logview").scrollHeight;
    } catch (e) {
      el("logview").textContent = "Could not load this file.";
    }
  }

  el("logfilter").addEventListener("change", render);
  window.addEventListener("hashchange", route);
  route();
})();
