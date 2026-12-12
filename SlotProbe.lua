-- Slot probe (2026-12-11, for the Item Manager's docs/REDESIGN.md, "Next: show the order instead of making it"): can
-- Disorder place the Combined Backpack's own item buttons in an order of its own, leaving the items where they are?
--
-- While it's on, every time Blizzard lays the Combined Backpack out (UpdateItemLayout: when the bags open or the frame
-- shows, and on a bag change, on Forever's ContainerFrame.lua), its buttons are laid out again, the items left where
-- they are. Two modes:
--   - reverse: the backpack's first slot at the bottom right instead of the top left (the first run, 2026-12-11);
--   - Disorder's order: each place shows the slot whose item goes there, as Items does (Sort.Preview), the empty
--     slots in the gaps. With auto-sort paused (Debug > Tools), the bags stay scrambled and only the view is sorted.
-- Then try the bag as usual: use, drag, split, sell, mail, loot in combat.
--
-- What it records, in DisorderItemManagerDebugDB.slotProbe.log for reading after a /reload:
--   - each layout: how many buttons, the mode, what called it (does anything besides opening lay the bag out?), and
--     in Disorder's order the planner's and the layout's time;
--   - a button found somewhere else after a bag change (did anything move them back?);
--   - every action the game blocked or forbade, with the addon blamed (taint), also said in chat.
-- Off by default; the switch is kept across a /reload, and turning it on starts a fresh log.

local _, D = ...
local Probe = {}
D.SlotProbe = Probe

local LOG_MAX = 300
local hooked = false
local expected -- { button, point, x, y } for the first and last button as laid out, to see if they stay

local function State()
	local db = D.DB()
	db.slotProbe = db.slotProbe or {}
	db.slotProbe.log = db.slotProbe.log or {}
	return db.slotProbe
end

local function Log(...)
	if not D.DB() then
		return -- before the saved data has loaded
	end
	local log = State().log
	local parts = { ("%.2f"):format(GetTime()), InCombatLockdown() and "combat" or "-" }
	for i = 1, select("#", ...) do
		parts[#parts + 1] = tostring((select(i, ...)))
	end
	log[#log + 1] = table.concat(parts, " ")
	while #log > LOG_MAX do
		table.remove(log, 1)
	end
end

-- Who called the layout, in one line: the few stack lines above the hook.
local function Caller()
	local stack = debugstack and debugstack(3, 4, 0) or "?"
	return (stack:gsub("Interface[/\\]AddOns[/\\]", ""):gsub("%s*\n%s*", " | "))
end

function Probe.IsOn()
	return D.DB() ~= nil and State().on == true
end

-- "disorder" (Disorder's order) or "reverse".
function Probe.Mode()
	return D.DB() ~= nil and State().mode == "disorder" and "disorder" or "reverse"
end

local function Remember(items)
	expected = {}
	for _, b in ipairs({ items[1], items[#items] }) do
		local point, _, _, x, y = b:GetPoint(1)
		expected[#expected + 1] = { button = b, point = point, x = x, y = y }
	end
end

-- Buttons by bag, then slot: the Combined Backpack's own on-screen order, the backpack's slot 1 at the top left.
local function ByAddress(a, b)
	local ba, bb = a:GetBagID(), b:GetBagID()
	if ba ~= bb then
		return ba < bb
	end
	return a:GetID() < b:GetID()
end

local function Reversed(list)
	local out = {}
	for i = #list, 1, -1 do
		out[#out + 1] = list[i]
	end
	return out
end

-- Disorder's order: Sort.Preview gives, for each place in the normal bags in on-screen order (top left first), the
-- item that goes there, read from its slot; that place gets the slot's button. The empty places get the empty slots'
-- buttons, in their own order; buttons of slots Disorder doesn't sort as normal bags (a profession bag in a bag slot)
-- come after. Returns the buttons top left first, and a note for the log.
local function DisorderOrder(items)
	local start = debugprofilestop()
	local layout, n, places = D.ns.Sort.Preview()
	local previewMs = debugprofilestop() - start
	local byAddress, main = {}, {}
	for _, b in ipairs(items) do
		byAddress[b:GetBagID() .. ":" .. b:GetID()] = b
	end
	for _, s in ipairs(places or {}) do
		main[s.bag .. ":" .. s.slot] = true
	end
	local onScreen, used, gaps = {}, {}, {}
	for p = 1, n do
		local item = layout[p]
		local b = item and byAddress[item.bag .. ":" .. item.slot]
		if b and not used[b] then
			onScreen[p], used[b] = b, true
		else
			gaps[#gaps + 1] = p
		end
	end
	local empties, others = {}, {}
	table.sort(items, ByAddress)
	for _, b in ipairs(items) do
		if not used[b] then
			local list = main[b:GetBagID() .. ":" .. b:GetID()] and empties or others
			list[#list + 1] = b
		end
	end
	for i, p in ipairs(gaps) do
		onScreen[p] = empties[i]
	end
	local out = {}
	for p = 1, n do
		if onScreen[p] then
			out[#out + 1] = onScreen[p]
		end
	end
	for i = #gaps + 1, #empties do
		out[#out + 1] = empties[i] -- more empty buttons than gaps: shouldn't happen
	end
	for _, b in ipairs(others) do
		out[#out + 1] = b
	end
	return out, ("in Disorder's order, %d places, %d not normal bags; planner %.1f ms"):format(n, #others, previewMs)
end

-- After Blizzard's layout: the same grid and anchor, the buttons in the probe's order. GridLayout fills from the
-- bottom right (Direction BottomRightToTopLeft), so a list that reads top left first goes in reversed.
local function Relayout(frame)
	if not Probe.IsOn() then
		return
	end
	local items = {}
	for _, b in ipairs(frame.Items or {}) do
		if b:IsShown() then
			items[#items + 1] = b
		end
	end
	if #items == 0 then
		Log("layout: no buttons", Caller())
		return
	end
	local start = debugprofilestop()
	local order, note
	if Probe.Mode() == "disorder" then
		local ok, list, text = pcall(DisorderOrder, items)
		if not ok then
			Log("layout: Disorder's order failed:", list)
			return
		end
		order, note = Reversed(list), text
	else
		table.sort(items, ByAddress)
		order, note = items, "reversed" -- the backpack's slot 1 first, so at the bottom right
	end
	AnchorUtil.GridLayout(order, frame:GetInitialItemAnchor(), frame:GetAnchorLayout())
	Remember(order)
	Log(("layout: %d buttons %s; %.1f ms in all; called from"):format(#order, note, debugprofilestop() - start),
		Caller())
end

-- Are the buttons still where the probe put them?
local function CheckPlaces(why)
	local frame = ContainerFrameCombinedBags
	if not (Probe.IsOn() and expected and frame and frame:IsVisible()) then
		return
	end
	for _, e in ipairs(expected) do
		local point, _, _, x, y = e.button:GetPoint(1)
		if point ~= e.point or x ~= e.x or y ~= e.y then
			Log("moved by something else after", why, ("%s/%s now at %s %s,%s"):format(
				tostring(e.button:GetBagID()), tostring(e.button:GetID()), tostring(point), tostring(x), tostring(y)))
			expected = nil
			return
		end
	end
end

local function Hook()
	if hooked then
		return true
	end
	local frame = ContainerFrameCombinedBags
	if not (frame and frame.UpdateItemLayout and AnchorUtil and AnchorUtil.GridLayout) then
		D.Print("slot probe: no Combined Backpack layout to hook on this client.")
		return false
	end
	hooksecurefunc(frame, "UpdateItemLayout", Relayout)
	hooked = true
	return true
end

-- Lay the bag out again now, if it's open: Blizzard's layout, then the probe's if it's on.
local function LayOutNow()
	local frame = ContainerFrameCombinedBags
	if frame and frame:IsVisible() and frame.UpdateItemLayout then
		if InCombatLockdown() then
			Log("not laid out now: in combat; it takes effect when the bags next open")
		else
			frame:UpdateItemLayout()
		end
	end
end

function Probe.SetMode(mode)
	State().mode = mode == "disorder" and "disorder" or nil
	Log("mode:", Probe.Mode())
	LayOutNow()
end

function Probe.SetOn(on)
	local state = State()
	if on then
		if not Hook() then
			return
		end
		state.on, state.log = true, {}
		local combined = GetCVarBool and GetCVarBool("combinedBags")
		Log("probe on, mode", Probe.Mode() .. "; Combined Backpack",
			combined == nil and "unknown" or (combined and "on" or "off"))
		D.Print(("slot probe on: the Combined Backpack shows its slots %s. /reload to write the log to disk."):format(
			Probe.Mode() == "disorder" and "in Disorder's order" or "in reverse"))
	else
		state.on = nil
		expected = nil
		Log("probe off")
		D.Print("slot probe off.")
	end
	LayOutNow()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
events:SetScript("OnEvent", function(_, event, arg1, arg2)
	if event == "PLAYER_LOGIN" then
		if Probe.IsOn() and Hook() then
			Log("probe on at login")
		end
	elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
		if Probe.IsOn() then
			Log(event, tostring(arg1), tostring(arg2))
			D.Print(("slot probe: %s, %s blamed for %s."):format(event, tostring(arg1), tostring(arg2)))
		end
	else
		CheckPlaces(event)
	end
end)
