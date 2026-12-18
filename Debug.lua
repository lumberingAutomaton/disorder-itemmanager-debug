-- Disorder - Item Manager Debug: developer tools, a separate addon players don't get (user, 2026-11-26: no Debug
-- mode switch; the tools exist only when the right files are there). It works on the Item Manager from outside,
-- through its namespace (the DisorderItemManager global), and keeps everything it records in its own saved file
-- (DisorderItemManagerDebugDB), so a player's save never holds any of it.
--
-- Since step 6a (2026-12-16) it has one place in the Item Manager: the Debug view in the bag panel, opened with
-- /dim debug (BagPanel.AddView), "the place for probes and experiments" (user). In it now: Scramble, Custom re-reads
-- and Scan bags. Recording with no buttons: the sort trace (here) and the bag view log (BagViewLog.lua). The rest
-- went that day (user: "we don't need files ... we don't really need testing or tools right now either"): Files,
-- Testing's recent sorts and frame timing, the timing line in the bag, Auto-sort status, Cancel sort, Mute test,
-- Tooltip probe, the live probe (Shift the bag, Drop target), Swap lanes, Clear sort trace and Corners.

local ADDON, D = ...
local ns = DisorderItemManager -- the Item Manager's namespace
D.ns = ns
local Pages = ns.Pages
local Flow, Text, HelpText = Pages.Flow, Pages.Text, Pages.HelpText
local GAP_HELP, GAP_GROUP = Pages.GAP_HELP, Pages.GAP_GROUP

-- A number box: Escape puts back what it showed.
local function NewBox(parent, width)
	local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	box:SetSize(width or 54, 20)
	box:SetAutoFocus(false)
	box:SetMaxLetters(10)
	box:SetScript("OnEditFocusGained", function(self)
		self.startText = self:GetText()
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:SetText(self.startText or self:GetText()) -- cancel: put back what it showed
		self:ClearFocus()
	end)
	return box
end

local function Print(msg)
	ns.Print(msg)
end
D.Print = Print

-- Saved data ------------------------------------------------------------------------------------
-- DisorderItemManagerDebugDB: sortTrace, lastScan (for dev/sim.lua), benchMode and benchSeed (the scramble's),
-- customRereads, bagViewLog (BagViewLog.lua). Keys of tools since gone are cleared at load.
-- Until 2026-11-29 these lived in the Item Manager's own save; the first load moves them over (a debug-only step:
-- players never had them).
local MOVED = { "sortTrace", "lastScan", "benchMode", "benchSeed" }
local GONE = { "autoSort", "slotProbe", "pauseAutoSort", "fullSort", "benchHistory", "benchStatusText", "swapLanes",
	"onePerFrame", "tooltipProbe", "corner" }

function D.DB()
	return DisorderItemManagerDebugDB
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
	if name ~= ADDON then
		return
	end
	DisorderItemManagerDebugDB = DisorderItemManagerDebugDB or {}
	local db, main = DisorderItemManagerDebugDB, DisorderItemManagerDB
	for _, key in ipairs(GONE) do
		db[key] = nil
	end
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
	self:UnregisterEvent("ADDON_LOADED")
end)
D.loader = loader -- for dev/setup_check.lua

-- The sort trace ------------------------------------------------------------------------------
-- Every step of every sort (merges and scrambles: start, rounds, each move with both slots, waits and why, bag
-- updates, how it ended), kept in DisorderItemManagerDebugDB.sortTrace for reading after a /reload
-- (dev/trace_report.lua). The Item Manager calls ns.SortTrace wherever it has something to say; without this addon
-- there is none and nothing is recorded.
local TRACE_MAX = 5000 -- ~100 bytes a line in the save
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

-- Scan bags -------------------------------------------------------------------------------------
-- Every item in the bags with its class, subclass, quality, flags and place, in chat; also saved to
-- DisorderItemManagerDebugDB.lastScan for dev/sim.lua.
local function Scan()
	local rows = {}
	local slots = ns.Bags.Read()
	for _, s in ipairs(slots) do
		local item = s.item
		if item then
			item.place = ns.Place.Resolve(item)
			local levels, winner = ns.Place.Explain(item)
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

D.Scan = Scan

-- Custom re-reads -------------------------------------------------------------------------------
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


-- Scramble -------------------------------------------------------------------------------------
-- Swaps items about in the normal bags, to check the bag view doesn't change with the real bags (user, 2026-12-11:
-- the full sort is gone; the scramble stays for this). A list of swaps, made in order by the Item Manager
-- (Sort.Scramble). Seeded, so the same seed on the same bags always makes the same mess:
--   Drift:   a few items leave their spot for the first empty slot, each leaving a hole: what looting and using
--            things up do.
--   Minimal: swap a few items between the top and bottom thirds.
--   Full:    shuffle every normal-bag slot.
--   Maximal: reverse the whole order, then a few top/bottom swaps.
local BENCH_MODES = { "Drift", "Minimal", "Full", "Maximal" }
D.BENCH_MODES = BENCH_MODES

-- Park-Miller generator: WoW's math.random can't be seeded. Returns a function giving 1..n.
local function SeededRandom(seed)
	local state = math.floor(math.abs(seed)) % 2147483647
	if state == 0 then
		state = 1
	end
	return function(n)
		state = state * 16807 % 2147483647
		return state % n + 1
	end
end

-- The scramble's swaps: { a, b } positions among the normal-bag slots, in on-screen order.
local function ScrambleSwaps(modeName, seed)
	local layout = {} -- what each slot holds as the swaps are made, so Drift finds the empty slots
	for _, s in ipairs(ns.Bags.Read()) do
		if s.zone ~= "main" then
			break -- normal-bag slots come first
		end
		layout[#layout + 1] = s.item and true or false
	end
	local n = #layout
	local roll = SeededRandom(seed)
	local swaps = {}
	local function Swap(a, b)
		if a ~= b then
			swaps[#swaps + 1] = { a, b }
			layout[a], layout[b] = layout[b], layout[a]
		end
	end
	local function SwapEnds(count)
		local third = math.max(1, math.floor(n / 3))
		for _ = 1, count do
			Swap(roll(third), n - roll(third) + 1)
		end
	end
	if modeName == "Drift" then
		-- Four different items move to the first empty slot, each leaving a hole.
		local arrived = {}
		for _ = 1, 4 do
			local filled, empty = {}, nil
			for i = 1, n do
				if layout[i] and not arrived[i] then
					filled[#filled + 1] = i
				elseif not layout[i] and not empty then
					empty = i
				end
			end
			if not empty or #filled == 0 then
				break
			end
			Swap(filled[roll(#filled)], empty)
			arrived[empty] = true
		end
	elseif modeName == "Minimal" then
		SwapEnds(4)
	elseif modeName == "Full" then
		for i = n, 2, -1 do
			Swap(i, roll(i))
		end
	else
		for i = 1, math.floor(n / 2) do
			Swap(i, n - i + 1)
		end
		SwapEnds(4)
	end
	return swaps
end
D.ScrambleSwaps = ScrambleSwaps

-- Swap the bags about by the mode and seed kept; the Item Manager says nothing in chat, so this does.
local function Scramble()
	local db = D.DB()
	if not ns.Sort.Scramble(ScrambleSwaps(db.benchMode or "Drift", db.benchSeed or 42)) then
		Print("a merge or scramble is already running.")
	end
end
D.Scramble = Scramble

ns.Sort.Watch(function(event, info)
	if event ~= "start" and info.kind == "scramble" and info.message then
		Print(info.message)
	end
end)

-- The Debug view --------------------------------------------------------------------------------
-- In the bag panel, no tab: /dim debug. Each tool a button with a line of help; Scramble with its mode and seed.

local function Button(page, label, width, run)
	local b = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(label)
	b:SetScript("OnClick", run)
	return b
end

local function BuildDebugView(page)
	page.refreshers = {}
	local place = Flow(page)
	place(Text(page, "GameFontNormal", "Scramble"), 0, 4)
	place(HelpText(page, "Swaps items about in your bags with seeded swaps, to check the bag view keeps its order."),
		GAP_HELP, 4, true)
	page.mode = Button(page, "Drift", 80, function(self)
		local db = D.DB()
		local current = db.benchMode or "Drift"
		for i, m in ipairs(BENCH_MODES) do
			if m == current then
				db.benchMode = BENCH_MODES[i % #BENCH_MODES + 1]
				break
			end
		end
		self:SetText(db.benchMode)
	end)
	place(page.mode, GAP_HELP, 4)
	local seedLabel = Text(page, "GameFontNormalSmall", "Seed")
	seedLabel:SetPoint("LEFT", page.mode, "RIGHT", 10, 0)
	page.seed = NewBox(page, 50)
	page.seed:SetPoint("LEFT", seedLabel, "RIGHT", 8, 0)
	page.seed:SetNumeric(true)
	page.seed:SetMaxLetters(6)
	page.seed:SetScript("OnEnterPressed", page.seed.ClearFocus)
	page.seed:SetScript("OnEditFocusLost", function(self)
		D.DB().benchSeed = tonumber(self:GetText()) or 42
		self:SetText(tostring(D.DB().benchSeed))
	end)
	page.scramble = Button(page, "Scramble", 80, function()
		page.seed:ClearFocus()
		Scramble()
	end)
	page.scramble:SetPoint("LEFT", page.seed, "RIGHT", 10, 0)
	page.refreshers[#page.refreshers + 1] = function()
		page.mode:SetText(D.DB().benchMode or "Drift")
		if not page.seed:HasFocus() then
			page.seed:SetText(tostring(D.DB().benchSeed or 42))
		end
	end
	page.rereads = place(Button(page, "Custom re-reads", 140, CustomRereads), GAP_GROUP, 4)
	place(HelpText(page, "Reads every tooltip a Custom keeps again, and lists any that read differently since login."),
		GAP_HELP, 4, true)
	page.scan = place(Button(page, "Scan bags", 140, Scan), GAP_GROUP, 4)
	place(HelpText(page, "Every item's kind and place, in chat; saved for dev/sim.lua after a /reload."), GAP_HELP, 4,
		true)
	page:SetScript("OnShow", function()
		for _, f in ipairs(page.refreshers) do
			f()
		end
	end)
	D.view = page -- for dev/setup_check.lua
end

ns.BagPanel.AddView("Debug", BuildDebugView)
