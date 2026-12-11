# Pair the Tiles

A mahjong-style pair matching game (tile solitaire) in the wireframe look of Load the Truck and VHS
Bootlegger of SPLORR!!: 72 tiles in three layers, seen nearly from above. Take them off in matching pairs;
a tile can go when nothing lies on it and its left or right side is open. Every deal can be cleared.

A SPLORR!! game by TheGrumpyGameDev, made in Odin (`js_wasm32`, 2D canvas) by an AI agent (Claude Code) at
the author's direction. Font m5x7 by Daniel Linssen (CC0). Tile icons
by Lorc, Caro Asercion and Delapouite from game-icons.net (CC BY 3.0; see `assets/icons/README.md`).

```bash
tools/test.sh
tools/build.sh
python3 -m http.server -d build/web 8068
```
