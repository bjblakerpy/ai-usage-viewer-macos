const pages = {
  claude: "https://claude.ai/settings/usage",
  gemini: "https://gemini.google.com/usage"
};
const poll = "dashboard-check";
const prefix = "temporary:";
const timeout = 45000;

// Serialize ownership changes with messages and activation events. Session
// storage survives worker suspension, but never carries tab IDs across restarts.
let pending = Promise.resolve();
function enqueue(work) {
  const task = pending.then(work);
  pending = task.catch(() => console.warn("Dashboard check unavailable"));
  return task;
}

async function release(id, close) {
  const key = prefix + id;
  const entry = (await chrome.storage.session.get(key))[key];
  if (!entry) return;
  await chrome.storage.session.remove(key);
  await chrome.alarms.clear(key);
  if (!close) return;
  try {
    const tab = await chrome.tabs.get(id);
    if (!tab.active && !tab.pinned) await chrome.tabs.remove(id);
  } catch {
    // Already closed by the user or browser.
  }
}

async function startCheck() {
  const busy = new Set();
  for (const [key, entry] of Object.entries(await chrome.storage.session.get(null))) {
    if (!key.startsWith(prefix)) continue;
    if (entry.deadline <= Date.now()) await release(Number(key.slice(prefix.length)), true);
    else busy.add(entry.provider);
  }

  const windows = await chrome.windows.getAll({windowTypes: ["normal"]});
  const normal = windows.filter(w => !w.incognito);
  const target = normal.find(w => w.focused) || normal[0];
  if (!target) return;
  for (const [provider, url] of Object.entries(pages)) {
    if (busy.has(provider)) continue;
    try {
      const tab = await chrome.tabs.create({windowId: target.id, active: false, url});
      if (tab.active || tab.pinned) continue;
      const key = prefix + tab.id;
      const deadline = Date.now() + timeout;
      await chrome.storage.session.set({[key]: {provider, deadline}});
      await chrome.alarms.create(key, {when: deadline});
    } catch {
      console.warn("Could not start " + provider + " dashboard check");
    }
  }
}

chrome.tabs.onActivated.addListener(({tabId}) => enqueue(() => release(tabId, false)));
chrome.tabs.onRemoved.addListener(id => enqueue(() => release(id, false)));
chrome.tabs.onUpdated.addListener((id, change) => {
  if (change.pinned) enqueue(() => release(id, false));
});

chrome.alarms.onAlarm.addListener(({name}) => {
  if (name === poll) enqueue(startCheck);
  else if (name.startsWith(prefix)) enqueue(() => release(Number(name.slice(prefix.length)), true));
});

chrome.runtime.onMessage.addListener((message, sender, reply) => {
  if (sender.frameId !== 0 || !sender.tab || !sender.url) return false;
  const url = new URL(sender.url);
  const path = url.origin + url.pathname.replace(/\/$/, "");
  const expected = path === pages.gemini ? "gemini"
    : path === pages.claude || path === "https://claude.ai/new" ? "claude" : null;
  if (!expected || message.provider !== expected || !Array.isArray(message.rows)
      || !message.rows.length || message.rows.length > 2) return false;

  enqueue(async () => {
    const result = await chrome.runtime.sendNativeMessage("com.aiusageviewer.dashboard", message);
    if (!result?.ok) return false;
    // Allow a slower second meter to render before closing a partial reading.
    if (message.rows.length === 2) await release(sender.tab.id, true);
    return true;
  }).then(reply, () => reply(false));
  return true;
});

async function schedule() {
  if (!(await chrome.alarms.get(poll))) {
    await chrome.alarms.create(poll, {periodInMinutes: 5});
    await startCheck();
  }
}

chrome.runtime.onInstalled.addListener(() => enqueue(schedule));
chrome.runtime.onStartup.addListener(() => enqueue(schedule));
chrome.action.onClicked.addListener(() => enqueue(startCheck));
enqueue(schedule);
