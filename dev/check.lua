-- Loads the Item Manager (from ../disorder-itemmanager) and this addon against mocked frames, then checks this addon:
-- /dim debug, the scramble's plan run against mocked bags, the Debug view's buttons and lines, the bag view log and
-- dev/trace_report.lua. It checks the logic and that nothing errors, not how anything looks. Nothing in the Item
-- Manager's folder is changed.
-- Run: lua dev/check.lua   (from this repo's folder)

local CORE = "../disorder-itemmanager/"
local failures = 0
local function Check(ok, what)
	if not ok then
		failures = failures + 1
		io.stdout:write("FAIL ", what, "\n")
	end
end

-- Mock objects: every object keeps shown/text/scripts; unknown methods (CamelCase) do nothing and return nil.
local Methods = {}
local function NewObj()
	local o = { shown = true, text = "", scripts = {}, events = {} }
	return setmetatable(o, { __index = function(_, k)
		if Methods[k] then
			return Methods[k]
		end
		if type(k) == "string" and k:match("^%u") then
			return function() end
		end
	end })
end
function Methods.Show(o)
	local was = o.shown
	o.shown = true
	if not was and o.scripts.OnShow then o.scripts.OnShow(o) end
end
function Methods.Hide(o)
	local was = o.shown
	o.shown = false
	if was and o.scripts.OnHide then o.scripts.OnHide(o) end
end
function Methods.IsShown(o) return o.shown end
function Methods.IsVisible(o) return o.shown end
function Methods.SetText(o, t) o.text = t end
function Methods.GetText(o) return o.text end
function Methods.SetScript(o, n, f) o.scripts[n] = f end
function Methods.GetScript(o, n) return o.scripts[n] end
function Methods.HookScript(o, n, f)
	local was = o.scripts[n]
	o.scripts[n] = was and function(...) was(...) f(...) end or f
end
function Methods.HasFocus() return false end
function Methods.CreateFontString() return NewObj() end
function Methods.CreateTexture() return NewObj() end
function Methods.GetStringHeight() return 12 end
function Methods.GetStringWidth() return 50 end
function Methods.RegisterEvent(o, e) o.events[e] = true end
function Methods.UnregisterEvent(o, e) o.events[e] = nil end
function Methods.UnregisterAllEvents(o) o.events = {} end

local frames = {}
function CreateFrame()
	local f = NewObj()
	frames[#frames + 1] = f
	return f
end
local function Fire(event, ...)
	for _, f in ipairs(frames) do
		if f.events[event] and f.scripts.OnEvent then
			f.scripts.OnEvent(f, event, ...)
		end
	end
end
UIParent = NewObj()

-- The game's API, as far as loading and these checks need it.
local clock, combat, shift = 100, false, false
GetTime = function() return clock end
date = os.date
InCombatLockdown = function() return combat end
IsShiftKeyDown = function() return shift end
debugprofilestop = function() return clock * 1000 end
debugstack = function() return "stack line 1\nstack line 2" end
GetCursorInfo = function() return nil end
ClearCursor = function() end
hooksecurefunc = function() end
strtrim = function(s) return (s:match("^%s*(.-)%s*$")) end
tinsert = table.insert
unpack = table.unpack
SlashCmdList = {}
C_Timer = {
	After = function() end,
	NewTicker = function() return { Cancel = function() end } end,
	NewTimer = function() return { Cancel = function() end } end,
}
Enum = setmetatable({ BagIndex = { Backpack = 0, Bag_4 = 4, ReagentBag = 5 } }, {
	__index = function() return {} end,
})

-- The bags: bag -> { size, [slot] = { itemID, count, bound, locked } }.
local bags = {}
local function Link(itemID) return "|Hitem:" .. itemID .. "|h[Item " .. itemID .. "]|h" end
C_Container = {
	GetContainerNumSlots = function(bag) return bags[bag] and bags[bag].size or 0 end,
	GetContainerNumFreeSlots = function() return 0, 0 end,
	ContainerIDToInventoryID = function(bag) return 30 + bag end,
	GetContainerItemInfo = function(bag, slot)
		local it = bags[bag] and bags[bag][slot]
		if not it then return nil end
		return { itemID = it.itemID, itemName = "Item " .. it.itemID, hyperlink = Link(it.itemID),
			stackCount = it.count, quality = 1, isBound = it.bound or false, isLocked = it.locked or false }
	end,
	GetContainerItemQuestInfo = function() return { isQuestItem = false } end,
	GetContainerItemEquipmentSetInfo = function() return false, "" end,
}
GetInventoryItemID = function() return nil end
C_Item = {
	GetItemInfoInstant = function(id) return id, nil, nil, "", nil, id % 3, 0 end,
	GetItemClassInfo = function(c) return "Class " .. c end,
	GetItemSubClassInfo = function(c, s) return "Sub " .. c .. ":" .. s end,
	GetItemMaxStackSizeByID = function() return 20 end,
	GetItemInfo = function(id) return "Item " .. id end,
}

-- Missing globals read while loading: nil, as in the game for anything not there, but noted.
local missing = {}
setmetatable(_G, { __index = function(_, k)
	missing[k] = true
end })

-- Captured output.
local printed = {}
print = function(...)
	local parts = {}
	for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
	printed[#printed + 1] = table.concat(parts, " ")
end
local realPrint = _G.io and function(s) io.stdout:write(s, "\n") end
local function Said(pattern)
	for _, l in ipairs(printed) do
		if l:find(pattern) then return true end
	end
	return false
end

-- Load the Item Manager, then this addon, as the game would.
local ns, D = {}, {}
local function LoadToc(folder, toc, name, space)
	for line in io.lines(folder .. toc) do
		local file = line:gsub("\r", ""):match("^([^#%s].-%.lua)%s*$")
		if file then
			local chunk = assert(loadfile(folder .. file))
			local ok, err = pcall(chunk, name, space)
			Check(ok, "loading " .. folder .. file .. ": " .. tostring(err))
		end
	end
end
LoadToc(CORE, "Disorder_ItemManager.toc", "Disorder_ItemManager", ns)
Check(DisorderItemManager == ns, "the Item Manager sets DisorderItemManager")

-- The Debug view's build, as the bag panel will call it.
local views = {}
local AddView = ns.BagPanel.AddView
ns.BagPanel.AddView = function(name, build)
	views[name] = build
	return AddView(name, build)
end
LoadToc("", "Disorder_ItemManager_Debug.toc", "Disorder_ItemManager_Debug", D)
Fire("ADDON_LOADED", "Disorder_ItemManager")
Fire("ADDON_LOADED", "Disorder_ItemManager_Debug")
Check(type(DisorderItemManagerDebugDB) == "table", "the debug save is made at load")
Check(ns.SortTrace ~= nil, "the sort trace is set")
Check(views.Debug ~= nil, "the Debug view is added to the bag panel")

-- The sort trace --------------------------------------------------------------------------------
ns.Trace("start", "merge", "paced")
local trace = DisorderItemManagerDebugDB.sortTrace
Check(trace and trace[#trace] == "100.00 start merge paced", "the Item Manager's trace lines land in the debug save")

-- /dim debug ------------------------------------------------------------------------------------
do
	local opened, toggled = {}, 0
	local OpenView, Toggle = ns.BagPanel.OpenView, ns.BagPanel.Toggle
	ns.BagPanel.OpenView = function(name) opened[#opened + 1] = name end
	ns.BagPanel.Toggle = function() toggled = toggled + 1 end
	SlashCmdList.DISORDERITEMMANAGER("debug")
	SlashCmdList.DISORDERITEMMANAGER("  Debug ")
	Check(#opened == 2 and opened[1] == "Debug" and opened[2] == "Debug", "/dim debug opens the Debug view")
	Check(toggled == 0, "/dim debug doesn't toggle the panel")
	SlashCmdList.DISORDERITEMMANAGER("")
	SlashCmdList.DISORDERITEMMANAGER("something")
	Check(toggled == 2 and #opened == 2, "/dim with anything else goes to the Item Manager's handler")
	combat = true
	SlashCmdList.DISORDERITEMMANAGER("debug")
	combat = false
	Check(#opened == 2 and Said("combat"), "/dim debug in combat says so and opens nothing")
	ns.BagPanel.OpenView, ns.BagPanel.Toggle = OpenView, Toggle
end

-- Scramble --------------------------------------------------------------------------------------
-- Two normal bags of 16 slots, items of several kinds (two of them the same, so a swap between them is passed over),
-- and empty slots between.
local function FillBags()
	bags = { [0] = { size = 16 }, [1] = { size = 16 } }
	local n = 0
	for bag = 0, 1 do
		for slot = 1, 16 do
			n = n + 1
			if n % 4 ~= 0 then
				bags[bag][slot] = { itemID = 1000 + (n % 7), count = n % 5 + 1 }
			end
		end
	end
end
local function Contents()
	local c = {}
	for bag = 0, 1 do
		for slot = 1, 16 do
			local it = bags[bag][slot]
			c[#c + 1] = it and (it.itemID .. "x" .. it.count) or "-"
		end
	end
	return c
end
local function Same(a, b)
	if #a ~= #b then return false end
	for i = 1, #a do
		if a[i] ~= b[i] then return false end
	end
	return true
end

-- What the swaps should make: each applied in order to what the bags held, except between two stacks of the same
-- item (the game would merge them, so the plan passes those over).
local function Expected(swaps)
	local c = Contents()
	local function ItemOf(v) return v:match("^(%d+)x") end
	for _, s in ipairs(swaps) do
		local a, b = ItemOf(c[s[1]]), ItemOf(c[s[2]])
		if not (a and a == b) then
			c[s[1]], c[s[2]] = c[s[2]], c[s[1]]
		end
	end
	return c
end

-- The engine, as far as a plan sees it: each round the bags read, locked slots left out of `slots`; the moves made by
-- picking up the source's stack and dropping it on the destination. cutShort(round, batch) gives how many of a round's
-- moves go through.
local function RunPlan(spec, cutShort)
	local rounds, moves = 0, 0
	while true do
		local all = ns.Bags.Read()
		local slots = {}
		for _, s in ipairs(all) do
			if not (s.item and s.item.isLocked) then slots[#slots + 1] = s end
		end
		local batch = spec.plan(slots, all)
		if #batch == 0 then
			return rounds, moves
		end
		rounds = rounds + 1
		Check(rounds < 500, "the scramble's plan ends")
		if rounds >= 500 then return rounds, moves end
		local used = {}
		for _, m in ipairs(batch) do
			Check(m.kind == "swap", "a scramble move is a swap")
			Check(m.src.item ~= nil, "a swap's source holds an item")
			for _, s in ipairs({ m.src, m.dst }) do
				local key = s.bag * 1000 + s.slot
				Check(not used[key], "no slot twice in one round")
				used[key] = true
				local locked = bags[s.bag][s.slot] and bags[s.bag][s.slot].locked
				Check(not locked, "no move touches a locked slot")
			end
		end
		local go = cutShort and cutShort(rounds, batch) or #batch
		for i = 1, go do
			local m = batch[i]
			local a, b = bags[m.src.bag], bags[m.dst.bag]
			a[m.src.slot], b[m.dst.slot] = b[m.dst.slot], a[m.src.slot]
			moves = moves + 1
		end
	end
end

local function Filled()
	local addresses, filled = {}, {}
	for _, s in ipairs(ns.Bags.Read()) do
		if s.zone == "main" then
			addresses[#addresses + 1] = { bag = s.bag, slot = s.slot }
			filled[#filled + 1] = s.item ~= nil
		end
	end
	return addresses, filled
end

for _, mode in ipairs(D.BENCH_MODES) do
	for _, seed in ipairs({ 1, 42, 9999 }) do
		FillBags()
		local addresses, filled = Filled()
		local swaps = D.ScrambleSwaps(mode, seed, filled)
		Check(#swaps > 0, mode .. " " .. seed .. ": makes swaps")
		local again = D.ScrambleSwaps(mode, seed, filled)
		local sameList = #again == #swaps
		for i = 1, #swaps do
			sameList = sameList and again[i][1] == swaps[i][1] and again[i][2] == swaps[i][2]
		end
		Check(sameList, mode .. " " .. seed .. ": the same seed makes the same swaps")
		local want = Expected(swaps)
		RunPlan(D.ScrambleSpec(swaps, addresses))
		Check(Same(Contents(), want), mode .. " " .. seed .. ": the bags end as the swaps say")

		-- A round cut short (a slot locked mid-round): the moves not made are sent again, and the end is the same.
		FillBags()
		RunPlan(D.ScrambleSpec(swaps, addresses), function(round, batch)
			return (round % 2 == 1 and #batch > 1) and 1 or #batch
		end)
		Check(Same(Contents(), want), mode .. " " .. seed .. ": rounds cut short still end as the swaps say")
	end
end

-- Drift moves items into empty slots only, leaving holes.
do
	FillBags()
	local addresses, filled = Filled()
	local swaps = D.ScrambleSwaps("Drift", 7, filled)
	Check(#swaps == 4, "Drift: four moves")
	local layout = {}
	for i, f in ipairs(filled) do layout[i] = f end
	for _, s in ipairs(swaps) do
		Check(layout[s[1]] ~= layout[s[2]], "Drift: each move is an item into an empty slot")
		layout[s[1]], layout[s[2]] = layout[s[2]], layout[s[1]]
	end
end

-- A locked slot: never moved, its swaps skipped and counted.
do
	FillBags()
	bags[0][1].locked = true
	local addresses, filled = Filled()
	local swaps = D.ScrambleSwaps("Full", 3, filled)
	local spec = D.ScrambleSpec(swaps, addresses)
	local rounds, moves = RunPlan(spec)
	Check(bags[0][1].locked and bags[0][1].itemID == 1001, "a locked slot's item stays")
	Check(spec.finished(moves, rounds, 1):find("skipped"), "the finish message counts the skipped swaps")
end

-- Scramble hands the engine a scramble; not while one runs, nor in combat.
do
	FillBags()
	local Run = ns.Sort.Run
	local given
	ns.Sort.Run = function(spec) given = spec return true end
	D.DB().benchMode, D.DB().benchSeed = "Minimal", 5
	D.Scramble()
	Check(given and given.kind == "scramble", "Scramble runs a scramble on the Item Manager's engine")
	ns.Sort.Run = function() return false end
	printed = {}
	D.Scramble()
	Check(Said("already running"), "Scramble says when the engine is busy")
	combat, given = true, nil
	ns.Sort.Run = function(spec) given = spec return true end
	printed = {}
	D.Scramble()
	Check(given == nil and Said("combat"), "Scramble does nothing in combat")
	combat = false
	ns.Sort.Run = Run
end

-- The Debug view --------------------------------------------------------------------------------
do
	local page = NewObj()
	page.shown = false
	views.Debug(page)
	Check(D.view == page, "the Debug view builds")
	ns.ClearErrors()
	page:Show()
	Check(page.errorsLine.text == "No errors kept.", "no errors: the view says so")
	Check(page.autoSortLine.text:find("^Merge "), "the auto-sort line shows: " .. page.autoSortLine.text)

	local function Boom() error("boom") end
	ns.Safe(Boom)
	ns.Safe(Boom)
	page.scripts.OnUpdate(page, 1)
	Check(page.errorsLine.text:find("^1 error kept"), "a caught error shows on the view, live: " .. page.errorsLine.text)
	printed = {}
	page.errors.scripts.OnClick(page.errors)
	Check(Said("x2") and Said("boom") and not Said("stack line"), "Errors lists them in chat, counted")
	printed, shift = {}, true
	page.errors.scripts.OnClick(page.errors)
	shift = false
	Check(Said("stack line 1"), "Shift-click lists their stacks too")
	page.clearErrors.scripts.OnClick(page.clearErrors)
	Check(#ns.Errors() == 0 and page.errorsLine.text == "No errors kept.", "Clear forgets them")

	D.DB().benchMode = "Drift"
	page.mode.scripts.OnClick(page.mode)
	Check(D.DB().benchMode == "Minimal" and page.mode.text == "Minimal", "the mode button steps to the next mode")
	page.seed.text = "123"
	page.seed.scripts.OnEditFocusLost(page.seed)
	Check(D.DB().benchSeed == 123, "the seed box keeps its seed")

	FillBags()
	printed = {}
	page.scan.scripts.OnClick(page.scan)
	Check(D.DB().lastScan and #D.DB().lastScan.rows == 24, "Scan bags saves every item")
	printed = {}
	page.rereads.scripts.OnClick(page.rereads)
	Check(Said("custom re%-reads"), "Custom re-reads reports")
end

-- The bag view log --------------------------------------------------------------------------------
do
	ns.BagView.OnLayout({ NewObj(), NewObj() }, "a note", 1.25)
	ns.BagView.OnLayout(0, "failed: x", 0)
	local log = D.DB().bagViewLog
	Check(log and log[#log - 1] == "100.00 - layout: 2 buttons, a note; 1.2 ms", "a layout is logged: " .. tostring(log and log[#log - 1]))
	Check(log[#log] == "100.00 - layout failed: x", "a failed layout is logged")
	printed = {}
	Fire("ADDON_ACTION_BLOCKED", "SomeAddon", "PickupContainerItem()")
	Check(log[#log]:find("ADDON_ACTION_BLOCKED SomeAddon") and Said("blamed"), "a blocked action is logged and said")
end

-- dev/trace_report.lua ---------------------------------------------------------------------------
do
	local lines = {
		"10.00 start merge paced",
		"10.05 round 1 merge 2 moves",
		"10.10 move merge 0/1 x -> 0/2 y",
		"10.20 move merge 0/3 x -> 0/4 y",
		"10.30 hurried: the rest at full speed",
		"10.40 landed 2 still waiting 0 ms 120 140",
		"10.50 stop ok merged: 2 moves in 1 rounds, 0.5 s",
		"11.00 bag: menu open slot 3",
		"12.00 start scramble full speed",
		"12.05 round 1 swap 3 moves",
		"12.10 move swap 0/1 x -> 0/9 y",
		"12.11 move swap 0/2 x -> 0/8 y",
		"12.12 move swap 0/3 x -> 0/7 y",
		"12.20 skipping locked 0/5 x",
		"14.20 not landed after 2 s: 2 moves; carrying on around them",
		"14.21 gave up on swap: stuck 0/2 x -> 0/8 y",
		"14.22 gave up on swap: ignored 0/3 x -> 0/7 y",
		"15.00 stop not ok stopped: combat",
		"16.00 start merge paced",
		"16.10 stop ok no stacks to merge",
	}
	local file = os.tmpname()
	local f = assert(io.open(file, "w"))
	f:write("DisorderItemManagerDebugDB = { sortTrace = {\n")
	for _, l in ipairs(lines) do f:write(("%q,\n"):format(l)) end
	f:write("} }\n")
	f:close()
	local function Report(extra)
		local p = assert(io.popen("lua dev/trace_report.lua " .. file .. (extra or "") .. " 2>&1"))
		local out = p:read("a")
		p:close()
		return out
	end
	local out = Report()
	Check(out:find("20 trace lines, 3 runs"), "the report counts the runs")
	Check(out:find("merge%s+paced>hurried%s+2%s+1"), "the report lists a hurried merge")
	Check(out:find("scramble%s+full speed%s+3%s+1.-2 %(1 stuck, 1 ignored%)%s+1%s+stopped: combat"),
		"the report lists the scramble's drops, verdicts, skips and end")
	Check(out:find("1 more runs moved nothing"), "the report counts runs that moved nothing")
	Check(out:find("1 bag panel lines"), "the report counts the panel's lines")
	Check(Report(" panel"):find("11.00 bag: menu open slot 3", 1, true), "the report lists the panel's lines on asking")
	os.remove(file)
	if failures > 0 then
		realPrint(out)
	end
end

local names = {}
for k in pairs(missing) do names[#names + 1] = k end
table.sort(names)
if failures > 0 then
	for _, l in ipairs(printed) do realPrint("  printed: " .. l) end
	realPrint("missing globals read: " .. table.concat(names, " "))
end
io.stdout:write(failures == 0 and "debug checks OK\n" or (failures .. " failed\n"))
os.exit(failures == 0 and 0 or 1)
