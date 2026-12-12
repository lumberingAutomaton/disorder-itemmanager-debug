-- The test bench: what every sort cost (frame timing, recent sorts), seeded scrambles to sort again, the status line
-- under the bag's search box, and the Testing section. Last file of the debug addon: it adds the Debug group.

local ADDON, D = ...
local ns = D.ns
local Settings = ns.Settings
local UI = Settings.UI
local L = ns.L
local Flow, Text, HelpText, NewBox, CheckRow = UI.Flow, UI.Text, UI.HelpText, UI.NewBox, UI.CheckRow
local GAP_HELP, GAP_GROUP = UI.GAP_HELP, UI.GAP_GROUP
local Bench = {}
D.Bench = Bench

-- Frame timing ---------------------------------------------------------------------------------
-- While a sort runs: count frames, track the slowest and the hitches (frames noticeably slower than normal), and the
-- worst one-second stretch, which is what an eye (or an FPS counter) actually judges. Otherwise: a running average
-- frame time, the "before" baseline.
local HITCH_FACTOR = 1.5 -- a frame this many times the normal frame time counts as a hitch
local perfWorst, perfBase, perfHitches, perfMinWindowFps = 0, nil, 0, math.huge
local baselineFrame = 1 / 60
local trackUntil = 0 -- keep watching the one-second window until a second after the sort ends
local window, windowSum = {}, 0 -- recent frame times covering the last second

local perf = CreateFrame("Frame")
perf:SetScript("OnUpdate", function(_, elapsed)
	elapsed = elapsed or 0
	if elapsed <= 0 then
		return
	end
	window[#window + 1] = elapsed
	windowSum = windowSum + elapsed
	while #window > 1 and windowSum - window[1] >= 1 do
		windowSum = windowSum - window[1]
		table.remove(window, 1)
	end
	local running = ns.Sort.IsRunning()
	local tracking = running or GetTime() < trackUntil
	if tracking and windowSum >= 0.9 then
		local fps = #window / windowSum
		if fps < perfMinWindowFps then
			perfMinWindowFps = fps
		end
	end
	if running then
		if elapsed > perfWorst then
			perfWorst = elapsed
		end
		if perfBase and elapsed > perfBase * HITCH_FACTOR then
			perfHitches = perfHitches + 1
		end
	elseif not tracking then
		baselineFrame = baselineFrame * 0.95 + elapsed * 0.05
	end
end)

-- Recent sorts: each sort that moved anything, with what it cost, newest first (the last 20, in
-- DisorderItemManagerDebugDB.benchHistory). The worst-second figure needs the second after the sort too (a short
-- sort's hitches sit in a window that runs past its end), so a run is finished off a second later.
local HISTORY_KEEP = 20

ns.Sort.Watch(function(event, info)
	if event == "start" then
		perfWorst, perfBase, perfHitches, perfMinWindowFps = 0, baselineFrame, 0, math.huge
		return
	end
	Bench.Refresh()
	if info.kind == "scramble" and info.message then
		D.Print(info.message) -- the Item Manager says nothing in chat; the bench does, for its own scrambles
	end
	if info.moves == 0 then
		return
	end
	local beforeFps = perfBase and 1 / perfBase or 0
	local run = {
		kind = info.kind, lanes = info.lanes, at = date("%H:%M:%S"),
		moves = info.moves, rounds = info.rounds, seconds = info.seconds, ourMs = info.cpuMs,
		worstMs = perfWorst * 1000, normalMs = perfBase and perfBase * 1000 or 0,
		hitches = perfHitches, hitchRate = perfHitches / math.max(info.seconds, 1),
		beforeFps = beforeFps, finished = info.finished,
	}
	trackUntil = GetTime() + 1
	local startTraced = ("%.2f"):format(info.startedAt) -- matches the trace's start line, for dev/trace_report.lua
	C_Timer.After(1.05, function()
		run.worstSecondFps = perfMinWindowFps < math.huge and perfMinWindowFps or beforeFps
		run.dropPct = beforeFps > 0 and math.max(0, (1 - run.worstSecondFps / beforeFps) * 100) or 0
		D.Trace("cost of sort started", startTraced, "worst-frame-ms", ("%.0f"):format(run.worstMs), "normal-ms",
			("%.0f"):format(run.normalMs), "worst-second-drop", ("%.0f"):format(run.dropPct), "hitches/s",
			("%.1f"):format(run.hitchRate))
		Bench.lastRun = run
		local db = D.DB()
		db.benchHistory = db.benchHistory or {}
		table.insert(db.benchHistory, 1, run)
		db.benchHistory[HISTORY_KEEP + 1] = nil
		Bench.Refresh()
	end)
end)

local function LastRun()
	return Bench.lastRun or (D.DB().benchHistory or {})[1]
end

-- Scrambles ------------------------------------------------------------------------------------
-- Seeded, so the same seed on the same sorted bag always makes the same mess, which makes before/after comparisons
-- fair:
--   Drift:   a few items leave their spot for the top of the gap, where loot lands: a hole plus an
--            arrival, the everyday case auto-sort really faces.
--   Minimal: swap a few items between the top and bottom thirds.
--   Full:    shuffle every normal-bag slot.
--   Maximal: reverse the whole order, then a few top/bottom swaps (worst case for a full sort).
-- Only the normal bags are scrambled.
local BENCH_MODES = { "Drift", "Minimal", "Full", "Maximal" }
Bench.BENCH_MODES = BENCH_MODES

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

-- The scrambled layout for the normal bags: one item signature (or nil = empty) per slot.
local function ScrambleTargets(modeName, seed)
	local layout = {}
	for _, s in ipairs(ns.Bags.Read()) do
		if s.zone ~= "main" then
			break -- normal-bag slots come first
		end
		layout[#layout + 1] = s.item and s.item.sig or false
	end
	local n = #layout
	local roll = SeededRandom(seed)
	local function SwapEnds(count)
		local third = math.max(1, math.floor(n / 3))
		for _ = 1, count do
			local a, b = roll(third), n - roll(third) + 1
			layout[a], layout[b] = layout[b], layout[a]
		end
	end
	if modeName == "Drift" then
		-- Four different items move to the first empty slot (the top of the gap), each leaving a hole.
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
			local from = filled[roll(#filled)]
			layout[empty], layout[from] = layout[from], false
			arrived[empty] = true
		end
	elseif modeName == "Minimal" then
		SwapEnds(4)
	elseif modeName == "Full" then
		for i = n, 2, -1 do
			local j = roll(i)
			layout[i], layout[j] = layout[j], layout[i]
		end
	else
		for i = 1, math.floor(n / 2) do
			layout[i], layout[n - i + 1] = layout[n - i + 1], layout[i]
		end
		SwapEnds(4)
	end
	local targets = {}
	for i = 1, n do
		targets[i] = layout[i] or nil
	end
	return targets, n -- n travels separately: empty slots are nil, and # stops at a gap
end
Bench.ScrambleTargets = ScrambleTargets

-- How a run reads ------------------------------------------------------------------------------

local function RunLabel(run)
	return run.kind == "auto" and "Auto" or run.kind == "merge" and "Merge" or "Scramble"
end

-- The swap lanes a sort ran with: each kind of sort it was, in turn, with its lanes ("auto 2, hurry 6"; one
-- number for sorts recorded before 2026-11-28).
local function RunLanes(run)
	if type(run.lanes) == "string" and run.lanes ~= "" then
		return run.lanes
	end
	return tostring(run.lanes or 1)
end

-- Everything about a sort on one line, for pasting (click the status text).
local function RunCopyText(run)
	local parts = { ("%s sort%s at %s: %d moves in %d rounds, %.1fs"):format(RunLabel(run),
		run.finished and "" or ", not finished,", run.at or "?", run.moves, run.rounds, run.seconds),
		"swap lanes " .. RunLanes(run) }
	if run.dropPct then
		parts[#parts + 1] = ("worst second -%.0f%%, %.0f fps, normally %.0f"):format(run.dropPct,
			run.worstSecondFps, run.beforeFps)
		parts[#parts + 1] = ("hitches %.1f/s"):format(run.hitchRate)
		parts[#parts + 1] = ("worst frame %.0fms, normally %.0fms"):format(run.worstMs, run.normalMs)
	end
	return table.concat(parts, "; ")
end

-- One short line for the bag: what ran, moves, time, worst-second drop, worst frame.
local function RunText(run)
	if not run then
		return L("AddonName") .. ": no sorts measured yet"
	end
	if not run.dropPct then
		return ("%s: %d moves, %.1fs"):format(RunLabel(run), run.moves, run.seconds)
	end
	return ("%s: %d moves, %.1fs, -%.0f%%, %.0fms"):format(
		RunLabel(run), run.moves, run.seconds, run.dropPct, run.worstMs)
end
Bench.RunText = RunText

-- The full detail, for the tooltip on the status text.
local function RunTooltip(run)
	GameTooltip_SetTitle(GameTooltip, "Last sort: " .. RunLabel(run))
	GameTooltip_AddNormalLine(GameTooltip, ("%d moves in %d rounds, %.1f seconds"):format(
		run.moves, run.rounds, run.seconds))
	GameTooltip_AddNormalLine(GameTooltip, "Swap lanes: " .. RunLanes(run))
	if run.dropPct then
		GameTooltip_AddNormalLine(GameTooltip, ("Worst second: %.0f fps against %.0f normally, down %.0f%%"):format(
			run.worstSecondFps, run.beforeFps, run.dropPct))
		GameTooltip_AddNormalLine(GameTooltip, ("Hitches: %.1f per second"):format(run.hitchRate))
		GameTooltip_AddNormalLine(GameTooltip, ("Worst frame: %.0f ms against %.0f ms normally"):format(
			run.worstMs, run.normalMs))
	end
	GameTooltip_AddInstructionLine(GameTooltip, "Click to copy")
end

-- WoW won't let an addon put text on the clipboard, so: a box with the text selected, for Ctrl+C.
local copyBox
function Bench.ShowCopyBox(text)
	if not copyBox then
		local f = CreateFrame("Frame", "DisorderItemManagerCopy", UIParent, "BackdropTemplate")
		f:SetSize(560, 62)
		f:SetPoint("CENTER", 0, 150)
		f:SetFrameStrata("DIALOG")
		f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
		f:SetBackdropColor(0.05, 0.05, 0.05, 1)
		f:EnableMouse(true)
		tinsert(UISpecialFrames, "DisorderItemManagerCopy") -- Escape closes it
		f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		f.label:SetPoint("TOPLEFT", 10, -8)
		f.label:SetText("Ctrl+C to copy, then Escape.")
		local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -2, -2)
		f.box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
		f.box:SetPoint("BOTTOMLEFT", 16, 10)
		f.box:SetPoint("BOTTOMRIGHT", -12, 10)
		f.box:SetHeight(20)
		f.box:SetAutoFocus(false)
		f.box:SetMaxLetters(0)
		f.box:SetScript("OnEscapePressed", function() f:Hide() end)
		f.box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
		f.box:SetScript("OnTextChanged", function(self, typed)
			if typed then -- read-only: typing puts the text back
				self:SetText(f.text)
				self:HighlightText()
			end
		end)
		f:Hide()
		copyBox = f
	end
	copyBox.text = text
	copyBox.box:SetText(text)
	copyBox:Show()
	copyBox.box:SetFocus()
	copyBox.box:HighlightText()
end

-- The status line: one line in the strip between the bag's search box and its first row, what the last sort cost.
-- Shown with the bag while the Testing section's "Status text" checkbox is on (benchStatusText, on by default).
local readout

local function Readout()
	if readout then
		return readout
	end
	local bag, search = ContainerFrameCombinedBags, BagItemSearchBox
	if not bag then
		return nil
	end
	readout = CreateFrame("Frame", nil, bag)
	readout:SetFrameLevel(bag:GetFrameLevel() + 20)
	readout:SetHeight(14)
	if search then
		readout:SetPoint("TOPLEFT", search, "BOTTOMLEFT", -4, -3)
	else
		readout:SetPoint("TOPLEFT", bag, "TOPLEFT", 12, -60)
	end
	readout:SetPoint("RIGHT", bag, "RIGHT", -60, 0) -- stop short of the slot at the top right
	readout.text = readout:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	readout.text:SetPoint("LEFT", 4, 0)
	readout.text:SetPoint("RIGHT", -4, 0)
	readout.text:SetJustifyH("LEFT")
	readout.text:SetWordWrap(false) -- one line; anything too long is cut off, never wrapped
	readout:EnableMouse(true)
	readout:SetScript("OnEnter", function(self)
		local run = LastRun()
		if run then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			RunTooltip(run)
			GameTooltip:Show()
		end
	end)
	readout:SetScript("OnLeave", GameTooltip_Hide)
	readout:SetScript("OnMouseUp", function()
		local run = LastRun()
		if run then
			GameTooltip_Hide()
			Bench.ShowCopyBox(RunCopyText(run))
		end
	end)
	readout:Hide()
	return readout
end

function Bench.Refresh()
	local r = Readout()
	if r then
		if D.DB().benchStatusText ~= false then
			r.text:SetText(RunText(LastRun()))
			r:Show()
		else
			r:Hide()
		end
	end
	Settings.RefreshPage("Testing")
end

-- The status line from the start, once the bag exists (after the Item Manager's own login setup).
local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function()
	C_Timer.After(0, Bench.Refresh)
end)

-- The Testing section ----------------------------------------------------------------------------

local function BuildTestingPage(page)
	page.refreshers = {}
	local place = Flow(page)
	place(HelpText(page, "Scramble the bags with a seed. The bag still shows them in order; to sort the real bags "
		.. "again, turn Full sort on in Tools, then close this window and the bags. The same seed on the same sorted "
		.. "bags makes the same mess. Drift is the everyday case."), 0, 4, true)

	local modeButton = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	modeButton:SetSize(90, 22)
	place(modeButton, GAP_GROUP, 2)
	local function ShowMode()
		modeButton:SetText(D.DB().benchMode or "Drift")
	end
	modeButton:SetScript("OnClick", function()
		local db = D.DB()
		local current = db.benchMode or "Drift"
		for i, m in ipairs(BENCH_MODES) do
			if m == current then
				db.benchMode = BENCH_MODES[i % #BENCH_MODES + 1]
				break
			end
		end
		ShowMode()
	end)
	page.refreshers[#page.refreshers + 1] = ShowMode

	local seedLabel = page:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	seedLabel:SetPoint("LEFT", modeButton, "RIGHT", 12, 0)
	seedLabel:SetText("Seed")
	local seedBox = NewBox(page, 50)
	seedBox:SetPoint("LEFT", seedLabel, "RIGHT", 8, 0)
	seedBox:SetNumeric(true)
	seedBox:SetMaxLetters(6)
	seedBox:SetScript("OnEnterPressed", seedBox.ClearFocus)
	seedBox:SetScript("OnEditFocusLost", function(self)
		D.DB().benchSeed = tonumber(self:GetText()) or 42
		self:SetText(tostring(D.DB().benchSeed))
	end)
	page.refreshers[#page.refreshers + 1] = function()
		if not seedBox:HasFocus() then
			seedBox:SetText(tostring(D.DB().benchSeed or 42))
		end
	end

	local scramble = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
	scramble:SetSize(90, 22)
	scramble:SetPoint("LEFT", seedBox, "RIGHT", 12, 0)
	scramble:SetText("Scramble")
	scramble:SetScript("OnClick", function()
		seedBox:ClearFocus()
		local seed = tonumber(seedBox:GetText()) or 42
		D.DB().benchSeed = seed
		if not ns.Sort.Scramble(ScrambleTargets(D.DB().benchMode or "Drift", seed)) then
			D.Print("a sort is already running.")
		end
	end)

	CheckRow(page, place, GAP_GROUP, "Last sort's cost in the bag",
		function() return D.DB().benchStatusText ~= false end,
		function(on) D.DB().benchStatusText = on Bench.Refresh() end)

	place(Text(page, "GameFontNormal", "Recent sorts"), GAP_GROUP, 4)
	page.history = {}
	for i = 1, 10 do
		local line = place(Text(page, "GameFontHighlightSmall"), i == 1 and GAP_HELP or 4, 8, true)
		line:SetWordWrap(false)
		page.history[i] = line
	end
	page.refreshers[#page.refreshers + 1] = function()
		local history = D.DB().benchHistory or {}
		for i, line in ipairs(page.history) do
			line:SetText(history[i] and RunText(history[i]) or " ")
		end
	end
end

Settings.AddPage("Testing", { build = BuildTestingPage })
Settings.AddGroup("Debug", { "Testing", "Tools", "Files" })
