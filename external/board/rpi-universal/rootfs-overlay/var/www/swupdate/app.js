/*
  SWUpdate OTA update page behavior: upload the update package, show progress and messages, reboot
  Choose File ─> Update ─> POST /upload (multipart/form-data)
  WebSocket /ws ─> message(log window) / status(status) / step(progress bar)
  After a successful update ─> Restart ─> POST /restart
*/
const $ = (id) => document.getElementById(id);
let working = false;    // uploading
let running = false;    // SWUpdate is installing
let ws = null;
let connected = false;
let restarting = false;
let succeeded = false;

function log(text, error) {
  const time = new Date().toLocaleTimeString("en-GB");
  $("log").textContent += `[${time}] ${error ? "ERROR: " : ""}${text}\n`;
  $("log").scrollTop = $("log").scrollHeight;
}

function progress(percent, label) {
  $("progress").style.setProperty("--percent", percent);
  $("progress").setAttribute("aria-valuenow", percent);
  $("progress").setAttribute("aria-valuetext", label);
  $("progress-text").textContent = label;
  $("progress-fill").textContent = label;
}

function buttons() {
  const busy = working || running || !connected || restarting;
  $("choose").disabled = busy;
  $("update").disabled = busy || !$("file").files.length;
  $("restart").disabled = running || restarting || !connected;
  $("restart-row").hidden = !succeeded;
}

function connect() {
  const scheme = location.protocol === "https:" ? "wss:" : "ws:";
  ws = new WebSocket(`${scheme}//${location.host}/ws`);
  ws.onopen = () => {
    if (restarting) log("Reconnected.");
    connected = true;
    restarting = false;
    if (!working && !running && !succeeded) progress(0, "Ready");
    buttons();
  };
  ws.onclose = () => {
    if (connected && !restarting) log("Connection lost. The device may be rebooting...");
    connected = false;
    if (!working) progress(0, "Reconnecting...");
    buttons();
    setTimeout(connect, 1000);
  };
  ws.onmessage = (event) => {
    let msg;
    try { msg = JSON.parse(event.data); } catch { return; }
    if (msg.type === "message") {
      log(msg.text, Number(msg.level) <= 3);
    } else if (msg.type === "status") {
      status(msg.status);
    } else if (msg.type === "step") {
      const percent = Math.round(
        (100 * (Number(msg.step) - 1) + Number(msg.percent)) / Number(msg.number));
      progress(percent, `Writing ${msg.name || ""} ${percent}%`.replace("  ", " "));
    }
  };
}

function status(state) {
  switch (state) {
    case "START":
    case "RUN":
      running = true;
      succeeded = false;
      if (state === "START") progress(0, "Verifying");
      break;
    case "SUCCESS":
      running = false;
      succeeded = true;
      progress(100, "Update succeeded.");
      log("Update succeeded.");
      break;
    case "FAILURE":
      running = false;
      progress(0, "Update failed.");
      log("Update failed.", true);
      break;
    case "DONE":
      running = false;
      break;
    default:
      return;
  }
  buttons();
}

function upload(file) {
  return new Promise((resolve, reject) => {
    const request = new XMLHttpRequest();
    let logged = 0;
    request.upload.onprogress = (e) => {
      if (!e.lengthComputable) return;
      const percent = Math.floor(e.loaded / e.total * 100);
      progress(percent, `Uploading ${percent}%`);
      if (percent >= logged + 10) {
        logged = percent - percent % 10;
        log(`Uploading: ${logged}%`);
      }
    };
    request.onload = () => {
      if (request.status >= 200 && request.status < 300) resolve();
      else reject(request.responseText.trim() || `HTTP ${request.status}`);
    };
    request.onerror = () => reject("Connection lost.");
    request.open("POST", "/upload");
    const form = new FormData();
    form.append("file", file, file.name);
    request.send(form);
  });
}

$("choose").addEventListener("click", () => $("file").click());

// Cannot scroll while collapsed; scroll to the latest message when expanded
$("logbox").addEventListener("toggle", () => { $("log").scrollTop = $("log").scrollHeight; });

$("file").addEventListener("change", () => {
  const file = $("file").files[0];
  $("filename").textContent = file ? file.name : "No file chosen";
  $("filename").title = file ? file.name : "";
  buttons();
});

$("update").addEventListener("click", async () => {
  const file = $("file").files[0];
  if (!file) return;
  working = true;
  succeeded = false;
  buttons();
  progress(0, "Uploading 0%");
  log(`Uploading ${file.name}...`);
  try {
    await upload(file);
    log("Upload complete.");
  } catch (message) {
    log(`Update failed. ${message}`, true);
    progress(0, "Update failed.");
  }
  working = false;
  buttons();
});

$("restart").addEventListener("click", async () => {
  restarting = true;
  buttons();
  progress(0, "Rebooting");
  log("Restarting the device...");
  try {
    await fetch("/restart", { method: "POST" });
  } catch {
    log("Could not send the restart request.", true);
    restarting = false;
    buttons();
    return;
  }
  succeeded = false;
  buttons();
});

connect();

// Device info: generated at boot by S85deviceinfo as /info.json
fetch("/info.json", { cache: "no-store" })
  .then((r) => (r.ok ? r.json() : Promise.reject()))
  .then((info) => {
    for (const id of ["board", "cpu", "ram", "device", "version"]) {
      if (info[id]) $(id).textContent = info[id];
    }
  })
  .catch(() => {});
