-- Disorder - Item Manager Debug: developer tools, a separate addon players don't get. It works on the Item Manager
-- from outside, through its namespace (the DisorderItemManager global), using only what the Item Manager offers outside
-- tools; the Item Manager never knows it's there. Everything it records goes in its own saved file
-- (DisorderItemManagerDebugDB), so a player's save never holds any of it.
--
-- Its one place in the Item Manager: the Debug view in the bag panel, opened with /dim debug. In it: Scramble, Custom
-- re-reads, Scan bags, the errors the Item Manager caught, and what auto-sort is waiting for. Recorded with no buttons:
-- the sort trace (here) and the bag view log (BagViewLog.lua).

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
-- DisorderItemManagerDebugDB: sortTrace, lastScan (for the Item Manager's Tests/sim.lua), benchMode and benchSeed (the
-- scramble's), customRereads, bagViewLog (BagViewLog.lua).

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
	self:UnregisterEvent("ADDON_LOADED")
end)

-- The sort trace ------------------------------------------------------------------------------
-- Every step of every run of the Item Manager's move engine (merges and scrambles: start, rounds, each move with both
-- slots, waits and why, bag updates, how it ended), and the bag panel's menu actions (lines starting "bag:"), kept in
-- DisorderItemManagerDebugDB.sortTrace for reading after a /reload (dev/trace_report.lua). The Item Manager calls
-- ns.SortTrace when it is set; without this addon nothing is recorded.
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

-- Scan bags -------------------------------------------------------------------------------------
-- Every item in the bags with its class, subclass, quality, flags and place, in chat; also saved to
-- DisorderItemManagerDebugDB.lastScan for the Item Manager's Tests/sim.lua.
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
-- The Item Manager reads every tooltip a Custom keeps again when the bag panel or the Custom editor opens, and notes
-- any that read differently (Custom.changes). This reads them again now and lists every change noted since login:
-- the lines the first read lacked, and any it had that are gone. Saved to DisorderItemManagerDebugDB.customRereads for
-- after a /reload.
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
-- Swaps items between real slots in the normal bags, to check the bag view keeps its order while the bags change
-- under it. Seeded, so the same seed on the same bags always makes the same mess:
--   Drift:   a few items leave their spot for the first empty slot, each leaving a hole: what looting and using
--            things up do.
--   Minimal: swap a few items between the top and bottom thirds.
--   Full:    shuffle every normal-bag slot.
--   Maximal: reverse the whole order, then a few top/bottom swaps.
-- The swaps are made by the Item Manager's move engine (Sort.Run), the one its merges use, with a plan of this addon's.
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

-- The scramble's swaps: { a, b } indexes into the normal-bag slots (Bags.Read's order: bag by bag, slot by slot).
-- filled[i]: does slot i hold an item (for Drift's empty slots).
local function ScrambleSwaps(modeName, seed, filled)
	local layout = {} -- what each slot holds as the swaps are made, so Drift finds the empty slots
	for i, f in ipairs(filled) do
		layout[i] = f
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
	if n == 0 then
		return swaps
	end
	if modeName == "Drift" then
		-- Four different items move to the first empty slot, each leaving a hole.
		local arrived = {}
		for _ = 1, 4 do
			local items, empty = {}, nil
			for i = 1, n do
				if layout[i] and not arrived[i] then
					items[#items + 1] = i
				elseif not layout[i] and not empty then
					empty = i
				end
			end
			if not empty or #items == 0 then
				break
			end
			Swap(items[roll(#items)], empty)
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

local EMPTY = ""
local function Key(s)
	return s.bag * 1000 + s.slot
end
local function Holds(s)
	return s and s.item and s.item.sig or EMPTY, s and s.item and s.item.count or 0
end

-- The engine's spec for a list of swaps between real slots (addresses: { bag, slot } per index). Each round it reads
-- the bags fresh and sends the next swaps in order, up to the first that would use a slot twice. A swap of two empty
-- slots, or of two of the same item (the game would merge them), is passed over; one whose slot is locked is skipped
-- and counted. A swap of the last round that never happened (its round cut short) is sent again.
local function ScrambleSpec(swaps, addresses)
	local nextSwap = 1
	local sent = {}  -- last round's: { index, keyA, keyB, beforeA, beforeB } (each before: { sig, count })
	local skipped, nSkipped = {}, 0 -- by swap index: a swap looked at again after a resend counts once
	local function Plan(slots, all)
		local now, free = {}, {}
		for _, s in ipairs(all) do
			now[Key(s)] = s
		end
		for _, s in ipairs(slots) do
			free[Key(s)] = true
		end
		-- Last round: the first swap whose two slots still hold what they held is sent again, and everything after it.
		for _, p in ipairs(sent) do
			local sigA, countA = Holds(now[p.keyA])
			local sigB, countB = Holds(now[p.keyB])
			if sigA == p.beforeA[1] and countA == p.beforeA[2] and sigB == p.beforeB[1] and countB == p.beforeB[2]
				and free[p.keyA] and free[p.keyB] then
				nextSwap = p.index
				break
			end
		end
		sent = {}
		local batch, used = {}, {}
		while nextSwap <= #swaps do
			local pair = swaps[nextSwap]
			local a, b = addresses[pair[1]], addresses[pair[2]]
			local keyA, keyB = a.bag * 1000 + a.slot, b.bag * 1000 + b.slot
			local sa, sb = now[keyA], now[keyB]
			local sigA, countA = Holds(sa)
			local sigB, countB = Holds(sb)
			if used[keyA] or used[keyB] then
				break -- this round has a move there already: next round
			end
			if sigA == sigB then
				-- nothing to swap: both empty, or the same item (the game would merge them)
			elseif not (free[keyA] and free[keyB]) then
				if not skipped[nextSwap] then
					skipped[nextSwap], nSkipped = true, nSkipped + 1
				end
			else
				local src, dst = sa, sb
				if not sa.item then
					src, dst = sb, sa
				end
				batch[#batch + 1] = { kind = "swap", src = src, dst = dst }
				sent[#sent + 1] = { index = nextSwap, keyA = keyA, keyB = keyB, beforeA = { sigA, countA },
					beforeB = { sigB, countB } }
				used[keyA], used[keyB] = true, true
			end
			nextSwap = nextSwap + 1
		end
		return batch
	end
	return {
		kind = "scramble",
		plan = Plan,
		finished = function(n, r, seconds)
			return ("scramble done: %d swaps in %d rounds, %.1f s%s."):format(n, r, seconds,
				nSkipped > 0 and (", %d skipped (locked slots)"):format(nSkipped) or "")
		end,
	}
end
D.ScrambleSpec = ScrambleSpec

-- Scramble the normal bags by the mode and seed kept. The engine says nothing in chat; the watcher below does.
local function Scramble()
	local db = D.DB()
	local addresses, filled = {}, {}
	for _, s in ipairs(ns.Bags.Read()) do
		if s.zone ~= "main" then
			break -- normal-bag slots come first
		end
		addresses[#addresses + 1] = { bag = s.bag, slot = s.slot }
		filled[#filled + 1] = s.item ~= nil
	end
	local swaps = ScrambleSwaps(db.benchMode or "Drift", db.benchSeed or 42, filled)
	if InCombatLockdown() then
		Print("not in combat.")
	elseif not ns.Sort.Run(ScrambleSpec(swaps, addresses)) then
		Print("a merge or scramble is already running.")
	end
end
D.Scramble = Scramble

ns.Sort.Watch(function(event, info)
	if event == "finish" and info.kind == "scramble" and info.message then
		Print(info.message)
	end
end)

-- Errors ---------------------------------------------------------------------------------------
-- The errors the Item Manager caught (ns.Errors: it says nothing in chat when something fails), newest first, in chat;
-- with Shift, each one's stack too. Clear forgets them (they're kept in the Item Manager's save).
local function ErrorsSummary()
	local list = ns.Errors()
	if #list == 0 then
		return "No errors kept."
	end
	return ("%d error%s kept, the newest at %s."):format(#list, #list == 1 and "" or "s", list[1].last)
end
D.ErrorsSummary = ErrorsSummary

local function ShowErrors(withStacks)
	local list = ns.Errors()
	for i, e in ipairs(list) do
		print(("  %d. x%d, %s to %s: %s"):format(i, e.count, e.first, e.last, e.message))
		if withStacks and e.stack then
			for line in e.stack:gmatch("[^\n]+") do
				print("       " .. line)
			end
		end
	end
	Print(ErrorsSummary() .. (#list > 0 and not withStacks and " Shift-click for their stacks." or ""))
end
D.ShowErrors = ShowErrors

-- Auto-sort ------------------------------------------------------------------------------------
-- What the merge of partial stacks is waiting for right now (AutoSort.Blockers), in a line on the view.
local function AutoSortStatus()
	local A = ns.AutoSort
	local blockers = A.Blockers()
	local waiting = #blockers > 0 and ("waiting for: " .. table.concat(blockers, "; ")) or "nothing in its way"
	return ("Merge %s, %s."):format(A.IsPending() and "pending" or "not pending", waiting)
end
D.AutoSortStatus = AutoSortStatus

-- The Debug view --------------------------------------------------------------------------------
-- In the bag panel, no tab: /dim debug. Each tool a button with a line of help; Scramble with its mode and seed.

local function Button(page, label, width, run)
	local b = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(label)
	b:SetScript("OnClick", run)
	return b
end

local REFRESH = 0.5 -- seconds between updates of the live lines while the view shows

local function BuildDebugView(page)
	page.refreshers = {}
	local place = Flow(page)
	place(Text(page, "GameFontNormal", "Scramble"), 0, 4)
	place(HelpText(page, "Swaps items between slots in your bags with seeded swaps, to check the bag view keeps its order."),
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
	place(HelpText(page, "Every item's kind and place, in chat; saved for Tests/sim.lua after a /reload."), GAP_HELP, 4,
		true)

	page.errors = place(Button(page, "Errors", 140, function()
		ShowErrors(IsShiftKeyDown())
	end), GAP_GROUP, 4)
	page.clearErrors = Button(page, "Clear", 80, function()
		ns.ClearErrors()
		page.errorsLine:SetText(ErrorsSummary())
	end)
	page.clearErrors:SetPoint("LEFT", page.errors, "RIGHT", 10, 0)
	page.errorsLine = place(HelpText(page, ErrorsSummary()), GAP_HELP, 4, true)
	place(HelpText(page, "What the Item Manager caught and kept quiet about, in chat; Shift-click for the stacks."),
		GAP_HELP, 4, true)

	place(Text(page, "GameFontNormal", "Auto-sort"), GAP_GROUP, 4)
	page.autoSortLine = place(HelpText(page, ""), GAP_HELP, 4, true)
	place(HelpText(page, "What the merge of partial stacks waits for, live (the open bag is always one)."), GAP_HELP, 4,
		true)

	local function Live()
		page.errorsLine:SetText(ErrorsSummary())
		page.autoSortLine:SetText(AutoSortStatus())
	end
	page.refreshers[#page.refreshers + 1] = Live
	local since = 0
	page:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if since >= REFRESH then
			since = 0
			Live()
		end
	end)
	page:SetScript("OnShow", function()
		for _, f in ipairs(page.refreshers) do
			f()
		end
	end)
	D.view = page -- for dev/check.lua
end

ns.BagPanel.AddView("Debug", BuildDebugView)

-- /dim debug ------------------------------------------------------------------------------------
-- The Item Manager's /dim takes no words; this addon puts its own handler in front: "debug" opens the Debug view,
-- anything else goes to the Item Manager's handler unchanged.
local itemManagerSlash = SlashCmdList.DISORDERITEMMANAGER
SlashCmdList.DISORDERITEMMANAGER = function(msg, ...)
	if (msg or ""):match("^%s*(.-)%s*$"):lower() == "debug" then
		if InCombatLockdown() then
			Print("the Debug view doesn't open in combat.")
		else
			ns.BagPanel.OpenView("Debug")
		end
		return
	end
	return itemManagerSlash(msg, ...)
end
