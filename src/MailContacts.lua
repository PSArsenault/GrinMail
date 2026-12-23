local _, P = ...
if not P.isForever then return end

-- Recipient selection only. Never sends mail, attaches items, or accepts dialogs.
local M = {}
P.MailContacts = M
local panel, search, pending, installed
local offset, activeTab = 0, "All"
local selectedName, lastHidden
local mailboxOpen, rosterTimer=false,nil
local rosterSources={}
local rosterGeneration=0
local rosterScans=0
local lastRosterScope, lastRosterRuleset, lastRosterRegion
-- Session-only index, built on demand and released when the mailbox closes.
local directory
local currentGuild
local sourceDefaults={friends=true,guild=true,otherGuilds=false,alts=true,recent=true}
local sessionOptions={}
local diagnostics = {}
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
    if value:find("^%s") or value:find("%s$") then
        value = value:match("^%s*(.-)%s*$")
    end
    if value == "" or #value > 100 or value:find("[%c|]") then return nil end
    return value
end
local function activeRule(id)
    if id==nil then return nil end
    local ok,value=pcall(C_GameRules.IsGameRuleActive,id)
    if ok then return P.Plain(value) end
end
local function ruleset()
    local rules = Enum and Enum.GameRule
    if not (rules and C_GameRules and C_GameRules.IsGameRuleActive) then return nil end
    -- All three flags must exist: a missing API is not evidence of Normal.
    local hardcore=activeRule(rules.HardcoreRuleset)
    local pvp=activeRule(rules.PvPRuleset)
    local rp=activeRule(rules.RPRuleset)
    if type(hardcore)~="boolean" or type(pvp)~="boolean" or type(rp)~="boolean" then return nil end
    if hardcore then return "Hardcore" end
    if rp then return pvp and "RPPvP" or "RP" end
    return pvp and "PvP" or "Normal"
end
local realmNames={PVP="PvP",PVE="Normal",NORMAL="Normal",RP="RP",RPPVP="RPPvP",HARDCORE="Hardcore"}
local function realmRuleset(value)
    value=clean(value)
    if not value then return nil end
    value=value:upper():gsub("%s",""):gsub("%-","")
    return realmNames[value] or realmNames[value:match("^CAMWOW[A-Z]+%d+REALM%d+(%a+)$")]
end
local function currentRuleset()
    return ruleset() or realmRuleset(GetRealmName())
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
local function rosterLocked()
    return InCombatLockdown() or (InChatMessagingLockdown and InChatMessagingLockdown())
end
local autocompleteWrapper, autocompleteColorHooked
local function dismissSuggestions()
    if mailboxOpen and autocompleteWrapper and SendMailNameEditBox
        and SendMailNameEditBox.autoCompleteSource==autocompleteWrapper
        and AutoComplete_HideIfAttachedTo and not rosterLocked() then
        AutoComplete_HideIfAttachedTo(SendMailNameEditBox)
    end
end
local function requestRoster()
    if rosterLocked() then return end
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
end
-- Keep the raw realm identity for zoning checks, even when the address book
-- belongs to a larger group of characters.
function M.Scope()
    local realm=clean(GetRealmName())
    if not realm and GetRealmID then
        local id=P.Plain(GetRealmID())
        if id and id~=0 then realm="realmID:"..tostring(id) end
    end
    -- Never merge unknown realms across characters.
    if not realm then realm="character:"..tostring(UnitGUID and clean(UnitGUID("player")) or "Unknown") end
    return realm .. ":" .. (P.Plain(UnitFactionGroup("player")) or "Unknown")
end
local function region()
    local r=GetCurrentRegion and P.Plain(GetCurrentRegion())
    if type(r)=="number" and r>0 then return r end
end
local function groupKey(r,rule,faction)
    if r and rule and (faction=="Horde" or faction=="Alliance") then
        return tostring(r)..":"..rule..":"..faction
    end
end
local function identity()
    return region(),currentRuleset(),P.Plain(UnitFactionGroup("player")),UnitGUID and clean(UnitGUID("player"))
end
local function sourceOptions(guid)
    if not guid or guid=="Unknown" then return sessionOptions end
    local db=P.DB()
    db.contactSources=db.contactSources or {}
    db.contactSources[guid]=db.contactSources[guid] or {}
    return db.contactSources[guid]
end
function M.SourceEnabled(key)
    local value=sourceOptions(UnitGUID and clean(UnitGUID("player")))[key]
    if value==nil then return sourceDefaults[key] end
    return value
end
local function ownerKey(guid,faction)
    if guid and guid~="Unknown" and (faction=="Horde" or faction=="Alliance") then
        return "character:"..guid..":"..faction
    end
end

-- Merge by full address. Changes made in the shared book take precedence
-- over older data, even if its owner was identified on a later login.
local function importContacts(book,source,rule,cleared)
    for key,old in pairs(source) do
        local name=type(old)=="table" and clean(old.name)
        local address=name and name:lower()
        local canonical=address and (key==address or not source[address])
        local verified=name and (old.ruleset==rule or
            (not old.ruleset and (old.localContact or not (old.bnet or old.friendUnknown))))
        if canonical and verified then
            local entry=book[address] or {name=name}
            if not entry.seen or (old.seen or 0)>entry.seen then
                entry.name=name
                entry.class=old.class or entry.class
                entry.seen=old.seen
            elseif not entry.class then entry.class=old.class end
            if not (cleared and cleared[address]) then
                if old.sent and old.sent>(entry.sent or 0) then entry.sent=old.sent end
                if old.recent then entry.recent=true end
            end
            if old.friend then entry.friend=true end
            -- Earlier guild flags have no guild identity or removal history.
            if old.localContact and (not old.guild or old.recent or (old.friend and not old.bnet)) then
                entry.localContact=true
            end
            if old.bnet and old.ruleset==rule then
                entry.bnet=true
                entry.friend=true
                entry.ruleset=rule
                entry.sameRealm=true
                entry.friendUnknown=nil
            end
            if not entry.favoriteEdited and old.favoriteOverride~=nil and entry.favoriteOverride~=false then
                entry.favoriteOverride=old.favoriteOverride
            end
            if entry.favoriteOverride~=nil then entry.saved=entry.favoriteOverride or nil
            elseif old.saved then entry.saved=true end
            if entry.friend or entry.recent or entry.saved then book[address]=entry end
        end
    end
end

-- Grinikth may be enabled for the first time after a character's old book
-- has already been imported. Only the newly copied records belong here.
function M.ImportAdditional(group,source)
    local db=P.DB()
    local book=db.sharedContacts and db.sharedContacts[group]
    local rule=group:match("^%d+:([^:]+):")
    if book and rule then
        importContacts(book,source,rule,db.skipLegacyHistory and db.skipLegacyHistory[group])
        directory=nil
    end
end

-- Leave the old books intact for rollback. Mark each imported owner once so
-- a cleared history or removed favorite cannot come back on the next login.
local checkedBook,checkedOwner
local function importOwners(db,book,group,r,rule,faction,owner)
    local legacy=db.mailContacts
    if not legacy then return end
    db.contactImports=db.contactImports or {}
    local function import(key)
        if key and not db.contactImports[key] and type(legacy[key])=="table" then
            importContacts(book,legacy[key],rule,db.skipLegacyHistory and db.skipLegacyHistory[group])
            db.contactImports[key]=group
        end
    end
    import(owner)
    for guid,alt in pairs(db.alts or {}) do
        if type(alt)=="table" and alt.guid==guid and alt.region==r and alt.ruleset==rule and alt.faction==faction then
            import(ownerKey(guid,faction))
        end
    end
end

local temporary={}
local function partialKey(r,rule)
    return tostring(r or "?")..":"..(rule or "?")
end
local function importPending(db,book,owner,r,rule)
    local pending=owner and db.pendingContacts and db.pendingContacts[owner]
    if not pending then return end
    -- A known region or ruleset must still agree when the missing part arrives.
    for _,key in ipairs({partialKey(r,nil),partialKey(nil,rule),partialKey(nil,nil)}) do
        if pending[key] then
            importContacts(book,pending[key],rule)
            pending[key]=nil
        end
    end
    if not next(pending) then db.pendingContacts[owner]=nil end
end
local function contactStore(r,rule,faction,guid)
    local db=P.DB()
    local group=groupKey(r,rule,faction)
    local owner=ownerKey(guid,faction)
    if not group then
        checkedBook=nil
        -- An unavailable ruleset or region is never a shared identity.
        -- Queue observations for this character until it can identify itself.
        local partial=partialKey(r,rule)
        if not owner then
            local scope=partial..":"..M.Scope()
            temporary[scope]=temporary[scope] or {}
            return temporary[scope],"session"
        end
        db.pendingContacts=db.pendingContacts or {}
        db.pendingContacts[owner]=db.pendingContacts[owner] or {}
        local pending=db.pendingContacts[owner]
        pending[partial]=pending[partial] or {}
        return pending[partial],owner
    end
    db.sharedContacts=db.sharedContacts or {}
    local book=db.sharedContacts[group]
    if not book then book={}; db.sharedContacts[group]=book end
    if checkedBook~=book or checkedOwner~=owner then
        -- The first shared beta stored unscoped guild flags. Remove them
        -- from its working book, leaving the original character lists intact.
        for key,entry in pairs(book) do
            if entry.guild then
                entry.guild=nil
                if not entry.recent and not (entry.friend and not entry.bnet) then entry.localContact=nil end
                if not (entry.friend or entry.friendUnknown or entry.recent or entry.saved or entry.favoriteEdited) then
                    book[key]=nil
                end
            end
        end
        importOwners(db,book,group,r,rule,faction,owner)
        importPending(db,book,owner,r,rule)
        checkedBook,checkedOwner=book,owner
        directory=nil
    end
    return book,group
end
function M.Store()
    return contactStore(identity())
end
local function blocks(group)
    local db=P.DB(); db.blockedContacts=db.blockedContacts or {}
    local key=group or groupKey(identity()) or M.Scope()
    db.blockedContacts[key]=db.blockedContacts[key] or {}
    return db.blockedContacts[key]
end
local ignored={}
function M.RefreshIgnores()
    if rosterLocked() then return end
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
    directory=nil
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
    directory=nil
    if enabled then dismissSuggestions() end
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
    local rule=currentRuleset()
    local faction=P.Plain(UnitFactionGroup("player"))
    local r=region()
    if not (name and ownerKey(guid,faction) and groupKey(r,rule,faction)) then return end
    local db=P.DB(); db.alts=db.alts or {}
    local previous=db.alts[guid]
    local class=UnitClass and clean(UnitClass("player"))
    if not login and previous and previous.nameFormat==2 and previous.name==name and previous.class==class
        and previous.region==r and previous.faction==faction and previous.ruleset==rule and previous.lastLogin then return end
    directory=nil
    local sameGroup=previous and previous.region==r and previous.faction==faction and previous.ruleset==rule
    db.alts[guid]={name=name,class=class,guildID=sameGroup and previous.guildID or nil,
        ruleset=rule,faction=faction,region=r,guid=guid,alt=true,localContact=true,
        nameFormat=2,lastLogin=login and GetServerTime() or previous and previous.lastLogin or GetServerTime()}
end
-- A matching full name wins if another character with that name is out of scope.
-- False denotes a known alt whose name must also be excluded from social results.
local function indexAlts(current,playerRegion,faction)
    local alts={}
    for _,alt in pairs(P.DB().alts or {}) do
        if alt.nameFormat==2 then
            local key=alt.name:lower()
            if alt.region==playerRegion and alt.ruleset==current and alt.faction==faction then
                alts[key]=alt
            elseif not alts[key] then
                alts[key]=false
            end
        end
    end
    return alts
end
local function copyEntry(entry)
    local copy={}
    for k,v in pairs(entry) do copy[k]=v end
    return copy
end
local function personalEntry(entry,options)
    local friends=options.friends~=false
    local history=options.recent~=false
    local saved=entry.saved and (friends or not entry.bnet or entry.favoriteOverride)
    if not (saved or (friends and (entry.friend or entry.friendUnknown)) or (history and entry.recent)) then return end
    if not entry.guild and friends and history then return entry end
    -- Temporary books may also predate guild scoping.
    local copy=copyEntry(entry)
    copy.guild=nil
    if entry.guild and not entry.recent and not (entry.friend and not entry.bnet) then copy.localContact=nil end
    if not friends then copy.friend=nil; copy.friendUnknown=nil; copy.saved=saved end
    if not history then copy.recent=nil; copy.sent=nil end
    return copy
end
local function overlayRoster(result,roster,other)
    for key,member in pairs(roster) do
        local existing=result[key]
        if existing or other then
            local entry=copyEntry(existing or member)
            if other and not (existing and existing.guild) then entry.otherGuild=true end
            entry.guild=true
            entry.localContact=true
            entry.class=member.class or entry.class
            result[key]=entry
        else result[key]=member end
    end
end
local function mergeEntries(store,alts,guid,selfName,group)
    local result={}
    local options=sourceOptions(guid)
    -- Legacy imports may carry a differently cased key. Always filter and
    -- deduplicate on the address that would actually be entered in To.
    for key,entry in pairs(store) do
        local name=clean(entry.name)
        if name then
            local address=name:lower()
            if key==address or not store[address] then result[address]=personalEntry(entry,options) end
        end
    end
    if options.guild~=false then
        local active=currentGuild and currentGuild.store==store and currentGuild.guid==guid and currentGuild
        if active then overlayRoster(result,active.rows) end
        local rosters=group and P.DB().guildRosters and P.DB().guildRosters[group]
        if options.otherGuilds and rosters and active and (active.id or active.unguilded) then
            local included={}
            if active.id then included[active.id]=true end
            for _,alt in pairs(alts) do
                local id=alt and alt.guid~=guid and alt.guildID
                if id and not included[id] and rosters[id] then
                    included[id]=true
                    overlayRoster(result,rosters[id],true)
                end
            end
        end
    end
    for key,alt in pairs(alts) do
        if options.alts~=false and alt and alt.guid~=guid then
            local entry={}
            for k,v in pairs(result[key] or {}) do entry[k]=v end
            for k,v in pairs(alt) do entry[k]=v end
            result[key]=entry
        end
    end
    -- The current character may also be cached as a guildmate, friend or recent.
    -- Exclude only their full address; keep other characters sharing a first name.
    if selfName then result[selfName:lower()]=nil end
    return result
end
function M.Remember(name, source, metadata, store, now)
    name = clean(name)
    if not name then return end
    local db = store or M.Store()
    local key = name:lower()
    local entry = db[key] or {name=name}
    local class=metadata and clean(metadata.class)
    local battle=metadata and metadata.bnet
    local isLocal=not battle and (source=="friend" or source=="recent")
    -- Updating the last-seen timestamp alone does not change the list.
    local newSource=not entry[source] and not (battle and source=="friendUnknown" and metadata.ruleset)
    if directory and (newSource or source=="recent" or (isLocal and not entry.localContact)
        or (class and class~=entry.class)) then
        directory=nil
    end
    entry[source] = true
    if isLocal then entry.localContact=true end
    if class then entry.class=class end
    if battle then
        local sameRealm=metadata.sameRealm or false
        local favorite=entry.favoriteOverride==nil and metadata.favorite==true
        if not entry.bnet or entry.ruleset~=metadata.ruleset or entry.sameRealm~=sameRealm
            or (favorite and not entry.saved) then directory=nil end
        entry.bnet=true
        entry.ruleset=metadata.ruleset
        entry.friendUnknown=metadata.ruleset==nil or nil
        entry.sameRealm=sameRealm
        if favorite then entry.saved=true end
    end
    entry.seen = now or GetServerTime()
    if source == "recent" then entry.sent = entry.seen end
    db[key] = entry
    return entry
end
function M.SetFavorite(name, enabled)
    name=clean(name); if not name then return end
    local entry=M.Store()[name:lower()]
    if not entry and enabled then
        local visible=M.Entries()[name:lower()]
        if visible then entry=M.Remember(name,"saved",{class=visible.class}) end
    end
    if entry then
        entry.saved=enabled or nil
        entry.favoriteOverride=not not enabled
        entry.favoriteEdited=true
        directory=nil
    end
end
local function legacyHasAddress(source,key)
    if source[key] then return true end
    -- Some old books used display casing. Match the same address as importContacts.
    for _,old in pairs(source) do
        local name=type(old)=="table" and clean(old.name)
        if name and name:lower()==key then return true end
    end
    return false
end
function M.ClearHistory(name)
    name=clean(name); if not name then return end
    local store,scope=M.Store()
    local key=name:lower()
    local entry=store[key]
    if not entry then return end
    -- Only retain a suppression marker for an address that actually exists
    -- in an unresolved old list. Never keep a second log of cleared mail.
    local db=P.DB()
    for owner,source in pairs(db.mailContacts or {}) do
        if not (db.contactImports and db.contactImports[owner]) and type(source)=="table" and legacyHasAddress(source,key) then
            db.skipLegacyHistory=db.skipLegacyHistory or {}
            db.skipLegacyHistory[scope]=db.skipLegacyHistory[scope] or {}
            db.skipLegacyHistory[scope][key]=true
            break
        end
    end
    entry.recent=nil; entry.sent=nil
    directory=nil
    if not (entry.saved or entry.friend or entry.friendUnknown) then
        -- Preserve only an explicit unstar so a late import cannot undo it.
        store[key]=entry.favoriteEdited and {name=name,favoriteEdited=true,favoriteOverride=false} or nil
    end
end
function M.RemoveAlt(name)
    name=clean(name); if not name then return end
    local entry=M.Entries()[name:lower()]
    if entry and entry.alt and entry.guid and P.DB().alts then
        P.DB().alts[entry.guid]=nil
        directory=nil
    end
end
local function accountExclusion(info,playerFaction)
    if not info or not P.Plain(info.isOnline) then return "offline" end
    if P.Plain(info.wowProjectID)~=WOW_PROJECT_ID then return "project" end
    if not P.Plain(info.isInCurrentRegion) then return "region" end
    if not playerFaction or P.Plain(info.factionName)~=playerFaction then return "faction" end
end
local function recordRealmSample(samples,info,remoteRules,conflict,readableName)
    local sample="ruleset="..(remoteRules or (conflict and "conflicting evidence" or "unknown"))
        .."; realm="..diagnosticValue(info.realmName).."; display="..diagnosticValue(info.realmDisplayName)
        .."; id="..diagnosticValue(info.realmID).."; faction="..diagnosticValue(info.factionName)
        .."; readableName="..tostring(readableName)
    samples[sample]=(samples[sample] or 0)+1
end

-- Guild membership is a snapshot, never an accumulating address-book flag.
-- A roster without a usable club ID is only valid for the current session.
local function guildClub()
    if not (C_Club and C_Club.GetGuildClubId) then return end
    local ok,value=pcall(C_Club.GetGuildClubId)
    if not ok then return end
    value=P.Plain(value)
    if type(value)=="number" and value>0 then return value end
    if type(value)=="string" and value~="" and value~="0" then return value end
end
local function collectGuild(store)
    diagnostics.guildRows=0; diagnostics.clubRows=0
    local r,rule,faction,guid=identity()
    local group=groupKey(r,rule,faction)
    local db=P.DB()
    local alt=db.alts and db.alts[guid]
    if alt and (alt.region~=r or alt.ruleset~=rule or alt.faction~=faction) then alt=nil end
    local member=IsInGuild and P.Plain(IsInGuild())
    local club=member and guildClub()
    local id=club and tostring(club) or nil
    local rows={}
    local rosters=group and db.guildRosters and db.guildRosters[group]
    local previous=id and rosters and rosters[id]
    if not previous and currentGuild and currentGuild.store==store and currentGuild.id==id then previous=currentGuild.rows end
    currentGuild={store=store,guid=guid,group=group,id=id,rows=rows,unguilded=member==false}
    if member~=true then
        if member==false and alt then alt.guildID=nil end
        return
    end
    if alt then alt.guildID=id end
    local function add(name,class)
        name=clean(name)
        if not name then return end
        local key=name:lower()
        local old=previous and previous[key]
        class=clean(class) or (old and old.class)
        if old and old.name==name and old.class==class then rows[key]=old
        else rows[key]={name=name,class=class,guild=true,localContact=true} end
    end
    local canRead=club and C_Club.GetClubMembers and C_Club.GetMemberInfo
    local authoritative=canRead and C_Club.AreMembersReady
    if authoritative then
        local ok,ready=pcall(C_Club.AreMembersReady,club)
        if not ok or P.Plain(ready)~=true then return end
    end
    -- Never union two snapshots. The older API can lag a member removal.
    if canRead then
        local loaded,members=pcall(C_Club.GetClubMembers,club)
        if not loaded or (issecretvalue and issecretvalue(members)) or type(members)~="table" then return end
        for _,memberID in ipairs(members) do
            diagnostics.clubRows=diagnostics.clubRows+1
            if not (issecretvalue and issecretvalue(memberID)) then
                local found,info=pcall(C_Club.GetMemberInfo,club,memberID)
                if found and not (issecretvalue and issecretvalue(info)) and type(info)=="table" then
                    add(info.name,className(info))
                end
            end
        end
    elseif GetNumGuildMembers and GetGuildRosterInfo then
        local count=P.Plain(GetNumGuildMembers())
        for i=1,type(count)=="number" and count or 0 do
            diagnostics.guildRows=diagnostics.guildRows+1
            local name,_,_,_,class=GetGuildRosterInfo(i)
            add(name,class)
        end
    else return end
    if group and id and alt then
        db.guildRosters=db.guildRosters or {}
        db.guildRosters[group]=rosters or {}
        db.guildRosters[group][id]=rows
    end
end
local function guildChanged(old)
    if not old or old.store~=currentGuild.store or old.id~=currentGuild.id
        or old.guid~=currentGuild.guid or old.unguilded~=currentGuild.unguilded then return true end
    for key,entry in pairs(old.rows) do
        if currentGuild.rows[key]~=entry then return true end
    end
    for key in pairs(currentGuild.rows) do
        if not old.rows[key] then return true end
    end
    return false
end
function M.Collect(sources,login,realmSamples)
    if rosterLocked() then return end
    rosterScans=rosterScans+1
    local full=not sources
    if full then
        M.CacheAlt(login)
        lastRosterScope,lastRosterRuleset,lastRosterRegion=M.Scope(),currentRuleset(),region()
    end
    if full or sources.ignore then M.RefreshIgnores() end
    if full or sources.battle then
        for _,key in ipairs({"accounts","accepted","realmUnknown","offline","region","project","realm","faction","unreadable"}) do diagnostics[key]=0 end
    end
    local contactStore=M.Store()
    local now=GetServerTime()
    if (full or sources.battle) and BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendNumGameAccounts and C_BattleNet.GetFriendGameAccountInfo then
        local localRules=currentRuleset()
        local realm=clean(GetRealmName())
        local id=GetRealmID and P.Plain(GetRealmID())
        local playerFaction=P.Plain(UnitFactionGroup("player"))
        for i=1, BNGetNumFriends() do
            local favorite
            for j=1, C_BattleNet.GetFriendNumGameAccounts(i) do
                local info=C_BattleNet.GetFriendGameAccountInfo(i,j)
                diagnostics.accounts=diagnostics.accounts+1
                local reason=accountExclusion(info,playerFaction)
                if not reason then
                    if favorite==nil then
                        local account=C_BattleNet.GetFriendAccountInfo and C_BattleNet.GetFriendAccountInfo(i)
                        favorite=account and P.Plain(account.isFavorite)==true or false
                    end
                    local remoteRules,conflict=M.RemoteRuleset(info)
                    local sameRealm=remoteRules and localRules and remoteRules==localRules
                    if not remoteRules and not conflict then
                        sameRealm=(realm and clean(info.realmName)==realm) or (id and id~=0 and P.Plain(info.realmID)==id)
                    end
                    -- Record mismatches too, so a previously valid name cannot stay visible.
                    local entry=M.Remember(info.characterName,sameRealm and "friend" or "friendUnknown",
                        {bnet=true,class=className(info),ruleset=remoteRules,
                         favorite=favorite,sameRealm=sameRealm},contactStore,now)
                    if not sameRealm then
                        reason="realm"
                        if not remoteRules then diagnostics.realmUnknown=diagnostics.realmUnknown+1 end
                        if realmSamples then
                            recordRealmSample(realmSamples,info,remoteRules,conflict,entry~=nil)
                        end
                    elseif not entry then reason="unreadable" end
                end
                if reason then
                    diagnostics[reason]=diagnostics[reason]+1
                else diagnostics.accepted=diagnostics.accepted+1 end
            end
        end
    end
    if (full or sources.friend) and C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex then
        for i = 1, C_FriendList.GetNumFriends() do
            local info = C_FriendList.GetFriendInfoByIndex(i)
            if info then M.Remember(info.name, "friend", {class=className(info)},contactStore,now) end
        end
    end
    if full or sources.guild then
        local old=currentGuild
        collectGuild(contactStore)
        if (directory or (mailboxOpen and autocompleteWrapper)) and guildChanged(old) then
            directory=nil
            dismissSuggestions()
        end
    end
end
function M.Status()
    -- Detailed diagnostic strings are only needed for the status command.
    local realmSamples={}
    M.Collect(nil,false,realmSamples)
    local friends,recent=0,0
    local store,scope=M.Store()
    for _,v in pairs(store) do
        if v.friend or v.friendUnknown then friends=friends+1 end
        if v.recent then recent=recent+1 end
    end
    P.Say("Mail contacts loaded; scope="..scope.."; cached friends="..friends.."; visible guild="..#M.List("","Guild").."; recent="..recent
        .."; Battle.net friends="..tostring(BNGetNumFriends and BNGetNumFriends() or 0))
    P.Say("Visible contacts="..#M.List("").."; visible friends="..#M.List("","Friends")..". Cached counts include filtered contacts.")
    if not mailboxOpen then directory=nil end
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
local function matchesRuleset(entry,current)
    if entry.ruleset and current and entry.ruleset~=current then return false end
    if (entry.bnet or entry.friendUnknown) and not entry.localContact then
        if entry.ruleset then return current~=nil and current==entry.ruleset end
        return entry.sameRealm==true
    end
    return true
end
-- Compare full names only; first names cannot uniquely identify a character.
function M.KnownAltAllowed(name)
    name=clean(name); if not name then return false end
    local alts=indexAlts(currentRuleset(),region(),P.Plain(UnitFactionGroup("player")))
    return alts[name:lower()]~=false
end
function M.Eligible(entry)
    return not M.BlockReason(entry.name) and M.KnownAltAllowed(entry.name) and matchesRuleset(entry,currentRuleset())
end
local function visibleContacts()
    local playerRegion,current,faction,guid=identity()
    local store=contactStore(playerRegion,current,faction,guid)
    local selfName=M.PlayerName()
    -- Characters can share a book but have different self exclusions.
    if directory and directory.store==store and directory.ruleset==current
        and directory.region==playerRegion and directory.guid==guid and directory.selfName==selfName then
        return directory
    end
    local alts=indexAlts(current,playerRegion,faction)
    local group=groupKey(playerRegion,current,faction)
    local entries=mergeEntries(store,alts,guid,selfName,group)
    local hidden=blocks(group)
    local keys={}
    for key,entry in pairs(entries) do
        if not ignored[key] and not hidden[key] and alts[key]~=false and matchesRuleset(entry,current) then
            keys[#keys+1]=key
        end
    end
    -- The merged keys are lowercase full names. Sort once for both the
    -- panel and the To field without lowercasing on every comparison.
    table.sort(keys,function(left,right)
        local a,b=entries[left],entries[right]
        if not not a.saved ~= not not b.saved then return not not a.saved end
        if (a.sent or 0) ~= (b.sent or 0) then return (a.sent or 0) > (b.sent or 0) end
        return left<right
    end)
    directory={store=store,ruleset=current,region=playerRegion,guid=guid,selfName=selfName,entries=entries,keys=keys}
    return directory
end
function M.Entries()
    return visibleContacts().entries
end
local function blockedList(query)
    local names,result={},{}
    for key,name in pairs(blocks()) do names[key]=name end
    for key,name in pairs(ignored) do names[key]=name end
    for key,name in pairs(names) do
        if key:find(query,1,true) then
            result[#result+1]={name=name,reason=ignored[key] and "Social ignore" or "Manually hidden"}
        end
    end
    table.sort(result,function(a,b) return a.name:lower()<b.name:lower() end)
    return result
end
function M.List(query, category)
    query=(clean(query) or ""):lower()
    if category=="Blocked" then return blockedList(query) end
    local contacts=visibleContacts()
    category=category or "All"
    if contacts.query==query and contacts.category==category then return contacts.result end
    local result={}
    for _,key in ipairs(contacts.keys) do
        local entry=contacts.entries[key]
        local matchTab=category=="All" or category=="Alts" and entry.alt or category=="Favorites" and entry.saved
            or category=="Friends" and (entry.friend or entry.friendUnknown)
            or category=="Guild" and entry.guild or category=="Recent" and entry.recent
        if matchTab and (query=="" or key:find(query,1,true) or (entry.class or ""):lower():find(query,1,true)) then
            result[#result+1]=entry
        end
    end
    -- Keep just the last view so scrolling does not repeat the search.
    contacts.query,contacts.category,contacts.result=query,category,result
    return result
end
function M.NameColor(entry)
    return entry.alt and "|cffc4a7e7" or (entry.friend or entry.friendUnknown) and "|cff66b3ff"
        or entry.guild and "|cff40ff40" or entry.recent and "|cffffb454" or "|cffffffff"
end
function M.Complete(source, text, limit, cursor, allowFullMatch, ...)
    -- Do not call the native provider: its alt suggestions can cross Forever rulesets.
    -- Keep Blizzard's dropdown/keyboard UI, populated exclusively by our filtered list.
    if rosterLocked() then return {} end
    local query=clean(text)
    if not query then return {} end
    query=query:lower()
    local contacts=visibleContacts()
    local result={}
    for _,key in ipairs(contacts.keys) do
        if #result>=limit then break end
        if key:find(query,1,true)==1 and (allowFullMatch or key~=query) then
            local entry=contacts.entries[key]
            result[#result+1]={name=entry.name, priority=Enum.AutoCompletePriority.Friend, grinMailColor=M.NameColor(entry)}
        end
    end
    return result
end
function M.ColorAutocomplete(dropdown, results)
    if not dropdown or dropdown.parent~=SendMailNameEditBox
        or SendMailNameEditBox.autoCompleteSource~=autocompleteWrapper
        or rosterLocked() then return end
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
    local roles={}
    if entry.alt then roles[#roles+1]="Alt" end
    if entry.friend then roles[#roles+1]="Friend"
    elseif entry.friendUnknown then roles[#roles+1]="Friend (ruleset unknown)" end
    if entry.guild then roles[#roles+1]=entry.otherGuild and "Alt's guild (last known roster)" or "Current guild" end
    if entry.recent then roles[#roles+1]="Recent mail recipient" end
    if entry.saved then roles[#roles+1]="Favorite" end
    return table.concat(roles," · ")
end
function M.Select(name)
    if not usable() then return end
    name = clean(name)
    if not name or M.BlockReason(name) then return end
    local selfName=M.PlayerName()
    if selfName and name:lower()==selfName:lower() then return end
    local entry=M.Entries()[name:lower()]
    if not entry then return end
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
local tabSource={Friends="friends",Guild="guild",Alts="alts",Recent="recent"}
local classTokens={Warrior="WARRIOR",Paladin="PALADIN",Hunter="HUNTER",Rogue="ROGUE",Priest="PRIEST",
    Shaman="SHAMAN",Mage="MAGE",Warlock="WARLOCK",Druid="DRUID"}
for _,names in ipairs({LOCALIZED_CLASS_NAMES_FEMALE or {},LOCALIZED_CLASS_NAMES_MALE or {}}) do
    for token,label in pairs(names) do classTokens[label]=token end
end
local function layout()
    local width=(SendMailFrame:GetWidth() or 338)+24
    local height=SendMailFrame:GetHeight() or 424
    if panel:GetWidth()==width and panel:GetHeight()==height then return end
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
end
local function refreshRecipient(store)
    if not panel:IsShown() then return end
    local recipient=clean(SendMailNameEditBox:GetText())
    panel.recipient:SetWidth(panel:GetWidth()-(lastHidden and 92 or 32))
    panel.recipient:SetText(lastHidden and ("Hidden: "..lastHidden) or recipient and ("Recipient: |cffffd36b"..recipient.."|r") or "Choose a contact or enter a name in To")
    if lastHidden then panel.undo:Show() else panel.undo:Hide() end
    for _,b in ipairs(panel.actions) do
        if recipient then b:Enable(); b:SetAlpha(1) else b:Disable(); b:SetAlpha(0.45) end
    end
    local cached=recipient and (store or M.Store())[recipient:lower()]
    if not (cached and cached.recent) then panel.actions[2]:Disable(); panel.actions[2]:SetAlpha(0.45) end
end
local function refresh(entries)
    if not panel or not panel:IsShown() then return end
    layout()
    if not entries then
        entries=M.List(search:GetText(),activeTab)
        local found=false
        for _,entry in ipairs(entries) do if entry.name==selectedName then found=true; break end end
        if not found then selectedName=entries[1] and entries[1].name or nil end
    end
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
    if panel.rowWidth~=rowWidth then
        panel.rowWidth=rowWidth
        for _,row in ipairs(panel.rows) do
            row:SetWidth(rowWidth)
            row.text:SetWidth(rowWidth-82); row.detail:SetWidth(rowWidth-82)
        end
    end
    for i,row in ipairs(panel.rows) do
        local entry=i<=panel.visibleRows and entries[offset+i] or nil
        row.entry=entry
        if entry then
            local color=M.NameColor(entry)
            row.text:SetText(color..entry.name.."|r")
            row.detail:SetText(entry.reason or entry.class or "Class unknown")
            if entry.name==selectedName then row.selection:Show() else row.selection:Hide() end
            local token=classTokens[entry.class]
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
    if panel.displayedTab~=activeTab then
        panel.displayedTab=activeTab
        for name,tab in pairs(panel.tabs) do
            if name==activeTab then tab:Disable() else tab:Enable() end
            tab:SetBackdropColor(name==activeTab and 0.28 or 0.10,name==activeTab and 0.21 or 0.09,0.07,1)
            tab:SetBackdropBorderColor(name==activeTab and 1 or 0.45,name==activeTab and 0.72 or 0.36,0.22,1)
        end
    end
    local last=math.min(offset+panel.visibleRows,#entries)
    panel.count:SetText(#entries>0 and ((offset+1).."–"..last.." / "..#entries) or "0 contacts")
    refreshRecipient(activeTab~="Blocked" and directory and directory.store)
    local hidden=tabSource[activeTab] and not M.SourceEnabled(tabSource[activeTab])
    panel.empty:SetText(hidden and "This source is hidden on this character.\nOpen Sources to show it again."
        or clean(search:GetText()) and "No search matches.\nTry another name or class, or clear the search."
        or activeTab=="Guild" and "No guildmates to show.\nGrinMail uses your current guild roster by default."
        or activeTab=="Alts" and "No matching alts learned yet.\nLog into your other characters with GrinMail enabled."
        or activeTab=="Blocked" and "No hidden contacts.\nRight-click a contact to hide it."
        or activeTab=="Favorites" and "No favorites yet.\nClick a star beside a contact to pin it."
        or activeTab=="Recent" and "No recent recipients.\nSuccessful mail sends appear here."
        or "No eligible contacts yet.\nFriends are learned as their character information becomes available.")
    if #entries==0 then panel.empty:Show() else panel.empty:Hide() end
    if search:GetText()=="" then panel.placeholder:Show() else panel.placeholder:Hide() end
end
local function updateSources()
    for key,toggle in pairs(panel.sourceButtons) do
        local available=key~="otherGuilds" or M.SourceEnabled("guild")
        local on=available and M.SourceEnabled(key)
        toggle:SetText(on and "|cffffd36bOn|r" or "Off")
        toggle:SetBackdropColor(on and 0.28 or 0.10,on and 0.21 or 0.09,0.07,1)
        if available then toggle:Enable() else toggle:Disable() end
        toggle:SetAlpha(available and 1 or 0.4)
        toggle.label:SetAlpha(available and 1 or 0.4)
    end
end
function M.SetSource(key,enabled)
    if sourceDefaults[key]==nil then return end
    local options=sourceOptions(UnitGUID and clean(UnitGUID("player")))
    options[key]=not not enabled
    directory=nil; offset=0; selectedName=nil
    dismissSuggestions()
    if panel and panel.sources:IsShown() then updateSources() end
    refresh()
end
local function installSources()
    local pane=CreateFrame("Frame",nil,panel,"BackdropTemplate")
    panel.sources=pane
    pane:SetPoint("TOPLEFT",10,-40); pane:SetPoint("BOTTOMRIGHT",-10,10)
    pane:SetFrameLevel(panel:GetFrameLevel()+10)
    pane:EnableMouse(true); pane:EnableMouseWheel(true)
    pane:SetScript("OnMouseWheel",function() end)
    pane:SetBackdrop({bgFile="Interface/Buttons/WHITE8X8",edgeFile="Interface/Tooltips/UI-Tooltip-Border",edgeSize=10})
    pane:SetBackdropColor(0.055,0.044,0.03,1); pane:SetBackdropBorderColor(0.55,0.44,0.24,1)
    local function label(font,text,x,y)
        local line=pane:CreateFontString(nil,"OVERLAY",font)
        line:SetPoint("TOPLEFT",x,y); line:SetText(text)
        return line
    end
    label("GameFontNormal","Choose who appears",14,-16)
    label("GameFontHighlightSmall","For this character's contacts and autocomplete",14,-37)
    panel.sourceButtons={}
    for i,choice in ipairs({
        {"friends","|cff66b3ffFriends|r"},
        {"guild","|cff40ff40Guildmates|r"},
        {"otherGuilds","Include alts' other guilds"},
        {"alts","|cffc4a7e7Alts|r"},
        {"recent","|cffffb454Recent mail recipients|r"},
    }) do
        local key,y=choice[1],-59-(i-1)*35
        local toggle=button(pane,"",52,0,0,function() M.SetSource(key,not M.SourceEnabled(key)) end)
        toggle:ClearAllPoints(); toggle:SetPoint("TOPRIGHT",-14,y)
        toggle.label=label("GameFontHighlight",choice[2],key=="otherGuilds" and 30 or 14,y-5)
        panel.sourceButtons[key]=toggle
    end
    local detail=label("GameFontHighlightSmall","Other guilds use the last roster seen on each alt.\nHiding a source keeps your history and manual favorites.",14,-245)
    detail:SetPoint("TOPRIGHT",-14,-245); detail:SetJustifyH("LEFT"); detail:SetSpacing(3)
    -- Keep the live count up to date behind the page title during roster changes.
    local heading=panel:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    heading:SetPoint("TOPRIGHT",-38,-18); heading:SetText("Sources"); heading:Hide()
    panel.sourcesTitle=heading
    local backText="Back to contacts"
    local function showContacts()
        pane:Hide(); heading:Hide(); panel.count:Show()
        panel.sourcesButton:SetText("Sources"); panel.sourcesButton:SetWidth(62)
        panel.sourcesButton:SetBackdropBorderColor(0.45,0.36,0.22,0.8)
    end
    local function goBack()
        showContacts()
        search:SetFocus()
    end
    panel.sourcesBack=button(pane,backText,128,0,0,goBack)
    panel.sourcesBack:ClearAllPoints(); panel.sourcesBack:SetPoint("BOTTOM",0,14)
    panel.sourcesButton=button(panel,"Sources",62,158,-12,function()
        if pane:IsShown() then goBack(); return end
        search:ClearFocus(); updateSources()
        panel.count:Hide(); heading:Show()
        panel.sourcesButton:SetWidth(110); panel.sourcesButton:SetText(backText)
        panel.sourcesButton:SetBackdropBorderColor(1,0.72,0.22,1)
        pane:Show()
    end)
    panel:HookScript("OnHide",function()
        if pane:IsShown() then showContacts() end
    end)
    pane:Hide()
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
    refresh(entries)
end
function M.HideContact(name)
    name=clean(name); if not name then return end
    M.SetBlocked(name,true); lastHidden=name; refresh()
end
function M.UndoHide()
    if lastHidden then M.SetBlocked(lastHidden,false); lastHidden=nil; refresh() end
end
local function cancelRosterRefresh()
    rosterGeneration=rosterGeneration+1
    if rosterTimer then rosterTimer:Cancel(); rosterTimer=nil end
end
local function flushRoster()
    cancelRosterRefresh()
    if rosterLocked() then return end
    local sources=rosterSources
    rosterSources={}
    M.Collect(not sources.all and sources or nil,sources.login)
    if mailboxOpen then refresh() end
end
function M.Toggle()
    if not usable() then P.Say("Open the mailbox's Send Mail tab outside combat first."); return end
    if not installed then return end
    if panel:IsShown() then panel:Hide(); return end
    -- MAIL_SHOW already collected the roster. Only flush changes since then.
    if next(rosterSources) then flushRoster() end
    offset=0
    selectedName=nil
    search:SetText("")
    panel:Show()
    refresh()
    search:SetFocus()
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
        for _,line in ipairs({"Lavender names are alts, blue are friends, green are guildmates and amber are recent mail recipients.",
            "Choose Sources to filter this character's list. Click Back to contacts to return. Changes save automatically.",
            "Friends, favorites and mail history are shared within the same account, region, ruleset and faction.",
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
            else
                M.Select(self.entry.name)
                refresh()
            end
        end)
        row:SetScript("OnEnter",function(self)
            GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
            GameTooltip:SetText(self.entry and self.entry.name or "Contact")
            if self.entry and activeTab~="Blocked" then GameTooltip:AddLine(M.Tag(self.entry),1,0.83,0.45,true) end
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
    installSources()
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
    SendMailNameEditBox:HookScript("OnTextChanged",function() refreshRecipient() end)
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
local function scheduleRosterRefresh(source)
    if source then rosterSources[source]=true end
    if rosterTimer or not next(rosterSources) or InCombatLockdown() then return end
    if C_Timer and C_Timer.NewTimer then
        local generation=rosterGeneration
        rosterTimer=C_Timer.NewTimer(mailboxOpen and 1 or 30,function()
            if generation~=rosterGeneration then return end
            rosterTimer=nil
            flushRoster()
        end)
    elseif mailboxOpen then
        flushRoster()
    end
end
for _, event in ipairs({"IGNORELIST_UPDATE","MAIL_SHOW","MAIL_CLOSED","MAIL_SEND_SUCCESS","MAIL_FAILED",
    "PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","PLAYER_LOGIN","PLAYER_ENTERING_WORLD","BN_FRIEND_INFO_CHANGED",
    "BN_FRIEND_ACCOUNT_ONLINE","FRIENDLIST_UPDATE","GUILD_ROSTER_UPDATE","PLAYER_GUILD_UPDATE","INITIAL_CLUBS_LOADED",
    "CLUB_ADDED","CLUB_REMOVED","CLUB_MEMBER_ADDED","CLUB_MEMBER_UPDATED","CLUB_MEMBER_REMOVED","CLUB_MEMBERS_UPDATED"}) do
    frame:RegisterEvent(event)
end
frame:SetScript("OnEvent",function(_,event,unitOrClub)
    if event=="PLAYER_LOGIN" then
        activeTab="All"; offset=0; selectedName=nil
        checkedBook=nil
        temporary={}; sessionOptions={}; currentGuild=nil
        directory=nil
        rosterSources.all=true
        rosterSources.login=true
        flushRoster()
        return
    end
    if event=="MAIL_SHOW" then
        mailboxOpen=true
        install(); installAutocomplete()
        rosterSources.all=true
        flushRoster()
        requestRoster()
    elseif event=="MAIL_SEND_SUCCESS" then
        if pending then
            M.Remember(pending,"recent")
            pending=nil
            refresh()
        end
    elseif event=="MAIL_CLOSED" then
        pending=nil; mailboxOpen=false; cancelRosterRefresh()
        directory=nil
        if panel then panel:Hide() end
        scheduleRosterRefresh()
    elseif event=="MAIL_FAILED" then pending=nil
    elseif event=="PLAYER_REGEN_DISABLED" then
        cancelRosterRefresh(); if panel then panel:Hide() end
    elseif event=="PLAYER_REGEN_ENABLED" then
        scheduleRosterRefresh()
    elseif event=="PLAYER_ENTERING_WORLD" then
        -- Login can precede realm/ruleset availability. Retry a changed
        -- identity, but ordinary loading screens need no new roster scan.
        M.CacheAlt()
        if lastRosterScope~=M.Scope() or lastRosterRuleset~=currentRuleset() or lastRosterRegion~=region() then
            scheduleRosterRefresh("all")
        else
            scheduleRosterRefresh()
        end
    elseif event=="BN_FRIEND_INFO_CHANGED" or event=="BN_FRIEND_ACCOUNT_ONLINE" then scheduleRosterRefresh("battle")
    elseif event=="FRIENDLIST_UPDATE" then scheduleRosterRefresh("friend")
    elseif event=="IGNORELIST_UPDATE" then scheduleRosterRefresh("ignore")
    elseif event=="PLAYER_GUILD_UPDATE" or event=="CLUB_MEMBER_REMOVED" or event=="CLUB_REMOVED" then
        local value=P.Plain(unitOrClub)
        if event=="PLAYER_GUILD_UPDATE" then
            if value and value~="player" then return end
        elseif currentGuild and currentGuild.id and value and tostring(value)~=currentGuild.id then return end
        -- Stop suggesting a departed member immediately, even if the roster
        -- refresh must wait for combat to end. Rebuild once per event burst.
        if currentGuild then
            local lists=P.DB().guildRosters
            local rosters=lists and lists[currentGuild.group]
            if rosters and currentGuild.id and event~="PLAYER_GUILD_UPDATE" then rosters[currentGuild.id]=nil end
            if next(currentGuild.rows) then
                currentGuild.rows={}
                directory=nil; selectedName=nil
                dismissSuggestions()
                if mailboxOpen and not rosterLocked() then refresh() end
            end
        end
        scheduleRosterRefresh("guild")
    else scheduleRosterRefresh("guild") end
end)
