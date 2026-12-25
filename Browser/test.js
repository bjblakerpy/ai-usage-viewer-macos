const assert = require("node:assert/strict");
const read = require("./extension/parse.js");
const now = new Date(2026, 11, 24, 19, 5);
const gemini = read("gemini", "Current usage\n4% used\nResets at 7:10 PM\nWeekly limit\nResets Dec 30 at 5:10 PM\n12% used", now);
assert.deepEqual(gemini.rows, [
  {window:"session", used:4, reset:+new Date(2026,11,24,19,10)/1000},
  {window:"weekly", used:12, reset:+new Date(2026,11,30,17,10)/1000}
]);
const claude = read("claude", "Current session\n2x\nStarts with your first message\n0%\nThis week\nResets Friday 6:00 AM\nNow: day 7 of 7\n11%\nUsage credits\n90%", now);
assert.deepEqual(claude.rows, [
  {window:"session", used:0, reset:null},
  {window:"weekly", used:11, reset:+new Date(2026,11,25,6)/1000}
]);
assert.deepEqual(read("claude", "Current session\nResets in 1h 5m\n60% left", now).rows,
  [{window:"session", used:40, reset:+now/1000 + 3900}]);
assert.deepEqual(read("gemini", "Current usage\nWeekly limit\n120% used\nUsage settings\n10% used", now).rows, []);
console.log("Dashboard formats passed");

// Exercise the redirect without reading the underlying new-session page.
const vm = require("node:vm");
const fs = require("node:fs");
const capture = fs.readFileSync(__dirname + "/extension/capture.js", "utf8");
const captured = [];
const context = {
  readQuota: read, location: {origin:"https://claude.ai", pathname:"/new", hash:"#settings/usage"},
  document: {body: {}, querySelector: () => ({innerText:"Your usage\nCurrent session\n1%\nThis week\n11%"})},
  chrome:{runtime:{sendMessage: async data => { captured.push(data); return true; }}},
  MutationObserver: class {observe() {}}, setInterval() {}
};
vm.runInNewContext(capture, context);
assert.deepEqual(captured[0].rows.map(row => row.used), [1,11]);
context.location.hash = "";
context.document.querySelector = () => { throw new Error("Unexpected dialog access"); };
vm.runInNewContext("capture()", context);
console.log("Claude redirect passed");
