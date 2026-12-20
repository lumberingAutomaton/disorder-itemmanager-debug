#!/bin/sh
# This addon's checks: sh dev/run.sh. Needs the Item Manager checked out beside this repo (../disorder-itemmanager),
# which dev/check.lua loads; nothing there is changed. One line each, a failure's last lines under it. Exits non-zero
# if anything failed.
cd "$(dirname "$0")/.." || exit 1
status=0

run() {
	name=$1
	shift
	out=$( (ulimit -v 1000000; timeout 60 "$@") 2>&1 )
	if [ $? -eq 0 ]; then
		echo "ok    $name"
	else
		echo "FAIL  $name"
		echo "$out" | tail -15 | sed 's/^/      /'
		status=1
	fi
}

[ -f ../disorder-itemmanager/Disorder_ItemManager.toc ] || { echo "FAIL  the Item Manager isn't beside this repo"; exit 1; }
run globals sh dev/check_globals.sh
run check lua dev/check.lua
exit $status
