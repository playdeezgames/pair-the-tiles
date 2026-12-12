# CLAUDE.md

## Project

**Pair the Tiles** (working name) is a browser mahjong-style pair matching game (tile solitaire) in the
wireframe 3D look of Load the Truck and VHS Bootlegger of SPLORR!!, seen nearly top-down from a fixed camera.
Odin compiled to `js_wasm32`. Started December 11, 2026. `DESIGN.md` separates the user's decisions from
provisional choices; record any new rule there with the date.

## Layout

- `game/`: rules and state (layout, free rule, solvable deals, shuffle, hint, undo, cursor, sounds). No JS.
  `game_test.odin` is `#+build !js`.
- `src/web/main.odin` (`#+build js`): the renderer (camera, near-plane clipping, back-face culling,
  painter's order: layer, then far to near), picking tiles under the pointer, HUD and saving; imports
  `ptt:game` through `-collection:ptt=.`.
- `web/index.html`: the canvas shim (`poly`, `line`, m5x7 text, Web Audio `SOUNDS` ordered like
  `game.Sound`), input mapped to `game.Command`, footer back links. `__BUILD__` is stamped by `tools/build.sh`.

## Build and run

```bash
tools/test.sh
tools/build.sh      # --size for shipping
python3 -m http.server -d build/web 8068
```

The browser pane throttles frames: `memory.exports.qa_advance(secs)` steps and draws, `press(cmd)` sends a
command, `qa_take_pair()` takes a hinted pair. Screenshots show the frame before the last draw.

## Rules (from the vault's `Home.md`, `/home/yermom/git/bok-of-splorr/splorr`)

- Never `git push` or ship unless the user says so ("push" is `git push`; "ship" is itch.io).
- GitHub Pages: the repo is public (https://github.com/playdeezgames/pair-the-tiles) and Pages serves
  `main` `/docs` at https://playdeezgames.github.io/pair-the-tiles/ (since December 11, 2026, the user's
  "Yes, set up Pages"). To update it, run `tools/pages.sh`, commit `docs/`, and push only when the user
  says push.
- itch.io: no page. `tools/ship.sh` / `shippit.sh` push only with `--push`, on the user's "ship", after
  Coxswain's `ship_today`. LootLocker "Send feedback" link not added yet.
- Vault note: `Games/Pair the Tiles.md`.
