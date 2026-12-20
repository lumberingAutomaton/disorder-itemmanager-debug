#!/bin/sh
# Fail if any of this addon's files reads or writes a global that isn't a known WoW API, Lua library, the Item
# Manager's or this addon's own. Catches a local used above where it's declared, and typos.
# Usage: sh dev/check_globals.sh   (from this repo's folder). Add new legitimate names to ALLOWED.
ALLOWED="_G ipairs pairs print select table tonumber tostring type math string date
CreateFrame GetTime InCombatLockdown IsShiftKeyDown SlashCmdList
DisorderItemManager DisorderItemManagerDebugDB"
status=0
for f in $(grep -E '\.lua\s*$' Disorder_ItemManager_Debug.toc | tr -d '\r'); do
	luac -p "$f" || { status=1; continue; }
	for name in $(luac -p -l "$f" | grep -E '(GET|SET)TABUP.*_ENV' | grep -oE '"[A-Za-z_][A-Za-z_0-9]*"' | tr -d '"' | sort -u); do
		case " $(echo $ALLOWED) " in
			*" $name "*) ;;
			*) echo "$f: unexpected global '$name'"; status=1 ;;
		esac
	done
done
[ $status -eq 0 ] && echo "globals OK"
exit $status
