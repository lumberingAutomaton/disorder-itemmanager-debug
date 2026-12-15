-- Live probe (2026-12-15, the bag customizer's step 1, docs/REDESIGN.md in the Item Manager): before the bag is laid
-- out live while it's open, see what that does. Both in Debug > Tools, both written to the bag view log
-- (DisorderItemManagerDebugDB.bagViewLog, after a /reload) and said in chat.
-- - Shift the bag: 3 seconds after the click, the open bag's buttons move one place along (point at an item first,
--   and pick one up if you like); 3 seconds later the Item Manager lays it out again in its order (BagView.LayOutNow,
--   as the customizer will). Before and after each, at once, a frame later and 0.2 s later: what the pointer is on,
--   the tooltip's owner and item, what's on the cursor. Blocked actions are logged as ever (BagViewLog.lua).
-- - Drop target: a box left of the bag; drop an item from the bag on it. What the cursor held is logged, the cursor
--   is cleared (the item goes back to its slot), and 0.2 s later any slot still locked.

local _, D = ...
local ns = D.ns
local Probe = {}
D.LiveProbe = Probe
local WAIT = 3

local function Say(msg)
	D.Print("live probe: " .. msg)
end

local function Log(...)
	D.BagViewLog("probe", ...)
end

-- A bag button as "bag/slot", or a frame's name.
local function Name(f)
	if type(f) ~= "table" then
		return "nothing"
	end
	if f.GetBagID and f.GetID then
		local ok, bag, slot = pcall(function() return f:GetBagID(), f:GetID() end)
		if ok then
			return ("%s/%s"):format(tostring(bag), tostring(slot))
		end
	end
	return (f.GetName and f:GetName()) or "a frame"
end

local function Pointer()
	if GetMouseFoci then
		local foci = GetMouseFoci()
		return type(foci) == "table" and foci[1] or nil
	end
	return GetMouseFocus and GetMouseFocus() or nil
end

-- What the pointer, the tooltip and the cursor are on now.
local function Look(tag)
	local tip = "hidden"
	if GameTooltip:IsShown() then
		local name = GameTooltip.GetItem and select(1, GameTooltip:GetItem())
		tip = ("owner %s, item %s"):format(Name(GameTooltip:GetOwner()), tostring(name))
	end
	local kind, id = GetCursorInfo()
	Log(tag .. ": pointer on " .. Name(Pointer()), "| tooltip " .. tip,
		"| cursor " .. (kind and (tostring(kind) .. " " .. tostring(id)) or "empty"))
end

-- Look now, a frame later and 0.2 s later.
local function LookThrice(tag)
	Look(tag .. ", at once")
	C_Timer.After(0, function() Look(tag .. ", next frame") end)
	C_Timer.After(0.2, function() Look(tag .. ", 0.2 s") end)
end

-- The open bag's buttons, top left first, by where they are on screen.
local function OnScreen(frame)
	local list = {}
	for _, b in ipairs(frame.Items or {}) do
		if b:IsShown() then
			list[#list + 1] = b
		end
	end
	table.sort(list, function(a, b)
		local ta, tb = a:GetTop() or 0, b:GetTop() or 0
		if math.abs(ta - tb) > 1 then
			return ta > tb
		end
		return (a:GetLeft() or 0) < (b:GetLeft() or 0)
	end)
	return list
end

-- Every button one place along: the last to the first place. GridLayout fills from the bottom right.
local function ShiftOne(frame)
	local list = OnScreen(frame)
	if #list < 2 then
		return false
	end
	table.insert(list, 1, table.remove(list))
	local order = {}
	for i = #list, 1, -1 do
		order[#order + 1] = list[i]
	end
	AnchorUtil.GridLayout(order, frame:GetInitialItemAnchor(), frame:GetAnchorLayout())
	return true
end

function Probe.Shift()
	local frame = ContainerFrameCombinedBags
	if not (frame and frame:IsShown()) then
		Say("open your bags first.")
		return
	end
	Say(("in %d seconds the bag shifts one place: point at an item, and pick one up if you like."):format(WAIT))
	C_Timer.After(WAIT, function()
		if not frame:IsShown() then
			Say("the bag closed; nothing shifted.")
			return
		end
		Look("before the shift")
		local start = debugprofilestop()
		local shifted = ShiftOne(frame)
		Log(("shifted %s, %.1f ms"):format(tostring(shifted), debugprofilestop() - start))
		LookThrice("after the shift")
		Say(("shifted. In %d seconds, back to the order."):format(WAIT))
		C_Timer.After(WAIT, function()
			if not frame:IsShown() then
				Say("the bag closed; not laid out again.")
				return
			end
			Look("before laying out again")
			ns.BagView.LayOutNow()
			LookThrice("after laying out again")
			Say("laid out again. The log has the details after a /reload.")
		end)
	end)
end

-- The drop target ---------------------------------------------------------------------------------------------

local target, handled

local function LockedSlots()
	local out = {}
	for bag = 0, 4 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if type(info) == "table" and info.isLocked then
				out[#out + 1] = bag .. "/" .. slot
			end
		end
	end
	return #out > 0 and table.concat(out, " ") or "none"
end

local function OnDrop()
	if handled == GetTime() then
		return -- OnReceiveDrag and OnMouseUp in the same frame: once
	end
	handled = GetTime()
	local kind, id, link = GetCursorInfo()
	if not kind then
		Log("drop target: let go with nothing on the cursor")
		return
	end
	Log("drop target: got", tostring(kind), tostring(id), tostring(link))
	Say(("got %s %s; putting it back."):format(tostring(kind), tostring(link or id)))
	ClearCursor()
	Look("after clearing the cursor")
	C_Timer.After(0.2, function()
		local locked = LockedSlots()
		Log("drop target: 0.2 s later, locked slots: " .. locked)
		Say("locked slots after: " .. locked)
	end)
end

local function Target()
	if target then
		return target
	end
	local t = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	t:SetSize(140, 90)
	t:SetFrameStrata("DIALOG")
	t:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	t:SetBackdropColor(0.05, 0.05, 0.06, 0.95)
	t:SetBackdropBorderColor(1, 0.82, 0, 1)
	t.text = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	t.text:SetPoint("CENTER")
	t.text:SetText("Drop an item here")
	t:EnableMouse(true)
	t:SetScript("OnReceiveDrag", OnDrop)
	t:SetScript("OnMouseUp", OnDrop)
	t:SetScript("OnEnter", function()
		local kind, id = GetCursorInfo()
		Log("drop target: entered, cursor " .. (kind and (tostring(kind) .. " " .. tostring(id)) or "empty"))
	end)
	t:Hide()
	target = t
	return t
end

-- Show or hide it, left of the open bag (the middle of the screen without one).
function Probe.ToggleTarget()
	local t = Target()
	if t:IsShown() then
		t:Hide()
		return
	end
	t:ClearAllPoints()
	local bag = ContainerFrameCombinedBags
	if bag and bag:IsShown() then
		t:SetPoint("TOPRIGHT", bag, "TOPLEFT", -12, 0)
	else
		t:SetPoint("CENTER")
	end
	t:Show()
	Say("drop target shown: drag an item from the bag onto it.")
end
