import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile

with tempfile.TemporaryDirectory() as home:
    host = Path(__file__).with_name("dashboard.py").resolve()
    env = dict(os.environ, HOME=home)
    subprocess.run([host, "--install", "a"*32], env=env, check=True)
    host = Path(home)/"Library/Application Support/AI Usage Viewer/dashboard.py"
    data = json.dumps({"provider": "gemini", "rows": [{"window": "weekly", "used": 12, "reset": None}],
                       "unexpected": "never save this"}).encode()
    result = subprocess.run([host, "chrome-extension://" + "a"*32 + "/"], env=env, check=True,
                            input=struct.pack("=I", len(data))+data, capture_output=True)
    assert json.loads(result.stdout[4:])["ok"]
    path = Path(home)/"Library/Application Support/AI Usage Viewer/gemini-dashboard.json"
    assert json.loads(path.read_text())["readings"]["weekly"]["used"] == 12
    assert "unexpected" not in path.read_text()
    print("Native messaging passed")
