const assert = require("node:assert/strict");
const vm = require("node:vm");
const fs = require("node:fs");
const source = fs.readFileSync(__dirname + "/extension/worker.js", "utf8");
const alarms = new Map(), tabs = new Map(), session = {}, deliveries = [];
let nextID = 1, available = true;
function event() {
  return {addListener(callback) { this.fire = callback; }};
}

function boot() {
  const chrome = {
    alarms: {
      get: async name => alarms.get(name),
      create: async (name, args) => alarms.set(name, args),
      clear: async name => alarms.delete(name),
      onAlarm: event()
    },
    storage: {session: {
      get: async key => key === null ? {...session} : {[key]:session[key]},
      set: async values => Object.assign(session, values),
      remove: async key => delete session[key]
    }},
    windows: {getAll: async () => available ? [{id:7, focused:true}] : []},
    tabs: {
      create: async options => {
        const tab = {id:nextID++, ...options};
        tabs.set(tab.id, tab);
        return tab;
      },
      get: async id => tabs.get(id),
      remove: async id => tabs.delete(id),
      onActivated:event(), onUpdated:event(), onRemoved:event()
    },
    runtime: {
      onMessage:event(), onStartup:event(), onInstalled:event(),
      sendNativeMessage: async (host, data) => {
        assert.equal(host, "com.aiusageviewer.dashboard");
        deliveries.push(data.provider);
        return {ok:true};
      }
    },
    action:{onClicked:event()}
  };
  const context = vm.createContext({chrome, URL, console});
  vm.runInContext(source, context);
  return {chrome, drain: () => vm.runInContext("pending", context)};
}

async function main() {
  let worker = boot();
  await worker.drain();
  assert.equal(alarms.get("dashboard-check").periodInMinutes, 5);
  assert.equal(tabs.size, 2);
  for (const tab of tabs.values()) {
    assert.equal(tab.active, false);
    assert.equal(tab.windowId, 7);
  }
  const tick = async () => {
    worker.chrome.alarms.onAlarm.fire({name:"dashboard-check"});
    await worker.drain();
  };
  const deliver = (id, provider, count=2) => new Promise(resolve => {
    const tab = tabs.get(id);
    const url = provider === "claude" ? "https://claude.ai/new#settings/usage" : tab.url;
    assert.equal(worker.chrome.runtime.onMessage.fire(
      {provider, rows:Array(count).fill({used:5})}, {frameId:0,tab,url}, resolve), true);
  });
  await tick();
  assert.equal(tabs.size, 2);
  worker = boot(); // suspended worker resumes with the same session
  await worker.drain();
  assert.equal(tabs.size, 2);
  assert.ok(await deliver(1,"claude"));
  assert.ok(await deliver(2,"gemini"));
  assert.deepEqual(deliveries, ["claude","gemini"]);
  assert.equal(tabs.size, 0);
  assert.equal(alarms.size, 1);
  await tick();
  assert.equal(tabs.size, 2);
  await deliver(3,"claude",1);
  assert.ok(tabs.has(3));
  await deliver(3,"claude");
  worker.chrome.alarms.onAlarm.fire({name:"temporary:4"});
  await worker.drain();
  assert.equal(tabs.size, 0);
  await tick();
  worker.chrome.tabs.onActivated.fire({tabId:5});
  worker.chrome.tabs.onUpdated.fire(6,{pinned:true});
  await worker.drain();
  await deliver(5,"claude");
  await deliver(6,"gemini");
  assert.equal(tabs.size, 2);
  assert.equal(Object.keys(session).length, 0);
  available = false;
  await tick();
  assert.equal(tabs.size, 2);
  console.log("Scheduled refresh, cleanup, suspension and user tab protection passed");
}
main().catch(error => { console.error(error); process.exitCode = 1; });
