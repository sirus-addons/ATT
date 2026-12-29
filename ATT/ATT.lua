--[[
Name: Arena Team Tracker Classic
Author(s): by Izy inspired by the old Party Ability Bars (PAB)
Contact/support at twitch.tv/imedia
Description: Track all selected cooldowns of your party members
--]]

local addon, SPELLDB = ...	
local addon, ATTdefault = ...
local lower = string.lower
local match = string.match
local remove = table.remove
local GetSpellInfo = GetSpellInfo
local UnitClass = UnitClass
local UnitGUID = UnitGUID
local UnitName = UnitName
local IsInInstance = IsInInstance
local IsInGroup = IsInGroup	
local IsInRaid = IsInRaid	
local UnitLevel = UnitLevel
local CooldownFrame_Set = CooldownFrame_SetTimer
local ChatPrefix  = "ATT-CheckC" 
local ATTversion = 7.52
local ATTnewversion

local db
local dbModif = dbModif
local dbTrinket = dbTrinket

local ATT = CreateFrame("Frame","ATT",UIParent)
local ATTIcons = CreateFrame("Frame",nil,UIParent)
local ATTAnchor = CreateFrame("Frame",nil,UIParent)
local ATTTooltip = CreateFrame("GameTooltip", "ATTGameTooltip", nil, "GameTooltipTemplate")

local iconlist = {}
local anchors = {}
local activeGUIDS = {}

local validUnits = {
	["player"] = true,
	["party1"] = true,
	["party2"] = true,
	["party3"] = true,
	["party4"] = true,
	["pet"] = true,
	["partypet1"] = true,
	["partypet2"] = true,
	["partypet3"] = true,
	["partypet4"] = true,
}

local function GetSpellTexture(id)
	local icon = select(3, GetSpellInfo(id))
	return icon
end

local function convertspellids(t)
	local temp = {}
	for class, table in pairs(t) do
		temp[class] = {}
		for spec, spells in pairs(table) do
			spec = tostring(spec)
			temp[class][spec] = {}
			for k, spell in ipairs(spells) do
				local spellInfo = GetSpellInfo(spell[1])
				if spellInfo then temp[class][spec][#temp[class][spec]+1] = { ability = spellInfo, cooldown = spell[2], id = spell[1], maxcharges = spell[3], talent = spell.talent } end
			end
		end
	end
	return temp
end

local ATTdefaultAbilities = convertspellids(ATTdefault.defaultAbilities)
local defaultCharges = {}
for class, groups in pairs(ATTdefaultAbilities) do
	defaultCharges[class] = {}
	for _, entries in pairs(groups) do
		for _, entry in ipairs(entries) do
			if entry.maxcharges then defaultCharges[class][entry.id] = entry.maxcharges end
		end
	end
end

local groupedCooldowns = {
	["DRUID"] = {
		[16979] = 1, -- Feral Charge - Bear
		[49376] = 1, -- Feral Charge - Cat
	},
	["SHAMAN"] = {
		[49231] = 1, -- Earth Shock
		[49233] = 1, -- Flame Shock
		[49236] = 1, -- Frost Shock
	},
	["HUNTER"] = {
		[60192] = 1, -- Freezing Arrow
		[14311] = 1, -- Freezing Trap
		[13809] = 1, -- Frost Trap
		[49067] = 2, -- Explosive Trap
		[49056] = 2, -- Immolation Trap
		[34600] = 3, -- Snake Trap
	},
	["MAGE"] = {
		[43010] = 1,  -- Fire Ward
		[43012] = 1,  -- Frost Ward
	},
}
local function Gconvertspellids(t)
	local temp = {}
	for class,spells in pairs(t) do
		temp[class] = {}
		for spell, k in pairs(spells) do
			local spellName = GetSpellInfo(spell)
			if spellName then
				temp[class][spellName] = k
			end
		end
	end
	return temp
end
groupedCooldowns = Gconvertspellids(groupedCooldowns)
dbSpecAbilities = Gconvertspellids(dbSpecAbilities)
overallCooldowns = Gconvertspellids(overallCooldowns)

local cooldownResetters = {
	[11958] = { -- Cold Snap
		[42931] = 1, -- Cone of Cold
		[42917] = 1, -- Frost Nova
		[43012] = 1, -- Frost Ward
		[43039] = 1, -- Ice Barrier
		[45438] = 1, -- Ice Block
		[31687] = 1, -- Summon Water Elemental
		[44572] = 1, -- Deep Freeze
		[44545] = 1, -- Fingers of Frost
		[12472] = 1, -- Icy Veins
	},
	[14185] = { -- Preparation
		[14177] = 1, -- Cold Blood
		[26669] = 1, -- Evasion
		[11305] = 1, -- Sprint
		[26889] = 1, -- Vanish
		[36554] = 1, -- Shadowstep
		[1766] = 10, -- Kick
		[51722] = 60,-- Dismantle
	},
	[23989] = { -- Readiness
		[19503] = 1, -- Scatter Shot
		[60192] = 1, -- Freezing Arrow
		[13809] = 1, -- Frost Trap
		[14311] = 1, -- Freezing Trap
		[19574] = 1, -- Bestial Wrath
		[34490] = 1, -- Silencing Shot
		[19263] = 1, -- Deterrence
		[53271] = 1, -- Master's Call
		[49012] = 1, -- Wyvern Sting
	},
}

local temp = {}
for k, v in pairs(cooldownResetters) do
	local spellInfo = GetSpellInfo(k)
	if spellInfo then
		temp[spellInfo] = {}
		if type(v) == "table" then
			for id in pairs(v) do
				local spellInfo2 = GetSpellInfo(id)
				if spellInfo2 then temp[spellInfo][spellInfo2] = 1 end
			end
		else
			local spellInfo3 = GetSpellInfo(k)
			if spellInfo3 then
				temp[spellInfo3] = v
			end
		end
	end
end

cooldownResetters = temp
temp = nil
convertspellids = nil

local supportedUnits = { "player", "party1", "party2", "party3", "party4" }
function ATT:FindUnitByGUID(guid)
	if guid then
		for i, unit in pairs(supportedUnits) do
			if UnitGUID(unit) == guid then
				return unit
			end
		end
	end
end

-- Player Inspect

local inspectData = {
	frame = nil,
	current = nil,
	last = 0,
	throttle = 0,
	lastQuery = nil
}

function ATT:UpdateSpec(anchor, inspect)
	local group = GetActiveTalentGroup(inspect)
	local spells = dbSpecAbilities[anchor.class] or {}
	local talents, tab, most, hasData = {}, nil, 0, false
	for tree = 1, GetNumTalentTabs(inspect, false) or 0 do
		local _, _, points = GetTalentTabInfo(tree, inspect, false, group)
		if points and points > most then
			tab, most = tree, points
		end
		for index = 1, GetNumTalents(tree, inspect, false) or 0 do
			local name, _, _, _, rank = GetTalentInfo(tree, index, inspect, false, group)
			if name and rank ~= nil then
				hasData = true
				if spells[name] then talents[name] = rank > 0 end
			end
		end
	end
	if inspect and not hasData then
		anchor.spec, anchor.specTab = nil, nil
		return
	end
	anchor.inspectAttempts = nil
	anchor.spec = talents
	anchor.specTab = tab
end

function ATT:QuerySpecInfo(elapsed)
	inspectData.throttle = inspectData.throttle + elapsed

	if inspectData.lastQuery then
		inspectData.lastQuery = inspectData.lastQuery + elapsed
		if inspectData.lastQuery > 10 then -- we've been waiting for 10s... give up
			inspectData.current = nil
			inspectData.lastQuery = nil
		end
	end

	if inspectData.throttle < 0.5 then return end
	inspectData.throttle = 0

	-- are we fighting
	if InCombatLockdown() then return end
	-- if we're currently awaiting an INSPECT_TALENT_READY
	if inspectData.current then return end
	-- are we dead
	if UnitIsDead("player") then return end
	-- is the player inspecting
	if InspectFrame and InspectFrame:IsShown() then return end

	if not inspectData.frame then
		inspectData.frame = CreateFrame("Frame")
		inspectData.frame:SetScript("OnEvent", function (self, event, guid)
			-- are we fighting
			if InCombatLockdown() then return end
			-- is the player inspecting
			if InspectFrame and InspectFrame:IsShown() then return end

			if not inspectData.current then return end
			if guid ~= UnitGUID("party"..inspectData.current) then return end
			local anchor = anchors[inspectData.current]
			
			if not anchor or not anchor.class then
				-- anchor not yet created
				inspectData.current = nil
				return
			end

			ATT:UpdateSpec(anchor, true)
			inspectData.current, inspectData.lastQuery = nil, nil
			ATT:UpdateAnchors()
			ClearInspectPlayer()
		end)
		inspectData.frame:RegisterEvent("INSPECT_READY")
	end

	local numParty = math.min(GetNumSubgroupMembers(), 4)
	for n=1, numParty do
		local i = (inspectData.last + n - 1) % numParty + 1
		local anchor = anchors[i]
		if not anchor then return end
		if anchor.class and not anchor.spec and (anchor.inspectAttempts or 0) < 3
			and CanInspect("party"..i) and UnitIsConnected("party"..i) then
			anchor.inspectAttempts = (anchor.inspectAttempts or 0) + 1
			inspectData.current = i
			inspectData.last = i
			inspectData.lastQuery = 0
			NotifyInspect("party"..i)
			break
		end
	end
end

function ATT:SavePositions()
	for k,anchor in ipairs(anchors) do
		local scale = anchor:GetEffectiveScale()
		local worldscale = UIParent:GetEffectiveScale()
		local left, top = anchor:GetLeft(), anchor:GetTop()
		if left and top then
			db.positions[k] = db.positions[k] or {}
			db.positions[k].x = left * scale
			db.positions[k].y = top * scale - UIParent:GetTop() * worldscale
		end
	end
end

function ATT:RaidInfo()	
	for i = 1, GetNumGroupMembers() do
		if UnitIsUnit("raid"..i, "player") then return select(3, GetRaidRosterInfo(i)) end
   end	
end	

function ATT:FindCompactRaidFrameByUnit(unit)	
	if not unit or not UnitGUID(unit) then return end	
	local unitGUID = UnitGUID(unit)
	local function matches(frame)
		return frame and frame.unit and frame:IsVisible() and UnitGUID(frame.unit) == unitGUID
	end
	for _, prefix in ipairs({"ElvUF_PartyGroup1UnitButton", "TukuiPartyUnitButton", "SUFHeaderpartyUnitButton",
			"Grid2LayoutHeader1UnitButton", "CompactPartyFrameMember", "CompactRaidFrame", "PartyMemberFrame"}) do
		for i = 1, 40 do
			local frame = _G[prefix..i]
			if matches(frame) then return frame end
		end
	end
	for group = 1, 8 do
		for member = 1, 5 do
			local frame = _G["CompactRaidGroup"..group.."Member"..member]
			if matches(frame) then return frame end
		end
	end
end

function ATT:LoadPositions()	
	if InCombatLockdown() then
		self.pendingLayout = true
		return
	end
	self.pendingLayout = nil
	db.positions = db.positions or {}
	for k,anchor in ipairs(anchors) do	
		anchors[k]:ClearAllPoints()	
		local raidFrame	
		 if db.attach then raidFrame = self:FindCompactRaidFrameByUnit(k==5 and "player" or "party"..k) end	
		if raidFrame then	
		   if db.horizontal then 	
   			 anchors[k]:SetPoint(db.growLeft and "BOTTOMLEFT" or "BOTTOMRIGHT", raidFrame, db.growLeft and "BOTTOMRIGHT" or "BOTTOMLEFT", db.offsetX, db.offsetY)	
             else	
			 anchors[k]:SetPoint(db.growLeft and "BOTTOMLEFT" or "BOTTOMRIGHT", raidFrame, db.growLeft and "TOPLEFT" or "TOPRIGHT", db.offsetX, db.offsetY)	
		    end	
		else	
			if db.positions[k] and db.positions[k].x and db.positions[k].y then
				local x = db.positions[k].x	
				local y = db.positions[k].y	
				local scale = anchors[k]:GetEffectiveScale()	
				anchors[k]:SetPoint("TOPLEFT", UIParent,"TOPLEFT", x/scale, y/scale)	
			else	
				anchors[k]:SetPoint("CENTER", UIParent, "CENTER")	
			end	
		end	
	end 	
end

function ATT:CreateAnchors()
    local backdrop = {bgFile="Interface\\Tooltips\\UI-Tooltip-Background", edgeFile="", tile=false,}
	for i = 1, 5 do
		local anchor = CreateFrame("Frame","ATTAnchor"..i ,ATTAnchor)
		anchor:SetBackdrop(backdrop)
		anchor:SetHeight(15)
		anchor:SetWidth(15)
		anchor:SetBackdropColor(1,0,0,1)
		anchor:EnableMouse(true)
		anchor:SetMovable(true)
		anchor:Show()
		anchor.icons = {}
		anchor.spells = {}
		anchor.HideIcons = function() for k,icon in ipairs(anchor.icons) do icon:Hide(); icon.inUse = nil end end
		anchor:SetScript("OnMouseDown",function(self,button) if button == "LeftButton" and not db.attach then self:StartMoving() end end)
		anchor:SetScript("OnMouseUp",function(self,button) if button == "LeftButton" and not db.attach then self:StopMovingOrSizing(); ATT:SavePositions() end end)
		anchor:Hide()
		anchors[i] = anchor
		local index = anchor:CreateFontString(nil,"ARTWORK","GameFontNormal")
		index:SetPoint("CENTER")
		index:SetText(i)
	end 
end

-- creates a new raw frame icon that can be used/reused to show cooldowns
local function CreateIcon(anchor)	
	local icon = CreateFrame("Frame",anchor:GetName().."Icon".. (#anchor.icons+1),ATTIcons,"ATTButtonTemplate")	
	icon:SetSize(40,40) 	
	local cd = CreateFrame("Cooldown",icon:GetName().."Cooldown",icon,"CooldownFrameTemplate")
	icon.cd = cd	
	cd:SetAllPoints(icon)
	icon.Stop = function()
		CooldownFrame_Set(cd, 0, 0, 0)
		icon.starttime, icon.active, icon.charges = 0, nil, icon.maxcharges
		icon.chargesText:SetText(icon.maxcharges or "")
		if icon.GUID and icon.ability and activeGUIDS[icon.GUID] then
			activeGUIDS[icon.GUID][icon.ability] = nil
		end
	end

	icon.SetTimer = function(start, duration, charges)
		if not start or not duration or duration <= 0 then return icon.Stop() end
		local unitGUID = icon.GUID
		local state = activeGUIDS[unitGUID] or {}
		local maximum = icon.maxcharges
		if maximum then
			charges = charges or (state[icon.ability] and state[icon.ability].charges) or maximum - 1
			local regained = math.floor(math.max(0, GetTime() - start) / duration)
			charges = charges + regained
			if charges >= maximum then return icon.Stop() end
			start = start + regained * duration
		elseif start + duration <= GetTime() then
			return icon.Stop()
		end
		icon.starttime, icon.cooldown = start, duration
		icon.charges, icon.active = charges, true
		icon.chargesText:SetText(charges or "")
		state[icon.ability] = {starttime = start, cooldown = duration, charges = charges}
		activeGUIDS[unitGUID] = state
		CooldownFrame_Set(cd, start, duration, 1, charges, maximum)
	end

	icon.Start = function(sentCD)
		local duration = tonumber(sentCD)
		if not duration or duration <= 0 then return end
		local start = GetTime()
		local charges
		if icon.maxcharges then
			if icon.active then
				icon.SetTimer(icon.starttime, icon.cooldown, icon.charges)
			end
			if icon.active then start = icon.starttime end
			charges = math.max(0, (icon.charges or icon.maxcharges) - 1)
		end
		icon.SetTimer(start, duration, charges)
		icon:Show()
	end

	local texture = icon:CreateTexture(nil,"ARTWORK")	
	texture:SetAllPoints(true)	
	icon.texture = texture	
		
	ATT:ApplyIconTextureBorder(icon)	
			
	icon.chargesText = icon:CreateFontString(nil, nil, "DialogButtonHighlightText")	
    icon.chargesText:SetTextColor(1, 1, 1)	
	icon.chargesText:SetText("")	
	icon.chargesText:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT")	
	-- tooltip:	
	icon:EnableMouse(db.showTooltip and true or false)
	icon:SetScript('OnEnter', function()	
		if db.showTooltip and icon.abilityID then	
			ATTTooltip:ClearLines()	
			ATTTooltip:SetOwner(WorldFrame, "ANCHOR_CURSOR")	
			ATTTooltip:SetHyperlink("spell:"..icon.abilityID)
		end	
	end)	
	icon:SetScript('OnLeave', function()	
		if db.showTooltip and icon.abilityID then	
			ATTTooltip:ClearLines()	
			ATTTooltip:Hide()	
		end	
	end)	
	return icon	
end	


-- adds a new icon to icon list of anchor
function ATT:AddIcon(icons,anchor)
	local newicon = CreateIcon(anchor)
	iconlist[#iconlist+1] = newicon
	icons[#icons+1] = newicon
	
	newicon.isNeedStart = function(sentCD)
		return not newicon.active or newicon.starttime + newicon.cooldown - GetTime() < sentCD
	end
	
	return newicon
end

-- applies texture border to an icon
function ATT:ApplyIconTextureBorder(icon)
    if db.showIconBorders then
		icon.texture:SetTexCoord(0,1,0,1)
	else
		icon.texture:SetTexCoord(0.07,0.9,0.07,0.90)
	end
end

-- hides anchors currently not in use due to too few party members	
function ATT:ToggleAnchorDisplay()
	for k, anchor in ipairs(anchors) do
		local present = k == 5 and db.showSelf or (k < 5 and UnitExists("party"..k))
		if present and anchor.GUID then
			anchor:Show()
		else
			anchor:Hide()
			if anchor.GUID then
				anchor.GUID, anchor.class, anchor.spec, anchor.specTab, anchor.zodiac = nil, nil, nil, nil, nil
				wipe(anchor.spells)
				for _, icon in ipairs(anchor.icons) do
					icon.active, icon.seen, icon.showing, icon.ability = nil, nil, nil, nil
				end
				anchor:HideIcons()
			end
		end
	end
end

function ATT.detectConstellation(unit)
	for key = 1, 40 do
		local _, _, icon, _, _, duration, expirationTime, _, _, _, spellID = UnitAura(unit, key, "HARMFUL")
        if not spellID then break end
        if constellations[spellID] then
			return constellations[spellID], spellID
		end
	end

	return;
end

function ATT:UpdateAnchor(unit, i, PvPTrinket, TraceID, tcooldown)
    local _,class = UnitClass(unit)	
    local guid = UnitGUID(unit)	
    if not class or not guid then return end	
    local anchor = anchors[i]	
	if anchor.GUID ~= guid then
		anchor.spec, anchor.specTab, anchor.lastCast, anchor.inspectAttempts = nil, nil, nil, nil
		for _, icon in ipairs(anchor.icons) do icon.seen = nil end
	end
    anchor.GUID = guid	
    anchor.class = class
	if unit == "player" and not anchor.spec then self:UpdateSpec(anchor, false) end
    local icons = anchor.icons	
    local numIcons = 1	
	local function add(entry, texture)
		if not entry or not entry.ability then return end
		local icon = self:UpdateAnchorIcon(anchor, numIcons, entry)
		if texture then icon.texture:SetTexture(texture) end
		local saved = activeGUIDS[guid] and activeGUIDS[guid][entry.ability]
		if saved then
			icon.SetTimer(saved.starttime, saved.cooldown, saved.charges)
		else
			icon.Stop()
		end
		numIcons = numIcons + 1
	end

	if db.showTrinket then add(PvPTrinket, TraceID) end
	local sign, zodiac
	if db.showRacial then sign, zodiac = ATT.detectConstellation(unit) end
	anchor.zodiac = zodiac
	if sign then
		add({ability = GetSpellInfo(sign.id), id = sign.id, cooldown = sign.cd}, sign.icon)
	end

	wipe(anchor.spells)
	local specSpells = dbSpecAbilities[class] or {}
	local bySpec = db.abilities[class] or {}
	local function append(abilities, tab)
		for _, entry in ipairs(abilities or {}) do
			local name = entry.ability
			local available = not tab or not anchor.specTab or tab == anchor.specTab
			if specSpells[name] then available = anchor.spec and anchor.spec[name] end
			if name and entry.spellStatus ~= "DISABLED" and available then
				table.insert(anchor.spells, entry)
				add(entry)
			end
		end
	end
	append(bySpec.ALL)
	for specID, abilities in pairs(bySpec) do
		if specID ~= "ALL" then
			append(abilities, dbSpecs[class] and dbSpecs[class][specID])
		end
	end
		-- clean leftover icons
		for j=numIcons,#icons do
			icons[j].seen = nil
			icons[j].active = nil
			icons[j].inUse = nil
			icons[j].showing = nil
		end
		self:ToggleIconDisplay(i)
end

function ATT:UpdateAnchorIcon(anchor, numIcons, abilityTable)
	local icons = anchor.icons
	local ability, id, cooldown, maxcharges, talent, spellStatus = abilityTable.ability, abilityTable.id, abilityTable.cooldown, abilityTable.maxcharges, abilityTable.talent, abilityTable.spellStatus
	local icon = icons[numIcons] or self:AddIcon(icons,anchor)
	if icon.abilityID ~= id or icon.GUID ~= anchor.GUID then icon.seen = nil end
	icon.texture:SetTexture(self:FindAbilityIcon(ability, id))
	icon:EnableMouse(db.showTooltip and true or false)
	icon.GUID = anchor.GUID
	icon.ability = ability
	icon.abilityID = id
	icon.cooldown = cooldown
	icon.maxcharges = maxcharges
	icon.chargesText:SetText(maxcharges or "")
	icon.shouldShow = true
	icon.inUse = true
	icon.spec = talent
	icon.spellStatus = spellStatus
	
	ATT:ApplyIconTextureBorder(icon)
	
	return icon
end

-- responsible for actual anchoring of icons
function ATT:ToggleIconDisplay(i)	
	local anchor = anchors[i]	
	local icons = anchor.icons	
	local count = 1	
	local lastActiveIndex = 0;
		
	-- hiding all icons before anchoring and deciding whether to show them	
	for k, icon in ipairs(icons) do
		if icon and icon.ability and icon.inUse then	
			if icon.spec then	
				icon.showing = (not db.hidden and icon.seen) or (db.hidden and activeGUIDS[icon.GUID] and activeGUIDS[icon.GUID][icon.ability] and icon.active)
			else	
				icon.showing = (activeGUIDS[icon.GUID] and activeGUIDS[icon.GUID][icon.ability] and icon.active) or (not db.hidden)	
			end	
		end	
		icon:ClearAllPoints()	
		icon:Hide()	
	end	
	for k, icon in ipairs(icons) do
		if icon and icon.ability and icon.showing then	
         if db.tworows then	
            if count == 1 then 	
				icon:SetPoint(db.growLeft and "TOPRIGHT" or "TOPLEFT", anchor, db.growLeft and "BOTTOMLEFT" or "BOTTOMRIGHT", db.growLeft and -1 * db.iconOffsetX or db.iconOffsetX, 0)	
			elseif  (count % 2 == 0 )  then				
				icon:SetPoint(db.growLeft and "TOP" or "TOP", icons[lastActiveIndex], db.growLeft and "BOTTOM" or "BOTTOM", db.growLeft and 0 or 0, -1 * db.iconOffsetY )			 	
			else		
                icon:SetPoint(db.growLeft and "BOTTOMRIGHT" or "BOTTOMLEFT", icons[lastActiveIndex], db.growLeft and "TOPLEFT" or "TOPRIGHT", db.growLeft and -1 * db.iconOffsetX  or db.iconOffsetX, db.iconOffsetY)	
			 end 	
		 else	
			if count == 1  then	
				icon:SetPoint(db.growLeft and "TOPRIGHT" or "TOPLEFT", anchor, db.growLeft and "BOTTOMLEFT" or "BOTTOMRIGHT", db.growLeft and -1 * db.iconOffsetX or db.iconOffsetX, 0)	
			else	
				icon:SetPoint(db.growLeft and "RIGHT" or "LEFT", icons[lastActiveIndex], db.growLeft and "LEFT" or "RIGHT", db.growLeft and -1 * db.iconOffsetX or db.iconOffsetX, 0)	
			end	
	     end	
			lastActiveIndex = k	
			count = count + 1	
			icon:Show()	
		end	
	end	
end

-- Checking PVP trinket

function ATT:TrinketCheck(unit, i)
	local       raceID = UnitFactionGroup(unit)
    local pvpid = 42292
	local TraceID
	if raceID == "Alliance" then TraceID = GetItemIcon(18854) else TraceID = GetItemIcon(18849) end
	local PvPTrinketName = GetSpellInfo(pvpid)
	local PvPTrinket = { ability = PvPTrinketName, id = pvpid, cooldown = 120}
	self:UpdateAnchor(unit, i, PvPTrinket, TraceID)  
end



function ATT:UpdateAnchors() 
	-- Player (Test):
	 if db.showSelf and anchors[5] then self:TrinketCheck("player",5) end
	-- Party members:
	for i = 1, 4 do
		local unit = "party"..i
		if UnitExists(unit) then self:TrinketCheck(unit, i) end
	end
    self:LoadPositions()
	self:ToggleAnchorDisplay()
	self:ApplyAnchorSettings() 
end

function ATT:UpdateIcons()	
	-- Player (Test):	
	for i = 1, 5 do
		if anchors[i].GUID then self:ToggleIconDisplay(i) end
	end
end	

function ATT:ApplyAnchorSettings()	
    local _, instanceType = IsInInstance()	
	ATTIcons:SetScale(db.scale or 1)		
	 	
	if (db.arena and instanceType == "arena") or 	
	   (db.dungeons and instanceType == "party") or 	
	   (db.scenarios and instanceType == "scenario") or 	
	   (db.inraid and (instanceType == "raid" or instanceType == "pvp") ) or	
	   (db.outside and instanceType == "none")  	
    then	
			ATTIcons:Show()	
			self:Show()	
	else			
		    ATTIcons:Hide()	
			self:Hide()	
	end 	
	if db.lock then ATTAnchor:Hide() else ATTAnchor:Show() end	
    self:UpdateIcons()	
end	


function ATT:GROUP_ROSTER_UPDATE()
	inspectData.current = nil
	inspectData.lastQuery = nil
	inspectData.throttle = 0
	self:RequestSync()
	self:UpdateAnchors()
end

function ATT:PLAYER_ENTERING_WORLD()
	local inInstance, instanceType = IsInInstance()
	if instanceType == "arena" then self:StopAllIcons() end
	for _, anchor in ipairs(anchors) do
		anchor.spec, anchor.specTab, anchor.lastCast, anchor.inspectAttempts = nil, nil, nil, nil
	end
	self:RequestSync()
	self:UpdateAnchors()
end

function ATT:FindAbilityByName(abilities, name)
	if abilities then
		for i, v in pairs(abilities) do
			if v and v.ability and v.ability == name then return v, i end
		end
	end
end

function ATT:FindAbilityByID(abilities, id)
	if abilities then
		for i, v in pairs(abilities) do
			if v and v.id and v.id == id then return v, i end
		end
	end
end

function ATT:GetUnitByGUID(guid)
	if not guid then return end
	for k,v in pairs(validUnits) do
		if UnitGUID(k) == guid then
			return k
		end
	end
end

function ATT:ValidUnit(unit)
	for k,v in pairs(validUnits) do
		if k == unit then
			return k
		end 			
	end
end
   
function ATT:StartCooldown(spellId, unit, cooldown, source, spellName)
	if not unit or not self:IsShown() then return end
	local index = (unit == "player" or unit == "pet") and 5 or tonumber(match(unit, "^party[pet]*([1-4])$"))
	local anchor = anchors[index]
	if not anchor or not anchor.GUID or (index == 5 and not db.showSelf) then return end
	local owner = index == 5 and "player" or "party"..index
	if UnitGUID(owner) ~= anchor.GUID then return end

	spellId = tonumber(spellId)
	local name = spellId and GetSpellInfo(spellId) or spellName
	local entry = self:FindAbilityByID(anchor.spells, spellId) or self:FindAbilityByName(anchor.spells, name)
	if entry then
		name = entry.ability
		cooldown = cooldown or entry.cooldown
	elseif name then
		for _, icon in ipairs(anchor.icons) do
			if icon.inUse and (icon.abilityID == spellId or icon.ability == name) then
				name = icon.ability
				local other = self:FindAbilityByID(dbRacial, icon.abilityID) or self:FindAbilityByID(dbTrinket, icon.abilityID)
				cooldown = cooldown or other and other.cooldown
				break
			end
		end
	end
	if not name or not (cooldown or cooldownResetters[name] or groupedCooldowns[anchor.class] and groupedCooldowns[anchor.class][name]) then return end
	if source then
		anchor.lastCast = anchor.lastCast or {}
		local prev = anchor.lastCast[name]
		if prev and prev.unit == unit and prev.source ~= source and GetTime() - prev.time < 0.35 then
			anchor.lastCast[name] = nil
			return
		end
		anchor.lastCast[name] = {source = source, unit = unit, time = GetTime()}
	end
	self:TrackCooldown(anchor, name, cooldown)
end

function ATT:TrackCooldown(anchor, ability, cooldown)
	local groups = groupedCooldowns[anchor.class]
	local shared = overallCooldowns[anchor.zodiac]
	local reset = cooldownResetters[ability]
	for _, icon in ipairs(anchor.icons) do
		if icon.inUse then
			if icon.ability == ability and cooldown then
				icon.seen = true
				icon.Start(cooldown)
				if db.glow then
					icon.flashAnim:Play()
					icon.newitemglowAnim:Play()
				end
			elseif shared and shared[ability] and shared[icon.ability] and icon.isNeedStart(shared[icon.ability]) then
				icon.Start(shared[icon.ability])
			elseif cooldown and groups and groups[ability] and groups[icon.ability] == groups[ability] and icon.isNeedStart(cooldown) then
				icon.Start(cooldown)
			end
			if reset and (type(reset) ~= "table" or reset[icon.ability]) then
				if anchor.lastCast then anchor.lastCast[icon.ability] = nil end
				icon.Stop()
			end
		end
	end
	self:UpdateIcons()
end

function ATT:RequestSync()
	if not self.useCrossAddonCommunication or not IsInGroup() then return end
	local now = GetTime()
	if self.nextSync and self.nextSync > now then return end
	self.nextSync = now + 30
	local channel = IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and "INSTANCE_CHAT" or IsInRaid() and "RAID" or "PARTY"
	SendAddonMessage(ChatPrefix, "Version|"..ATTversion, channel)
end

function ATT:COMBAT_LOG_EVENT_UNFILTERED(...)	
    if not self:IsShown() then return end	
	local _, event, _, sourceGUID, _, _, _, _, _, _, _, spellId, spellName = ...
	if event ~= "SPELL_CAST_SUCCESS" then return end
	local unit = self:GetUnitByGUID(sourceGUID)
	if unit then self:StartCooldown(spellId, unit, nil, "combat", spellName) end
end


local timers, timerfuncs, timerargs = {}, {}, {}
function ATT:Schedule(duration,func,...)
	timers[#timers+1] = duration
	timerfuncs[#timerfuncs+1] = func
	timerargs[#timerargs+1] = {...}
end

local time = 0

local function ATT_OnUpdate(self,elapsed)
    if not self:IsShown() then return end
	time = time + elapsed
	if time > 0.05 then
		
		-- Inspection stuff:
		ATT:QuerySpecInfo(time)
		
		--  Update icon activity
		local expired
		for k,icon in ipairs(iconlist) do
			if icon.active and icon.cooldown then
				icon.timeleft = icon.starttime + icon.cooldown - GetTime()
				if icon.timeleft <= 0 then
					icon.SetTimer(icon.starttime, icon.cooldown, icon.charges)
					expired = true
				end
			end 
		end		
		if db.hidden and expired then ATT:UpdateIcons() end
		-- Update Timers
		if #timers > 0 then
			for i=#timers,1,-1 do 
				timers[i] = timers[i] - time
				if timers[i] <= 0 then
					remove(timers,i)
					remove(timerfuncs,i)(ATT,unpack(remove(timerargs,i)))
				end
			end
		end	
		time = 0
	end 
	
	
	
end

-- resets all icons on zone change
function ATT:StopAllIcons()
	for k,v in ipairs(iconlist) do
		v.Stop()
		v.seen = nil
	end
	wipe(activeGUIDS)
end

function ATT:CHAT_MSG_ADDON(prefix, message, dist, sender)
	if prefix ~= ChatPrefix then return end
	if dist ~= "RAID" and dist ~= "PARTY" and dist ~= "INSTANCE_CHAT" and dist ~= "GUILD" then return end
	if dist == "GUILD" and not IsInGuild() then return end
	local version = tonumber(match(message, "^Version|(%d+%.?%d*)$"))
	if version and version > ATTversion and not ATTnewversion then
		local vversion = version
				print("There is a new version of |cff33ff99Arena Team Tracker Classic|r: |cffFF4500v"..vversion.."|r You are currently using: |cffFF4500v"..ATTversion.."|r")
				ATTnewversion = message
	end
end


local talentActivationSpells = {}
for _, spellId in ipairs(TALENT_ACTIVATION_SPELLS) do
	local spellName = GetSpellInfo(spellId)
	if spellName then talentActivationSpells[spellName] = true end
end

function ATT:UNIT_SPELLCAST_SUCCEEDED(unit, ability, rank, castID, spellID)
	if not self:IsShown() or not validUnits[unit] then return end
	if talentActivationSpells[ability] then
		local index = unit == "player" and 5 or tonumber(match(unit, "^party([1-4])$"))
		if index then anchors[index].spec, anchors[index].specTab, anchors[index].inspectAttempts = nil, nil, nil end
		return
	end
	self:StartCooldown(spellID, unit, nil, "unit", ability)
end

function ATT:PLAYER_TALENT_UPDATE()
	anchors[5].spec = nil
	self:UpdateAnchors()
end

function ATT:PLAYER_REGEN_ENABLED()
	if self.pendingLayout then self:LoadPositions() end
end

function ATT:UNIT_AURA(unit)
	if not db.showRacial or not self:IsShown() then return end
	local index = unit == "player" and 5 or tonumber(match(unit or "", "^party([1-4])$"))
	if index and anchors[index].GUID then
		local _, sign = self.detectConstellation(unit)
		if anchors[index].zodiac ~= sign then self:TrinketCheck(unit, index) end
	end
end


local function ATT_OnLoad(self, event)
	self:UnregisterEvent("VARIABLES_LOADED")
	self.useCrossAddonCommunication = RegisterAddonMessagePrefix(ChatPrefix) or (IsAddonMessagePrefixRegistered and IsAddonMessagePrefixRegistered(ChatPrefix))
	self:RegisterEvent("PLAYER_ENTERING_WORLD")
	self:RegisterEvent("GROUP_ROSTER_UPDATE")
	self:RegisterEvent("PLAYER_TALENT_UPDATE")
	self:RegisterEvent("PLAYER_REGEN_ENABLED")
	self:RegisterEvent("UNIT_AURA")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    self:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
	if self.useCrossAddonCommunication then self:RegisterEvent("CHAT_MSG_ADDON") end
	self:SetScript("OnEvent",function(self,event, ...) if self[event] then self[event](self, ...) end end);	
	
	if type(ATTDB) ~= "table" then ATTDB = {} end
	db = ATTDB
	db.ATTversion = math.max(tonumber(db.ATTversion) or 0, ATTversion)
	for key, value in pairs({scale = 1, iconOffsetY = 2, iconOffsetX = 5, offsetX = 0, offsetY = 0}) do
		db[key] = tonumber(db[key]) or value
	end
	if db.glow == nil then db.glow = true end
	if type(db.abilities) ~= "table" then db.abilities = {} end
	for class, defaults in pairs(ATTdefaultAbilities) do
		if type(db.abilities[class]) ~= "table" then
			db.abilities[class] = CopyTable(defaults)
		else
			for specID in pairs(defaults) do
				if not db.abilities[class][specID] then db.abilities[class][specID] = {} end
			end
		end
	end
	for class, charges in pairs(defaultCharges) do
		if next(charges) then
			for _, entries in pairs(db.abilities[class]) do
				if type(entries) == "table" then
					for _, entry in ipairs(entries) do
						if type(entry) == "table" and entry.maxcharges == nil then entry.maxcharges = charges[entry.id] end
					end
				end
			end
		end
	end
	if not dbSpecs[db.classSelected] then db.classSelected = "WARRIOR" end
    
	self:CreateAnchors()
	self:LoadPositions()
	self:UpdateAnchors()
	self:CreateOptions()
	self:UpdateScrollBar()

   	self:SetScript("OnUpdate",ATT_OnUpdate)

	print("|cff33ff99A|rrena |cff33ff99T|ream |cff33ff99T|rracker |cff33ff99Classic|r by |cff33ff99Izy|r. Type |cffFF4500/att|r to open options.")
end

function ATT:FindAbilityIcon(ability, id)
	local icon;
	if id then
		icon = GetSpellTexture(id)
	else
		local foundID = self:FindAbilityID(ability)
		icon = foundID and GetSpellTexture(foundID)
	end
	return icon
end

function ATT:FindAbilityID(ability)
	for _, specs in pairs(db.abilities) do
		for _, entries in pairs(specs) do
			local entry = self:FindAbilityByName(entries, ability)
			if entry then return entry.id end
		end
	end
end

function ATT:FormatAbility(s)
	return strtrim(s or "")
end

-------------------------------------------------------------
-- Panel
-------------------------------------------------------------

local SO = LibStub("LibSimpleOptions-1.01")

local function CreateListButton(parent,index)
	local button = CreateFrame("Button",parent:GetName()..index,parent)
	button:SetWidth(190)
	button:SetHeight(25)
	local font = ATTListFont or CreateFont("ATTListFont")
	font:SetFont(GameFontNormal:GetFont(),12)
	font:SetJustifyH("LEFT")
	button:SetNormalFontObject(font)
	button:SetHighlightTexture("Interface\\ContainerFrame\\UI-Icon-QuestBorder")
	button:GetHighlightTexture():SetTexCoord(0.11,0.88,0.02,0.97)
	button:SetScript("OnClick",function(self)
		parent.currentButton = self.entry
		ATT:UpdateScrollBar()
	end)
	return button
end

local function CreateEditBox(name,parent,width,height)
	local editbox = CreateFrame("EditBox",parent:GetName()..name,parent,"InputBoxTemplate")
	editbox:SetHeight(height)
	editbox:SetWidth(width)
	editbox:SetAutoFocus(false)	
	local label = editbox:CreateFontString(nil, "BACKGROUND", "GameFontNormal")
	label:SetText(name)
	label:SetPoint("BOTTOMLEFT", editbox, "TOPLEFT",-3,0)
	return editbox
end

	function ATT:CreateOptions()	
	local panel = SO.AddOptionsPanel("Arena Team Tracker", function() end)	
	self.panel = panel	
	panel.cancel = function() end
	SO.AddSlashCommand("Arena Team Tracker","/att")	
	local scale = panel:MakeSlider(	
	     'name', 'Scale',	
	     'description', 'Adjust the scale of icons',	
	     'minText', '0.1',	
	     'maxText', '5',	
	     'minValue', 0.1,	
	     'maxValue', 5,	
	     'step', 0.05,	
	     'default', 1,	
	     'current', db.scale,	
	     'setFunc', function(value) db.scale = value; ATT:ApplyAnchorSettings() end,	
	     'currentTextFunc', function(value) return string.format("%.2f",value) end)	
	scale:SetPoint("TOPLEFT",panel,"TOPLEFT",15,-30)
	
	
	local offsetX = CreateEditBox("Offset X", panel, 50, 25)	
	offsetX:SetText(db.offsetX or "0")	
	offsetX:SetCursorPosition(0)	
	offsetX:SetPoint("LEFT", scale, "RIGHT", 18, 0)	
	offsetX:SetScript("OnEnterPressed", function(self)	
		self:ClearFocus()	
		local num = tonumber(self:GetText():match("^%-?%d+$"))
		if num then	
			print("Offset X changed and saved: " .. tostring(num))	
			db.offsetX = num	
			ATT:LoadPositions(); ATT:ApplyAnchorSettings();	
		else	
			print("Wrong value for Offset X/Y")	
			self:SetText(db.offsetX or "0")
		end	
	end)	
	panel.offsetX = offsetX
	
	local offsetY = CreateEditBox("Offset Y", panel, 50, 25)	
	offsetY:SetText(db.offsetY or "0")	
	offsetY:SetCursorPosition(0)	
	offsetY:SetPoint("LEFT", offsetX, "RIGHT", 8, 0)
	offsetY:SetScript("OnEnterPressed", function(self)	
		self:ClearFocus()	
		local num = tonumber(self:GetText():match("^%-?%d+$"))
		if num then	
			print("Offset Y changed and saved: " .. tostring(num))	
			db.offsetY = num	
			ATT:LoadPositions(); ATT:ApplyAnchorSettings();	
		else	
			print("Wrong value for Offset X/Y")	
			self:SetText(db.offsetY or "0")
		end	
	end)	
	panel.offsetY = offsetY	
	
	local iconOffsetX = CreateEditBox("Icon X", panel, 50, 25)	
	iconOffsetX:SetText(db.iconOffsetX or 5)	
	iconOffsetX:SetCursorPosition(0)
	iconOffsetX:SetPoint("LEFT", offsetY, "RIGHT", 8, 0)
	iconOffsetX:SetScript("OnEnterPressed", function(self)	
		self:ClearFocus()	
		local num = tonumber(self:GetText():match("^%-?%d+$"))
		if num then	
			print("Icon Offset X changed and saved: " .. tostring(num))	
			db.iconOffsetX = num	
			ATT:LoadPositions(); ATT:ApplyAnchorSettings();	
		else	
			print("Wrong value for Icon Offset X")	
			self:SetText(db.iconOffsetX)	
		end	
	end)	
	panel.iconOffsetX = iconOffsetX	
	
	local iconOffsetY = CreateEditBox("Icon Y", panel, 50, 25)	
	iconOffsetY:SetText(db.iconOffsetY or 2)	
	iconOffsetY:SetCursorPosition(0)
	iconOffsetY:SetPoint("LEFT", iconOffsetX, "RIGHT", 8, 0)	
	iconOffsetY:SetScript("OnEnterPressed", function(self)	
		self:ClearFocus()	
		local num = tonumber(self:GetText():match("^%-?%d+$"))
		if num then	
			print("Icon Offset Y changed and saved: " .. tostring(num))	
			db.iconOffsetY = num	
			ATT:LoadPositions(); ATT:ApplyAnchorSettings();	
		else	
			print("Wrong value for Icon Offset Y")	
			self:SetText(db.iconOffsetY)	
		end	
	end)	
	panel.iconOffsetY = iconOffsetY	
	
	local attach = panel:MakeToggle(
	     'name', 'Attach to frames',	
	     'description', 'Attach to Blizzard raid frames',	
	     'default', false,	
	     'getFunc', function() return db.attach end,	
	     'setFunc', function(value) db.attach = value; ATT:LoadPositions(); ATT:ApplyAnchorSettings() end)	
	attach:SetPoint("TOPLEFT",scale,"TOPLEFT",-5,-35)
	
	local lock = panel:MakeToggle(	
	     'name', 'Lock',	
	     'description', 'Hide/Show anchors',	
	     'default', false,	
	     'getFunc', function() return db.lock end,	
	     'setFunc', function(value) db.lock = value; ATT:ApplyAnchorSettings() end)	
	lock:SetPoint("LEFT",attach,"RIGHT",105,0)
	
	local hidden = panel:MakeToggle(	
	     'name', 'Hidden',	
	     'description', 'Show icons only when\nthey are on cooldown',	
	     'default', false,	
	     'getFunc', function() return db.hidden end,	
	     'setFunc', function(value) db.hidden = value;ATT:LoadPositions(); ATT:ApplyAnchorSettings() ATT:UpdateAnchors() end)	
	hidden:SetPoint("LEFT",lock,"RIGHT",32,0)
	
	local glow = panel:MakeToggle(	
	     'name', 'Glow Icons',	
	     'description', 'Glow icons blizzard style\nwhen ability is active',	
	     'default', true,	
	     'getFunc', function() return db.glow end,	
	     'setFunc', function(value) db.glow = value; ATT:LoadPositions(); ATT:ApplyAnchorSettings() ATT:UpdateAnchors()end)	
	glow:SetPoint("LEFT",hidden,"RIGHT",60,0)
		
	local growLeft = panel:MakeToggle(	
	     'name', 'Grow Left',	
	     'description', 'Grow icons to the left',	
	     'default', false,	
	     'getFunc', function() return db.growLeft end,	
	     'setFunc', function(value) db.growLeft = value; ATT:LoadPositions(); ATT:ApplyAnchorSettings() end)	
	growLeft:SetPoint("TOPLEFT",attach,"TOPLEFT",0,-25)
	
	local tworows = panel:MakeToggle(	
	     'name', 'Two rows',	
	     'description', 'Show icons on two rows',	
	     'default', false,	
	     'getFunc', function() return db.tworows end,	
	     'setFunc', function(value) db.tworows = value; ATT:LoadPositions(); ATT:ApplyAnchorSettings() end)
	tworows:SetPoint("LEFT",growLeft,"RIGHT",60,0)
	
	
	local horizontal = panel:MakeToggle(	
	     'name', 'Horizontal',	
	     'description', 'Show icons under raid frames\n(works when using horizontal group and attached raid frames)',
	     'default', false,	
	     'getFunc', function() return db.horizontal end,	
	     'setFunc', function(value) db.horizontal = value; ATT:LoadPositions(); ATT:ApplyAnchorSettings() end)	
	horizontal:SetPoint("LEFT",tworows,"RIGHT",60,0)
	
	local showIconBorders = panel:MakeToggle(	
	     'name', 'Draw borders',	
	     'description', 'Draw borders around icons',	
	     'default', true,	
	     'getFunc', function() return db.showIconBorders end,	
	     'setFunc', function(value) db.showIconBorders = value; ATT:LoadPositions();ATT:ApplyAnchorSettings(); ATT:UpdateAnchors() end)	
	showIconBorders:SetPoint("LEFT",horizontal,"RIGHT",65,0)	
	
	local arena = panel:MakeToggle(	
	     'name', 'Arena',	
	     'description', 'Enable icons in Arena',	
	     'default', false,	
	     'getFunc', function() return db.arena end,	
	     'setFunc', function(value) db.arena = value;ATT:LoadPositions(); ATT:ApplyAnchorSettings(); ATT:UpdateAnchors() end)	
	arena:SetPoint("TOPLEFT",growLeft,"TOPLEFT",0,-45)
	
	local dungeons = panel:MakeToggle(	
	     'name', 'Dungeons',	
	     'description', 'Enable icons in Dungeons',	
	     'default', false,	
	     'getFunc', function() return db.dungeons end,	
	     'setFunc', function(value) db.dungeons = value;ATT:LoadPositions(); ATT:ApplyAnchorSettings(); ATT:UpdateAnchors() end)	
	dungeons:SetPoint("LEFT",arena,"RIGHT",40,0)
	
	local inraid = panel:MakeToggle(	
	     'name', 'Raid/Bg',	
	     'description', 'Enable icons in Raid / BGs\n(only works for your group)',
	     'default', false,	
	     'getFunc', function() return db.inraid end,	
	     'setFunc', function(value) db.inraid = value;ATT:LoadPositions(); ATT:ApplyAnchorSettings(); ATT:UpdateAnchors() end)	
	inraid:SetPoint("LEFT",dungeons,"RIGHT",65,0)	
		
	local outside = panel:MakeToggle(	
	     'name', 'Outside World',	
	     'description', 'Enable icons in Outside World',	
	     'default', false,	
	     'getFunc', function() return db.outside end,	
	     'setFunc', function(value) db.outside = value;ATT:LoadPositions(); ATT:ApplyAnchorSettings(); ATT:UpdateAnchors() end)	
	outside:SetPoint("LEFT",inraid,"RIGHT",60,0)
	
	local showTrinket = panel:MakeToggle(	
	     'name', 'Trinket',	
	     'description', 'Show PvP Trinket',	
	     'default', false,	
	     'getFunc', function() return db.showTrinket end,	
	     'setFunc', function(value) db.showTrinket = value; ATT:LoadPositions();ATT:ApplyAnchorSettings(); ATT:UpdateAnchors() end)	
	showTrinket:SetPoint("TOPLEFT",arena,"TOPLEFT",0,-45)
	
	local showRacial = panel:MakeToggle(	
	     'name', 'Racial',	
	     'description', 'Show Racial icons',	
	     'default', false,	
	     'getFunc', function() return db.showRacial end,	
	     'setFunc', function(value) db.showRacial = value; ATT:LoadPositions(); ATT:ApplyAnchorSettings(); ATT:UpdateAnchors() end)
	showRacial:SetPoint("LEFT",showTrinket,"RIGHT",50,0)
	
	local showSelf = panel:MakeToggle(	
	     'name', 'Show Self',	
	     'description', 'Show your own icons',
	     'default', false,	
	     'getFunc', function() return db.showSelf end,	
	     'setFunc', function(value) db.showSelf = value; ATT:LoadPositions(); ATT:ApplyAnchorSettings(); ATT:UpdateAnchors() end)
	showSelf:SetPoint("LEFT",showRacial,"RIGHT",50,0)
	
	local showTooltip = panel:MakeToggle(	
	     'name', 'Show Tooltip',	
	     'description', 'Show tooltips over icons',
	     'default', false,	
	     'getFunc', function() return db.showTooltip end,	
		'setFunc', function(value) db.showTooltip = value; ATT:UpdateAnchors() end)
	showTooltip:SetPoint("LEFT",showSelf,"RIGHT",70,0)
		
    local title2, subText2 = panel:MakeTitleTextAndSubText("","Enable in:")
	title2:ClearAllPoints()
	title2:SetPoint("TOPLEFT",panel,"TOPLEFT",20,-110)
	
	local title2, subText2 = panel:MakeTitleTextAndSubText("","Show:")
	subText2:ClearAllPoints()
	subText2:SetPoint("TOPLEFT",panel,"TOPLEFT",20,-160)
	
	self:CreateAbilityEditor()
end


function ATT:UpdateScrollBar()
	local btns = self.btns
	local scrollframe = self.scrollframe
	local classSelectedSpecs = db.abilities[db.classSelected] 
	local line = 1
	
	if not btns then return end
	
	for specID, abilities in pairs(classSelectedSpecs) do
		for abilityIndex, abilityTable in ipairs(abilities) do
			if not btns[line] then
				local button = CreateListButton(scrollframe, tostring(line))
				button:SetPoint("TOPLEFT", btns[line-1], "BOTTOMLEFT")
				btns[line] = button
			end
			btns[line].entry = abilityTable
			local ability, id, cooldown, maxcharges, talent, spellStatus = abilityTable.ability, abilityTable.id, abilityTable.cooldown, abilityTable.maxcharges, abilityTable.talent, abilityTable.spellStatus
			local order = abilityTable.order or 1	
            local spectexture  =  "Interface\\Buttons\\UI-MicroButton-"..db.classSelected
		    local abilitytexture = self:FindAbilityIcon(ability, id)
			
			if spellStatus ~= "DISABLED" then
			    btns[line]:SetText("   |T"..(abilitytexture or "")..":18|t " ..ability)
			else
			    btns[line]:SetText("   |cff808080|T"..(abilitytexture or "")..":18|t " ..ability.."|r")
			end
			
			if abilityTable ~= scrollframe.currentButton then
				btns[line]:SetNormalTexture("")
			else 
				btns[line]:SetNormalTexture("Interface\\ContainerFrame\\UI-Icon-QuestBorder")
				btns[line]:GetNormalTexture():SetTexCoord(0.11,0.88,0.02,0.97)
				btns[line]:GetNormalTexture():SetBlendMode("ADD") 
				scrollframe.addeditbox:SetText(ability)
				scrollframe.ideditbox:SetText(id or "")
				scrollframe.cdeditbox:SetText(cooldown or "")
				scrollframe.order:SetValue(tonumber(order) or 1)
				
				scrollframe.dropdown2:SetValue(tostring(specID or "ALL"))
				
				scrollframe.spellStatusbox:SetValue(tostring(spellStatus or "ENABLED"))
			end
			
			btns[line]:Show()
			line = line + 1
		end 
	end 			
	for i = line, #btns do btns[i].entry = nil; btns[i]:Hide() end
	scrollframe:SetHeight(math.max(1, (line - 1) * 25))
end

function ATT:getSpecs()
	local classSpecs = dbSpecs[db.classSelected]
	local specs = {"ALL", "All specs"}
	for specName,_ in pairs(classSpecs) do
		table.insert(specs, specName)
		table.insert(specs, specName)
	end
	
	return specs
end

function ATT:CreateAbilityEditor()
	local panel = self.panel
	local btns = {}
	self.btns = btns
	local scrollframe = CreateFrame("ScrollFrame", "ATTScrollFrame",panel,"UIPanelScrollFrameTemplate")
	local backdrop = {
	bgFile = [=[Interface\Buttons\WHITE8X8]=],
	insets = { left = 0, right = 0, top = -5, bottom = -5 }}
	scrollframe:SetBackdrop(backdrop)
	scrollframe:SetBackdropColor(0,0,0,0.50)
	local child = CreateFrame("ScrollFrame" ,"ATTScrollFrameChild" , scrollframe )
	child:SetSize(130, 1)
	scrollframe:SetScrollChild(child)
	local button1 = CreateListButton(child,"1")
	button1:SetPoint("TOPLEFT",child,"TOPLEFT",2,0)
	btns[#btns+1] = button1
	for i=2,25 do
		local button = CreateListButton(child,tostring(i))
		button:SetPoint("TOPLEFT",btns[#btns],"BOTTOMLEFT")
		btns[#btns+1] = button
	end
	scrollframe:SetScript("OnShow",function(self) if not db.classSelected then db.classSelected = "WARRIOR" end; ATT:UpdateScrollBar();  end)
	self.scrollframe = child
	
	scrollframe:SetSize(130,176)
	scrollframe:SetPoint('LEFT',10,-100)
	child.dropdown2 = nil
   
	local dropdown = panel:MakeDropDown(
       'name', ' Class',
	     'description', 'Pick a class to edit abilities',
	     'values', {
		     		"WARRIOR", "Warrior",
					"PALADIN", "Paladin",
					"PRIEST", "Priest",
					"SHAMAN", "Shaman",
					"DRUID", "Druid",
					"ROGUE", "Rogue",
					"MAGE", "Mage",
					"WARLOCK", "Warlock",
					"HUNTER", "Hunter",
			"DEATHKNIGHT", "DeathKnight",
			"MONK", LOCALIZED_CLASS_NAMES_MALE.MONK or "Monk",
	      },
	     'default', 'WARRIOR',
	     'getFunc', function() return db.classSelected end ,
	     'setFunc', function(value)
	     	db.classSelected = value
			child.currentButton = nil
			if child.dropdown2 then
				child.dropdown2.values = ATT:getSpecs()
				child.dropdown2:SetValue("ALL")
				child.addeditbox:SetText("")
				child.ideditbox:SetText("")
				child.cdeditbox:SetText("")
			end
			ATT:UpdateScrollBar()
	     end)
	dropdown:SetPoint("TOPLEFT",scrollframe,"TOPRIGHT",15,-8)
	child.dropdown = dropdown  	
	
	local dropdown2 = panel:MakeDropDown(
       'name', ' Specialization',
	     'description', 'Pick a spec',
	     'values', ATT:getSpecs(),
	     'default', 'ALL',
	     'current', 'ALL',
	     'setFunc', function(value) end
	)
	
	dropdown2:SetPoint("TOPLEFT",dropdown,"BOTTOMLEFT",0,-15)
	child.dropdown2 = dropdown2
	
	local spellStatusbox = panel:MakeDropDown(
       'name', ' Status',
	     'description', 'Enable or disable ability',
	     'values', {
		     		"ENABLED", "Enabled",
					"DISABLED", "Disabled",
	      },
	     'default', 'ENABLED',
	     'current', 'ENABLED',
	     'setFunc', function(value) end)
	spellStatusbox:SetPoint("TOPLEFT",dropdown,"BOTTOMLEFT",115,30)
    child.spellStatusbox = spellStatusbox

	local addeditbox = CreateEditBox("Ability Name",scrollframe,90,25)
	child.addeditbox = addeditbox	
	addeditbox:SetPoint("TOPLEFT",dropdown2,"BOTTOMLEFT",20,-15)

	local ideditbox = CreateEditBox("Ability ID",scrollframe,70,25)
	ideditbox:SetPoint("LEFT",addeditbox,"RIGHT",7,0)
	child.ideditbox = ideditbox

	local cdeditbox = CreateEditBox("CD (s)",scrollframe,40,25)
	cdeditbox:SetPoint("LEFT",ideditbox,"RIGHT",7,0)
	child.cdeditbox = cdeditbox
    
    local order = panel:MakeSlider(	
	     'name', 'Icon Order',	
	     'description', 'Adjust icon order priority\nAll Specs icons are always first',
	     'minText', '1',	
	     'maxText', '6',	
	     'minValue', 1,	
	     'maxValue', 6,	
	     'step', 1,	
	     'vertical', 1,	
	     'default', 1,	
	     'current',  1,	
	     'setFunc', function() end,	
	     'currentTextFunc', function(value) return string.format("%.0f",value) end)	
	order:SetPoint("LEFT",dropdown2,"RIGHT",0,5)
	child.order = order

	local addbutton = panel:MakeButton(	
		 'name', 'Add/Update',	
		 'description', "Add / Update ability",	
		 'func', function() 	
			local id = tonumber(ideditbox:GetText():match("^%d+$"))
			local spec = dropdown2.value or "ALL"
			local ability = ATT:FormatAbility(addeditbox:GetText())
			local cooldown = tonumber(cdeditbox:GetText():match("^%d+$"))
			local name = id and GetSpellInfo(id)
			if ability == "" then ability = name end
			local abilities = db.abilities[db.classSelected][spec]
			if name and cooldown and cooldown > 0 and abilities then
				local entry = self:FindAbilityByID(abilities, id) or self:FindAbilityByName(abilities, ability)
				if not entry then
					entry = {}
					table.insert(abilities, entry)
				end
				if entry.id ~= id or entry.maxcharges == nil then
					local charges = defaultCharges[db.classSelected]
					entry.maxcharges = charges and charges[id]
				end
				entry.ability, entry.id, entry.cooldown = ability, id, cooldown
				entry.order = math.floor((tonumber(order.value) or 1) + 0.5)
				entry.spellStatus = spellStatusbox.value or "ENABLED"
				table.sort(abilities, function(a, b)
					local first, second = tonumber(a.order) or 1, tonumber(b.order) or 1
					if first == second then return (tonumber(a.id) or 0) < (tonumber(b.id) or 0) end
					return first < second
				end)
				child.currentButton = entry
				ATT:UpdateScrollBar()	
				ATT:UpdateAnchors()	
			else	
				print("Invalid/blank:|cffFF4500 Ability Name, ID or Cooldown|r")	
			end	
	end)
	addbutton:SetPoint("TOPLEFT",addeditbox,"BOTTOMLEFT",-5,-20)
	
	local removebutton = panel:MakeButton(	
	     'name', 'Remove',	
	     'description', 'Remove ability',	
	     'func', function()	
			local spec = dropdown2.value or "ALL"
			local abilities = db.abilities[db.classSelected][spec]
			local id = tonumber(ideditbox:GetText())
			local entry, index = self:FindAbilityByID(abilities, id)
			if not entry then entry, index = self:FindAbilityByName(abilities, addeditbox:GetText()) end
			if entry and index then
				table.remove(abilities, index)
					print("Removed ability |cffFF4500" .. addeditbox:GetText().."|r")
					addeditbox:SetText("");
					ideditbox:SetText("");
					cdeditbox:SetText("");
					order:SetValue(1)
					child.currentButton = nil;
					ATT:UpdateScrollBar();
					ATT:UpdateAnchors()
				else
					print("Invalid/blank:|cffFF4500 Ability ID|r")
				end
	end)	
	removebutton:SetPoint("TOPLEFT",addeditbox,"BOTTOMLEFT",120,-20)
	removebutton:SetWidth(100)
end

ATT:RegisterEvent("VARIABLES_LOADED")
ATT:SetScript("OnEvent",ATT_OnLoad)
