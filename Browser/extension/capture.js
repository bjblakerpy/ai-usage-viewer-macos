// Claude may redirect /settings/usage to the settings dialog on /new.
function dashboard() {
  if (location.origin === "https://claude.ai" && location.pathname === "/new") {
    return location.hash === "#settings/usage" ? "claude" : undefined;
  }
  return ({
  "https://claude.ai/settings/usage": "claude",
  "https://gemini.google.com/usage": "gemini"
})[location.origin + location.pathname.replace(/\/$/, "")];
}

let previous;
function capture() {
  if (!dashboard()) return;
  const root = location.pathname === "/new"
    ? document.querySelector('[role="dialog"],dialog[open]') : document.body;
  if (!root) return;
  const data = readQuota(dashboard(), root.innerText);
  const key = JSON.stringify(data.rows.map(r => [r.window, r.used]));
  if (!data.rows.length || previous === key) return;
  previous = key;
  chrome.runtime.sendMessage(data).then(ok => {
    if (!ok) console.warn("AI Usage Viewer dashboard helper unavailable");
  });
}
let timer;
new MutationObserver(() => {
  clearTimeout(timer);
  timer = setTimeout(capture, 750);
}).observe(document.body, {subtree:true, childList:true, characterData:true});
capture();
// Keep dedicated background dashboards current without interrupting visible tabs.
setInterval(() => {
  if (!dashboard() || !document.hidden || !previous) return;
  const dialogs = document.querySelectorAll('dialog[open], [role="dialog"]');
  if (location.pathname === "/new") {
    if (dialogs.length !== 1 || !dialogs[0].innerText.includes("Your usage")) return;
    // Never reload over a draft on the underlying new-session page.
    if ([...document.querySelectorAll('textarea,[contenteditable="true"]')]
        .some(field => (field.value || field.innerText || "").trim())) return;
  } else if (dialogs.length) return;
  location.reload();
}, 5 * 60 * 1000);
