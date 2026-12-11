// Browser layer: wireframe 3D drawing (Load the Truck's renderer and look), sounds, saving and input
// routing. Rules and state live in package game.
#+build js
package main

import "base:runtime"
import "core:fmt"
import "core:math"
import "ptt:game"

foreign import canvas "canvas"
@(default_calling_convention = "contextless")
foreign canvas {
	// rgb is 0xRRGGBB; coordinates are logical pixels, y down.
	clear_screen :: proc(rgb: u32) ---
	// A filled polygon of n points (x, y pairs), outlined. fill_alpha 0 leaves it hollow.
	poly :: proc(pts: [^]f32, n: i32, fill: u32, fill_alpha: f32, line: u32, dashed: bool) ---
	line :: proc(x1, y1, x2, y2: f32, rgb: u32) ---
	play_sound :: proc(sound: i32) ---
	// Bitmap text (m5x7). y is the baseline; x is the centre when centered.
	draw_text :: proc(x, y: f32, text: string, rgb: u32, scale: i32, centered: bool) ---
	// Kept between visits in localStorage: 0 boards cleared, 1 the best time in tenths of a second.
	load_count :: proc(which: i32) -> i32 ---
	save_counts :: proc(cleared, best_tenths: i32) ---
	random_seed :: proc() -> f64 ---
	// A game-icons.net icon (512 by 512) filled onto the parallelogram whose corners are p0 (the icon's
	// top left), p1 (top right) and p3 (bottom left), in logical pixels. False until the icons are ready.
	draw_icon :: proc(kind: i32, x0, y0, x1, y1, x3, y3: f32, rgb: u32, alpha: f32) -> b32 ---
}

W :: 320
H :: 200
HORIZON :: 100
FOV_DEG :: 70
PITCH_DEG :: 74 // nearly top-down, tilted just enough to show the stacks' sides (the user, December 11, 2026)
NEAR :: 0.05

BG :: 0x050a07
FLOOR_LINE :: 0x1c4a2e
FURNITURE :: 0x3fa866
TILE_LINE :: 0xd8f5dc // a free tile
TILE_DIM :: 0x4f7a5a // a blocked tile
FREE_FILL :: 0x10261a
HILITE :: 0xffffff
TEXT :: 0xd8f5dc
DIM :: 0x6f9a7a
PICKED :: 0xf2c14e

// The three glyph colours: the copier's cyan, the tapes' magenta, the cardboard amber.
COLOUR := [game.COLOURS]u32{0x5ac8fa, 0xe86fd0, 0xff8a5c}

// Tile size in cells (a cell is game.CELL_X by game.CELL_Z).
TILE_W :: 0.9
TILE_D :: 1.2
TILE_H :: 0.42

// The board's middle, which the camera circles.
CX :: 3.5 * game.CELL_X
CZ :: 2 * game.CELL_Z

V3 :: [3]f32

Cam :: struct {
	pos:  V3,
	f, r: V3,
}

ctx: runtime.Context
state: game.Game
cam: Cam
focal: f32
pitch_cos, pitch_sin: f32
anim: f32
saved_cleared: int
saved_best: f32

main :: proc() {
	ctx = context
	seed := u64(random_seed())
	state = game.new_game(seed)
	state.cleared = int(load_count(0))
	state.best = f32(load_count(1)) / 10
	saved_cleared, saved_best = state.cleared, state.best
	focal = (W / 2) / math.tan(f32(FOV_DEG) * math.PI / 360)
	pitch_cos, pitch_sin = math.cos(f32(PITCH_DEG) * math.PI / 180), math.sin(f32(PITCH_DEG) * math.PI / 180)
}

@(export)
press :: proc "c" (cmd: i32) {
	context = ctx
	if cmd < 0 || cmd > i32(max(game.Command)) {return}
	game.press(&state, game.Command(cmd))
}

// A click or tap at logical pixel (x, y): the button strip, or the tile under it.
@(export)
click :: proc "c" (x, y: f32) {
	context = ctx
	if state.phase != .Play {
		game.press(&state, .Select)
		return
	}
	if y >= STRIP_Y {
		b := int(x / (W / f32(len(BUTTONS))))
		if b >= 0 && b < len(BUTTONS) {game.press(&state, BUTTONS[b].cmd)}
		return
	}
	if i := tile_at(x, y); i >= 0 {game.click(&state, i)}
}

// The pointer moving over a tile puts the cursor on it.
@(export)
hover :: proc "c" (x, y: f32) {
	context = ctx
	if state.phase != .Play || y >= STRIP_Y {return}
	if i := tile_at(x, y); i >= 0 {state.cursor = i}
}

// QA: advance the game by secs in 60 Hz frames and draw, for a browser that is not running frames.
@(export)
qa_advance :: proc "c" (secs: f32) {
	context = ctx
	for t: f32 = 0; t < secs; t += 1.0 / 60 {tick(1.0 / 60)}
	draw()
	free_all(context.temp_allocator)
}

// QA: takes a hinted pair (or shuffles), as a player would.
@(export)
qa_take_pair :: proc "c" () {
	context = ctx
	g := &state
	if g.phase != .Play {return}
	a, b, ok := game.find_pair(g)
	if !ok {
		game.select(g)
		return
	}
	g.cursor = a
	game.press(g, .Select)
	g.cursor = b
	game.press(g, .Select)
}

tick :: proc(dt: f32) {
	anim += dt
	game.update(&state, dt)
	for s in game.take_sounds(&state) {play_sound(i32(s))}
	if state.cleared != saved_cleared || state.best != saved_best {
		saved_cleared, saved_best = state.cleared, state.best
		save_counts(i32(state.cleared), i32(math.round(state.best * 10)))
	}
}

@(export)
step :: proc(dt: f64, c: runtime.Context) -> bool {
	context = ctx
	tick(f32(min(dt, 0.1)))
	draw()
	free_all(context.temp_allocator)
	return true
}

// --- Camera and projection -------------------------------------------------------------------

// A fixed camera south of the board, looking north and steeply down at its middle (no turning: the
// user, December 11, 2026).
CAM_DIST :: 9.6
CAM_SHIFT :: 0.55 // aimed a little short of the middle: the HUD strips take the screen's edges

make_cam :: proc() -> Cam {
	f := V3{0, 0, -1}
	r := V3{1, 0, 0}
	target := V3{CX, 0.3, CZ + CAM_SHIFT}
	pos := target - f * (CAM_DIST * pitch_cos) + V3{0, CAM_DIST * pitch_sin, 0}
	return {pos, f, r}
}

to_cam :: proc(p: V3) -> V3 {
	d := p - cam.pos
	y, z := d.y, d.x * cam.f.x + d.z * cam.f.z
	return {d.x * cam.r.x + d.z * cam.r.z, y * pitch_cos + z * pitch_sin, z * pitch_cos - y * pitch_sin}
}

project :: proc(c: V3) -> (x, y: f32) {
	return W / 2 + c.x / c.z * focal, HORIZON - c.y / c.z * focal
}

// Clips a camera-space polygon to the near plane and draws it.
draw_cam_poly :: proc(pts: []V3, fill: u32, fill_alpha: f32, line_rgb: u32, dashed := false) {
	clipped: [24]V3
	n := 0
	for i in 0 ..< len(pts) {
		a := pts[i]
		b := pts[(i + 1) % len(pts)]
		a_in, b_in := a.z >= NEAR, b.z >= NEAR
		if a_in {
			clipped[n] = a
			n += 1
		}
		if a_in != b_in {
			t := (NEAR - a.z) / (b.z - a.z)
			clipped[n] = a + (b - a) * t
			n += 1
		}
	}
	if n < 3 {return}
	flat: [48]f32
	for i in 0 ..< n {
		flat[i * 2], flat[i * 2 + 1] = project(clipped[i])
	}
	poly(&flat[0], i32(n), fill, fill_alpha, line_rgb, dashed)
}

fill_world_poly :: proc(pts: []V3, fill: u32, fill_alpha: f32, line_rgb: u32, dashed := false) {
	c: [16]V3
	for p, i in pts {c[i] = to_cam(p)}
	draw_cam_poly(c[:len(pts)], fill, fill_alpha, line_rgb, dashed)
}

draw_world_line :: proc(a, b: V3, rgb: u32) {
	ca, cb := to_cam(a), to_cam(b)
	if ca.z < NEAR && cb.z < NEAR {return}
	if ca.z < NEAR {ca = ca + (cb - ca) * ((NEAR - ca.z) / (cb.z - ca.z))}
	if cb.z < NEAR {cb = cb + (ca - cb) * ((NEAR - cb.z) / (ca.z - cb.z))}
	x1, y1 := project(ca)
	x2, y2 := project(cb)
	line(x1, y1, x2, y2, rgb)
}

BOX_FACES := [6][4]int{{0, 2, 6, 4}, {1, 3, 7, 5}, {0, 1, 5, 4}, {2, 3, 7, 6}, {0, 1, 3, 2}, {4, 5, 7, 6}}

// Draws the faces of a box that face the camera, filled with the background so it hides what is
// behind. Bit 0 of a corner's index is the high x, bit 1 the high y, bit 2 the high z.
draw_world_box :: proc(lo, hi: V3, line_rgb: u32) {
	corners: [8]V3
	centre: V3
	for i in 0 ..< 8 {
		p := V3{lo.x if i & 1 == 0 else hi.x, lo.y if i & 2 == 0 else hi.y, lo.z if i & 4 == 0 else hi.z}
		corners[i] = to_cam(p)
		centre += corners[i]
	}
	centre /= 8
	for face in BOX_FACES {
		q := [4]V3{corners[face[0]], corners[face[1]], corners[face[2]], corners[face[3]]}
		fc := (q[0] + q[1] + q[2] + q[3]) / 4
		n := fc - centre
		if n.x * fc.x + n.y * fc.y + n.z * fc.z >= 0 {continue} // facing away
		draw_cam_poly(q[:], BG, 1, line_rgb)
	}
}

// --- The board -------------------------------------------------------------------------------

tile_centre :: proc(t: game.Tile) -> V3 {
	return {f32(t.x) * game.CELL_X, f32(t.y) * TILE_H, f32(t.z) * game.CELL_Z}
}

top_quad :: proc(t: game.Tile, inset: f32 = 0) -> [4]V3 {
	c := tile_centre(t)
	y := c.y + TILE_H
	hw, hd := TILE_W / 2 - inset, TILE_D / 2 - inset
	return {{c.x - hw, y, c.z - hd}, {c.x + hw, y, c.z - hd}, {c.x + hw, y, c.z + hd}, {c.x - hw, y, c.z + hd}}
}

// Draw order: lower layers first (the camera is above every tile, so nothing on a lower layer can hide
// one above), then far to near.
draw_order :: proc() -> (order: [game.N_TILES]int, n: int) {
	key: [game.N_TILES]f32
	for t, i in state.tiles {
		if !t.alive {continue}
		c := tile_centre(t)
		dx, dz := c.x - cam.pos.x, c.z - cam.pos.z
		key[i] = f32(t.y) * 1000 - (dx * dx + dz * dz)
		order[n] = i
		n += 1
	}
	for i in 1 ..< n {
		k := order[i]
		j := i - 1
		for j >= 0 && key[order[j]] > key[k] {
			order[j + 1] = order[j]
			j -= 1
		}
		order[j + 1] = k
	}
	return
}

// The glyph's outline on the tile's face, in the face's own units (x across, z along the tile).
glyph_pts :: proc(shape: int, out: ^[16][2]f32) -> int {
	R :: 0.27
	switch shape {
	case 0: // circle
		for i in 0 ..< 12 {
			a := f32(i) * math.PI / 6
			out[i] = {math.cos(a) * R, math.sin(a) * R}
		}
		return 12
	case 1: // triangle, pointing away from the south side
		out[0], out[1], out[2] = {0, -R * 1.1}, {R * 1.05, R * 0.75}, {-R * 1.05, R * 0.75}
		return 3
	case 2: // square
		s :: R * 0.82
		out[0], out[1], out[2], out[3] = {-s, -s}, {s, -s}, {s, s}, {-s, s}
		return 4
	case 3: // diamond
		out[0], out[1], out[2], out[3] = {0, -R * 1.2}, {R * 0.9, 0}, {0, R * 1.2}, {-R * 0.9, 0}
		return 4
	case 4, 5: // plus; the cross is the plus turned an eighth
		a, b :: R * 1.05, R * 0.36
		p := [12][2]f32{{-b, -a}, {b, -a}, {b, -b}, {a, -b}, {a, b}, {b, b}, {b, a}, {-b, a}, {-b, b}, {-a, b}, {-a, -b}, {-b, -b}}
		for q, i in p {
			if shape == 4 {
				out[i] = q
			} else {
				k :: 0.7071
				out[i] = {(q[0] - q[1]) * k, (q[0] + q[1]) * k}
			}
		}
		return 12
	}
	return 0
}

draw_tile :: proc(i: int) {
	t := state.tiles[i]
	free := game.is_free(&state, i)
	c := tile_centre(t)
	rgb: u32 = TILE_LINE if free else TILE_DIM
	picked := state.selected == i
	hinted := state.hint_t > 0 && (state.hint[0] == i || state.hint[1] == i) && int(anim * 4) % 2 == 0
	cursor := state.cursor == i && state.phase == .Play
	if picked {rgb = PICKED}
	if cursor {rgb = HILITE}
	draw_world_box({c.x - TILE_W / 2, c.y, c.z - TILE_D / 2}, {c.x + TILE_W / 2, c.y + TILE_H, c.z + TILE_D / 2}, rgb)
	top := top_quad(t)
	if picked {
		fill_world_poly(top[:], PICKED, 0.35, rgb)
	} else if hinted {
		fill_world_poly(top[:], HILITE, 0.3, rgb)
	} else if free {
		fill_world_poly(top[:], FREE_FILL, 1, rgb)
	}
	if cursor {
		in_q := top_quad(t, 0.07)
		fill_world_poly(in_q[:], HILITE, 0, HILITE, true)
	}
	// The icon (game-icons.net), in the face's middle; the old shapes stand in until the icons load.
	col := COLOUR[t.kind / game.SHAPES]
	{
		ICON :: 0.8 // the icon's square, in cells
		y := c.y + TILE_H + 0.001
		a := to_cam({c.x - ICON / 2, y, c.z - ICON / 2})
		b := to_cam({c.x + ICON / 2, y, c.z - ICON / 2})
		d := to_cam({c.x - ICON / 2, y, c.z + ICON / 2})
		if a.z > NEAR && b.z > NEAR && d.z > NEAR {
			ax, ay := project(a)
			bx, by := project(b)
			dx, dy := project(d)
			if draw_icon(i32(t.kind), ax, ay, bx, by, dx, dy, col, 1 if free else 0.45) {return}
		}
	}
	pts: [16][2]f32
	n := glyph_pts(t.kind % game.SHAPES, &pts)
	world: [16]V3
	y := c.y + TILE_H + 0.001
	for k in 0 ..< n {world[k] = {c.x + pts[k][0], y, c.z + pts[k][1] * 1.15}}
	fill_world_poly(world[:n], col, 0.45 if free else 0.2, col)
}

draw_table :: proc() {
	x0, x1 := f32(-1.5) * game.CELL_X - 0.5, f32(8.5) * game.CELL_X + 0.5
	z0, z1 := f32(-0.5) * game.CELL_Z - 0.5, f32(4.5) * game.CELL_Z + 0.5
	// A floor grid far below, then the table top.
	for k in -6 ..= 14 {
		x := f32(k)
		draw_world_line({x, -2.5, -5}, {x, -2.5, 11}, FLOOR_LINE)
	}
	for k in -5 ..= 11 {
		z := f32(k)
		draw_world_line({-6, -2.5, z}, {14, -2.5, z}, FLOOR_LINE)
	}
	draw_world_box({x0, -0.25, z0}, {x1, 0, z1}, FURNITURE)
	// Felt lines on the table
	for k in 1 ..< 4 {
		z := z0 + (z1 - z0) * f32(k) / 4
		draw_world_line({x0, 0.001, z}, {x1, 0.001, z}, FLOOR_LINE)
	}
}

// The tile whose face is under (x, y), topmost and nearest first; -1 for none.
tile_at :: proc(x, y: f32) -> int {
	cam = make_cam()
	order, n := draw_order()
	for k := n - 1; k >= 0; k -= 1 {
		i := order[k]
		if !game.is_top(&state, i) {continue}
		q := top_quad(state.tiles[i])
		px: [4][2]f32
		ok := true
		for p, j in q {
			cp := to_cam(p)
			if cp.z < NEAR {ok = false}
			px[j][0], px[j][1] = project(cp)
		}
		if ok && inside(px, x, y) {return i}
	}
	return -1
}

inside :: proc(q: [4][2]f32, x, y: f32) -> bool {
	pos, neg := false, false
	for i in 0 ..< 4 {
		a, b := q[i], q[(i + 1) % 4]
		cr := (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0])
		if cr > 0 {pos = true}
		if cr < 0 {neg = true}
	}
	return !(pos && neg)
}

// --- Screen ----------------------------------------------------------------------------------

STRIP_Y :: 187

Button :: struct {
	label: string,
	cmd:   game.Command,
}
BUTTONS := [3]Button{{"H hint", .Hint}, {"U undo", .Undo}, {"N new deal", .New}}

clock :: proc(secs: f32) -> string {
	s := int(secs)
	return fmt.tprintf("%d:%02d", s / 60, s % 60)
}

draw :: proc() {
	clear_screen(BG)
	cam = make_cam()
	draw_table()
	order, n := draw_order()
	for k in 0 ..< n {draw_tile(order[k])}
	g := &state
	switch g.phase {
	case .Title:
		draw_title()
	case .Play:
		draw_hud()
	case .Won:
		draw_hud()
		draw_won()
	}
}

panel :: proc(x0, y0, x1, y1: f32) {
	pts := [8]f32{x0, y0, x1, y0, x1, y1, x0, y1}
	poly(&pts[0], 4, BG, 0.88, FURNITURE, false)
}

band :: proc(y0, y1: f32) {
	pts := [8]f32{0, y0, W, y0, W, y1, 0, y1}
	poly(&pts[0], 4, BG, 1, BG, false)
}

draw_hud :: proc() {
	g := &state
	// Solid bands behind the text, so no table or floor line runs through it (the user saw the status
	// line struck through, December 11, 2026).
	band(0, 12)
	if g.phase == .Play {band(STRIP_Y - 12, H)}
	draw_text(4, 9, fmt.tprintf("TILES %d", game.remaining(g)), TEXT, 1, false)
	draw_text(W / 2, 9, fmt.tprintf("PAIRS OPEN %d", game.moves(g)), TEXT if game.moves(g) > 0 else PICKED, 1, true)
	draw_text(W - 30, 9, clock(g.time), TEXT, 1, false)
	if g.phase != .Play {return}
	draw_text(W / 2, STRIP_Y - 4, game.status(g), DIM, 1, true)
	bw := f32(W) / f32(len(BUTTONS))
	for b, i in BUTTONS {
		x := bw * f32(i)
		pts := [8]f32{x + 2, STRIP_Y, x + bw - 2, STRIP_Y, x + bw - 2, H - 2, x + 2, H - 2}
		poly(&pts[0], 4, BG, 1, FLOOR_LINE, false)
		draw_text(x + bw / 2, H - 4, b.label, DIM, 1, true)
	}
}

draw_title :: proc() {
	panel(36, 36, W - 36, 160)
	draw_text(W / 2, 62, "PAIR THE TILES", TEXT, 2, true)
	draw_text(W / 2, 80, "Take the tiles off in matching pairs.", TEXT, 1, true)
	draw_text(W / 2, 92, "A tile can go when nothing lies on it", DIM, 1, true)
	draw_text(W / 2, 102, "and its left or right side is open.", DIM, 1, true)
	draw_text(W / 2, 118, "Arrows move the cursor  Space picks a tile", DIM, 1, true)
	draw_text(W / 2, 128, "H hint  U undo  N new deal  or click a tile", DIM, 1, true)
	draw_text(W / 2, 148, "Press Space or click to start", HILITE if int(anim * 2) % 2 == 0 else TEXT, 1, true)
	if state.cleared > 0 {
		draw_text(W / 2, 176, fmt.tprintf("Boards cleared %d   Best %s", state.cleared, clock(state.best)), DIM, 1, true)
	}
}

draw_won :: proc() {
	g := &state
	panel(60, 52, W - 60, 148)
	draw_text(W / 2, 74, "CLEARED!", PICKED, 2, true)
	draw_text(W / 2, 92, fmt.tprintf("Time %s%s", clock(g.time), "  (best!)" if g.new_best else ""), TEXT, 1, true)
	draw_text(W / 2, 104, fmt.tprintf("Hints %d   Undos %d   Shuffles %d", g.hints, g.undos, g.shuffles), DIM, 1, true)
	draw_text(W / 2, 116, fmt.tprintf("Boards cleared %d   Best %s", g.cleared, clock(g.best)), DIM, 1, true)
	draw_text(W / 2, 136, "Space or click: next deal", HILITE if int(anim * 2) % 2 == 0 else TEXT, 1, true)
}
