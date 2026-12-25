chrome.runtime.onMessage.addListener((message, sender, reply) => {
  const url = new URL(sender.url);
  const expected = {
    "https://claude.ai/new": "claude",
    "https://claude.ai/settings/usage": "claude",
    "https://gemini.google.com/usage": "gemini"
  }[url.origin + url.pathname.replace(/\/$/, "")];
  if (!expected || message.provider !== expected || sender.frameId !== 0) return false;
  chrome.runtime.sendNativeMessage("com.aiusageviewer.dashboard", message)
    .then(result => reply(result.ok)).catch(() => reply(false));
  return true;
});
