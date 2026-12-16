-- Disorder - Item Manager Debug: developer tools, a separate addon players don't get (user, 2026-11-26: no Debug
-- mode switch; the tools exist only when the right files are there). It works on the Item Manager from outside,
-- through its namespace (the DisorderItemManager global), and keeps everything it records in its own saved file
-- (DisorderItemManagerDebugDB), so a player's save never holds any of it.
--
-- This file: the saved data, the sort trace, the test lanes, and the Tools and Files
-- sections. Bench.lua: the test bench (frame timing, recent sorts, scrambles, the status line in the bag) and Testing;
-- it adds the Debug group to the settings window. BagViewLog.lua: a log of the Item Manager's bag view.

local ADDON, D = ...
local ns = DisorderItemManager -- the Item Manager's namespace
D.ns = ns
local Settings = ns.Settings
local UI = Settings.UI
local Flow, Text, HelpText, NewBox, CheckRow = UI.Flow, UI.Text, UI.HelpText, UI.NewBox, UI.CheckRow
local GAP_HELP, GAP_GROUP, CONTROL_X = UI.GAP_HELP, UI.GAP_GROUP, UI.CONTROL_X

local function Print(msg)
	ns.Print(msg)
end
D.Print = Print

-- Saved data ------------------------------------------------------------------------------------
-- DisorderItemManagerDebugDB: sortTrace, benchHistory, lastScan (for dev/sim.lua), benchMode, benchSeed,
-- benchStatusText, swapLanes ({ kind = n }), onePerFrame, tooltipProbe (the Tooltip probe's last results),
-- customRereads (Custom re-reads), corner (Corners), bagViewLog (BagViewLog.lua). autoSort, slotProbe, pauseAutoSort and fullSort, from earlier switches, are cleared at load.
-- Until 2026-11-29 these lived in the Item Manager's own save; the first load moves them over (a debug-only step:
-- players never had them).
local MOVED = { "sortTrace", "benchHistory", "lastScan", "benchMode", "benchSeed", "benchStatusText", "swapLanes",
	"onePerFrame" }

function D.DB()
	return DisorderItemManagerDebugDB
end

-- The test lanes in effect: what Debug > Tools set, or the players' settings.
local function ApplyTestSettings()
	local db = D.DB()
	ns.Sort.testLanes = type(db.swapLanes) == "table" and next(db.swapLanes) and db.swapLanes or nil
	ns.Sort.testOnePerFrame = db.onePerFrame
	if db.corner and ns.Borders.SetCorner then
		ns.Borders.SetCorner(db.corner)
	end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
	if name ~= ADDON then
		return
	end
	DisorderItemManagerDebugDB = DisorderItemManagerDebugDB or {}
	local db, main = DisorderItemManagerDebugDB, DisorderItemManagerDB
	db.autoSort, db.slotProbe, db.pauseAutoSort, db.fullSort = nil, nil, nil, nil -- earlier switches, all gone
	if main then
		for _, key in ipairs(MOVED) do
			if main[key] ~= nil then
				if db[key] == nil then
					db[key] = main[key]
				end
				main[key] = nil
			end
		end
	end
	if type(db.swapLanes) ~= "table" then
		db.swapLanes = nil -- one number for every kind, before 2026-11-28
	end
	ApplyTestSettings()
	self:UnregisterEvent("ADDON_LOADED")
end)
D.loader = loader -- for dev/setup_check.lua

-- The sort trace ------------------------------------------------------------------------------
-- Every step of every sort (start, rounds, each move with both slots, waits and why, bag updates, how it ended),
-- kept in DisorderItemManagerDebugDB.sortTrace for reading after a /reload (dev/trace_report.lua). The Item Manager
-- calls ns.SortTrace wherever it has something to say; without this addon there is none and nothing is recorded.
local TRACE_MAX = 5000 -- a whole test session (swap lanes testing, 2026-11-27); ~100 bytes a line in the save
function ns.SortTrace(...)
	local db = D.DB()
	if not db then
		return -- before the saved data has loaded
	end
	db.sortTrace = db.sortTrace or {}
	local parts = { ("%.2f"):format(GetTime()) }
	for i = 1, select("#", ...) do
		parts[#parts + 1] = tostring((select(i, ...)))
	end
	table.insert(db.sortTrace, table.concat(parts, " "))
	while #db.sortTrace > TRACE_MAX do
		table.remove(db.sortTrace, 1)
	end
end
D.Trace = ns.SortTrace

-- Tools ---------------------------------------------------------------------------------------

-- What auto-sort is waiting for, and what the last sort cost.
local function Status()
	local blocked, S = ns.AutoSort.Blockers(), ns.Sort
	Print(("auto-sort: sort %s. Blocked by: %s."):format(ns.AutoSort.IsPending() and "pending" or "not pending",
		#blocked > 0 and table.concat(blocked, ", ") or "nothing"))
	Print(("last sort: %d moves, %d rounds, %d frames. Total %.1fms = planning %.1fms + swaps %.1fms"
		.. "; slowest swap %.1f ms."):format(
		S.lastMoves or 0, S.lastRounds or 0, S.lastFrames or 0, S.lastCpuMs or 0,
		(S.lastCpuMs or 0) - (S.lastSendMs or 0), S.lastSendMs or 0, S.lastMaxSwapMs or 0))
end
D.Status = Status

-- Every item in the bags with its class, subclass, quality, flags and place, in chat; also saved to
-- DisorderItemManagerDebugDB.lastScan for dev/sim.lua.
local function Scan()
	local rows = {}
	local slots = ns.Bags.Read()
	for _, s in ipairs(slots) do
		local item = s.item
		if item then
			item.place = ns.Rules.Resolve(item)
			local levels, winner = ns.Rules.Explain(item)
			item.placeFrom = levels[winner].label
			rows[#rows + 1] = item
			print(("  %d/%d %s x%d | %s #%d > %s #%d | q%s%s%s | place %s from %s"):format(
				item.bag, item.slot, item.link, item.count,
				item.className or "?", item.classID, item.subclassName or "?", item.subclassID,
				tostring(item.quality), item.isQuestItem and " QUEST" or "", item.isBound and " bound" or "",
				item.place == nil and "-" or tostring(item.place), item.placeFrom))
		end
	end
	D.DB().lastScan = { time = date("%Y-%m-%d %H:%M:%S"), rows = rows }
	Print(("%d items in %d sortable slots. /reload to write the scan to disk."):format(#rows, #slots))
end

-- Mute the item sounds for 15 seconds, to move items by hand and hear whether the mute takes. Separates "no
-- MuteSoundFile" from "Forever uses other sound files".
local function MuteTest()
	if not MuteSoundFile then
		Print("MuteSoundFile doesn't exist on this client, so the item sounds can't be muted this way.")
		return
	end
	ns.Sound.Hold()
	Print(("muted %d item sounds for 15s. Move some items by hand: do they still clink?"):format(ns.Sound.COUNT))
	C_Timer.After(15, function()
		ns.Sound.Release()
		Print("mute test over.")
	end)
end

-- Tooltip probe (2026-12-04, for Custom rules: docs/TODO.md): can Forever read an item's tooltip by item ID, how, how
-- fast, and what do its tooltips say. Two ways, each timed: C_TooltipInfo.GetItemByID (the modern one, if Forever has
-- it), and a hidden tooltip read line by line (the old way). Every item ID in the bags, once; again 2 and 10 seconds
-- later. The first run found "Use:" lines missing on items whose tooltip shows one on hover (the spell's text loads
-- after the item's), so the probe also asks for those spells' data and logs what the game sends back. Saved to
-- DisorderItemManagerDebugDB.tooltipProbe for reading after a /reload.
local probeTip
local function ProbeTip()
	if not probeTip then
		probeTip = CreateFrame("GameTooltip", "DisorderItemManagerProbeTip", nil, "GameTooltipTemplate")
	end
	probeTip:SetOwner(UIParent, "ANCHOR_NONE")
	return probeTip
end

-- One line as text: "left" or "left || right".
local function Line(left, right)
	if right and right ~= "" then
		return (left or "") .. " || " .. right
	end
	return left or ""
end

-- C_TooltipInfo: the lines, or nil and why not.
local function ReadInfo(itemID)
	if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then
		return nil, "no C_TooltipInfo.GetItemByID"
	end
	local ok, data = pcall(C_TooltipInfo.GetItemByID, itemID)
	if not ok then
		return nil, "error: " .. tostring(data)
	end
	if not data or not data.lines then
		return nil, "no data"
	end
	local lines = {}
	for _, l in ipairs(data.lines) do
		local left, right = l.leftText, l.rightText
		if left == nil and l.args then -- older builds: the text is in args, by field name
			for _, a in ipairs(l.args) do
				if a.field == "leftText" then left = a.stringVal end
				if a.field == "rightText" then right = a.stringVal end
			end
		end
		lines[#lines + 1] = Line(left, right)
	end
	return lines
end

-- The hidden tooltip: the lines, or nil and why not.
local function ReadTip(itemID)
	local tip = ProbeTip()
	tip:ClearLines()
	local ok, err = pcall(function()
		if tip.SetItemByID then
			tip:SetItemByID(itemID)
		else
			tip:SetHyperlink("item:" .. itemID)
		end
	end)
	if not ok then
		return nil, "error: " .. tostring(err)
	end
	local lines = {}
	for i = 1, tip:NumLines() do
		local l, r = _G["DisorderItemManagerProbeTipTextLeft" .. i], _G["DisorderItemManagerProbeTipTextRight" .. i]
		lines[#lines + 1] = Line(l and l:GetText(), r and r:IsShown() and r:GetText() or nil)
	end
	tip:Hide()
	return lines
end

-- The item's use spell: its name and ID, or nil. Classic has GetItemSpell; newer builds C_Item.GetItemSpell.
local function ItemSpell(itemID)
	local get = (C_Item and C_Item.GetItemSpell) or GetItemSpell
	if get then
		return get(itemID)
	end
end

-- A spell's description, or nil: C_Spell.GetSpellDescription on newer builds, GetSpellDescription on Classic.
local function SpellDescription(spellID)
	local get = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription
	if get then
		return get(spellID)
	end
end

local function HasUseLine(lines)
	if type(lines) ~= "table" then
		return false
	end
	for _, l in ipairs(lines) do
		if l:find("^Use:") then
			return true
		end
	end
	return false
end

-- One pass over the item IDs: each way's lines (the hidden tooltip's on the first pass only: it carries other addons'
-- lines, so it's out), time per item, total and slowest, and how many came back without the item's data (no lines, or
-- only a name). Items with a use spell also get the spell, whether its data is cached, its description, and whether
-- C_TooltipInfo's lines have the "Use:" line yet; noUse counts those without.
local function ProbePass(ids, keepTip)
	local pass = { info = { totalMs = 0, maxMs = 0, empty = 0 }, tip = { totalMs = 0, maxMs = 0, empty = 0 },
		uncached = 0, noUse = 0, items = {} }
	for _, id in ipairs(ids) do
		local row = { id = id, cached = C_Item.IsItemDataCachedByID and C_Item.IsItemDataCachedByID(id) or nil }
		if row.cached == false then
			pass.uncached = pass.uncached + 1
		end
		for _, way in ipairs({ { "info", ReadInfo }, { "tip", ReadTip } }) do
			local key, read = way[1], way[2]
			local t0 = debugprofilestop()
			local lines, why = read(id)
			local ms = debugprofilestop() - t0
			local w = pass[key]
			w.totalMs, w.maxMs = w.totalMs + ms, math.max(w.maxMs, ms)
			if not lines or #lines <= 1 then
				w.empty = w.empty + 1
			end
			w.why = w.why or why
			row[key .. "Ms"] = ms
			if key == "info" or keepTip then
				row[key] = lines or why
			end
		end
		row.spell, row.spellID = ItemSpell(id)
		if row.spellID then
			if C_Spell and C_Spell.IsSpellDataCached then
				row.spellCached = C_Spell.IsSpellDataCached(row.spellID)
			end
			row.spellText = SpellDescription(row.spellID)
			row.hasUse = HasUseLine(row.info)
			if not row.hasUse then
				pass.noUse = pass.noUse + 1
			end
		end
		pass.items[#pass.items + 1] = row
	end
	return pass
end

-- While the probe runs: the game's answers to data requests, with the time since the probe started.
local probeEvents
local function WatchLoads(probe, t0)
	probeEvents = probeEvents or CreateFrame("Frame")
	probe.events = {}
	probeEvents:SetScript("OnEvent", function(_, event, id, ok)
		probe.events[#probe.events + 1] = { event = event, id = id, ok = ok, atMs = debugprofilestop() - t0 }
	end)
	probeEvents:RegisterEvent("SPELL_DATA_LOAD_RESULT")
	probeEvents:RegisterEvent("ITEM_DATA_LOAD_RESULT")
end

local function StopWatching()
	probeEvents:UnregisterAllEvents()
end

local function TooltipProbe()
	local ids, seen, names = {}, {}, {}
	for _, s in ipairs(ns.Bags.Read()) do
		if s.item and not seen[s.item.itemID] then
			seen[s.item.itemID] = true
			ids[#ids + 1] = s.item.itemID
			names[s.item.itemID] = s.item.name
		end
	end
	local build, _, _, toc = GetBuildInfo()
	local probe = { time = date("%Y-%m-%d %H:%M:%S"), build = build, toc = toc,
		hasTooltipInfo = C_TooltipInfo ~= nil and C_TooltipInfo.GetItemByID ~= nil,
		hasSetItemByID = ProbeTip().SetItemByID ~= nil, count = #ids,
		hasItemSpell = (C_Item and C_Item.GetItemSpell or GetItemSpell) ~= nil,
		hasSpellDescription = ((C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription) ~= nil,
		hasSpellCached = C_Spell ~= nil and C_Spell.IsSpellDataCached ~= nil,
		hasRequestSpell = C_Spell ~= nil and C_Spell.RequestLoadSpellData ~= nil }
	local t0 = debugprofilestop()
	WatchLoads(probe, t0)
	probe.first = ProbePass(ids, true)
	for _, row in ipairs(probe.first.items) do
		row.name = names[row.id]
	end
	-- Ask the game for the spell data of every item whose "Use:" line is missing, and see what arrives.
	probe.requested = {}
	if probe.hasRequestSpell then
		for _, row in ipairs(probe.first.items) do
			if row.spellID and not row.hasUse then
				C_Spell.RequestLoadSpellData(row.spellID)
				probe.requested[#probe.requested + 1] = row.spellID
			end
		end
	end
	D.DB().tooltipProbe = probe
	Print(("tooltip probe: %d items, %d without their Use line; C_TooltipInfo %s; more passes at 2s and 10s.")
		:format(#ids, probe.first.noUse, probe.hasTooltipInfo and "yes" or "no"))
	C_Timer.After(2, function()
		probe.second = ProbePass(ids, false)
		C_Timer.After(8, function()
			probe.third = ProbePass(ids, false)
			StopWatching()
			Print(("tooltip probe done: %d, then %d, then %d without their Use line. /reload to write it to disk.")
				:format(probe.first.noUse, probe.second.noUse, probe.third.noUse))
		end)
	end)
end
D.TooltipProbe = TooltipProbe

-- Custom re-reads (2026-12-16): a Custom missed "This Item Begins a Quest" until a /reload. The Item Manager now reads
-- every kept tooltip again when the bag panel or the Custom editor opens, and notes any that read differently
-- (Custom.changes). This reads them again now and lists every change noted since login: the lines the first read
-- lacked, and any it had that are gone. Saved to DisorderItemManagerDebugDB.customRereads for after a /reload.
local function CustomRereads()
	local C = ns.Custom
	local n = C.ReadAgain()
	local function Diff(from, to)
		local have, out = {}, {}
		for _, l in ipairs(from) do have[l] = true end
		for _, l in ipairs(to) do
			if not have[l] then out[#out + 1] = l end
		end
		return out
	end
	local saved = {}
	for _, c in ipairs(C.changes) do
		local gained, lost = Diff(c.was.lines, c.now.lines), Diff(c.now.lines, c.was.lines)
		print(("  %s, item %d: gained %s; lost %s"):format(c.now.name, c.itemID,
			#gained > 0 and table.concat(gained, " / ") or "nothing", #lost > 0 and table.concat(lost, " / ") or "nothing"))
		saved[#saved + 1] = { itemID = c.itemID, name = c.now.name, gained = gained, lost = lost }
	end
	D.DB().customRereads = saved
	Print(("custom re-reads: %d changed just now; %d noted since login.%s"):format(n, #C.changes,
		#C.changes > 0 and " /reload to write them to disk." or ""))
end
D.CustomRereads = CustomRereads

-- Corners (2026-12-16): the borders' outer corners, cut, square or at 45 degrees (Borders.CORNERS), to compare in
-- game. Each click the next; the open bag and panel redrawn; kept in DisorderItemManagerDebugDB.corner.
local function NextCorner()
	local B, list = ns.Borders, ns.Borders.CORNERS
	local now, next = B.Corner(), list[1]
	for i, c in ipairs(list) do
		if c == now then
			next = list[i % #list + 1]
		end
	end
	B.SetCorner(next)
	D.DB().corner = next
	ns.BagView.RefreshBorders()
	ns.BagPanel.Refresh()
	Print("corners: " .. next .. ".")
end
D.NextCorner = NextCorner

-- The names Debug > Tools gives the kinds of sort that have their own swap lanes (Sort.LANE_KINDS).
local LANE_LABELS = { auto = "Auto-sort, bags closed", hurry = "Auto-sort, bags opened mid-sort" }

-- A kind's test lanes; the players' number clears it.
local function SetTestLanes(kind, n)
	local db = D.DB()
	db.swapLanes = db.swapLanes or {}
	db.swapLanes[kind] = n ~= ns.Sort.LANES[kind] and n or nil
	if not next(db.swapLanes) then
		db.swapLanes = nil
	end
	ApplyTestSettings()
end
D.SetTestLanes = SetTestLanes

local function BuildToolsPage(page)
	page.refreshers = {}
	local place = Flow(page)
	local function Tool(label, help, run, gap)
		local b = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
		b:SetSize(160, 22)
		place(b, gap, 2)
		b:SetText(label)
		b:SetScript("OnClick", run)
		place(HelpText(page, help), GAP_HELP, 4, true)
		return b
	end
	page.status = Tool("Auto-sort status", "What auto-sort is waiting for, and what the last sort cost.", Status, 0)
	page.scan = Tool("Scan bags", "Every item's class, subclass, quality, flags and place, in chat; saved for "
		.. "dev/sim.lua after a /reload.", Scan, GAP_GROUP)
	page.mute = Tool("Mute test", "Mutes the item pick-up and put-down sounds for 15 seconds, to check muting works.",
		MuteTest, GAP_GROUP)
	page.cancel = Tool("Cancel sort", "Stops a sort that's running.", function() ns.Sort.Cancel() end, GAP_GROUP)
	page.probe = Tool("Tooltip probe", "Reads every item's tooltip both ways and times it, for Custom rules; saved "
		.. "after a /reload.", TooltipProbe, GAP_GROUP)
	page.corners = Tool("Corners", "Each click: the next way to finish the borders' corners, cut, square, or at 45 "
		.. "degrees two or three pixels in. Your bag shows it at once; it says which in chat.", NextCorner, GAP_GROUP)
	page.rereads = Tool("Custom re-reads", "Reads every kept tooltip again and lists the ones that read differently "
		.. "since login: a short first read is why a Custom would miss an item until a /reload.", CustomRereads,
		GAP_GROUP)
	-- The live probe (LiveProbe.lua): the bag customizer's step 1.
	page.shift = Tool("Shift the bag", "With your bags open: 3 seconds later the bag shifts one place, 3 more and it's "
		.. "laid out again. Point at an item first, or hold one. Logged.", function() D.LiveProbe.Shift() end,
		GAP_GROUP)
	page.dropTarget = Tool("Drop target", "Shows or hides a box beside the bag: drop an item from the bag on it. "
		.. "Logged.", function() D.LiveProbe.ToggleTarget() end, GAP_GROUP)
	-- Swap lanes (user, 2026-11-27 / 28): how many of our swaps may wait for the game at once, for each kind of sort,
	-- and whether each swap goes out in a frame of its own. For finding what the game takes; watch for red that stays.
	place(Text(page, "GameFontNormal", "Swap lanes"), GAP_GROUP, 4)
	place(HelpText(page, ("How many swaps may wait for the game at once, 1 to 10, for each kind of sort. Players get "
		.. "%d. The sort trace records the lanes each sort ran with."):format(ns.Sort.LANES.auto)), GAP_HELP, 4, true)
	-- A label with a small number box, one line: a whole number from low to high.
	local function NumberRow(text, gap, x, low, high, get, set)
		local label = place(Text(page, "GameFontHighlight", text), gap, x)
		local box = NewBox(page, 40)
		box:SetPoint("LEFT", label, "LEFT", CONTROL_X - 12 - (x - 16), 0)
		box:SetScript("OnEnterPressed", function(self)
			self:ClearFocus()
		end)
		box:SetScript("OnEditFocusLost", function(self)
			local n = tonumber(self:GetText())
			if n then
				set(math.floor(math.max(low, math.min(high, n))))
			end
			self:SetText(tostring(get()))
		end)
		page.refreshers[#page.refreshers + 1] = function()
			if not box:HasFocus() then
				box:SetText(tostring(get()))
			end
		end
		return box
	end
	page.lanes = {} -- for dev/setup_check.lua
	for _, kind in ipairs(ns.Sort.LANE_KINDS) do
		page.lanes[kind] = NumberRow(LANE_LABELS[kind], GAP_HELP + 8, 16, 1, 10, function()
			return ns.Sort.Lanes(kind)
		end, function(n)
			SetTestLanes(kind, n)
			D.Trace("swap lanes for", kind, "set to", n)
		end)
	end
	page.onePerFrame = CheckRow(page, place, GAP_GROUP, "One swap sent per frame", ns.Sort.OnePerFrame, function(on)
		D.DB().onePerFrame = on
		ApplyTestSettings()
		D.Trace("one swap per frame", on and "on" or "off")
	end, "Each swap goes out in a frame of its own, so no frame carries several swaps' work. The lanes still let "
		.. "several wait for the game at once.")
	page.clearTrace = Tool("Clear sort trace", "Empties the sort trace: every step of every sort, kept for reading "
		.. "after a /reload.", function()
		D.DB().sortTrace = nil
		Print("sort trace cleared.")
	end, GAP_GROUP)
end

-- Files: the version the game read from the .toc, and every file the Item Manager expects with whether it loaded
-- (user, 2026-11-25: "how would I know if it worked?" after a /reload with a new file).
local function AddonVersion()
	local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
	return get and get(ns.ADDON, "Version") or "?"
end

local function BuildFilesPage(page)
	page.refreshers = {}
	local place = Flow(page)
	local version = place(Text(page, "GameFontHighlight"), 0, 4, true)
	local summary = place(Text(page, "GameFontNormal"), GAP_GROUP, 4, true)
	place(HelpText(page, "Each file marks itself as it loads. A missing file means the install is incomplete."),
		GAP_HELP, 4, true)
	local lines = {}
	for i, file in ipairs(ns.FILES) do
		lines[i] = place(Text(page, "GameFontHighlight"), i == 1 and GAP_GROUP or 4, 12)
		lines[i].file = file
	end
	page.refreshers[#page.refreshers + 1] = function()
		version:SetText("Version in the .toc: " .. AddonVersion())
		local missing = #ns.MissingFiles()
		summary:SetText(missing == 0 and ("|cff66ff66All %d files loaded.|r"):format(#ns.FILES)
			or ("|cffff6666%d of %d files missing.|r"):format(missing, #ns.FILES))
		for _, line in ipairs(lines) do
			local ok = ns.loadedFiles[line.file]
			line:SetText(("%s   %s"):format(line.file, ok and "|cff66ff66loaded|r"
				or "|cffff6666missing|r"))
		end
	end
end

Settings.AddPage("Tools", { build = BuildToolsPage })
Settings.AddPage("Files", { build = BuildFilesPage })
