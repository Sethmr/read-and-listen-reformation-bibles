#!/usr/bin/env python3
"""ui.py tap <label> | has <label> | dump : act on the emulator screen by a node's text or content description."""
import re, subprocess, sys, os
ADB = os.path.expanduser("~/Library/Android/sdk/platform-tools/adb")
def dump():
    subprocess.run([ADB, "shell", "uiautomator", "dump", "/sdcard/ui.xml"], capture_output=True)
    xml = subprocess.run([ADB, "shell", "cat", "/sdcard/ui.xml"], capture_output=True).stdout.decode("utf-8", "replace")
    nodes = []
    for m in re.finditer(r"<node [^>]*>", xml):
        a = dict(re.findall(r'([\w-]+)="([^"]*)"', m.group(0)))
        b = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", a.get("bounds", ""))
        if b:
            x1, y1, x2, y2 = map(int, b.groups())
            nodes.append((a.get("text", ""), a.get("content-desc", ""), (x1 + x2) // 2, (y1 + y2) // 2))
    return nodes
cmd = sys.argv[1]
nodes = dump()
if cmd == "dump":
    for t, d, x, y in nodes:
        if t or d: print(f"{x},{y}\t{t!r}\t{d!r}")
    sys.exit(0)
label = sys.argv[2]
hit = [n for n in nodes if label == n[0] or label == n[1]] or [n for n in nodes if label in n[0] or label in n[1]]
if not hit:
    print(f"ui.py: no node {label!r}", file=sys.stderr); sys.exit(1)
if cmd == "tap":
    subprocess.run([ADB, "shell", "input", "tap", str(hit[0][2]), str(hit[0][3])])
print("ok", hit[0])
