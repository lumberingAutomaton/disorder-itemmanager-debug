-- Reads the sort trace (DisorderItemManagerDebugDB.sortTrace, in the debug addon's save): what the Item Manager's move
-- engine (Bags/Sort.lua) did in each run, a merge or a scramble.
-- Three parts:
-- 1. Every run in the trace, in order: its kind, paced or full speed (and whether it hurried), moves, rounds, seconds,
--    moves per second, the game's median answer time, moves the game never answered, slots it planned around, and how
--    it ended when it didn't finish.
-- 2. A summary per kind and pacing.
-- 3. How many of the bag panel's lines ("bag:", menu actions) the trace also holds; listed with "panel".
-- Usage: lua dev/trace_report.lua <WTF/Account/<account>/SavedVariables/Disorder_ItemManager_Debug.lua> [runs | panel]
--   runs: how many of the newest runs to list (40).
local USAGE = "usage: lua dev/trace_report.lua <SavedVariables/Disorder_ItemManager_Debug.lua> [runs | panel]"
local path = assert(arg[1], USAGE)
local showPanel = arg[2] == "panel"
local listCount = tonumber(arg[2]) or 40
dofile(path)
local trace = (DisorderItemManagerDebugDB or {}).sortTrace or {}

local runs, panel = {}, {}
local cur

for _, line in ipairs(trace) do
	local t, what, rest = line:match("^([%d.]+) (%S+) ?(.*)$")
	local tn = tonumber(t)
	if not what then
		-- not a trace line
	elseif what == "bag:" then
		panel[#panel + 1] = line
	elseif what == "start" then
		local kind, pacing = rest:match("^(%S+) (.*)$")
		cur = { t0 = tn, kind = kind or rest, paced = pacing == "paced", moves = 0, rounds = 0, answers = {},
			drops = 0, stuck = 0, ignored = 0, unmatched = 0, skipped = 0, replans = 0 }
		runs[#runs + 1] = cur
	elseif cur and what == "round" then
		cur.rounds = cur.rounds + 1
	elseif cur and what == "move" then
		cur.moves = cur.moves + 1
	elseif cur and what == "hurried:" then
		cur.hurried = true
	elseif cur and what == "landed" then
		for ms in (rest:match("ms (.*)$") or ""):gmatch("%d+") do
			cur.answers[#cur.answers + 1] = tonumber(ms)
		end
	elseif cur and what == "not" and rest:match("^landed") then
		cur.drops = cur.drops + (tonumber(rest:match("s: (%d+) moves")) or 1)
	elseif cur and what == "gave" then
		local verdict = rest:match("^up on swap: (%S+)")
		if verdict and cur[verdict] then
			cur[verdict] = cur[verdict] + 1
		end
	elseif cur and what == "skipping" then
		cur.skipped = cur.skipped + 1
	elseif cur and what == "locked" then
		cur.replans = cur.replans + 1
	elseif cur and what == "stop" then
		cur.t1, cur.ok = tn, rest:match("^ok") ~= nil
		cur.message = rest:gsub("^not ok ?", ""):gsub("^ok ?", "")
		cur = nil
	end
end

local function Pacing(r)
	return r.paced and (r.hurried and "paced>hurried" or "paced") or "full speed"
end

local function Median(list)
	if #list == 0 then
		return nil
	end
	local c = {}
	for i, v in ipairs(list) do
		c[i] = v
	end
	table.sort(c)
	return c[math.ceil(#c / 2)]
end

local function Num(v, fmt)
	return v and fmt:format(v) or "-"
end

-- 1. Every run, in order. Runs that moved nothing (a merge finding no partial stacks) are counted, not listed.
print(("%d trace lines, %d runs"):format(#trace, #runs))
print()
print(("%-9s %-9s %-14s %6s %6s %6s %7s %9s %6s %7s  %s"):format("started", "kind", "pacing", "moves", "rounds", "secs",
	"moves/s", "answer ms", "drops", "skipped", "ended"))
local listed, empty, running = {}, 0, 0
for _, r in ipairs(runs) do
	if not r.t1 then
		running = running + 1
	elseif r.moves > 0 then
		listed[#listed + 1] = r
	else
		empty = empty + 1
	end
end
for i = math.max(1, #listed - listCount + 1), #listed do
	local r = listed[i]
	local secs = r.t1 - r.t0
	local verdicts = {}
	for _, v in ipairs({ "stuck", "ignored", "unmatched" }) do
		if r[v] > 0 then
			verdicts[#verdicts + 1] = r[v] .. " " .. v
		end
	end
	print(("%-9.2f %-9s %-14s %6d %6d %6.1f %7.1f %9s %6s %7d  %s"):format(r.t0, r.kind, Pacing(r), r.moves, r.rounds,
		secs, secs > 0 and r.moves / secs or 0, Num(Median(r.answers), "%d"),
		r.drops .. (#verdicts > 0 and (" (" .. table.concat(verdicts, ", ") .. ")") or ""), r.skipped,
		r.ok and "finished" or r.message))
end
print(("%d more runs moved nothing.%s"):format(empty,
	running > 0 and (" %d had no end in the trace (a /reload mid-run, or still running)."):format(running) or ""))

-- 2. Per kind and pacing.
local groups, order = {}, {}
for _, r in ipairs(runs) do
	if r.t1 and r.moves > 0 then
		local k = r.kind .. " " .. Pacing(r)
		local G = groups[k]
		if not G then
			G = { runs = 0, moves = 0, secs = 0, answers = {}, drops = 0, stuck = 0, ignored = 0, skipped = 0,
				replans = 0, unfinished = 0 }
			groups[k] = G
			order[#order + 1] = k
		end
		G.runs = G.runs + 1
		G.moves = G.moves + r.moves
		G.secs = G.secs + (r.t1 - r.t0)
		G.drops, G.stuck, G.ignored = G.drops + r.drops, G.stuck + r.stuck, G.ignored + r.ignored
		G.skipped, G.replans = G.skipped + r.skipped, G.replans + r.replans
		G.unfinished = G.unfinished + (r.ok and 0 or 1)
		for _, a in ipairs(r.answers) do
			G.answers[#G.answers + 1] = a
		end
	end
end
table.sort(order)
print()
print(("%-26s %5s %6s %7s %9s %6s %6s %7s %7s %7s %10s"):format("kind and pacing", "runs", "moves", "moves/s",
	"answer ms", "drops", "stuck", "ignored", "skipped", "replans", "unfinished"))
for _, k in ipairs(order) do
	local G = groups[k]
	print(("%-26s %5d %6d %7.1f %9s %6d %6d %7d %7d %7d %10d"):format(k, G.runs, G.moves,
		G.secs > 0 and G.moves / G.secs or 0, Num(Median(G.answers), "%d"), G.drops, G.stuck, G.ignored, G.skipped,
		G.replans, G.unfinished))
end
print("answer ms: the median time from a move sent to the game showing it landed.")
print("drops: moves not seen landing within 2 s; of those, stuck = slots still locked, ignored = the game never")
print("carried it out (as at a battleground's end), unmatched = it went through, but not as expected.")
print("skipped: locked slots planned around (items in use, stuck items, a vendor holding them).")
print("replans: rounds cut short because a slot locked after planning.")
print("paced>hurried: a paced merge that finished at full speed because the bags opened.")

-- 3. The bag panel's lines.
print()
if showPanel then
	for _, line in ipairs(panel) do
		print(line)
	end
else
	print(("%d bag panel lines (menu actions); list them with: lua dev/trace_report.lua <save> panel"):format(#panel))
end
