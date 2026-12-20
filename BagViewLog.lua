-- Bag view log: what the Item Manager's bag view does, for reading after a /reload, in
-- DisorderItemManagerDebugDB.bagViewLog:
--   - each layout of the Combined Backpack: how many buttons, the note the bag view gives, and its time
--     (BagView.OnLayout);
--   - every action the game blocked or forbade, with the addon blamed (taint), also said in chat.
-- Always on while this addon is loaded; the newest 300 lines are kept.

local _, D = ...
local ns = D.ns
local LOG_MAX = 300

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

ns.BagView.OnLayout = function(order, note, ms)
	if type(order) ~= "table" then
		Log("layout", note)
		return
	end
	Log(("layout: %d buttons, %s; %.1f ms"):format(#order, note, ms))
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
events:SetScript("OnEvent", function(_, event, arg1, arg2)
	Log(event, tostring(arg1), tostring(arg2))
	D.Print(("bag view: %s, %s blamed for %s."):format(event, tostring(arg1), tostring(arg2)))
end)
