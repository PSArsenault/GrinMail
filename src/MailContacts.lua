local _, P = ...
if not P.isForever then return end

-- Recipient selection only. Never sends mail, attaches items, or accepts dialogs.
local M = {}
P.MailContacts = M
local panel, search, pending, installed
local offset, activeTab = 0, "All"
local selectedName, lastHidden
local mailboxOpen, rosterTimer=false,nil
local rosterDirty=false
local rosterSources={}
local rosterGeneration=0
local rosterScans=0
local diagnostics = {}
local realmSamples = {}
local function diagnosticValue(value)
    value=P.Plain(value)
    if value==nil then return "<unavailable>" end
    if type(value)=="string" then
        if value=="" then return "<empty>" end
        if value:find("[%c|]") then return "<encoded>" end
        return value:sub(1,80)
    end
    return tostring(value)
end
local function clean(value)
    value = P.Plain(value)
    if type(value) ~= "string" then return nil end
    value = value:match("^%s*(.-)%s*$")
    if value == "" or #value > 100 or value:find("[%c|]") then return nil end
    return value
end
local function ruleset()
    local rules = Enum and Enum.GameRule
    if not (rules and C_GameRules and C_GameRules.IsGameRuleActive) then return nil end
    -- All three flags must exist: a missing API is not evidence of Normal.
    for _, key in ipairs({"HardcoreRuleset","PvPRuleset","RPRuleset"}) do
        if rules[key] == nil then return nil end
    end
    local values = {}
    for _, key in ipairs({"HardcoreRuleset","PvPRuleset","RPRuleset"}) do
        local ok, value = pcall(C_GameRules.IsGameRuleActive, rules[key])
        value = ok and P.Plain(value)
        if type(value) ~= "boolean" then return nil end
        values[key] = value
    end
    if values.HardcoreRuleset then return "Hardcore" end
    if values.RPRuleset then return values.PvPRuleset and "RPPvP" or "RP" end
    return values.PvPRuleset and "PvP" or "Normal"
end
local function realmRuleset(value)
    value=clean(value)
    if not value then return nil end
    value=value:upper():gsub("%s",""):gsub("%-","")
    local names={PVP="PvP",PVE="Normal",NORMAL="Normal",RP="RP",RPPVP="RPPvP",HARDCORE="Hardcore"}
    return names[value] or names[value:match("^CAMWOW[A-Z]+%d+REALM%d+(%a+)$")]
end
function M.RemoteRuleset(info)
    local fromRealm=realmRuleset(info.realmName) or realmRuleset(info.realmDisplayName)
    local presence=clean(info.richPresence)
    local label=presence and presence:match("^Forever %-%s*(.-)%s+%-")
    local fromStatus=realmRuleset(label)
    if fromRealm and fromStatus and fromRealm~=fromStatus then return nil,true end
    return fromStatus or fromRealm
end
local function className(info)
    local name=clean(info.className)
    if name then return name end
    local id=P.Plain(info.classID)
    if type(id)=="number" and C_CreatureInfo and C_CreatureInfo.GetClassInfo then
        local data=C_CreatureInfo.GetClassInfo(id)
        if data then return clean(data.className) end
    end
end
local function requestRoster()
    if InCombatLockdown() or (InChatMessagingLockdown and InChatMessagingLockdown()) then return end
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
end
function M.Scope()
    local realm=clean(GetRealmName())
    if not realm and GetRealmID then
        local id=P.Plain(GetRealmID())
        if id and id~=0 then realm="realmID:"..tostring(id) end
    end
    -- Never merge unknown realms across characters.
    if not realm then realm="character:"..tostring(P.Plain(UnitGUID("player")) or "Unknown") end
    return realm .. ":" .. (P.Plain(UnitFactionGroup("player")) or "Unknown")
end
function M.Store()
    local db = P.DB()
    db.mailContacts = db.mailContacts or {}
    local key = M.Scope()
    db.mailContacts[key] = db.mailContacts[key] or {}
    return db.mailContacts[key]
end
-- Account-wide identity cache; only verified matching region/ruleset/faction is shared.
local function region()
    return GetCurrentRegion and P.Plain(GetCurrentRegion()) or nil
end
local function sharedScope()
    local r=region()
    local rule=ruleset() or realmRuleset(GetRealmName())
    local faction=P.Plain(UnitFactionGroup("player"))
    if r and rule and faction then return tostring(r)..":"..rule..":"..faction end
    return M.Scope()
end
local function blocks()
    local db=P.DB(); db.blockedContacts=db.blockedContacts or {}
    local key=sharedScope(); db.blockedContacts[key]=db.blockedContacts[key] or {}
    return db.blockedContacts[key]
end
local ignored={}
function M.RefreshIgnores()
    if InCombatLockdown() or (InChatMessagingLockdown and InChatMessagingLockdown()) then return end
    if not (C_FriendList and C_FriendList.GetNumIgnores and C_FriendList.GetIgnoreName) then return end
    local ok,count=pcall(C_FriendList.GetNumIgnores)
    count=ok and P.Plain(count)
    if type(count)~="number" then return end
    local names={}
    for i=1,count do
        local found,name=pcall(C_FriendList.GetIgnoreName,i)
        name=found and clean(name)
        if name then names[name:lower()]=name end
    end
    ignored=names
end
function M.BlockReason(name)
    name=clean(name); if not name then return nil end
    local key=name:lower()
    if ignored[key] then return "Social ignore" end
    if blocks()[key] then return "Manually hidden" end
end
function M.SetBlocked(name,enabled)
    name=clean(name); if not name then return end
    blocks()[name:lower()]=enabled and name or nil
    if not enabled and lastHidden and lastHidden:lower()==name:lower() then lastHidden=nil end
end
function M.PlayerName()
    -- Forever returns the surname separately; UnitName's first result is not a mail address.
    local name,surname
    if UnitNameUnmodified then name,surname=UnitNameUnmodified("player")
    elseif UnitName then name,surname=UnitName("player") end
    name=clean(name); surname=clean(surname)
    local separator=Constants and Constants.CharacterNameSeparatorConsts
        and P.Plain(Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR) or " "
    if name and surname then name=clean(name..separator..surname) end
    return name
end
function M.CacheAlt(login)
    local name=M.PlayerName()
    local guid=UnitGUID and clean(UnitGUID("player"))
    local rule=ruleset() or realmRuleset(GetRealmName())
    local faction=P.Plain(UnitFactionGroup("player"))
    local r=region()
    if not (name and guid and rule and faction and r) then return end
    local db=P.DB(); db.alts=db.alts or {}
    local previous=db.alts[guid]
    db.alts[guid]={name=name,class=UnitClass and clean(UnitClass("player")),
        ruleset=rule,faction=faction,region=r,guid=guid,alt=true,localContact=true,
        nameFormat=2,lastLogin=login and GetServerTime() or previous and previous.lastLogin or GetServerTime()}
end
function M.Entries()
    local result={}
    for key,entry in pairs(M.Store()) do result[key]=entry end
    local current=ruleset() or realmRuleset(GetRealmName())
    local guid=UnitGUID and P.Plain(UnitGUID("player"))
    for _,alt in pairs(P.DB().alts or {}) do
        if alt.nameFormat==2 and alt.guid~=guid and alt.region==region() and alt.ruleset==current
            and alt.faction==P.Plain(UnitFactionGroup("player")) then
            local key=alt.name:lower(); local entry={}
            for k,v in pairs(result[key] or {}) do entry[k]=v end
            for k,v in pairs(alt) do entry[k]=v end
            result[key]=entry
        end
    end
    -- The current character may also be cached as a guildmate, friend or recent.
    -- Exclude only their full address; keep other characters sharing a first name.
    local selfName=M.PlayerName()
    if selfName then result[selfName:lower()]=nil end
    return result
end
function M.Remember(name, source, metadata, store)
    name = clean(name)
    if not name then return end
    local db = store or M.Store()
    local key = name:lower()
    local entry = db[key] or {name=name}
    entry[source] = true
    if source=="friend" or source=="guild" or source=="recent" then
        if not (metadata and metadata.bnet) then entry.localContact=true end
    end
    if metadata then
        entry.class=clean(metadata.class) or entry.class
        if metadata.bnet then
            entry.bnet=true
            entry.ruleset=metadata.ruleset
            entry.friendUnknown=metadata.ruleset==nil or nil
            if entry.favoriteOverride==nil and metadata.favorite==true then entry.saved=true end
        end
    end
    entry.seen = GetServerTime()
    if source == "recent" then entry.sent = entry.seen end
    db[key] = entry
end
function M.SetFavorite(name, enabled)
    name=clean(name); if not name then return end
    local entry=M.Store()[name:lower()]
    if not entry and M.Entries()[name:lower()] then
        M.Remember(name,"saved"); entry=M.Store()[name:lower()]
    end
    if entry then entry.saved=enabled or nil; entry.favoriteOverride=not not enabled end
end
function M.ClearHistory(name)
    name=clean(name); if not name then return end
    local entry=M.Store()[name:lower()]
    if not entry then return end
    entry.recent=nil; entry.sent=nil
    if not (entry.saved or entry.friend or entry.friendUnknown or entry.guild) then M.Store()[name:lower()]=nil end
end
function M.RemoveAlt(name)
    name=clean(name); if not name then return end
    local entry=M.Entries()[name:lower()]
    if entry and entry.alt and entry.guid and P.DB().alts then P.DB().alts[entry.guid]=nil end
end
function M.Collect(sources)
    if InCombatLockdown() or (InChatMessagingLockdown and InChatMessagingLockdown()) then return end
    rosterScans=rosterScans+1
    local full=not sources
    if full then M.CacheAlt() end
    if full or sources.ignore then M.RefreshIgnores() end
    if full or sources.battle then
        for _,key in ipairs({"accounts","accepted","realmUnknown","offline","region","project","realm","faction","unreadable"}) do diagnostics[key]=0 end
        realmSamples = {}
    end
    if full or sources.guild then diagnostics.guildRows=0; diagnostics.clubRows=0 end
    local contactStore=M.Store()
    local localRules = ruleset() or realmRuleset(GetRealmName())
    local realm=clean(GetRealmName())
    local id=GetRealmID and P.Plain(GetRealmID())
    local playerFaction=P.Plain(UnitFactionGroup("player"))
    if (full or sources.battle) and BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendNumGameAccounts and C_BattleNet.GetFriendGameAccountInfo then
        for i=1, BNGetNumFriends() do
            local account=C_BattleNet.GetFriendAccountInfo and C_BattleNet.GetFriendAccountInfo(i)
            local favorite=account and P.Plain(account.isFavorite)
            for j=1, C_BattleNet.GetFriendNumGameAccounts(i) do
                local info=C_BattleNet.GetFriendGameAccountInfo(i,j)
                diagnostics.accounts=diagnostics.accounts+1
                local remoteRules,conflict
                if info and P.Plain(info.isOnline) and P.Plain(info.wowProjectID)==WOW_PROJECT_ID
                    and P.Plain(info.isInCurrentRegion) and P.Plain(info.factionName)==playerFaction then
                    remoteRules,conflict=M.RemoteRuleset(info)
                end
                local sameRealm=remoteRules and localRules and remoteRules==localRules
                if not remoteRules and info and not conflict then
                    sameRealm=(realm and clean(info.realmName)==realm) or (id and id~=0 and P.Plain(info.realmID)==id)
                end
                local unknownRealm=not remoteRules and not sameRealm
                local reason
                if not info or not P.Plain(info.isOnline) then reason="offline"
                elseif P.Plain(info.wowProjectID)~=WOW_PROJECT_ID then reason="project"
                elseif not P.Plain(info.isInCurrentRegion) then reason="region"
                elseif not playerFaction or P.Plain(info.factionName)~=playerFaction then reason="faction"
                elseif not sameRealm then reason="realm"
                elseif not clean(info.characterName) then reason="unreadable" end
                if reason=="realm" then
                    local sample="ruleset="..(remoteRules or (conflict and "conflicting evidence" or "unknown"))
                        .."; realm="..diagnosticValue(info.realmName).."; display="..diagnosticValue(info.realmDisplayName)
                        .."; id="..diagnosticValue(info.realmID).."; faction="..diagnosticValue(info.factionName)
                        .."; readableName="..tostring(clean(info.characterName)~=nil)
                    realmSamples[sample]=(realmSamples[sample] or 0)+1
                end
                -- Update known identities even when rejected, so stale cache cannot bypass the filter.
                if info and (not reason or reason=="realm") then
                    M.Remember(info.characterName,sameRealm and "friend" or "friendUnknown",
                        {bnet=true,class=className(info),ruleset=remoteRules,
                         favorite=favorite},contactStore)
                    local name=clean(info.characterName)
                    if name then contactStore[name:lower()].sameRealm=sameRealm and true or false end
                end
                if reason then
                    diagnostics[reason]=diagnostics[reason]+1
                    if reason=="realm" and unknownRealm then diagnostics.realmUnknown=diagnostics.realmUnknown+1 end
                else diagnostics.accepted=diagnostics.accepted+1 end
            end
        end
    end
    if (full or sources.friend) and C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex then
        for i = 1, C_FriendList.GetNumFriends() do
            local info = C_FriendList.GetFriendInfoByIndex(i)
            if info then M.Remember(info.name, "friend", {class=className(info)},contactStore) end
        end
    end
    if (full or sources.guild) and GetNumGuildMembers and GetGuildRosterInfo then
        for i = 1, GetNumGuildMembers() do
            diagnostics.guildRows=diagnostics.guildRows+1
            local name,_,_,_,class=GetGuildRosterInfo(i)
            M.Remember(name,"guild",{class=class},contactStore)
        end
    end
    if (full or sources.guild) and C_Club and C_Club.GetGuildClubId and C_Club.GetClubMembers and C_Club.GetMemberInfo then
        local ok, club=pcall(C_Club.GetGuildClubId)
        club=ok and P.Plain(club)
        if club then
            local loaded, members=pcall(C_Club.GetClubMembers,club)
            if loaded and type(members)=="table" and not (issecretvalue and issecretvalue(members)) then
                for _,member in ipairs(members) do
                    diagnostics.clubRows=diagnostics.clubRows+1
                    member=P.Plain(member)
                    if member then
                        local found, info=pcall(C_Club.GetMemberInfo,club,member)
                        if found and info then M.Remember(info.name,"guild",{class=className(info)},contactStore) end
                    end
                end
            end
        end
    end
end
function M.Status()
    M.Collect()
    local friends,guild,recent=0,0,0
    for _,v in pairs(M.Store()) do
        if v.friend or v.friendUnknown then friends=friends+1 end
        if v.guild then guild=guild+1 end
        if v.recent then recent=recent+1 end
    end
    P.Say("Mail contacts loaded; scope="..M.Scope().."; cached friends="..friends.."; guild="..guild.."; recent="..recent
        .."; Battle.net friends="..tostring(BNGetNumFriends and BNGetNumFriends() or 0))
    P.Say("Visible contacts="..#M.List("").."; visible friends="..#M.List("","Friends")..". Cached counts include filtered contacts.")
    P.Say("Roster scans this session="..rosterScans.."; mailbox open="..tostring(mailboxOpen))
    local parts={"ruleset="..(ruleset() or "unknown")}
    for _, key in ipairs({"accounts","accepted","realmUnknown","offline","project","region","realm","faction","unreadable","guildRows","clubRows"}) do
        parts[#parts+1]=key.."="..tostring(diagnostics[key] or 0)
    end
    P.Say(table.concat(parts,"; "))
    P.Say("guildMember="..diagnosticValue(IsInGuild and IsInGuild())
        .."; legacyFriends="..diagnosticValue(C_FriendList and C_FriendList.IsLegacyFriendSystemEnabled and C_FriendList.IsLegacyFriendSystemEnabled()))
    local samples={}
    for sample in pairs(realmSamples) do samples[#samples+1]=sample end
    table.sort(samples)
    for i=1,math.min(4,#samples) do
        local sample=samples[i]
        P.Say("Rejected ruleset group ("..realmSamples[sample].."): "..sample)
    end
end
function M.Eligible(entry)
    if M.BlockReason(entry.name) then return false end
    if not M.KnownAltAllowed(entry.name) then return false end
    local current=ruleset() or realmRuleset(GetRealmName())
    if entry.ruleset and current and entry.ruleset~=current then return false end
    if (entry.bnet or entry.friendUnknown) and not entry.localContact then
        local current=ruleset() or realmRuleset(GetRealmName())
        if entry.ruleset then return current~=nil and current==entry.ruleset end
        return entry.sameRealm==true
    end
    return true
end
function M.List(query, category)
    query = (clean(query) or ""):lower()
    local result = {}
    local entries=M.Entries()
    if category=="Blocked" then
        entries={}
        for key,name in pairs(blocks()) do entries[key]={name=name} end
        for key,name in pairs(ignored) do entries[key]={name=name} end
    end
    for _, entry in pairs(entries) do
        local matchTab=category=="Blocked" or category=="Alts" and entry.alt or not category or category=="All" or category=="Favorites" and entry.saved
            or category=="Friends" and (entry.friend or entry.friendUnknown)
            or category=="Guild" and entry.guild or category=="Recent" and entry.recent
        if matchTab and (category=="Blocked" or M.Eligible(entry)) and (entry.name:lower():find(query,1,true)
            or (entry.class or ""):lower():find(query,1,true)) then result[#result+1]=entry end
    end
    table.sort(result, function(a,b)
        if not not a.saved ~= not not b.saved then return not not a.saved end
        if (a.sent or 0) ~= (b.sent or 0) then return (a.sent or 0) > (b.sent or 0) end
        return a.name:lower() < b.name:lower()
    end)
    return result
end
-- Compare full names only; first names cannot uniquely identify a character.
function M.KnownAltAllowed(name)
    name=clean(name); if not name then return false end
    local known=false
    local current=ruleset() or realmRuleset(GetRealmName())
    for _,alt in pairs(P.DB().alts or {}) do
        if alt.nameFormat==2 and alt.name:lower()==name:lower() then
            known=true
            if alt.region==region() and alt.ruleset==current and alt.faction==P.Plain(UnitFactionGroup("player")) then return true end
        end
    end
    return not known
end
function M.NameColor(entry)
    return entry.alt and "|cffc4a7e7" or (entry.friend or entry.friendUnknown) and "|cff66b3ff" or entry.guild and "|cff40ff40" or "|cffffffff"
end
function M.Complete(source, text, limit, cursor, allowFullMatch, ...)
    -- Do not call the native provider: its alt suggestions can cross Forever rulesets.
    -- Keep Blizzard's dropdown/keyboard UI, populated exclusively by our filtered list.
    if InCombatLockdown() or (InChatMessagingLockdown and InChatMessagingLockdown()) then return {} end
    local query=clean(text)
    if not query then return {} end
    query=query:lower()
    local result,seen={},{}
    for _,entry in ipairs(M.List(query)) do
        local key=entry.name:lower()
        if #result>=limit then break end
        if key:sub(1,#query)==query and not seen[key] and (allowFullMatch or key~=query) then
            result[#result+1]={name=entry.name, priority=Enum.AutoCompletePriority.Friend, grinMailColor=M.NameColor(entry)}
            seen[key]=true
        end
    end
    return result
end
local autocompleteWrapper, autocompleteColorHooked
function M.ColorAutocomplete(dropdown, results)
    if not dropdown or dropdown.parent~=SendMailNameEditBox
        or SendMailNameEditBox.autoCompleteSource~=autocompleteWrapper
        or InCombatLockdown() or (InChatMessagingLockdown and InChatMessagingLockdown()) then return end
    local maximum=AUTOCOMPLETE_MAX_BUTTONS or 5
    for i=1,math.min(#results,maximum) do
        -- The last button is the native continuation marker when more results exist.
        if i<maximum or #results<=maximum then
            local info=results[i]
            local button=_G["AutoCompleteButton"..i]
            if button and info.grinMailColor then
                button:SetText(info.grinMailColor..info.name.."|r")
            end
        end
    end
end
local function installAutocomplete()
    local box=SendMailNameEditBox
    if not box or not Enum or not Enum.AutoCompletePriority then return end
    if not autocompleteColorHooked and type(AutoComplete_UpdateResults)=="function" then
        hooksecurefunc("AutoComplete_UpdateResults",M.ColorAutocomplete)
        autocompleteColorHooked=true
    end
    if box.autoCompleteSource==autocompleteWrapper and autocompleteWrapper then return end
    local source=box.autoCompleteSource
    if type(source)~="function" then return end
    autocompleteWrapper=function(...) return M.Complete(source, ...) end
    box.autoCompleteSource=autocompleteWrapper
end
local function usable()
    return SendMailFrame and SendMailFrame:IsShown() and not InCombatLockdown()
end
function M.Tag(entry)
    if entry.friendUnknown and not entry.friend and not entry.guild then return "Friend · ruleset unknown" end
    return entry.saved and "Saved" or entry.recent and "Recent" or entry.friend and "Friend" or "Guild"
end
function M.Select(name)
    if not usable() then return end
    name = clean(name)
    if not name or M.BlockReason(name) then return end
    local selfName=M.PlayerName()
    if selfName and name:lower()==selfName:lower() then return end
    local entry=M.Entries()[name:lower()]
    if entry and entry.friendUnknown and not entry.friend and not entry.guild then
        P.Say("This friend's ruleset is unavailable. Verify the intended character uses your ruleset before sending.")
    end
    if entry and not M.Eligible(entry) then P.Say("This contact is not verified for your current ruleset."); return end
    selectedName=name
    SendMailNameEditBox:SetText(name)
end
local function button(parent, text, width, x, y, action)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(width, 22); b:SetPoint("TOPLEFT", x, y)
    b:SetNormalFontObject("GameFontHighlightSmall")
    b:SetHighlightFontObject("GameFontNormalSmall")
    b:SetDisabledFontObject("GameFontNormalSmall")
    b:SetText(text)
    b:SetBackdrop({bgFile="Interface/Buttons/WHITE8X8",edgeFile="Interface/Tooltips/UI-Tooltip-Border",edgeSize=8,
        insets={left=2,right=2,top=2,bottom=2}})
    b:SetBackdropColor(0.10,0.09,0.07,1)
    b:SetBackdropBorderColor(0.45,0.36,0.22,0.8)
    b:SetHighlightTexture("Interface/QuestFrame/UI-QuestTitleHighlight")
    b:SetScript("OnClick", action)
    return b
end
local tabOrder={"All","Favorites","Friends","Guild","Alts","Recent","Blocked"}
local function classToken(name)
    for _,names in ipairs({LOCALIZED_CLASS_NAMES_MALE or {},LOCALIZED_CLASS_NAMES_FEMALE or {}}) do
        for token,label in pairs(names) do if label==name then return token end end
    end
    local english={Warrior="WARRIOR",Paladin="PALADIN",Hunter="HUNTER",Rogue="ROGUE",Priest="PRIEST",
        Shaman="SHAMAN",Mage="MAGE",Warlock="WARLOCK",Druid="DRUID"}
    return english[name]
end
local function layout()
    local width=(SendMailFrame:GetWidth() or 338)+24
    local height=SendMailFrame:GetHeight() or 424
    panel:SetSize(width,height)
    panel.visibleRows=math.max(1,math.min(#panel.rows,math.floor((height-186)/32)))
    for i,name in ipairs(tabOrder) do
        local second=i>4
        local columns=second and 3 or 4
        local column=second and i-5 or i-1
        local w=(width-28-(columns-1)*4)/columns
        local tab=panel.tabs[name]
        tab:ClearAllPoints(); tab:SetPoint("TOPLEFT",14+column*(w+4),second and -96 or -72)
        tab:SetWidth(w)
    end
    local actionWidth=(width-36)/3
    for i,b in ipairs(panel.actions) do
        b:ClearAllPoints(); b:SetPoint("BOTTOMLEFT",12+(i-1)*(actionWidth+6),14)
        b:SetWidth(actionWidth)
    end
    panel.recipient:SetWidth(width-(lastHidden and 92 or 32))
end
local refresh
refresh=function()
    if not panel then return end
    layout()
    local entries=M.List(search:GetText(),activeTab)
    local found=false
    for _,entry in ipairs(entries) do if entry.name==selectedName then found=true; break end end
    if not found then selectedName=entries[1] and entries[1].name or nil end
    local maximum=math.max(0,#entries-panel.visibleRows)
    offset=math.max(0,math.min(offset,maximum))
    panel.adjusting=true
    panel.scroll:SetMinMaxValues(0,maximum)
    panel.scroll:SetValue(offset)
    panel.adjusting=false
    if maximum>0 then panel.scroll:Show() else panel.scroll:Hide() end
    -- Reserve a fixed 32px scrollbar lane only when scrolling is needed.
    -- Row backgrounds fill the remaining content width; names stop before stars.
    local rowWidth=panel:GetWidth()-28-(maximum>0 and 32 or 0)
    for _,row in ipairs(panel.rows) do
        row:SetWidth(rowWidth)
        row.text:SetWidth(rowWidth-82); row.detail:SetWidth(rowWidth-82)
    end
    for i,row in ipairs(panel.rows) do
        local entry=i<=panel.visibleRows and entries[offset+i] or nil
        row.entry=entry
        if entry then
            local color=M.NameColor(entry)
            row.text:SetText(color..entry.name.."|r")
            row.detail:SetText(M.BlockReason(entry.name) or (entry.class or "Class unknown"))
            if entry.name==selectedName then row.selection:Show() else row.selection:Hide() end
            local token=classToken(entry.class)
            local coords=token and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[token]
            local tint=token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
            if coords then row.classIcon:SetTexCoord(unpack(coords)); row.classIcon:Show() else row.classIcon:Hide() end
            if tint and activeTab~="Blocked" then row.detail:SetTextColor(tint.r,tint.g,tint.b,0.85)
            else row.detail:SetTextColor(0.65,0.65,0.65,1) end
            row.favorite:SetText(activeTab=="Blocked" and "Undo" or "")
            if activeTab~="Blocked" then
                row.favorite.icon:Show()
                row.favorite.icon:SetDesaturated(not entry.saved)
                row.favorite.icon:SetAlpha(entry.saved and 1 or 0.35)
            else row.favorite.icon:Hide() end
            row:Show()
        else row:Hide() end
    end
    for name,tab in pairs(panel.tabs) do
        if name==activeTab then tab:Disable() else tab:Enable() end
        tab:SetBackdropColor(name==activeTab and 0.28 or 0.10,name==activeTab and 0.21 or 0.09,0.07,1)
        tab:SetBackdropBorderColor(name==activeTab and 1 or 0.45,name==activeTab and 0.72 or 0.36,0.22,1)
    end
    local last=math.min(offset+panel.visibleRows,#entries)
    panel.count:SetText(#entries>0 and ((offset+1).."–"..last.." / "..#entries) or "0 contacts")
    local recipient=clean(SendMailNameEditBox:GetText())
    panel.recipient:SetText(lastHidden and ("Hidden: "..lastHidden) or recipient and ("Recipient: |cffffd36b"..recipient.."|r") or "Choose a contact or enter a name in To")
    if lastHidden then panel.undo:Show() else panel.undo:Hide() end
    for _,b in ipairs(panel.actions) do
        if recipient then b:Enable(); b:SetAlpha(1) else b:Disable(); b:SetAlpha(0.45) end
    end
    local cached=recipient and M.Store()[recipient:lower()]
    if not (cached and cached.recent) then panel.actions[2]:Disable(); panel.actions[2]:SetAlpha(0.45) end
    panel.empty:SetText(clean(search:GetText()) and "No search matches.\nTry another name or class, or clear the search."
        or activeTab=="Guild" and IsInGuild and not IsInGuild() and "You're not in a guild.\nGuild contacts appear when you join one."
        or activeTab=="Alts" and "No matching alts learned yet.\nLog into your other characters with GrinMail enabled."
        or activeTab=="Blocked" and "No hidden contacts.\nRight-click a contact to hide it."
        or activeTab=="Favorites" and "No favorites yet.\nClick a star beside a contact to pin it."
        or activeTab=="Recent" and "No recent recipients.\nSuccessful mail sends appear here."
        or "No eligible contacts yet.\nFriends are learned as their character information becomes available.")
    if #entries==0 then panel.empty:Show() else panel.empty:Hide() end
    if search:GetText()=="" then panel.placeholder:Show() else panel.placeholder:Hide() end
end
function M.MoveSelection(delta)
    if not panel then return end
    local entries=M.List(search:GetText(),activeTab)
    if #entries==0 then return end
    local index=1
    for i,entry in ipairs(entries) do if entry.name==selectedName then index=i; break end end
    index=math.max(1,math.min(#entries,index+delta))
    selectedName=entries[index].name
    if index<=offset then offset=index-1
    elseif index>offset+panel.visibleRows then offset=index-panel.visibleRows end
    refresh()
end
function M.HideContact(name)
    name=clean(name); if not name then return end
    M.SetBlocked(name,true); lastHidden=name; refresh()
end
function M.UndoHide()
    if lastHidden then M.SetBlocked(lastHidden,false); lastHidden=nil; refresh() end
end
function M.Toggle()
    if not usable() then P.Say("Open the mailbox's Send Mail tab outside combat first."); return end
    if not installed then return end
    if panel:IsShown() then panel:Hide(); return end
    requestRoster(); M.Collect(); offset = 0; search:SetText(""); refresh(); panel:Show(); search:SetFocus()
end
local function install()
    if installed or not SendMailFrame or not SendMailNameEditBox then return end
    installed = true
    panel = CreateFrame("Frame", "GrinMailContacts", SendMailFrame, "BackdropTemplate")
    panel:SetPoint("TOPLEFT", SendMailFrame, "TOPRIGHT", 6, 0)
    panel:SetFrameStrata("DIALOG"); panel:EnableMouse(true)
    panel:SetBackdrop({bgFile="Interface/Buttons/WHITE8X8", edgeFile="Interface/Tooltips/UI-Tooltip-Border", tile=true, tileSize=16, edgeSize=16, insets={left=4,right=4,top=4,bottom=4}})
    panel:SetBackdropColor(0.035,0.028,0.02,1)
    panel:SetBackdropBorderColor(0.65,0.51,0.30,1)
    local title = panel:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    title:SetPoint("TOPLEFT",14,-14); title:SetText("GrinMail")
    local help=button(panel,"Help",42,110,-12,function() end)
    help:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT"); GameTooltip:SetText("GrinMail help")
        for _,line in ipairs({"Lavender names: your alts. Blue: friends. Green: guildmates. Alts take priority, then friends.",
            "Click a star to toggle a favorite. Favorites sort first.",
            "Click a contact to fill To; mail is never sent automatically.",
            "In search: Up/Down selects, Enter fills To, Escape clears or closes.",
            "Right-click to hide. Restore from Blocked or use Undo.",
            "In Alts: Shift-right-click removes an old character from the alt cache. Logging into it adds it again.",
            "Clear history removes recent-send history only; favorites remain."}) do
            GameTooltip:AddLine(line,0.85,0.85,0.85,true)
        end
        GameTooltip:Show()
    end)
    help:SetScript("OnLeave",function() GameTooltip:Hide() end)
    local close=CreateFrame("Button",nil,panel,"UIPanelCloseButton")
    close:SetPoint("TOPRIGHT",-3,-3); close:SetScript("OnClick",function() panel:Hide() end)
    search = CreateFrame("EditBox",nil,panel,"InputBoxTemplate")
    search:SetHeight(22); search:SetPoint("TOPLEFT",20,-43); search:SetPoint("TOPRIGHT",-16,-43); search:SetAutoFocus(false)
    search:SetTextInsets(4,24,0,0)
    panel.placeholder=search:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    panel.placeholder:SetPoint("LEFT",5,0); panel.placeholder:SetText("Search names or classes")
    search:SetMaxLetters(100)
    panel.search=search
    search:SetScript("OnTextChanged",function() offset=0; selectedName=nil; refresh() end)
    search:SetAltArrowKeyMode(false)
    search:SetScript("OnArrowPressed",function(_,key)
        if key=="UP" then M.MoveSelection(-1) elseif key=="DOWN" then M.MoveSelection(1) end
    end)
    search:SetScript("OnEscapePressed",function()
        if search:GetText()~="" then search:SetText("") else panel:Hide() end
    end)
    search:SetScript("OnEnterPressed",function()
        if activeTab=="Blocked" then return end
        if selectedName then M.Select(selectedName) end
    end)
    local clear=button(search,"X",20,0,0,function() search:SetText(""); search:SetFocus() end)
    clear:ClearAllPoints(); clear:SetPoint("RIGHT",-1,0); clear:SetSize(20,18)
    panel.tabs={}
    for i,name in ipairs(tabOrder) do
        local tabName=name
        panel.tabs[name]=button(panel,name,68,0,0,function()
            activeTab=tabName; offset=0; selectedName=nil; refresh(); search:SetFocus()
        end)
        panel.tabs[name]:SetScript("OnEnter",function(self)
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
            GameTooltip:SetText(tabName.." · "..#M.List("",tabName).." contacts")
            GameTooltip:Show()
        end)
        panel.tabs[name]:SetScript("OnLeave",function() GameTooltip:Hide() end)
    end
    panel.scroll=CreateFrame("Slider",nil,panel,"UIPanelScrollBarTemplate")
    panel.scroll:SetWidth(16)
    panel.scroll:SetPoint("TOPRIGHT",-14,-132)
    panel.scroll:SetPoint("BOTTOMRIGHT",-14,76)
    panel.scroll:SetValueStep(1); panel.scroll:SetObeyStepOnDrag(true)
    panel.scroll:SetScript("OnValueChanged",function(_,value)
        if not panel.adjusting then offset=math.floor(value+0.5); refresh() end
    end)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel",function(_,delta) offset=offset-delta*3; refresh() end)
    panel.rows={}
    for i=1,12 do
        local row=CreateFrame("Button",nil,panel)
        row:SetSize(326,32); row:SetPoint("TOPLEFT",14,-124-(i-1)*32)
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel",function(_,delta) offset=offset-delta*3; refresh() end)
        row:SetHighlightTexture("Interface/QuestFrame/UI-QuestTitleHighlight")
        local stripe=row:CreateTexture(nil,"BACKGROUND")
        stripe:SetAllPoints(); stripe:SetColorTexture(1,0.85,0.55,i%2==0 and 0.045 or 0.015)
        row.selection=row:CreateTexture(nil,"BACKGROUND",nil,1)
        row.selection:SetAllPoints(); row.selection:SetColorTexture(1,0.72,0.22,0.16)
        row.classIcon=row:CreateTexture(nil,"ARTWORK")
        row.classIcon:SetSize(24,24); row.classIcon:SetPoint("LEFT",5,0)
        row.classIcon:SetTexture("Interface/Glues/CharacterCreate/UI-CharacterCreate-Classes")
        row.text=row:CreateFontString(nil,"OVERLAY","GameFontHighlight")
        row.text:SetPoint("TOPLEFT",36,-2); row.text:SetWidth(245); row.text:SetJustifyH("LEFT")
        row.detail=row:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
        row.detail:SetPoint("TOPLEFT",36,-18); row.detail:SetWidth(245); row.detail:SetJustifyH("LEFT")
        row:RegisterForClicks("LeftButtonUp","RightButtonUp")
        row:SetScript("OnClick",function(self,mouse)
            if not self.entry then return end
            if activeTab=="Blocked" then return end
            if mouse=="RightButton" and activeTab=="Alts" and IsShiftKeyDown and IsShiftKeyDown() then
                M.RemoveAlt(self.entry.name); refresh()
            elseif mouse=="RightButton" then M.HideContact(self.entry.name)
            else M.Select(self.entry.name) end
        end)
        row:SetScript("OnEnter",function(self)
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
            GameTooltip:SetText(self.entry and self.entry.name or "Contact")
            if self.entry and self.entry.ruleset then GameTooltip:AddLine("Ruleset: "..self.entry.ruleset,0.7,0.7,0.7) end
            if self.entry and self.entry.alt then
                local stamp=self.entry.lastLogin
                GameTooltip:AddLine("Last login: "..(stamp and date and date("%b %d, %Y %H:%M",stamp) or "Not recorded"),0.7,0.7,0.7)
                if activeTab=="Alts" then GameTooltip:AddLine("Shift-right-click to remove this alt from the cache.",1,0.8,0.4,true) end
            end
            GameTooltip:AddLine(activeTab=="Blocked" and "Undo removes a manual block. Remove Social ignores in the Social pane."
                or "Click to fill the recipient. Right-click to hide. Restore hidden contacts from Blocked.",0.85,0.85,0.85,true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave",function() GameTooltip:Hide() end)
        row.favorite=button(row,"+",38,283,-5,function()
            if row.entry then
                if activeTab=="Blocked" then
                    M.SetBlocked(row.entry.name,false)
                    if M.BlockReason(row.entry.name) then P.Say("Remove this character from your Social ignore list to show it again.") end
                else M.SetFavorite(row.entry.name,not row.entry.saved) end
                refresh()
            end
        end)
        row.favorite:ClearAllPoints(); row.favorite:SetPoint("RIGHT",-2,0)
        row.favorite:SetBackdrop(nil)
        row.favorite:EnableMouseWheel(true)
        row.favorite:SetScript("OnMouseWheel",function(_,delta) offset=offset-delta*3; refresh() end)
        row.favorite.icon=row.favorite:CreateTexture(nil,"ARTWORK")
        row.favorite.icon:SetSize(16,16); row.favorite.icon:SetPoint("CENTER")
        row.favorite.icon:SetAtlas("PetJournal-FavoritesIcon")
        row.favorite:SetScript("OnEnter",function(self)
            row.favorite.icon:SetAlpha(1)
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
            GameTooltip:SetText(activeTab=="Blocked" and "Remove manual block" or (row.entry and row.entry.saved and "Remove favorite" or "Add favorite"))
            GameTooltip:Show()
        end)
        row.favorite:SetScript("OnLeave",function()
            row.favorite.icon:SetAlpha(row.entry and row.entry.saved and 1 or 0.35); GameTooltip:Hide()
        end)
        panel.rows[i]=row
    end
    panel.count=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    panel.count:SetPoint("TOPRIGHT",-38,-18)
    panel.recipient=panel:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    panel.recipient:SetPoint("BOTTOM",0,46); panel.recipient:SetJustifyH("CENTER")
    panel.undo=button(panel,"Undo",52,0,0,M.UndoHide)
    panel.undo:ClearAllPoints(); panel.undo:SetPoint("BOTTOMRIGHT",-12,40); panel.undo:Hide()
    panel.recipient:ClearAllPoints(); panel.recipient:SetPoint("BOTTOMLEFT",14,46); panel.recipient:SetJustifyH("LEFT")
    panel.empty=panel:CreateFontString(nil,"OVERLAY","GameFontDisableSmall")
    panel.empty:SetPoint("TOPLEFT",24,-170); panel.empty:SetPoint("TOPRIGHT",-24,-170)
    panel.empty:SetJustifyH("CENTER")
    panel.actions={}
    panel.actions[1]=button(panel,"Favorite",100,14,-436,function()
        M.Remember(SendMailNameEditBox:GetText(),"saved"); M.SetFavorite(SendMailNameEditBox:GetText(),true); refresh()
    end)
    panel.actions[2]=button(panel,"Clear history",100,185,-436,function()
        M.ClearHistory(SendMailNameEditBox:GetText()); refresh()
    end)
    panel.actions[3]=button(panel,"Hide",100,14,-466,function()
        M.HideContact(SendMailNameEditBox:GetText())
    end)
    local tips={"Favorite the name currently entered in To.",
        "Clear this recipient's recent-send history. Favorites, friends, guildmates and alts remain.",
        "Hide this recipient from contacts and autocomplete. Restore it from the Blocked tab."}
    for i,b in ipairs(panel.actions) do
        local tip=tips[i]
        b:SetScript("OnEnter",function(self)
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT"); GameTooltip:SetText(tip,1,0.85,0.55,1,true); GameTooltip:Show()
        end)
        b:SetScript("OnLeave",function() GameTooltip:Hide() end)
    end
    SendMailNameEditBox:HookScript("OnTextChanged",function() if panel:IsShown() then refresh() end end)
    local launch = CreateFrame("Button",nil,SendMailFrame)
    launch:SetSize(24,24)
    launch:SetPoint("LEFT",SendMailNameEditBox,"RIGHT",2,0)
    launch:SetNormalTexture("Interface/Buttons/UI-ScrollBar-ScrollDownButton-Up")
    launch:SetPushedTexture("Interface/Buttons/UI-ScrollBar-ScrollDownButton-Down")
    launch:SetHighlightTexture("Interface/Buttons/UI-ScrollBar-ScrollDownButton-Highlight")
    for _,texture in ipairs({launch:GetNormalTexture(),launch:GetPushedTexture(),launch:GetHighlightTexture()}) do
        if texture then texture:SetTexCoord(0.2,0.8,0.2,0.8) end
    end
    launch:SetScript("OnClick",M.Toggle)
    launch:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        GameTooltip:SetText("Mail contacts")
        GameTooltip:Show()
    end)
    launch:SetScript("OnLeave",function() GameTooltip:Hide() end)
    panel:Hide()
    -- Observe the user's existing send path, without replacing or invoking it.
    if type(SendMailFrame_SendMail)=="function" then
        hooksecurefunc("SendMailFrame_SendMail",function()
            pending=clean(SendMailNameEditBox:GetText())
        end)
    end
    SendMailFrame:HookScript("OnHide",function() panel:Hide() end)
end
local frame=CreateFrame("Frame")
M.Events=frame
local function cancelRosterRefresh()
    rosterGeneration=rosterGeneration+1
    if rosterTimer then rosterTimer:Cancel(); rosterTimer=nil end
end
local function scheduleRosterRefresh(source)
    if source then rosterSources[source]=true
    elseif not rosterDirty then rosterSources.all=true end
    rosterDirty=true
    if rosterTimer or InCombatLockdown() then return end
    if C_Timer and C_Timer.NewTimer then
        local generation=rosterGeneration
        rosterTimer=C_Timer.NewTimer(mailboxOpen and 1 or 30,function()
            if generation~=rosterGeneration then return end
            rosterTimer=nil
            if InCombatLockdown() or (InChatMessagingLockdown and InChatMessagingLockdown()) then return end
            rosterDirty=false
            local sources=rosterSources; rosterSources={}
            M.Collect(not sources.all and sources or nil)
            if mailboxOpen and panel and panel:IsShown() then refresh() end
        end)
    else
        if not mailboxOpen then return end
        rosterDirty=false
        local sources=rosterSources; rosterSources={}
        M.Collect(not sources.all and sources or nil); if panel and panel:IsShown() then refresh() end
    end
end
for _, event in ipairs({"IGNORELIST_UPDATE","MAIL_SHOW","MAIL_CLOSED","MAIL_SEND_SUCCESS","MAIL_FAILED","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","PLAYER_LOGIN","PLAYER_ENTERING_WORLD","BN_FRIEND_INFO_CHANGED","BN_FRIEND_ACCOUNT_ONLINE","FRIENDLIST_UPDATE","GUILD_ROSTER_UPDATE","CLUB_ADDED","CLUB_MEMBER_ADDED","CLUB_MEMBER_UPDATED"}) do frame:RegisterEvent(event) end
frame:SetScript("OnEvent",function(_,event)
    if event=="PLAYER_LOGIN" then
        activeTab="All"; offset=0; selectedName=nil
        M.CacheAlt(true); M.Collect()
        if panel and panel:IsShown() then refresh() end
        return
    end
    if event=="MAIL_SHOW" then
        mailboxOpen=true; cancelRosterRefresh(); rosterDirty=false; rosterSources={}
        install(); installAutocomplete(); M.Collect(); refresh()
        requestRoster()
    elseif event=="MAIL_SEND_SUCCESS" then
        if pending then M.Remember(pending,"recent") end
        pending=nil
    elseif event=="MAIL_CLOSED" then
        pending=nil; mailboxOpen=false; cancelRosterRefresh()
        if rosterDirty then scheduleRosterRefresh() end
    elseif event=="MAIL_FAILED" then pending=nil
    elseif event=="PLAYER_REGEN_DISABLED" then
        cancelRosterRefresh(); if panel then panel:Hide() end
    elseif event=="PLAYER_REGEN_ENABLED" then
        if rosterDirty then scheduleRosterRefresh() end
    elseif event=="PLAYER_ENTERING_WORLD" then
        M.CacheAlt(); scheduleRosterRefresh()
    elseif event=="BN_FRIEND_INFO_CHANGED" or event=="BN_FRIEND_ACCOUNT_ONLINE" then scheduleRosterRefresh("battle")
    elseif event=="FRIENDLIST_UPDATE" then scheduleRosterRefresh("friend")
    elseif event=="IGNORELIST_UPDATE" then scheduleRosterRefresh("ignore")
    else scheduleRosterRefresh("guild") end
end)
