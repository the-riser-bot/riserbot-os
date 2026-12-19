/*
  Console routing + Logs page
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

  function route() {
    const name = routes.includes(location.hash.slice(1)) ? location.hash.slice(1) : "info";
    document.querySelectorAll("[data-page]").forEach((p) => { p.hidden = p.dataset.page !== name; });
    document.querySelectorAll("nav a").forEach((a) => a.classList.toggle("active", a.dataset.route === name));
    clearInterval(timer);
    if (name === "logs") {
      loadIndex();
      timer = setInterval(loadIndex, 30000);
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
      tr.insertCell().textContent = new Date(f.mtime * 1000).toLocaleString("en-GB");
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
    el("logview-card").hidden = false;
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
