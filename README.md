# Disorder - Item Manager Debug

Developer tools for [Disorder - Item Manager](https://github.com/lumberingAutomaton/disorder-itemmanager). Not for
players: it lives in its own repo so a clone of the Item Manager has none of it.

**Install.** Check this repo out beside the Item Manager's (`~/Source/disorder-itemmanager-debug` next to
`~/Source/disorder-itemmanager`), and put it in the game as its own addon folder,
`Interface/AddOns/Disorder_ItemManager_Debug` (a copy or a symlink; the folder name must match the `.toc`). Restart
the game the first time. It needs the Item Manager and loads after it.

**How it works.** While it's loaded, the Item Manager's settings show a Debug group; without it, players never see
any of it, and none of it runs. It works on the Item Manager from outside, through the `DisorderItemManager` global
(the Item Manager's namespace), so it follows the Item Manager's internals: keep the two repos in step. What it
records (the sort trace, recent sorts, the bag scan, its own settings) is kept in its own save,
`SavedVariables/Disorder_ItemManager_Debug.lua`, so a player's save never holds any of it. Its files:
`Debug.lua` (the saved data, the trace, the test lanes, Tools and Files) and `Bench.lua` (frame
timing, recent sorts, scrambles, the status line, Testing; it adds the Debug group), `BagViewLog.lua` (the bag view's log)
and `LiveProbe.lua` (the live probe).

**Checks.** The Item Manager's checks (`dev/` there) cover this addon too when this repo sits beside it: the globals
check, the words check, the `.toc` check and the settings click-through, which installs this addon into a mocked
window.

**The tools:**
- **Testing:** scramble the real bags with a seed (Drift, Minimal, Full or Maximal: swaps from a few to every
  slot; the same seed on the same bags makes the same mess), then open them: the Item Manager's view should look
  just the same. An optional status line under the bag's search box shows what the last run cost (hover for
  details), and the section lists recent runs: merges and scrambles.
- **Swap lanes** (in Tools): how many swaps may wait for the game at once, 1 to 10, for each kind of sort:
  auto-sort with the bags closed, and at full speed: auto-sort when the bags open mid-sort, and scrambles.
  Players get 6, with one swap sent per frame. `One swap sent per frame` sends each swap in a frame of its own, so no frame carries several
  swaps' work, while the lanes still let several wait. For finding what the game takes; read the results with
  `lua dev/trace_report.lua <SavedVariables/Disorder_ItemManager_Debug.lua> [sorts]` (in this repo): every sort in order, then a
  summary per setting (swaps per second, the game's answer time, the most sent in one frame, frame cost, drops).
- **Tools:** `Auto-sort status` (what auto-sort is waiting for, what the last sort cost), `Scan bags` (every
  item's class, subclass, quality, flags and place in chat, saved for `dev/sim.lua` after a `/reload`),
  `Mute test` (the item sounds muted for 15 seconds), `Cancel sort`, `Tooltip probe` (every item's tooltip read
  both ways, C_TooltipInfo and a hidden tooltip, timed, with the lines; again at 2 and 10 seconds, with each item's
  use spell and whether its "Use:" line has loaded; in `tooltipProbe` after a /reload), `Custom re-reads` (every
  tooltip a Custom has read, read again; lists each one that read differently since login, the lines gained and
  lost; in `customRereads` after a /reload).
- **Corners** (in Tools, 2026-12-16): each click the next way to finish the borders' outer corners: cut (as they
  were), square, or at 45 degrees 2 or 3 pixels in. The bag redraws at once; kept across a /reload.
- **Live probe** (in Tools, 2026-12-15: the bag customizer's first step): `Shift the bag`, with your bags open: 3
  seconds later every button moves one place along, 3 more and the Item Manager lays the bag out again in its order;
  point at an item first, or hold one. Before and after each: what the pointer is on, the tooltip's owner and item,
  what's on the cursor, at once, a frame later and 0.2 s later. `Drop target`: a box beside the bag; drop an item from
  the bag on it: what the cursor held, the cursor cleared so the item goes back, and the slots still locked 0.2 s
  later. Both in the bag view log and in chat.
- **Bag view log** (always on): each time the Item Manager's bag view lays the Combined Backpack out, how many
  buttons, its time and what called it; a button moved by something else; every action the game blocked or forbade
  (also said in chat). In `bagViewLog` after a /reload.
- **Files:** the version the game read from the `.toc`, and every file **Disorder** expects, each marked
  loaded or missing. A missing file means the install is incomplete.
