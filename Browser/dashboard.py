#!/usr/bin/python3
"""Install a Chrome native messaging host or accept one local quota snapshot."""
import json
import os
from pathlib import Path
import re
import shutil
import struct
import sys
import tempfile
import time

support = Path.home() / "Library/Application Support"
folder = support / "AI Usage Viewer"
host = "com.aiusageviewer.dashboard"


def receive():
    size, = struct.unpack("=I", sys.stdin.buffer.read(4))
    if not 0 < size <= 2048:
        raise ValueError("Invalid size")
    message = json.loads(sys.stdin.buffer.read(size))
    provider = message["provider"]
    rows = message["rows"]
    if provider not in ("claude", "gemini") or not 1 <= len(rows) <= 2:
        raise ValueError("Invalid dashboard")
    now = int(time.time())
    readings = {}
    for row in rows:
        key, used, reset = row["window"], row["used"], row.get("reset")
        if key not in ("weekly", "session") or type(used) not in (int, float) or not 0 <= used <= 100:
            raise ValueError("Invalid percentage")
        if reset is not None and (type(reset) != int or not now < reset <= now + 604860):
            reset = None
        readings[key] = dict(used=used, reset=reset)
    folder.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", dir=folder, delete=False) as output:
        json.dump(dict(provider=provider, observed=now, readings=readings), output)
    os.replace(output.name, folder / (provider + "-dashboard.json"))
    reply = b'{"ok":true}'
    sys.stdout.buffer.write(struct.pack("=I", len(reply)) + reply)


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--install" and re.fullmatch("[a-p]{32}", sys.argv[2]):
        directory = support / "Google/Chrome/NativeMessagingHosts"
        directory.mkdir(parents=True, exist_ok=True)
        folder.mkdir(parents=True, exist_ok=True)
        target = folder / "dashboard.py"
        shutil.copyfile(__file__, target)
        target.chmod(0o700)
        manifest = dict(name=host, description="AI Usage Viewer", type="stdio",
                        path=str(target),
                        allowed_origins=["chrome-extension://" + sys.argv[2] + "/"])
        (directory / (host + ".json")).write_text(json.dumps(manifest))
    elif len(sys.argv) > 1 and sys.argv[1].startswith("chrome-extension://"):
        receive()
    else:
        sys.exit("Usage: Browser/dashboard.py --install CHROME_EXTENSION_ID")
