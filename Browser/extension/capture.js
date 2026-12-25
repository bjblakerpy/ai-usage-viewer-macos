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
  chrome.runtime.sendMessage(data).catch(() => false).then(ok => {
    if (!ok) {
      previous = undefined;
      console.warn("AI Usage Viewer dashboard helper unavailable");
    }
  });
}
let timer;
new MutationObserver(() => {
  if (!timer) timer = setTimeout(() => { timer = undefined; capture(); }, 750);
}).observe(document.body, {subtree:true, childList:true, characterData:true});
capture();
