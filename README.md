# Disorder - Item Manager Debug

Developer tools for [Disorder - Item Manager](https://github.com/lumberingAutomaton/disorder-itemmanager). Not for
players: it lives in its own repo so a clone of the Item Manager has none of it.

**Install.** Check this repo out beside the Item Manager's (`~/Source/disorder-itemmanager-debug` next to
`~/Source/disorder-itemmanager`), and put it in the game as its own addon folder,
`Interface/AddOns/Disorder_ItemManager_Debug` (a copy or a symlink; the folder name must match the `.toc`). Restart
the game the first time. It needs the Item Manager and loads after it.

**How it works.** While it's loaded, `/dim debug` opens the Item Manager's bag panel on a Debug view, with no tab
(Sorting, Options or Saves leave it); without it, players never see any of it, and none of it runs. Since
2026-12-16 the Debug view is "the place for probes and experiments": a new probe goes there. It works on the Item
Manager from outside, through the `DisorderItemManager` global (the Item Manager's namespace), so it follows the Item
Manager's internals: keep the two repos in step. What it records (the sort trace, the bag scan, the bag view log, the
scramble's mode and seed, Custom re-reads) is kept in its own save, `SavedVariables/Disorder_ItemManager_Debug.lua`,
so a player's save never holds any of it. Its files: `Debug.lua` (the saved data, the trace, the Debug view and its
tools) and `BagViewLog.lua` (the bag view's log).

**Checks.** The Item Manager's checks (`dev/` there) cover this addon too when this repo sits beside it: the globals
check, the words check, the `.toc` check and the settings click-through, which installs this addon into a mocked
game and uses the Debug view.

**The Debug view:**
- **Scramble:** swaps items about in the real bags with a seed (Drift, Minimal, Full or Maximal: from a few swaps to
  every slot; the same seed on the same bags makes the same mess), to check the bag view keeps its order.
- **Custom re-reads:** every tooltip a Custom has read, read again; lists each one that read differently since
  login, the lines gained and lost; in `customRereads` after a /reload.
- **Scan bags:** every item's class, subclass, quality, flags and place in chat, saved for `dev/sim.lua` after a
  `/reload`.

**Recording, no buttons:**
- **The sort trace:** every step of every merge and scramble, in `sortTrace`; read it with
  `lua dev/trace_report.lua <SavedVariables/Disorder_ItemManager_Debug.lua> [sorts]` (in this repo).
- **The bag view log:** each time the Item Manager's bag view lays the Combined Backpack out, how many buttons, its
  time and what called it; a button moved by something else; every action the game blocked or forbade (also said in
  chat). In `bagViewLog` after a /reload.

Gone 2026-12-16 (step 6a of the bag customizer): Files, Testing's recent sorts and frame timing, the status line in
the bag, Auto-sort status, Cancel sort, Mute test, Tooltip probe, the live probe, Swap lanes, Clear sort trace and
Corners. They're in the history if one is wanted again.
