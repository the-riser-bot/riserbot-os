/*
  Console routing + Logs page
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

  function route() {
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
      tr.insertCell().textContent = formatSize(f.size);
      tr.insertCell().textContent = f.day;
      const actions = tr.insertCell();
      const view = document.createElement("button");
      view.type = "button";
      view.className = "pure-button";
      view.textContent = "View";
      view.addEventListener("click", () => viewFile(f.name));
      const dl = document.createElement("a");
      dl.className = "pure-button";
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
