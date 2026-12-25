// The two English dashboards use local clock times, sometimes without a date.
function resetEpoch(line, now) {
  const relative = line.match(/^Resets in\s+(?:(\d+)\s*h(?:ours?|rs?)?\s*)?(?:(\d+)\s*m(?:in(?:ute)?s?)?)?$/i);
  if (relative && (relative[1] || relative[2])) {
    return Math.floor(now / 1000) + (+relative[1] || 0)*3600 + (+relative[2] || 0)*60;
  }
  const clock = line.match(/^Resets\s+(?:([A-Za-z]+)(?:\s+(\d{1,2}))?\s+)?(?:at\s+)?(\d{1,2}):(\d\d)\s*(AM|PM)$/i);
  if (!clock) return null;
  const [, label, day, hour, minute, ampm] = clock;
  const date = new Date(now);
  date.setHours(+hour % 12 + (ampm.toUpperCase() === "PM" ? 12 : 0), +minute, 0, 0);
  const word = label?.slice(0,3).toLowerCase();
  if (day) {
    const month = "jan feb mar apr may jun jul aug sep oct nov dec".split(" ").indexOf(word);
    if (month < 0) return null;
    date.setMonth(month, +day);
    if (date < now) date.setFullYear(date.getFullYear()+1);
  } else if (label && word !== "at") {
    const weekday = "sun mon tue wed thu fri sat".split(" ").indexOf(word);
    if (weekday < 0) return null;
    date.setDate(date.getDate() + (weekday - date.getDay() + 7) % 7);
    if (date <= now) date.setDate(date.getDate()+7);
  } else if (date <= now) date.setDate(date.getDate()+1);
  return Math.floor(date / 1000);
}

function readQuota(provider, text, now = new Date()) {
  const lines = text.split("\n").map(s => s.trim()).filter(Boolean);
  const labels = provider === "claude"
    ? [/^Current session$/i, /^(This week|All models|Weekly limit)$/i]
    : [/^Current usage$/i, /^Weekly limit$/i];
  const rows = [];
  for (const [i, label] of labels.entries()) {
    const start = lines.findIndex(s => label.test(s));
    if (start < 0) continue;
    let used, reset;
    for (const line of lines.slice(start+1, start+9)) {
      if (labels.some(l => l.test(line)) || /^(Extra usage|Usage credits|Usage we.re covering|Usage settings|Upgrade|Sonnet only)/i.test(line)) break;
      const pct = line.match(/^(\d+(?:\.\d+)?)\s*%\s*(used|remaining|left)?$/i);
      if (pct && used === undefined && (pct[2] || provider === "claude")) {
        used = /remaining|left/i.test(pct[2]) ? 100 - Number(pct[1]) : Number(pct[1]);
      }
      if (/^Resets /i.test(line)) reset = resetEpoch(line, now);
    }
    if (used >= 0 && used <= 100) {
      if (!reset || reset*1000 - now > (i ? 168 : 5)*3600000 + 60000) reset = null;
      rows.push({window:i ? "weekly" : "session", used, reset});
    }
  }
  return {provider, rows};
}
if (typeof module !== "undefined") module.exports = readQuota;
