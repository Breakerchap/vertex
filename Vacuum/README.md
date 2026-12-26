# Vacuum

Open **Vacuum** from the Vertex menu. From **Level editor**, choose **Vacuum editor** and **Square editor** to switch modes with both drafts intact.

## Editor

- In **Build**, choose **Particle** and click a sprite in the searchable palette to paint that particle. Right-click a hex or use **Inspect** to pick up its particle or remove an individual piece.
- Choose **Detector** and click a hex. Add requirements from the palette and adjust quantities with **−** and **+**. **Copy recipe** lets you paint more detectors with the same requirements. The board centres requirements inside an empty detector and shows them below the occupant when a particle shares the hex.
- Use the **Inventory** tab to add starting particles and adjust their counts. **Board settings** contains the size, title, and hint. Open **File → Edit source** to work directly with declarations, or use **Playtest** to try the current draft.
- On narrow screens, **Hide tools** gives the board more room while keeping the active brush. Short windows have separate **Show board** and **Show tools** views. Press **1–5** to switch build tools from the keyboard.

## Turns and scoring

- Choose a particle and a highlighted destination. Photons, neutrinos, and gluons travel two hexes in a straight line with a clear intermediate hex. Slow particles spend the first turn preparing and move on the second. A Higgs slows all neighbours to one hex over two turns. A slow move can be interrupted when the particle is displaced, reacts, or decays during its first turn.
- Inventory particles start ageing when placed. Placing a particle or choosing **Wait** takes one turn. Particles unstable in Vertex decay after five elapsed turns on the board.
- A moving Z pushes a line of particles one hex when there is room. After each turn, W+ draws adjacent particles onto its hex and W− pushes neighbours away one hex if they can enter the next hex. A particle can drift once per turn. Select an individual particle in the sidebar when two or more share a hex.
- Reactions take place when a move or placement reaches an occupied hex. The first product goes on the reaction hex. If the incoming particle moved from the board, the second product goes on its original hex. When a particle decays, the first product stays on its original hex.
- Choose a highlighted unoccupied neighbour of the reaction or decay hex for each remaining product. These choices cost no extra turns. A move or inventory placement that would leave too little room for its products is unavailable, and a crowded decay waits until a turn with enough space.
- Detectors consume particles and can require multiple copies or different types. Exact types take priority over quark families, then `any`. Win by emptying the board and inventory and satisfying every detector. The score is the total number of turns. **Undo** reverses one action, including both turns of a slow move.

## File format

Use Vertex-style declarations with a `width x height;` board size. Optional metadata includes `title:`, `hint:`, and `order:`. Start coordinates at the bottom left. Odd-numbered columns are offset half a hex upwards. Comments start with `#`.

| Declaration | Fields |
| --- | --- |
| `particle` | `{x=0, y=0, [electron]}` |
| `detector` | `{x=0, y=0, [photon, photon, up]}` |
| `wall` | `{x=0, y=0}` |
| `inventory` | `{[electron, positron]}` |

Each detector list item is one delivery. Use a specific type such as `up_r`, a quark family such as `up`, or `any`. Detectors are floor cells. A matching particle is consumed on arrival, including at setup. Other particles can occupy and cross detector cells.

Save custom puzzles to `user://vacuum_levels` to list them in **Custom puzzles**. Put each chapter’s five curated `.vlevel` files beside its `.level` files under `Levels/`. Vacuum checks chapter files against the cumulative particle introductions in `vacuum_catalog.gd`. For the verified Endless sequence, place manually verified files in `Levels/Vacuum/Endless/` with unique `order:` values from 1 to 100. Each clear unlocks the next verified puzzle in sequence.
