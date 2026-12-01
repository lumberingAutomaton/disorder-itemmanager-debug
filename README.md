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
`Debug.lua` (the saved data, the trace, the test lanes, the red overlay, Tools and Files) and `Bench.lua` (frame
timing, recent sorts, scrambles, the status line, Testing; it adds the Debug group).

**Checks.** The Item Manager's checks (`dev/` there) cover this addon too when this repo sits beside it: the globals
check, the words check, the `.toc` check and the settings click-through, which installs this addon into a mocked
window.

**The tools:**
- **Testing:** scramble the bags with a seed (Drift, Minimal, Full or Maximal; the same seed on the same
  sorted bag makes the same mess), then let auto-sort clean up. An optional status line under the bag's
  search box shows what the last sort cost (hover for details), and the section lists recent sorts.
- **Swap lanes** (in Tools): how many swaps may wait for the game at once, 1 to 10, for each kind of sort:
  auto-sort with the bags closed, auto-sort when the bags open mid-sort, Ordering edits, and the sort button.
  Players get 6, with one swap sent per frame. `One swap sent per frame` sends each swap in a frame of its own, so no frame carries several
  swaps' work, while the lanes still let several wait. For finding what the game takes; read the results with
  `lua dev/trace_report.lua <SavedVariables/Disorder_ItemManager_Debug.lua> [sorts]` (in this repo): every sort in order, then a
  summary per setting (swaps per second, the game's answer time, the most sent in one frame, frame cost, drops).
- **Tools:** `Auto-sort status` (what auto-sort is waiting for, what the last sort cost), `Scan bags` (every
  item's class, subclass, quality, flags and place in chat, saved for `dev/sim.lua` after a `/reload`),
  `Mute test` (the item sounds muted for 15 seconds), `Cancel sort`.
- **Files:** the version the game read from the `.toc`, and every file **Disorder** expects, each marked
  loaded or missing. A missing file usually means the game needs a full restart.
- **Red overlay on locked items:** any bag item the game has locked gets a red overlay over its whole slot as
  soon as the game reports it, and loses it when it unlocks. A normal move flashes red for a moment; an item that stays red is
  stuck (a move the game never answered; switching to another character and back frees it).
