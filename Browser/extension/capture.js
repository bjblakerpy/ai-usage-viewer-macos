const dashboard = () => ({
  "https://claude.ai/settings/usage": "claude",
  "https://gemini.google.com/usage": "gemini"
})[location.origin + location.pathname.replace(/\/$/, "")];

let previous;
function capture() {
  if (!dashboard()) return;
  const data = readQuota(dashboard(), document.body.innerText);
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
  if (dashboard() && document.hidden && previous && !document.querySelector('dialog[open], [role="dialog"]')) {
    location.reload();
  }
}, 5 * 60 * 1000);
