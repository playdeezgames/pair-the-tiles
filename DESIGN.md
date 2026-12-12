# Pair the Tiles: design record

## The user's decisions

- December 11, 2026: "a mahjong style pair matching game, in a similar visual style to load the truck and
  copy the tapes."
- December 11, 2026, after seeing the first build: "something closer to a top-down view, just at a slight
  angle so i can see the depth of the tile piles would be better. and no turning." The camera is fixed,
  looking north, pitched 74 degrees; the turn keys, buttons and sound are gone.

- December 11, 2026: "lets experiment with taking glyphs from game-icons.net". The user approved
  downloading 18 icons (16 by Lorc, the VHS by Caro Asercion, the cardboard box by Delapouite; CC BY 3.0).
  Each kind is one icon, filled as a vector onto the tile's face, in the kind's colour; blocked tiles show
  it at 45 percent. The old shapes remain only as a stand-in until the icons load.
- December 11, 2026: "swap the mushroom for something bolder"; the user picked Lorc's acorn from four
  offered. It takes the mushroom's kind (7, magenta).
- December 11, 2026: "swap the crown for enrage (enrage is what i use as my icon for my twitch stream)".
  Delapouite's enrage takes the crown's kind (2, cyan).

## Provisional choices (the agent's, December 11, 2026; confirm with the user)

- Working name "Pair the Tiles", after Load the Truck and Copy the Tapes.
- Original layout, not a classic one: 72 tiles on whole cells. Layer 0 is 8 by 5 plus a wing tile at each
  end of the middle row, layer 1 is 6 by 3, layer 2 is 4 by 3.
- Original faces, no mahjong suits: 6 wireframe shapes (circle, triangle, square, diamond, plus, cross) in
  3 colours (the box games' cyan, magenta and orange), 18 kinds, 4 tiles each. Any two of a kind match.
- Free rule: nothing on top and the left or right (along x) open.
- Every deal is built backwards (random free pairs taken from the full layout), so it can be cleared.
- Free tiles are drawn bright with a filled face; blocked ones dim.
- No pairs open: Space shuffles the tiles left, in their places (counted). If no shuffle can clear them (the
  last tiles stacked), U undoes and N deals anew. Undo goes back to the last shuffle.
- H hints a pair, and prefers one that doesn't strand the board.
- N mid-deal needs a second press. Win card: time, hints, undos, shuffles, boards cleared, best time.
- Boards cleared and the best time are kept in `localStorage`; the board itself is not saved.
- Controls: arrows or WASD move the cursor, Space or Enter picks; H, U (also Z, Backspace), N. The mouse
  points and clicks tiles, and a strip of buttons (hint, undo, new deal) sits at the bottom. Gamepad: d-pad
  or stick, A pick, X hint, B undo, Y new deal.
- Effect sounds only, no music.

## The user's findings

- December 11, 2026: the status line ("Space picks this tile." and the rest) looked crossed out, because the
  table's front edge ran through it. The top and bottom HUD lines now sit on solid bands.
