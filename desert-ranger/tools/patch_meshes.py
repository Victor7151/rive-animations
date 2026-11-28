"""Swap the computed <Mesh> elements into scene.rml, by mesh id.

Only the <Mesh> element of each image is replaced; every other line of the
markup is left as it is. Also checks that each Image's x/y still matches the
texture crop the mesh was computed for, and says so if not (fix those by hand).

usage: python tools/patch_meshes.py [--hero | --enemies] [scene.rml]
  --hero  patch the side-view hero meshes (tools/hero_side.py) instead of
          the front-view character
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
args = [a for a in sys.argv[1:] if a not in ("--hero", "--enemies")]
if "--hero" in sys.argv:
    from hero_side import LAYERS  # noqa
    report_file = "hero_report.json"
elif "--enemies" in sys.argv:
    from enemies import LAYERS  # noqa
    report_file = "raider_report.json"
else:
    from rig_data import LAYERS  # noqa
    report_file = "report.json"
scene = args[0] if args else os.path.join(ROOT, "scene.rml")
src = open(scene, encoding="utf-8").read()
report = {r["layer"]: r for r in json.load(open(os.path.join(ROOT, "work", "meshes", report_file)))}

for name, fname, image_id, mesh_id, asset_id in LAYERS:
    frag = open(os.path.join(ROOT, "work", "meshes", fname + ".xml"), encoding="utf-8").read().rstrip("\n")
    pat = re.compile(r'([ \t]*)<Mesh\b[^>]*\bid="%s"[^>]*?(?:/>|>.*?</Mesh>)' % re.escape(mesh_id), re.S)
    m = pat.search(src)
    if not m:
        sys.exit(f"no <Mesh id=\"{mesh_id}\"> for {name} in {scene}")
    indent = m.group(1)
    body = "\n".join(indent + line for line in frag.split("\n"))
    src = src[:m.start()] + body + src[m.end():]
    im = re.search(r'<Image\b[^>]*\bid="%s"[^>]*>' % re.escape(image_id), src)
    want = report[name]["image"]
    if im:
        x = float(re.search(r'\bx="([^"]+)"', im.group(0)).group(1))
        y = float(re.search(r'\by="([^"]+)"', im.group(0)).group(1))
        if abs(x - want["x"]) > 1e-3 or abs(y - want["y"]) > 1e-3:
            print(f"WARNING {name}: Image at {x},{y} but crop centre is {want['x']},{want['y']}")
    else:
        print(f"WARNING {name}: no <Image id=\"{image_id}\">")

open(scene, "w", encoding="utf-8", newline="\n").write(src)
print("patched", len(LAYERS), "meshes into", scene)
