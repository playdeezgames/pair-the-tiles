#!/usr/bin/env bash
# Build the wasm game into build/web. Pass --size for the shipping build.
# Every file URL the page loads carries ?v=<build id> (the __BUILD__ placeholder), so a CDN never pairs a
# new page with an old wasm (Gotchas: "GitHub Pages serves a new page with an old wasm").
set -euo pipefail
cd "$(dirname "$0")/.."
opt=speed
[[ "${1:-}" == "--size" ]] && opt=size
mkdir -p build/web
odin build src/web -collection:ptt=. -target:js_wasm32 -out:build/web/game.wasm -o:$opt -vet-shadowing -vet-unused
cp "$(odin root)/core/sys/wasm/js/odin.js" build/web/
cp assets/font/m5x7.png build/web/font.png
# The tile icons, in kind order, as one script of SVG path data (each icon's white path, without the
# black background square). The order is the game's kinds 0 to 17.
python3 -I - assets/icons build/web/icons.js <<'PY'
import json, re, sys
order = ["anchor", "key", "crown", "moon", "sun", "maple-leaf", "pine-tree", "mushroom-gills", "feather",
         "butterfly", "cat", "owl", "octopus", "turtle", "hourglass", "umbrella", "vhs", "cardboard-box"]
paths = []
for name in order:
    svg = open(f"{sys.argv[1]}/{name}.svg").read()
    d = [m for m in re.findall(r'<path[^>]*\sd="([^"]+)"', svg) if m != "M0 0h512v512H0z"]
    if len(d) != 1:
        sys.exit(f"build.sh: {name}.svg: expected one icon path, found {len(d)}")
    paths.append(d[0])
open(sys.argv[2], "w").write("const ICON_PATHS = " + json.dumps(paths) + ";\n")
PY
id="$(cat build/web/game.wasm build/web/icons.js web/index.html | sha1sum | cut -c1-10)"
sed "s/__BUILD__/$id/g" web/index.html > build/web/index.html
echo "built build/web ($opt, $id)"
