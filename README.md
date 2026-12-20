# Disorder - Item Manager Debug

Developer tools for [Disorder - Item Manager](https://github.com/lumberingAutomaton/disorder-itemmanager). Not for
players: it lives in its own repo so a clone of the Item Manager has none of it.

**Install.** Check this repo out beside the Item Manager's (`~/Source/disorder-itemmanager-debug` next to
`~/Source/disorder-itemmanager`), and put it in the game as its own addon folder,
`Interface/AddOns/Disorder_ItemManager_Debug` (a copy or a symlink; the folder name must match the `.toc`). It needs
the Item Manager and loads after it.

**How it works.** While it's loaded, `/dim debug` opens the Item Manager's bag panel on a Debug view, with no tab
(Sorting, Options or Saves leave it); `/dim` with anything else does what it always does. Without this addon, players
never see any of it, and none of it runs. The Debug view is the place for probes and experiments: a new probe goes
there. It works on the Item Manager from outside, through the `DisorderItemManager` global (the Item Manager's
namespace), using only what the Item Manager offers outside tools; the Item Manager never knows it's there, so it
follows the Item Manager's internals: keep the two repos in step. What it records (the sort trace, the bag scan, the
bag view log, the scramble's mode and seed, Custom re-reads) is kept in its own save,
`SavedVariables/Disorder_ItemManager_Debug.lua`, so a player's save never holds any of it. Its files: `Debug.lua`
(the saved data, the trace, the Debug view and its tools, `/dim debug`) and `BagViewLog.lua` (the bag view's log).

**Checks.** `sh dev/run.sh`, from this repo, with the Item Manager beside it: a globals check over this addon's files,
and `dev/check.lua`, which loads both addons against mocked frames and checks `/dim debug`, the scramble's plan against
mocked bags, the Debug view, the bag view log and the trace report. The Item Manager's own checks don't cover this
addon.

**The Debug view:**
- **Scramble:** swaps items between real slots in the bags, with a seed (Drift, Minimal, Full or Maximal: from a few
  swaps to every slot; the same seed on the same bags makes the same mess), to check the bag view keeps its order
  while the bags change under it. The swaps are made by the Item Manager's own move engine (`Sort.Run`, the one its
  merges use) with this addon's plan. A swap between two stacks of the same item is passed over (the game would merge
  them), and one touching a locked slot is skipped and counted.
- **Custom re-reads:** every tooltip a Custom has read, read again; lists each one that read differently since
  login, the lines gained and lost; in `customRereads` after a /reload.
- **Scan bags:** every item's class, subclass, quality, flags and place in chat, saved for the Item Manager's
  `Tests/sim.lua` after a `/reload`.
- **Errors:** what the Item Manager caught and kept quiet about (`ns.Errors`), with a live count on the view; the
  button lists them in chat (Shift-click for their stacks), Clear forgets them.
- **Auto-sort:** a live line of what the merge of partial stacks is waiting for (`AutoSort.Blockers`).

**Recording, no buttons:**
- **The sort trace:** every step of every run of the move engine (merges and scrambles), and the bag panel's menu
  actions, in `sortTrace`; read it with
  `lua dev/trace_report.lua <SavedVariables/Disorder_ItemManager_Debug.lua> [runs | panel]`.
- **The bag view log:** each time the Item Manager's bag view lays the Combined Backpack out, how many buttons and its
  time; every action the game blocked or forbade (also said in chat). In `bagViewLog` after a /reload.
