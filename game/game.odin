// Rules and state for Pair the Tiles: a mahjong-style pair matching game (tile solitaire). No JS here;
// the browser layer in src/web draws it in wireframe 3D and routes input.
package game

// The layout: 72 tiles in three layers on a whole-cell grid. Layer 0 is 8 by 5 with a wing tile at
// each end of the middle row, layer 1 is 6 by 3 on top, layer 2 is 4 by 3 on top of that.
N_TILES :: 72
SHAPES :: 6 // circle, triangle, square, diamond, plus, cross
COLOURS :: 3 // cyan, magenta, amber
KINDS :: SHAPES * COLOURS // 18 kinds, 4 tiles each
COPIES :: 4

// Grid spacing as the renderer draws it, so "nearest tile in that direction" matches the picture.
CELL_X :: 1.0
CELL_Z :: 1.3

Tile :: struct {
	x, y, z: int, // y is the layer
	kind:    int,
	alive:   bool,
}

Phase :: enum u8 {
	Title,
	Play,
	Won,
}

// Up, Down, Left and Right move the cursor in screen directions (north is up).
Command :: enum u8 {
	Up,
	Down,
	Left,
	Right,
	Select,
	Hint,
	Undo,
	New,
}

// Order matches SOUNDS in web/index.html.
Sound :: enum u8 {
	Step,
	Bump,
	Pick,
	Drop,
	Match,
	Undo,
	Shuffle,
	Won,
	Hint,
}

HINT_SECS :: 2.5
NOTE_SECS :: 3.0

Game :: struct {
	phase:     Phase,
	tiles:     [N_TILES]Tile,
	selected:  int, // -1 none
	cursor:    int, // -1 none
	history:   [N_TILES / 2][2]int,
	undo_n:    int,
	time:      f32,
	hints:     int,
	shuffles:  int,
	undos:     int,
	hint:      [2]int,
	hint_t:    f32,
	new_armed: bool,
	dead_end:  bool, // no pairs and no shuffle can make the rest clearable
	cleared:   int, // boards cleared, ever (kept by the page)
	best:      f32, // fastest clear in seconds, 0 none (kept by the page)
	new_best:  bool,
	note:      string,
	note_t:    f32,
	rng:       u64,
	sounds:    [16]Sound,
	n_sounds:  int,
}

new_game :: proc(seed: u64) -> Game {
	g: Game
	g.rng = seed ~ 0x9e3779b97f4a7c15
	g.phase = .Title
	new_deal(&g)
	g.phase = .Title
	return g
}

// --- Random numbers (splitmix64; no core:math/rand, see the vault's Gotchas on wasm RNG) ---------

next :: proc(g: ^Game) -> u64 {
	g.rng += 0x9e3779b97f4a7c15
	z := g.rng
	z = (z ~ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ~ (z >> 27)) * 0x94d049bb133111eb
	return z ~ (z >> 31)
}

below :: proc(g: ^Game, n: int) -> int {
	if n <= 1 {return 0}
	return int(next(g) % u64(n)) // modulo in u64: int is 32 bits on wasm
}

// --- Layout and the free rule ----------------------------------------------------------------

layout :: proc(g: ^Game) {
	n := 0
	put :: proc(g: ^Game, n: ^int, x, y, z: int) {
		g.tiles[n^] = {x = x, y = y, z = z, alive = true}
		n^ += 1
	}
	for z in 0 ..< 5 {for x in 0 ..< 8 {put(g, &n, x, 0, z)}}
	put(g, &n, -1, 0, 2)
	put(g, &n, 8, 0, 2)
	for z in 1 ..< 4 {for x in 1 ..< 7 {put(g, &n, x, 1, z)}}
	for z in 1 ..< 4 {for x in 2 ..< 6 {put(g, &n, x, 2, z)}}
	assert(n == N_TILES)
}

Live :: [N_TILES]bool

live_of :: proc(g: ^Game) -> (l: Live) {
	for t, i in g.tiles {l[i] = t.alive}
	return
}

occupied :: proc(g: ^Game, l: ^Live, x, y, z: int) -> bool {
	for t, i in g.tiles {
		if l[i] && t.x == x && t.y == y && t.z == z {return true}
	}
	return false
}

// A tile is free when nothing lies on it and its left or right (along x) is open.
free_in :: proc(g: ^Game, l: ^Live, i: int) -> bool {
	if !l[i] {return false}
	t := g.tiles[i]
	if occupied(g, l, t.x, t.y + 1, t.z) {return false}
	return !occupied(g, l, t.x - 1, t.y, t.z) || !occupied(g, l, t.x + 1, t.y, t.z)
}

is_free :: proc(g: ^Game, i: int) -> bool {
	if i < 0 || i >= N_TILES {return false}
	l := live_of(g)
	return free_in(g, &l, i)
}

// Nothing on top: the tile's face can be seen (and pointed at).
is_top :: proc(g: ^Game, i: int) -> bool {
	if i < 0 || i >= N_TILES || !g.tiles[i].alive {return false}
	l := live_of(g)
	t := g.tiles[i]
	return !occupied(g, &l, t.x, t.y + 1, t.z)
}

remaining :: proc(g: ^Game) -> int {
	n := 0
	for t in g.tiles {if t.alive {n += 1}}
	return n
}

// How many matching pairs can be taken right now.
moves :: proc(g: ^Game) -> int {
	l := live_of(g)
	count: [KINDS]int
	for i in 0 ..< N_TILES {if free_in(g, &l, i) {count[g.tiles[i].kind] += 1}}
	n := 0
	for c in count {n += c * (c - 1) / 2}
	return n
}

// A pair to hint at. It prefers a pair that leaves places that some deal could still clear, so a hint
// never walks into a dead end such as the last two tiles stacked on each other.
find_pair :: proc(g: ^Game) -> (a, b: int, ok: bool) {
	l := live_of(g)
	a, b = -1, -1
	for i in 0 ..< N_TILES {
		if !free_in(g, &l, i) {continue}
		for j in i + 1 ..< N_TILES {
			if !free_in(g, &l, j) || g.tiles[j].kind != g.tiles[i].kind {continue}
			if a < 0 {a, b, ok = i, j, true}
			after := l
			after[i], after[j] = false, false
			if places_clearable(g, after) {return i, j, true}
		}
	}
	return
}

// Whether the live places can be emptied two free tiles at a time, whatever their kinds (random tries,
// so a rare false "no" is possible; it only makes a hint less choosy).
places_clearable :: proc(g: ^Game, start: Live) -> bool {
	for _ in 0 ..< 40 {
		l := start
		for {
			free: [N_TILES]int
			nf, left := 0, 0
			for i in 0 ..< N_TILES {
				if l[i] {left += 1}
				if free_in(g, &l, i) {
					free[nf] = i
					nf += 1
				}
			}
			if left == 0 {return true}
			if nf < 2 {break}
			x := below(g, nf)
			y := below(g, nf - 1)
			if y >= x {y += 1}
			l[free[x]], l[free[y]] = false, false
		}
	}
	return false
}

// --- Dealing ---------------------------------------------------------------------------------
// A deal is built backwards: from the full layout, take away two random free tiles at a time and give
// them the same kind. Played forwards in the same order every pair is free together, so every deal
// (and every shuffle) can be cleared.

assign :: proc(g: ^Game, pairs: []int) -> bool {
	for _ in 0 ..< 400 {
		for i := len(pairs) - 1; i > 0; i -= 1 {
			j := below(g, i + 1)
			pairs[i], pairs[j] = pairs[j], pairs[i]
		}
		l := live_of(g)
		kinds: [N_TILES]int
		ok := true
		for p in pairs {
			free: [N_TILES]int
			nf := 0
			for i in 0 ..< N_TILES {
				if free_in(g, &l, i) {
					free[nf] = i
					nf += 1
				}
			}
			if nf < 2 {
				ok = false
				break
			}
			a := below(g, nf)
			b := below(g, nf - 1)
			if b >= a {b += 1}
			kinds[free[a]], kinds[free[b]] = p, p
			l[free[a]], l[free[b]] = false, false
		}
		if ok {
			for i in 0 ..< N_TILES {if g.tiles[i].alive {g.tiles[i].kind = kinds[i]}}
			return true
		}
	}
	return false
}

new_deal :: proc(g: ^Game) {
	layout(g)
	pairs: [N_TILES / 2]int
	for k in 0 ..< KINDS {
		pairs[k * 2], pairs[k * 2 + 1] = k, k
	}
	if !assign(g, pairs[:]) {
		// Never seen; a plain deal keeps the game going.
		for i in 0 ..< N_TILES {g.tiles[i].kind = i / COPIES}
	}
	g.phase = .Play
	g.selected = -1
	g.undo_n = 0
	g.time = 0
	g.hints, g.shuffles, g.undos = 0, 0, 0
	g.hint_t = 0
	g.new_armed = false
	g.dead_end = false
	g.new_best = false
	g.note, g.note_t = "", 0
	g.cursor = -1
	park_cursor(g, 3.5, 2)
}

// Deals the tiles still on the table again, keeping their places.
shuffle :: proc(g: ^Game) {
	count: [KINDS]int
	for t in g.tiles {if t.alive {count[t.kind] += 1}}
	pairs: [N_TILES / 2]int
	n := 0
	for c, k in count {
		for _ in 0 ..< c / 2 {
			pairs[n] = k
			n += 1
		}
	}
	if !assign(g, pairs[:n]) {
		g.dead_end = true
		sound(g, .Bump)
		say(g, "No shuffle can clear these. U undoes, N deals anew.")
		return
	}
	g.shuffles += 1
	g.undo_n = 0 // the kinds moved, so the old pairs can't come back
	g.selected = -1
	g.hint_t = 0
	sound(g, .Shuffle)
	say(g, "Shuffled.")
}

// --- Cursor ----------------------------------------------------------------------------------

DIR_FX := [4][2]f32{{0, -1}, {1, 0}, {0, 1}, {-1, 0}} // screen up, right, down, left (the camera looks north)

// The visible tile nearest a point (in cells).
park_cursor :: proc(g: ^Game, x, z: f32) {
	best, best_d := -1, f32(1e9)
	for t, i in g.tiles {
		if !is_top(g, i) {continue}
		dx, dz := (f32(t.x) - x) * CELL_X, (f32(t.z) - z) * CELL_Z
		d := dx * dx + dz * dz - f32(t.y) * 0.01
		if d < best_d {best, best_d = i, d}
	}
	g.cursor = best
}

// Moves the cursor to the nearest visible tile in a screen direction: 0 up, 1 right, 2 down, 3 left.
move_cursor :: proc(g: ^Game, screen: int) {
	if g.cursor < 0 || !is_top(g, g.cursor) {
		park_cursor(g, 3.5, 2)
		return
	}
	v := DIR_FX[screen]
	c := g.tiles[g.cursor]
	best, best_s := -1, f32(1e9)
	for t, i in g.tiles {
		if i == g.cursor || !is_top(g, i) {continue}
		dx, dz := f32(t.x - c.x) * CELL_X, f32(t.z - c.z) * CELL_Z
		along := dx * v[0] + dz * v[1]
		if along < 0.01 {continue}
		across := abs(dx * v[1] - dz * v[0])
		s := along + across * 2.5 - f32(t.y) * 0.01
		if s < best_s {best, best_s = i, s}
	}
	if best < 0 {
		sound(g, .Bump)
		return
	}
	g.cursor = best
	sound(g, .Step)
}

// --- Commands --------------------------------------------------------------------------------

sound :: proc(g: ^Game, s: Sound) {
	if g.n_sounds < len(g.sounds) {
		g.sounds[g.n_sounds] = s
		g.n_sounds += 1
	}
}

take_sounds :: proc(g: ^Game) -> []Sound {
	n := g.n_sounds
	g.n_sounds = 0
	return g.sounds[:n]
}

say :: proc(g: ^Game, s: string) {
	g.note, g.note_t = s, NOTE_SECS
}

press :: proc(g: ^Game, cmd: Command) {
	switch g.phase {
	case .Title:
		g.phase = .Play
		sound(g, .Pick)
		return
	case .Won:
		if cmd == .Select || cmd == .New {
			new_deal(g)
			sound(g, .Shuffle)
		}
		return
	case .Play:
	}
	if cmd != .New {g.new_armed = false}
	switch cmd {
	case .Up:
		move_cursor(g, 0)
	case .Right:
		move_cursor(g, 1)
	case .Down:
		move_cursor(g, 2)
	case .Left:
		move_cursor(g, 3)
	case .Select:
		select(g)
	case .Hint:
		hint(g)
	case .Undo:
		undo(g)
	case .New:
		if g.new_armed || remaining(g) == N_TILES {
			new_deal(g)
			sound(g, .Shuffle)
		} else {
			g.new_armed = true
			sound(g, .Bump)
			say(g, "Press N again to give up this deal.")
		}
	}
}

// Points at a tile and selects it (a click).
click :: proc(g: ^Game, i: int) {
	if g.phase != .Play {
		press(g, .Select)
		return
	}
	if !is_top(g, i) {return}
	g.cursor = i
	press(g, .Select)
}

select :: proc(g: ^Game) {
	if moves(g) == 0 && !g.dead_end {
		shuffle(g)
		return
	}
	c := g.cursor
	if c < 0 || !g.tiles[c].alive {return}
	if !is_free(g, c) {
		sound(g, .Bump)
		say(g, "Blocked: it needs nothing on top and its left or right open.")
		return
	}
	switch {
	case g.selected < 0:
		g.selected = c
		sound(g, .Pick)
	case g.selected == c:
		g.selected = -1
		sound(g, .Drop)
	case g.tiles[g.selected].kind == g.tiles[c].kind:
		a := g.selected
		g.tiles[a].alive, g.tiles[c].alive = false, false
		g.history[g.undo_n] = {a, c}
		g.undo_n += 1
		g.selected = -1
		g.hint_t = 0
		t := g.tiles[c]
		park_cursor(g, f32(t.x), f32(t.z))
		if remaining(g) == 0 {
			win(g)
		} else {
			sound(g, .Match)
			if moves(g) == 0 {say(g, "No pairs left. Space shuffles.")}
		}
	case:
		g.selected = c
		sound(g, .Pick)
	}
}

win :: proc(g: ^Game) {
	g.phase = .Won
	g.cleared += 1
	g.new_best = g.best == 0 || g.time < g.best
	if g.new_best {g.best = g.time}
	g.cursor = -1
	sound(g, .Won)
}

hint :: proc(g: ^Game) {
	a, b, ok := find_pair(g)
	if !ok {
		sound(g, .Bump)
		say(g, "No pairs left. Space shuffles." if !g.dead_end else "No shuffle can clear these. U undoes, N deals anew.")
		return
	}
	g.hint = {a, b}
	g.hint_t = HINT_SECS
	g.hints += 1
	sound(g, .Hint)
}

undo :: proc(g: ^Game) {
	if g.undo_n == 0 {
		sound(g, .Bump)
		say(g, "Nothing to undo." if g.shuffles == 0 else "Nothing to undo since the shuffle.")
		return
	}
	g.undo_n -= 1
	p := g.history[g.undo_n]
	g.tiles[p[0]].alive, g.tiles[p[1]].alive = true, true
	g.selected = -1
	g.hint_t = 0
	g.dead_end = false
	g.cursor = p[1]
	g.undos += 1
	sound(g, .Undo)
}

update :: proc(g: ^Game, dt: f32) {
	if g.phase == .Play {g.time += dt}
	g.hint_t = max(0, g.hint_t - dt)
	g.note_t = max(0, g.note_t - dt)
}

// The bottom line: what pressing would do now.
status :: proc(g: ^Game) -> string {
	if g.note_t > 0 {return g.note}
	if g.dead_end {return "No shuffle can clear these. U undoes, N deals anew."}
	if moves(g) == 0 {return "No pairs left. Space shuffles."}
	if g.new_armed {return "Press N again to give up this deal."}
	if g.cursor < 0 {return ""}
	if !is_free(g, g.cursor) {return "Blocked: nothing on top, and left or right open."}
	if g.selected < 0 {return "Space picks this tile."}
	if g.selected == g.cursor {return "Space puts it back."}
	if g.tiles[g.selected].kind == g.tiles[g.cursor].kind {return "Space takes the pair."}
	return "Not a match. Space picks this one instead."
}
