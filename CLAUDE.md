# Disorder - Item Manager Debug

Developer tools for Disorder - Item Manager, which lives beside this repo in `../disorder-itemmanager`. Start
from that repo's `CLAUDE.md`: its docs and working rules cover this addon too. This addon follows the
Item Manager's internals (through the `DisorderItemManager` global), so the two change together.

- What's here and how it works: `README.md`.
- This addon uses only what the Item Manager offers outside tools; changes for it are made here, not in the Item
  Manager.
- A change is done when `sh dev/run.sh` passes (from this repo; it loads the Item Manager from beside it).
- `dev/trace_report.lua <SavedVariables/Disorder_ItemManager_Debug.lua>` summarises the sort trace.
