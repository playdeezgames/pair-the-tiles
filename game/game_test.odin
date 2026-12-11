#+build !js
package game

import "core:testing"

started :: proc(seed: u64) -> Game {
	g := new_game(seed)
	press(&g, .Select) // past the title
	return g
}

@(test)
deal_has_four_of_each_kind :: proc(t: ^testing.T) {
	for seed in 1 ..= 20 {
		g := started(u64(seed))
		count: [KINDS]int
		for tile in g.tiles {
			testing.expect(t, tile.alive)
			count[tile.kind] += 1
		}
		for c in count {testing.expect_value(t, c, COPIES)}
	}
}

@(test)
free_rule :: proc(t: ^testing.T) {
	g := started(7)
	at :: proc(g: ^Game, x, y, z: int) -> int {
		for tile, i in g.tiles {if tile.alive && tile.x == x && tile.y == y && tile.z == z {return i}}
		return -1
	}
	testing.expect(t, is_free(&g, at(&g, -1, 0, 2)), "a wing is free")
	testing.expect(t, !is_free(&g, at(&g, 0, 0, 2)), "next to a wing and a neighbour: blocked")
	testing.expect(t, is_free(&g, at(&g, 0, 0, 0)), "a row end on the floor")
	testing.expect(t, !is_free(&g, at(&g, 3, 0, 0)), "the middle of a row")
	testing.expect(t, !is_free(&g, at(&g, 2, 1, 2)), "covered by layer 2")
	testing.expect(t, is_free(&g, at(&g, 2, 2, 2)), "a top row end")
	testing.expect(t, !is_free(&g, at(&g, 3, 2, 2)), "a top row middle")
}

// Plays random pairs (shuffling when none are left); a dead end starts the deal over. Every deal is
// built to be clearable, so some order clears it.
play_out :: proc(g: ^Game) -> bool {
	start := g^
	for attempt in 0 ..< 200 {
		g^ = start
		g.rng += u64(attempt) * 12345
		for _ in 0 ..< 400 {
			if g.phase == .Won {return true}
			if g.dead_end {break}
			l := live_of(g)
			free: [N_TILES]int
			nf := 0
			for i in 0 ..< N_TILES {
				if free_in(g, &l, i) {
					free[nf] = i
					nf += 1
				}
			}
			pa, pb: [N_TILES * N_TILES / 2]int
			np := 0
			for i in 0 ..< nf {
				for j in i + 1 ..< nf {
					if g.tiles[free[i]].kind == g.tiles[free[j]].kind {
						pa[np], pb[np] = free[i], free[j]
						np += 1
					}
				}
			}
			if np == 0 {
				select(g) // shuffles
				continue
			}
			k := below(g, np)
			g.cursor = pa[k]
			press(g, .Select)
			g.cursor = pb[k]
			press(g, .Select)
		}
	}
	return false
}

@(test)
deals_clear :: proc(t: ^testing.T) {
	for seed in 1 ..= 30 {
		g := started(u64(seed))
		testing.expectf(t, play_out(&g), "seed %d did not clear", seed)
		testing.expect_value(t, g.cleared, 1)
		testing.expect(t, g.best > 0 || g.time == 0)
	}
}

@(test)
undo_restores_the_pair :: proc(t: ^testing.T) {
	g := started(3)
	a, b, _ := find_pair(&g)
	g.cursor = a
	press(&g, .Select)
	testing.expect_value(t, g.selected, a)
	g.cursor = b
	press(&g, .Select)
	testing.expect_value(t, remaining(&g), N_TILES - 2)
	press(&g, .Undo)
	testing.expect_value(t, remaining(&g), N_TILES)
	testing.expect(t, g.tiles[a].alive && g.tiles[b].alive)
	press(&g, .Undo)
	testing.expect_value(t, g.undos, 1)
}

@(test)
blocked_tile_is_refused :: proc(t: ^testing.T) {
	g := started(5)
	for i in 0 ..< N_TILES {
		if is_top(&g, i) && !is_free(&g, i) {
			g.cursor = i
			press(&g, .Select)
			testing.expect_value(t, g.selected, -1)
			return
		}
	}
	testing.fail(t)
}

@(test)
mismatch_switches_the_pick :: proc(t: ^testing.T) {
	g := started(11)
	l := live_of(&g)
	first := -1
	for i in 0 ..< N_TILES {
		if !free_in(&g, &l, i) {continue}
		if first < 0 {
			first = i
		} else if g.tiles[i].kind != g.tiles[first].kind {
			g.cursor = first
			press(&g, .Select)
			g.cursor = i
			press(&g, .Select)
			testing.expect_value(t, g.selected, i)
			testing.expect_value(t, remaining(&g), N_TILES)
			return
		}
	}
	testing.fail(t)
}

@(test)
cursor_moves_on_screen :: proc(t: ^testing.T) {
	g := started(2)
	g.cursor = 0 // (0, 0, 0): the back-left floor corner
	press(&g, .Right)
	testing.expect_value(t, g.tiles[g.cursor].x, 1)
	testing.expect_value(t, g.tiles[g.cursor].z, 0)
	g.cursor = 0
	press(&g, .Down)
	testing.expect_value(t, g.tiles[g.cursor].x, 0)
	testing.expect_value(t, g.tiles[g.cursor].z, 1)
	g.cursor = 0
	press(&g, .Up) // nothing further north
	testing.expect_value(t, g.cursor, 0)
}

@(test)
new_needs_two_presses_mid_deal :: proc(t: ^testing.T) {
	g := started(9)
	a, b, _ := find_pair(&g)
	g.cursor = a
	press(&g, .Select)
	g.cursor = b
	press(&g, .Select)
	press(&g, .New)
	testing.expect_value(t, remaining(&g), N_TILES - 2)
	press(&g, .New)
	testing.expect_value(t, remaining(&g), N_TILES)
}
