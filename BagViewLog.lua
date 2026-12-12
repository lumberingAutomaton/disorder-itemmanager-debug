-- Bag view log (2026-12-11, the managed-slots branch): what the Item Manager's BagView.lua does, for reading after a
-- /reload, in DisorderItemManagerDebugDB.bagViewLog. It grew out of the Slot probe, which tried the idea first.
--   - each layout of the Combined Backpack: how many buttons, the note BagView gives, its time, and what called it
--     (does anything besides opening lay the bag out?);
--   - a button found somewhere else after a bag change (did anything move them back?);
--   - every action the game blocked or forbade, with the addon blamed (taint), also said in chat.
-- Always on while this addon is loaded; the newest 300 lines are kept.

local _, D = ...
local ns = D.ns
local LOG_MAX = 300
local expected -- { button, point, x, y } for the first and last button as laid out, to see if they stay

local function Log(...)
	local db = D.DB()
	if not db then
		return -- before the saved data has loaded
	end
	db.bagViewLog = db.bagViewLog or {}
	local log = db.bagViewLog
	local parts = { ("%.2f"):format(GetTime()), InCombatLockdown() and "combat" or "-" }
	for i = 1, select("#", ...) do
		parts[#parts + 1] = tostring((select(i, ...)))
	end
	log[#log + 1] = table.concat(parts, " ")
	while #log > LOG_MAX do
		table.remove(log, 1)
	end
end
D.BagViewLog = Log

-- Who called the layout, in one line: the few stack lines above BagView's hook.
local function Caller()
	local stack = debugstack and debugstack(4, 4, 0) or "?"
	return (stack:gsub("Interface[/\\]AddOns[/\\]", ""):gsub("%s*\n%s*", " | "))
end

ns.BagView.OnLayout = function(order, note, ms)
	if type(order) ~= "table" then
		Log("layout", note)
		return
	end
	expected = {}
	for _, b in ipairs({ order[1], order[#order] }) do
		local point, _, _, x, y = b:GetPoint(1)
		expected[#expected + 1] = { button = b, point = point, x = x, y = y }
	end
	Log(("layout: %d buttons, %s; %.1f ms; called from"):format(#order, note, ms), Caller())
end

-- Are the buttons still where BagView put them?
local function CheckPlaces(why)
	local frame = ContainerFrameCombinedBags
	if not (expected and frame and frame:IsVisible()) then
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

local events = CreateFrame("Frame")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
events:SetScript("OnEvent", function(_, event, arg1, arg2)
	if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
		Log(event, tostring(arg1), tostring(arg2))
		D.Print(("bag view: %s, %s blamed for %s."):format(event, tostring(arg1), tostring(arg2)))
	else
		CheckPlaces(event)
	end
end)
