-- Reads the sort trace (the debug addon's, in the saved settings) for picking swap lanes (user, 2026-11-27 / 28).
-- Two parts:
-- 1. Every sort in the trace, in order (the full picture: what ran back to back), with the kinds of sort it was and
--    their lanes, its swaps per second, the most swaps sent in one frame, its frame cost and any drops.
-- 2. A summary per setting (kind of sort, lanes, one per frame or not): sorts, swaps, swaps per second, the game's
--    answer time, the most sent in one frame, the frame cost, drops and skipped locked slots.
-- Drops are swaps the game never answered (their items stay locked until a restart: the red that stays).
-- Usage: lua dev/trace_report.lua <WTF/Account/<account>/SavedVariables/Disorder_ItemManager_Debug.lua> [sorts to list]
-- (the debug addon's save; given the Item Manager's own, it reads the one beside it, and falls back to a trace saved
-- in the Item Manager's before 2026-11-29).
local path = assert(arg[1], "usage: lua dev/trace_report.lua <SavedVariables/Disorder_ItemManager_Debug.lua> [sorts]")
local listCount = tonumber(arg[2]) or 40
local mainPath = path:gsub("_Debug%.lua$", ".lua")
for _, p in ipairs({ mainPath, (mainPath:gsub("%.lua$", "_Debug.lua")) }) do
	local f = io.open(p)
	if f then f:close() dofile(p) end
end
local trace = (DisorderItemManagerDebugDB or {}).sortTrace or (DisorderItemManagerDB or {}).sortTrace or {}

local sorts, byStart = {}, {}
local cur, seg

-- A setting a sort ran under, from its start or a "lanes" line.
local function Open(kind, lanes, perFrame, t)
	if seg and seg.moves == 0 and seg.t0 == t then
		seg.kind, seg.lanes, seg.perFrame = kind, lanes, perFrame -- the start line's guess, corrected
		seg.old = nil
		return
	end
	if seg then
		seg.t1 = t
	end
	seg = { kind = kind, lanes = lanes, perFrame = perFrame, t0 = t, moves = 0, answers = {}, mostInFrame = 1,
		drops = 0, skipped = 0, sameTime = 0, mostSameTime = 0 }
	cur.segs[#cur.segs + 1] = seg
end

for _, line in ipairs(trace) do
	local t, what, rest = line:match("^([%d.]+) (%S+) ?(.*)$")
	local tn = tonumber(t)
	if what == "start" then
		local kind = rest:match("^(%S+)") or "?"
		cur = { t0 = tn, start = t, segs = {}, drops = 0 }
		seg = nil
		sorts[#sorts + 1] = cur
		byStart[t] = cur
		Open(kind, tonumber(rest:match("lanes (%d+)")) or 1, false, tn) -- traces before 2026-11-28 end here
		seg.old = true -- until a "lanes" line says otherwise: no "sent N in one frame" lines either
	elseif cur and what == "lanes" then
		local kind, lanes, per = rest:match("^(%S+) (%d+) per%-frame (%S+)")
		if kind then
			Open(kind, tonumber(lanes), per == "one", tn)
		end
	elseif cur and what == "move" then
		seg.moves = seg.moves + 1
		-- Traces before 2026-11-28 don't say how many swaps a frame sent; moves with the same timestamp (10 ms) are
		-- the closest guess.
		seg.sameTime = t == seg.lastMoveT and seg.sameTime + 1 or 1
		seg.lastMoveT = t
		seg.mostSameTime = math.max(seg.mostSameTime, seg.sameTime)
	elseif cur and what == "sent" then
		seg.mostInFrame = math.max(seg.mostInFrame, tonumber(rest:match("^(%d+)")) or 1)
	elseif cur and what == "landed" then
		for ms in (rest:match("ms (.*)$") or ""):gmatch("%d+") do
			seg.answers[#seg.answers + 1] = tonumber(ms)
		end
	elseif cur and what == "not" and rest:match("^landed") then
		local n = tonumber(rest:match("s: (%d+) swaps")) or 1
		seg.drops = seg.drops + n
		cur.drops = cur.drops + n
	elseif cur and what == "gave" and rest:match("^up on swap: stuck") then
		seg.stuck = (seg.stuck or 0) + 1
		cur.stuck = (cur.stuck or 0) + 1
	elseif cur and what == "skipping" then
		seg.skipped = seg.skipped + 1
	elseif cur and what == "stop" then
		seg.t1 = tn
		cur.t1, cur.ok = tn, rest:match("^ok") ~= nil
		cur, seg = nil, nil
	elseif what == "cost" then
		local started = rest:match("started (%S+)")
		local s = started and byStart[started]
		if s then
			s.worstMs = tonumber(rest:match("worst%-frame%-ms (%d+)"))
			s.normalMs = tonumber(rest:match("normal%-ms (%d+)"))
			s.drop = tonumber(rest:match("worst%-second%-drop (%d+)"))
		end
	end
end

local function Key(g)
	return ("%s %d%s"):format(g.kind, g.lanes, g.perFrame and " 1/frame" or "")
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

-- 1. Every sort, in order.
print(("%d trace lines, %d sorts"):format(#trace, #sorts))
print()
print(("%-9s %-30s %6s %6s %8s %9s %10s %10s %6s"):format("started", "kind and lanes", "swaps", "secs", "swaps/s",
	"most/frm", "worst ms", "drop %", "drops"))
-- Sorts that moved nothing (an auto-sort finding the bags already sorted) are left out of the list.
local function Moves(s)
	local n = 0
	for _, g in ipairs(s.segs) do
		n = n + g.moves
	end
	return n
end
local listed, empty = {}, 0
for _, s in ipairs(sorts) do
	if s.t1 and Moves(s) > 0 then
		listed[#listed + 1] = s
	elseif s.t1 then
		empty = empty + 1
	end
end
for i = math.max(1, #listed - listCount + 1), #listed do
	local s = listed[i]
	do
		local moves, path, most, guessed = 0, {}, 1, false
		for _, g in ipairs(s.segs) do
			moves = moves + g.moves
			path[#path + 1] = Key(g)
			most = math.max(most, g.old and g.mostSameTime or g.mostInFrame)
			guessed = guessed or g.old
		end
		local secs = s.t1 - s.t0
		print(("%-9.2f %-30s %6d %6.1f %8.1f %9s %10s %10s %6d%s"):format(s.t0, table.concat(path, " > "), moves, secs,
			secs > 0 and moves / secs or 0, (guessed and "~" or "") .. most, Num(s.worstMs, "%d") .. (s.normalMs and ("/" .. s.normalMs) or ""),
			Num(s.drop, "-%d%%"), s.drops, (s.stuck and ("  " .. s.stuck .. " stuck") or "")
			.. (s.ok and "" or "  not finished")))
	end
end
print(("%d more sorts moved nothing. worst ms: the sort's worst frame / a normal frame before it. drop %%: its "
	.. "worst second's frame rate drop."):format(empty))

-- 2. Per setting. A sort's frame cost counts for the setting it made most of its swaps under.
local groups, order = {}, {}
for _, s in ipairs(sorts) do
	if s.t1 then
		local main
		for _, g in ipairs(s.segs) do
			local k = Key(g)
			local G = groups[k]
			if not G then
				G = { key = k, sorts = 0, swaps = 0, secs = 0, answers = {}, most = 1, drops = 0, stuck = 0, skipped = 0,
					worst = {},
					dropPct = {} }
				groups[k] = G
				order[#order + 1] = k
			end
			G.sorts = G.sorts + (g.moves > 0 and 1 or 0)
			G.swaps = G.swaps + g.moves
			G.secs = G.secs + ((g.t1 or s.t1) - g.t0)
			G.most = math.max(G.most, g.old and g.mostSameTime or g.mostInFrame)
			G.guessed = G.guessed or g.old
			G.drops = G.drops + g.drops
			G.stuck = G.stuck + (g.stuck or 0)
			G.skipped = G.skipped + g.skipped
			for _, a in ipairs(g.answers) do
				G.answers[#G.answers + 1] = a
			end
			if not main or g.moves > main.moves then
				main = { moves = g.moves, G = G }
			end
		end
		if main and s.worstMs then
			main.G.worst[#main.G.worst + 1] = s.worstMs
			main.G.dropPct[#main.G.dropPct + 1] = s.drop or 0
		end
	end
end
table.sort(order)
print()
print(("%-34s %5s %6s %7s %9s %8s %8s %7s %6s %6s %7s"):format("setting", "sorts", "swaps", "swaps/s", "answer ms",
	"most/frm", "worst ms", "drop %", "drops", "stuck", "skipped"))
for _, k in ipairs(order) do
	local G = groups[k]
	print(("%-34s %5d %6d %7.1f %9s %8s %8s %7s %6d %6s %7d"):format(k, G.sorts, G.swaps,
		G.secs > 0 and G.swaps / G.secs or 0, Num(Median(G.answers), "%d"), (G.guessed and "~" or "") .. G.most,
		Num(Median(G.worst), "%d"), Num(Median(G.dropPct), "-%d%%"), G.drops, G.stuck .. (G.guessed and "+?" or ""),
		G.skipped))
end
print("answer ms, worst ms and drop %: medians. most/frm: the most swaps sent in one frame; ~ marks a guess from")
print("moves sharing a timestamp, for traces from before 2026-11-28.")
print("Kinds: auto = auto-sort, bags closed; hurry = auto-sort finishing, bags open, or a scramble;")
print("edit, button = Ordering edits and the sort button, in traces from before the redesign. 1/frame = one swap sent per frame.")
print("stuck: +? where part of the trace is from before 2026-11-28.")
print("drops: swaps not seen landing within 2 s. Since 2026-11-28 the trace says which were stuck (slots still")
print("locked: the red that stays, until a restart) and which went through but not as expected (unmatched).")
print("skipped: locked slots sorts went around (stuck items, items in use, or a vendor holding them).")
