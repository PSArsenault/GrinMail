"""Offline mailbox checks. Does not load or operate a game client."""
from pathlib import Path
import sys
ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT.parent / 'test-runtime'))
from lupa.lua51 import LuaRuntime
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute('''
db={} realm="PvP" faction="Horde" combat=false hooks={} frames={}
P={isForever=true, Plain=function(v) return v end, DB=function() return db end, Say=function() end}
function GetRealmName() return realm end
function UnitFactionGroup() return faction end
function GetServerTime() return 100 end
function InCombatLockdown() return combat end
function CreateFrame(kind,name,parent)
 local w={scripts={},shown=true,text=""}
 if name then frames[name]=w end
 local methods={SetScript=function(s,k,v) s.scripts[k]=v end,
 SetSize=function(s,w,h) s.width=w; s.height=h end,
 SetWidth=function(s,w) s.width=w end, GetWidth=function(s) return rawget(s,"width") end,
 GetHeight=function(s) return rawget(s,"height") end,
 GetFrameLevel=function() return 1 end,
 SetMinMaxValues=function(s,lo,hi) s.min=lo; s.max=hi end,
 SetValue=function(s,v) s.value=v; if s.scripts.OnValueChanged then s.scripts.OnValueChanged(s,v) end end,
 Disable=function(s) s.disabled=true end, Enable=function(s) s.disabled=false end,
 HookScript=function(s,k,v) s.scripts[k]=v end,
 SetText=function(s,v) s.text=v if s.scripts.OnTextChanged then s.scripts.OnTextChanged(s) end end,
 GetText=function(s) return s.text end, IsShown=function(s) return s.shown end,
 SetFocus=function(s) s.focused=true end, ClearFocus=function(s) s.focused=false end,
 Show=function(s) s.shown=true end, Hide=function(s)
    if not s.shown then return end
    s.shown=false
    if s.scripts.OnHide then s.scripts.OnHide(s) end
 end,
 CreateFontString=function() return CreateFrame() end,
 CreateTexture=function() return CreateFrame() end}
 return setmetatable(w,{__index=function(s,k) return methods[k] or function() end end})
end
function hooksecurefunc(name,fn) hooks[name]=fn end
function SendMail() error("must never send") end
function SendMailFrame_SendMail() error("must never invoke send path") end
SendMailFrame=CreateFrame(); SendMailNameEditBox=CreateFrame(); SendMailSubjectEditBox=CreateFrame()
C_FriendList={GetNumFriends=function() return 1 end,GetFriendInfoByIndex=function() return {name="Friend Surname"} end}
function IsInGuild() return true end
function GetNumGuildMembers() return 1 end
function GetGuildRosterInfo() return "Guild Surname" end
WOW_PROJECT_ID=99
function BNGetNumFriends() return 2 end
C_BattleNet={GetFriendNumGameAccounts=function() return 1 end,GetFriendGameAccountInfo=function(i)
 return {isOnline=true,isInCurrentRegion=true,wowProjectID=99,realmName=i==1 and "PvP" or "PvE",factionName="Horde",characterName=i==1 and "Bnet Friend" or "Wrong Realm"}
end}
''')
lua.execute('assert(loadstring(...))("Grinikth",P)', (ROOT/'src/MailContacts.lua').read_text(encoding='utf-8'))
lua.execute('''
M=P.MailContacts
function event(e) M.Events.scripts.OnEvent(M.Events,e) end
event("MAIL_SHOW")
assert(#M.List("")==3)
assert(#M.List("surname")==2)
assert(#M.List("Wrong")==0)
M.Remember(" Friend Surname ","saved"); assert(#M.List("")==3)
assert(M.List("")[1].saved)
faction="Alliance"; assert(#M.List("")==0); faction="Horde"
M.Toggle(); M.Select("Friend Surname"); assert(SendMailNameEditBox:GetText()=="Friend Surname")
local contacts=frames.GrinMailContacts
local function checkPage(sources)
    assert(contacts.sources:IsShown()==sources and contacts.sourcesTitle:IsShown()==sources)
    assert(contacts.count:IsShown()~=sources and contacts.sourcesTitle:GetText()=="Sources")
    assert(contacts.sourcesButton:GetText()==(sources and "Back to contacts" or "Sources"))
    assert(contacts.sourcesButton:GetWidth()==(sources and 110 or 62))
end
checkPage(false)
contacts.tabs.Guild.scripts.OnClick()
contacts.search:SetText("surname")
contacts.sourcesButton.scripts.OnClick()
checkPage(true)
assert(not contacts.search.focused and contacts.sourcesBack:GetText()=="Back to contacts")
contacts.sourceButtons.guild.scripts.OnClick()
assert(#M.List("Guild Surname")==0 and contacts.sourceButtons.otherGuilds.disabled)
checkPage(true)
contacts.sourcesButton.scripts.OnClick()
checkPage(false)
assert(contacts.count:GetText()=="0 contacts" and contacts.search.focused)
assert(contacts.tabs.Guild.disabled and contacts.search:GetText()=="surname")
contacts.sourcesButton.scripts.OnClick()
contacts.sourceButtons.guild.scripts.OnClick()
assert(#M.List("Guild Surname")==1 and not contacts.sourceButtons.otherGuilds.disabled)
checkPage(true)
contacts.sourcesBack.scripts.OnClick()
checkPage(false)
assert(contacts.tabs.Guild.disabled and contacts.search:GetText()=="surname" and contacts.search.focused)
assert(contacts.rows[1].entry.name=="Guild Surname" and SendMailNameEditBox:GetText()=="Friend Surname")
contacts.sourcesButton.scripts.OnClick()
M.Toggle()
assert(not contacts:IsShown() and not contacts.search.focused)
M.Toggle()
checkPage(false)
contacts.tabs.All.scripts.OnClick()
combat=true; M.Select("Wrong Person"); assert(SendMailNameEditBox:GetText()=="Friend Surname"); combat=false
SendMailNameEditBox:SetText("New Recipient"); hooks.SendMailFrame_SendMail()
event("MAIL_FAILED"); event("MAIL_SEND_SUCCESS"); assert(#M.List("New Recipient")==0)
hooks.SendMailFrame_SendMail(); SendMailNameEditBox:SetText(""); event("MAIL_SEND_SUCCESS")
assert(#M.List("New Recipient")==1 and M.List("New Recipient")[1].recent)
SendMailNameEditBox:SetText("Cancelled Recipient"); hooks.SendMailFrame_SendMail(); event("MAIL_CLOSED"); event("MAIL_SEND_SUCCESS")
assert(#M.List("Cancelled")==0)
M.Remember("|Hbadlink", "saved"); assert(#M.List("badlink")==0)
-- Forever can return an empty realm name. IDs must isolate/cache correctly.
realm=""; function GetRealmID() return 123 end
C_BattleNet.GetFriendGameAccountInfo=function(i)
 return {isOnline=true,isInCurrentRegion=true,wowProjectID=99,realmName="Layer realm",realmID=i==1 and 123 or 456,factionName="Horde",characterName=i==1 and "ID Friend" or "Wrong ID"}
end
GetNumGuildMembers=function() return 0 end
C_Club={GetGuildClubId=function() return 10 end,GetClubMembers=function() return {1} end,
 GetMemberInfo=function() return {name="Community Guildmate"} end}
event("MAIL_SHOW"); event("CLUB_MEMBER_UPDATED")
assert(M.Scope()=="realmID:123:Horde")
assert(#M.List("ID Friend")==1 and #M.List("Wrong ID")==0)
assert(#M.List("Community Guildmate")==1)
-- Blank realm AND zero ID, as observed in the user's live Forever client.
function GetRealmID() return 0 end
function UnitGUID() return "Player-Test" end
Enum={GameRule={HardcoreRuleset=1,PvPRuleset=2,RPRuleset=3}}
C_GameRules={IsGameRuleActive=function(rule) return rule==2 end}
local cases={
 {"CAMWOWEU4Realm4PvP",99,"Horde",true,"Correct Ruleset"},
 {"CAMWOWEU5Realm4PvE",99,"Horde",true,"Wrong Ruleset"},
 {"CAMWOWEU4Realm4PvP",1,"Horde",true,"Wrong Project"},
 {"CAMWOWEU4Realm4PvP",99,"Alliance",true,"Wrong Faction"},
 {"CAMWOWEU4Realm4PvP",99,"Horde",false,"Wrong Region"},
 {"Unknown Realm",99,"Horde",true,"Unknown Ruleset"}}
BNGetNumFriends=function() return #cases end
C_BattleNet.GetFriendGameAccountInfo=function(i)
 local c=cases[i]
 return {isOnline=true,isInCurrentRegion=c[4],wowProjectID=c[2],realmName=c[1],factionName=c[3],characterName=c[5]}
end
M.Collect()
assert(#M.List("Correct Ruleset")==1)
assert(#M.List("Wrong")==0 and #M.List("Unknown Ruleset")==0)
assert(M.Scope()=="character:Player-Test:Horde")
M.Status()
-- Missing rule flags must not infer Normal or share contacts across characters.
Enum.GameRule.RPRuleset=nil
function UnitGUID() return "Player-Other" end
M.Collect(); assert(#M.List("Correct Ruleset")==0)
-- Actual live diagnostic shape: no realm fields, readable character names.
cases={
 {nil,99,"Horde",true,"Unverified Friend"},
 {nil,99,"Alliance",true,"Excluded Alliance"},
 {nil,1,"Horde",true,"Excluded Project"},
 {nil,99,"Horde",false,"Excluded Region"},
 {nil,99,nil,true,"Excluded Missing Faction"},
 {nil,99,"Horde",true,"|Kencoded|k"}}
M.Collect()
assert(#M.List("Unverified Friend")==0 and #M.List("Excluded")==0)
local suggestion=M.Store()["unverified friend"]
assert(suggestion.friendUnknown and not suggestion.localContact)
M.SetFavorite("Unverified Friend",true)
assert(#M.List("Unverified Friend")==0) -- favorites must not bypass ruleset filter
local notice
P.Say=function(text) notice=text end
SendMailNameEditBox:SetText("")
M.Select("Unverified Friend"); assert(SendMailNameEditBox:GetText()=="")
BNGetNumFriends=function() return 0 end
M.Collect(); assert(#M.List("Unverified Friend")==0)
M.Remember("Unverified Friend","friend"); assert(#M.List("Unverified Friend")==1)
-- Recipient autocomplete ignores native suggestions and uses filtered cached prefixes.
Enum.AutoCompletePriority={Friend=5}
M.Remember("Alice Surname","saved")
M.Remember("Alina Surname","saved")
local native={{name="Alice Surname",priority=1}}
local calls=0
local source=function(text,limit,cursor,full,include,exclude)
 calls=calls+1
 assert(include==123 and exclude==456)
 return native
end
SendMailNameEditBox.autoCompleteSource=source
function AutoComplete_UpdateResults() end
event("MAIL_SHOW")
local wrapper=SendMailNameEditBox.autoCompleteSource
assert(wrapper~=source)
event("MAIL_SHOW"); assert(SendMailNameEditBox.autoCompleteSource==wrapper)
local matches=wrapper("Ali",6,3,true,123,456)
assert(#matches==2 and matches[1].name==native[1].name and matches[2].name=="Alina Surname")
assert(#native==1 and calls==0)
assert(hooks.AutoComplete_UpdateResults==M.ColorAutocomplete)
local dismissed=0
function AutoComplete_HideIfAttachedTo(parent)
    assert(parent==SendMailNameEditBox); dismissed=dismissed+1
end
M.SetSource("guild",false)
assert(dismissed==1)
M.SetSource("guild",true)
AutoComplete_HideIfAttachedTo=nil
assert(M.NameColor({alt=true,friend=true,guild=true})=="|cffc4a7e7")
assert(M.NameColor({friend=true,guild=true})=="|cff66b3ff")
assert(M.NameColor({guild=true})=="|cff40ff40")
assert(M.NameColor({recent=true})=="|cffffb454")
AutoCompleteButton1=CreateFrame(); AutoCompleteButton2=CreateFrame()
AutoCompleteButton1.nameInfo=matches[1]
M.ColorAutocomplete({parent=SendMailNameEditBox},matches)
assert(AutoCompleteButton1:GetText()==matches[1].grinMailColor.."Alice Surname|r")
assert(AutoCompleteButton1.nameInfo.name=="Alice Surname")
AutoCompleteButton1:SetText("Chat unchanged")
M.ColorAutocomplete({parent=CreateFrame()},matches)
assert(AutoCompleteButton1:GetText()=="Chat unchanged")
AUTOCOMPLETE_MAX_BUTTONS=2
AutoCompleteButton2:SetText("...")
M.ColorAutocomplete({parent=SendMailNameEditBox},{matches[1],matches[2],matches[1]})
assert(AutoCompleteButton2:GetText()=="...")
AUTOCOMPLETE_MAX_BUTTONS=5
assert(#wrapper("Ali",1,3,true,123,456)==1)
assert(#M.Complete(nil,"Surname",6,7,true)==0)
assert(#M.Complete(nil,"Alice Surname",6,13,false)==0)
assert(#M.Complete(nil,"aLi",6,3,true)==2)
assert(#M.Complete(nil,"",6,0,true)==0)
combat=true; assert(#M.Complete(source,"Ali",6,3,true,123,456)==0); combat=false
-- Realistic rich presence, precise matching, classes and favorites.
Enum.GameRule.RPRuleset=3
assert(M.RemoteRuleset({richPresence="Forever - PvP - Orgrimmar"})=="PvP")
assert(M.RemoteRuleset({richPresence="Forever - RP-PvP - Ashenvale"})=="RPPvP")
assert(M.RemoteRuleset({richPresence="Forever - Normal - PvP Arena"})=="Normal")
assert(M.RemoteRuleset({richPresence="Retail - PvP - Orgrimmar"})==nil)
assert(M.RemoteRuleset({richPresence="Forever - Unfamiliar - PvP"})==nil)
assert(M.RemoteRuleset({realmName="PvE",richPresence="Forever - PvP - Orgrimmar"})==nil)
C_Club=nil
BNGetNumFriends=function() return 3 end
C_BattleNet.GetFriendAccountInfo=function() return {isFavorite=true} end
C_BattleNet.GetFriendGameAccountInfo=function(i)
 return {isOnline=true,isInCurrentRegion=true,wowProjectID=99,factionName="Horde",
 characterName="Status Friend "..i,className="Mage",richPresence=i==1 and "Forever - PvP - Orgrimmar" or i==2 and "Forever - Normal - Orgrimmar" or "Forever"}
end
M.Collect()
assert(#M.List("Status Friend")==1)
local known=M.List("Status Friend")[1]
assert(known.saved and known.class=="Mage" and known.ruleset=="PvP")
assert(#M.List("Status Friend","Favorites")==1)
M.SetFavorite(known.name,false);M.Collect();assert(not known.saved)
M.SetFavorite(known.name,true);assert(M.List("Status Friend")[1].saved)
assert(#M.Complete(nil,"Status Friend 2",6,15,true)==0)
local filtered=M.Complete(function() return {{name="Status Friend 2",priority=1}} end,"Status",6,6,true); assert(#filtered==1 and filtered[1].name=="Status Friend 1")
-- UI tabs, scroll extent, last row, and favorite-row reordering.
for i=1,30 do M.Remember(string.format("Scroll %02d",i),"friend",{class="Priest"}) end
M.Toggle()
local view=frames.GrinMailContacts
view.tabs.Friends.scripts.OnClick()
assert(view.tabs.Friends.disabled)
-- Locate search via the shared UI's mock frame list is unnecessary: tabs already filter.
assert(view.scroll.max>=22)
assert(view.scroll:IsShown() and view.scroll:GetWidth()==16)
assert(view.rows[1]:GetWidth()==view:GetWidth()-60)
assert(view.rows[1].text:GetWidth()+82==view.rows[1]:GetWidth())
view.scroll:SetValue(view.scroll.max)
assert(view.rows[view.visibleRows].entry~=nil)
local last=view.rows[view.visibleRows].entry.name
view.rows[view.visibleRows].favorite.scripts.OnClick()
assert(M.Store()[last:lower()].saved)
view.tabs.Favorites.scripts.OnClick()
assert(#M.List("","Favorites")>0)
view.tabs.Guild.scripts.OnClick()
assert(view.tabs.Guild.disabled and view.scroll.value==0)
assert(not view.scroll:IsShown())
assert(view.rows[1]:GetWidth()==view:GetWidth()-28)
assert(#M.List("Status Friend","Guild")==0)
C_Club=C_Club or {}; combat=true; C_Club.GetClubMembers=function() error("must not inspect restricted roster") end
M.Collect(); combat=false
''')
lua.execute('''
-- Account-wide alts survive scope changes, excluding self and other factions/regions/rulesets.
C_Club=nil
function GetCurrentRegion() return 1 end
local playerName,playerGuid="First Alt","Player-Alt1"
function UnitName() return playerName end
function UnitGUID() return playerGuid end
function UnitClass() return "Priest","PRIEST" end
event("PLAYER_LOGIN")
assert(db.alts[playerGuid].class=="Priest" and #M.List("First Alt","Alts")==0)
playerName="Second Alt"; playerGuid="Player-Alt2"; event("PLAYER_LOGIN")
assert(#M.List("First Alt","Alts")==1 and #M.List("Second Alt","Alts")==0)
assert(#M.Complete(nil,"First",6,5,true)==1)
M.SetFavorite("First Alt",true); assert(M.List("First Alt","Favorites")[1].saved)
faction="Alliance"; assert(#M.List("First Alt","Alts")==0); faction="Horde"
GetCurrentRegion=function() return 2 end; assert(#M.List("First Alt","Alts")==0)
GetCurrentRegion=function() return 1 end
C_GameRules.IsGameRuleActive=function() return false end; assert(#M.List("First Alt","Alts")==0)
C_GameRules.IsGameRuleActive=function(rule) return rule==2 end
-- Block precedence over alt/favorite/history and native suggestions, including uncached names.
M.Remember("First Alt","recent")
M.SetBlocked("First Alt",true)
for _,category in ipairs({"All","Alts","Favorites","Recent"}) do assert(#M.List("First Alt",category)==0) end
assert(#M.List("First Alt","Blocked")==1)
local nativeBlocked=function() return {{name="First Alt"}} end
assert(#M.Complete(nativeBlocked,"First",6,5,true)==0)
combat=true; assert(#M.Complete(nativeBlocked,"First",6,5,true)==0); combat=false
SendMailNameEditBox:SetText("unchanged"); M.Select("First Alt"); assert(SendMailNameEditBox:GetText()=="unchanged")
M.SetBlocked("First Alt",false); assert(M.List("First Alt","Favorites")[1].recent)
M.SetBlocked("Uncached Name",true)
assert(#M.Complete(function() return {{name="Uncached Name"}} end,"Un",6,2,true)==0)
-- Social ignore updates take priority and cannot be undone by a manual unblock.
C_FriendList.GetNumIgnores=function() return 1 end
C_FriendList.GetIgnoreName=function() return "First Alt" end
event("IGNORELIST_UPDATE")
assert(M.BlockReason("first alt")=="Social ignore" and #M.List("First Alt")==0)
M.SetBlocked("First Alt",false); assert(#M.List("First Alt")==0)
view=frames.GrinMailContacts; view.tabs.Blocked.scripts.OnClick()
assert(view.tabs.Blocked.disabled and #M.List("","Blocked")==2)
C_FriendList.GetNumIgnores=function() return 0 end; event("IGNORELIST_UPDATE")
assert(#M.List("First Alt","Alts")==1)
view.tabs.Alts.scripts.OnClick(); assert(view.rows[1].entry.name=="First Alt")
view.rows[1].scripts.OnClick(view.rows[1],"RightButton")
assert(#M.List("","Alts")==0)
view.tabs.Blocked.scripts.OnClick(); view.rows[1].favorite.scripts.OnClick()
assert(#M.List("First Alt","Alts")==1)
''')
lua.execute('''
-- Navigation crosses the visible boundary; Enter selects only, never sends.
view=frames.GrinMailContacts
view.tabs.All.scripts.OnClick()
for i=1,15 do M.Remember(string.format("Keyboard %02d",i),"friend") end
view.search:SetText("Keyboard")
assert(view.visibleRows==7)
for i=1,8 do view.search.scripts.OnArrowPressed(view.search,"DOWN") end
assert(view.scroll.value==2)
view.search.scripts.OnEnterPressed()
assert(SendMailNameEditBox:GetText()=="Keyboard 09")
view:Show(); M.Select("Keyboard 10")
assert(view:IsShown() and SendMailNameEditBox:GetText()=="Keyboard 10")
assert(rawget(view,"more")==nil and rawget(view,"moreMenu")==nil)
for _,name in ipairs({"All","Favorites","Friends","Guild","Alts","Recent","Blocked"}) do
 assert(view.tabs[name]:IsShown())
end
view.tabs.Recent.scripts.OnClick(); assert(view.tabs.Recent.disabled)
view.tabs.All.scripts.OnClick(); view.search:SetText("Keyboard")
M.HideContact("Keyboard 01")
assert(#M.List("Keyboard 01")==0 and view.undo:IsShown())
view.undo.scripts.OnClick()
assert(#M.List("Keyboard 01")==1 and not view.undo:IsShown())
''')
lua.execute('''
-- Unblocking through the Blocked row clears the same hide notification.
M.HideContact("Keyboard 01")
view.tabs.Blocked.scripts.OnClick(); view.search:SetText("Keyboard 01")
assert(view.undo:IsShown() and view.rows[1].entry.name=="Keyboard 01")
view.rows[1].favorite.scripts.OnClick()
assert(not view.undo:IsShown() and #M.List("Keyboard 01")==1)
-- Tabs persist within a session, but login ignores old saved preferences.
view.tabs.Favorites.scripts.OnClick(); view:Hide(); M.Toggle()
assert(view.tabs.Favorites.disabled)
db.mailTabs={[M.Scope()]="Blocked"}
event("PLAYER_LOGIN"); view:Hide(); M.Toggle()
assert(view.tabs.All.disabled)
-- Clearing history retains favorites and social flags; history-only entries disappear.
M.Remember("History Favorite","friend"); M.Remember("History Favorite","recent")
M.SetFavorite("History Favorite",true); M.ClearHistory("History Favorite")
assert(M.Store()["history favorite"].saved and M.Store()["history favorite"].friend)
assert(not M.Store()["history favorite"].recent and not M.Store()["history favorite"].sent)
M.Remember("History Only","recent"); M.ClearHistory("History Only"); assert(not M.Store()["history only"])
-- Roster refreshes must not rewrite last-login timestamps.
local now=200; GetServerTime=function() return now end
M.CacheAlt(true)
local guid=UnitGUID("player"); assert(db.alts[guid].lastLogin==200)
now=300; M.Collect(); assert(db.alts[guid].lastLogin==200)
M.CacheAlt(true); assert(db.alts[guid].lastLogin==300)
assert(#M.List("First Alt","Alts")==1)
M.RemoveAlt("First Alt"); assert(#M.List("First Alt","Alts")==0)
-- Search-empty messaging has priority over a category-empty explanation.
view.tabs.Alts.scripts.OnClick(); view.search:SetText("No Such Alt")
assert(view.empty.text:find("No search matches",1,true))
view.search:SetText(""); assert(view.empty.text:find("No matching alts learned",1,true))
''')
lua.execute('''
-- Forever surnames are the second return value, not a realm suffix.
Constants={CharacterNameSeparatorConsts={CHARACTERNAME_SURNAME_SEPARATOR=" "}}
UnitNameUnmodified=function() return "Grin","Bank" end
M.CacheAlt(true)
local id=UnitGUID("player")
assert(db.alts[id].name=="Grin Bank" and db.alts[id].nameFormat==2)
UnitNameUnmodified=function() return "Grin","Other" end
UnitGUID=function() return "Player-SurnameOther" end
M.CacheAlt(true)
assert(#M.List("Grin Bank","Alts")==1)
assert(M.List("Grin Bank","Alts")[1].name=="Grin Bank")
db.alts.legacy={name="Incomplete",guid="legacy",region=1,ruleset="PvP",faction="Horde",alt=true}
assert(#M.List("Incomplete","Alts")==0)
local provider=function() return {{name="Grin Bank"},{name="Unknown Person"}} end
local own=M.Complete(provider,"Gr",6,2,true)
assert(#own==1 and own[1].name=="Grin Bank")
C_GameRules.IsGameRuleActive=function() return false end
local results=M.Complete(provider,"Gr",6,2,true)
assert(#results==0)
combat=true; assert(#M.Complete(provider,"Gr",6,2,true)==0); combat=false
db.alts.normal={name="Grin Bank",guid="normal",region=1,ruleset="Normal",faction="Horde",nameFormat=2,alt=true}
assert(M.KnownAltAllowed("Grin Bank"))
db.alts.normal.faction="Alliance"; assert(not M.KnownAltAllowed("Grin Bank"))
db.alts.normal.faction="Horde"; db.alts.normal.region=2; assert(not M.KnownAltAllowed("Grin Bank"))
assert(#M.Complete(function() error("Native provider must never run") end,"Gr",6,2,true)==0)
''')
lua.execute('''
-- Event storms allocate one timer; background scans still learn recently online contacts.
event("MAIL_CLOSED")
local realCollect=M.Collect
local scans=0; M.Collect=function() scans=scans+1 end
for i=1,1000 do event("BN_FRIEND_INFO_CHANGED"); event("GUILD_ROSTER_UPDATE") end
assert(scans==0)
local timers={}
C_Timer={NewTimer=function(delay,callback)
 local t={delay=delay,callback=callback,Cancel=function(self) self.cancelled=true end}
 timers[#timers+1]=t; return t
end}
event("MAIL_SHOW"); assert(scans==1)
for i=1,1000 do event("BN_FRIEND_INFO_CHANGED") end
assert(#timers==1 and scans==1)
timers[1].callback(); assert(scans==2)
event("GUILD_ROSTER_UPDATE"); assert(#timers==2)
event("MAIL_CLOSED"); assert(timers[2].cancelled)
timers[2].callback(); assert(scans==2)
assert(#timers==3 and timers[3].delay==30)
for i=1,2000 do event("BN_FRIEND_INFO_CHANGED") end
assert(#timers==3 and scans==2)
timers[3].callback(); assert(scans==3)
-- A new burst gets one more window; no timer reschedules itself while idle.
assert(#timers==3)
event("GUILD_ROSTER_UPDATE"); assert(#timers==4)
combat=true; event("PLAYER_REGEN_DISABLED"); assert(timers[4].cancelled)
event("BN_FRIEND_INFO_CHANGED"); assert(#timers==4)
combat=false; event("PLAYER_REGEN_ENABLED"); assert(#timers==5)
event("MAIL_SHOW"); assert(scans==4 and timers[5].cancelled)
timers[5].callback(); assert(scans==4)
M.Collect=realCollect
''')
lua.execute('''
local oldName=UnitNameUnmodified
UnitNameUnmodified=function() return "Selftest","Current" end
for _,source in ipairs({"guild","friend","recent","saved"}) do M.Remember("Selftest Current",source) end
M.Remember("Selftest Other","friend")
for _,category in ipairs({"All","Friends","Guild","Recent","Favorites","Alts"}) do
 assert(#M.List("Selftest Current",category)==0)
end
local results=M.Complete(nil,"Selftest",10,8,true)
assert(#results==1 and results[1].name=="Selftest Other")
SendMailNameEditBox:SetText("Keep Recipient")
M.Select("selftest current"); assert(SendMailNameEditBox:GetText()=="Keep Recipient")
-- Switching characters must make the previous character eligible again.
UnitNameUnmodified=function() return "Selftest","Other" end
assert(#M.List("Selftest Current")==1 and #M.List("Selftest Other")==0)
UnitNameUnmodified=oldName
''')
lua.execute('''
-- A previously built list must immediately reflect recipient and identity changes.
event("MAIL_CLOSED")
db={}
realm="PvP"; faction="Horde"
C_GameRules.IsGameRuleActive=function(rule) return rule==2 end
local rule="PvP"
local accountReads=0
BNGetNumFriends=function() return 2 end
C_BattleNet.GetFriendNumGameAccounts=function(i) return i end
C_BattleNet.GetFriendAccountInfo=function()
 accountReads=accountReads+1
 return {isFavorite=false}
end
C_BattleNet.GetFriendGameAccountInfo=function(i,j)
 return {isOnline=true,wowProjectID=i==1 and 1 or 99,isInCurrentRegion=true,factionName="Horde",
         characterName="Cached Friend "..j,realmName=rule}
end
M.Collect({battle=true})
assert(accountReads==1 and #M.List("Cached Friend")==2)
assert(#M.Complete(nil,"Cached",6,6,true)==2)
rule="Normal"; M.Collect({battle=true})
assert(#M.List("Cached Friend")==0 and #M.Complete(nil,"Cached",6,6,true)==0)
rule="PvP"; M.Collect({battle=true})
assert(#M.Complete(nil,"Cached",6,6,true)==2)
local guildClass="Mage"
GetNumGuildMembers=function() return 1 end
GetGuildRosterInfo=function() return "Cached Guild",nil,nil,nil,guildClass end
M.Collect({guild=true})
assert(#M.List("Mage","Guild")==1)
guildClass="Warrior"; M.Collect({guild=true})
assert(#M.List("Mage","Guild")==0)
M.Remember("Cached Guild","recent")
assert(M.Complete(nil,"Cached",1,6,true)[1].name=="Cached Guild")
M.SetFavorite("Cached Friend 2",true)
assert(M.Complete(nil,"Cached",1,6,true)[1].name=="Cached Friend 2")
M.SetBlocked("Cached Friend 2",true)
assert(M.Complete(nil,"Cached",1,6,true)[1].name=="Cached Guild")
M.ClearHistory("Cached Guild")
assert(M.Complete(nil,"Cached",1,6,true)[1].name=="Cached Friend 1")
M.SetBlocked("Cached Friend 2",false)
assert(M.Complete(nil,"Cached",1,6,true)[1].name=="Cached Friend 2")
-- Imported keys can differ in case. They must not duplicate or bypass hidden names.
M.Store()["Cached Guild"]={name="Cached Guild",guild=true}
M.SetBlocked("Cached Guild",true)
assert(#M.Complete(nil,"Cached Guild",6,12,true)==0)
M.SetBlocked("Cached Guild",false)
assert(#M.Complete(nil,"Cached Guild",6,12,true)==1)
M.SetFavorite("Cached Guild",true)
assert(#M.List("Cached Guild","Favorites")==1)
M.Store()["Old Alias"]={name="Cached Friend 1",friend=true}
rule="Normal"; M.Collect({battle=true})
assert(#M.List("Cached Friend 1")==0 and #M.Complete(nil,"Cached Friend 1",6,15,true)==0)
rule="PvP"; M.Collect({battle=true})
assert(#M.List("Cached Friend 1")==1)
-- A matching alt wins over an out-of-scope namesake, regardless of iteration order.
db.alts={
 good={name="Shared Alt",guid="good",region=1,ruleset="PvP",faction="Horde",nameFormat=2,alt=true},
 other={name="Shared Alt",guid="other",region=2,ruleset="PvP",faction="Horde",nameFormat=2,alt=true}}
M.Remember("Shared Alt","recent")
assert(#M.List("Shared Alt","Alts")==1)
M.RemoveAlt("Shared Alt")
assert(#M.List("Shared Alt")==0 and #M.Complete(nil,"Shared",6,6,true)==0)
GetCurrentRegion=function() return 2 end
assert(#M.Complete(nil,"Shared",6,6,true)==1)
GetCurrentRegion=function() return 1 end
assert(#M.Complete(nil,"Shared",6,6,true)==0)
''')
lua.execute('''
-- No duplicate scan on zoning, no dropped roster work across chat or combat restrictions.
local timers={}
C_Timer.NewTimer=function(delay,callback)
 local timer={delay=delay,callback=callback,Cancel=function(self) self.cancelled=true end}
 timers[#timers+1]=timer
 return timer
end
local scans={}
local collect=M.Collect
M.Collect=function(sources,...)
 scans[#scans+1]=sources or {all=true}
 return collect(sources,...)
end
event("PLAYER_LOGIN")
for i=1,10 do event("PLAYER_ENTERING_WORLD") end
assert(#scans==1 and #timers==0)
realm="NewRealm"; event("PLAYER_ENTERING_WORLD")
assert(#timers==1 and timers[1].delay==30)
timers[1].callback()
assert(#scans==2 and scans[2].all)
event("GUILD_ROSTER_UPDATE")
combat=true; event("PLAYER_REGEN_DISABLED"); event("BN_FRIEND_INFO_CHANGED")
combat=false; event("PLAYER_REGEN_ENABLED")
timers[2].callback(); assert(#scans==2)
timers[3].callback()
assert(#scans==3 and scans[3].guild and scans[3].battle and not scans[3].all)
event("FRIENDLIST_UPDATE")
InChatMessagingLockdown=function() return true end
event("MAIL_SHOW")
assert(#scans==3 and timers[4].cancelled)
InChatMessagingLockdown=function() return false end
M.Toggle()
assert(#scans==4 and scans[4].all and view:IsShown())
event("IGNORELIST_UPDATE")
M.Toggle(); M.Toggle()
assert(#scans==5 and scans[5].ignore and not scans[5].guild and timers[5].cancelled)
timers[5].callback()
event("MAIL_CLOSED")
assert(#scans==5 and #timers==5 and not view:IsShown())
M.Collect=collect
''')
print('PASS: cached suggestions, scope and block changes, roster batching, lockdown recovery and zoning')

# Isolate character changes from the UI mocks used by benchmark_scans.py.
shared=LuaRuntime(unpack_returned_tuples=True)
shared.execute('''
local source,core=...
local rule,region,faction,realm="PvP",1,"Horde",""
local guid,name="Player-B","Second Alt"
local function alt(id,address,r,mode,side)
 return {guid=id,name=address,nameFormat=2,alt=true,region=r,ruleset=mode,faction=side}
end
local mainBook={
 ["Old Friend"]={name="Old Friend",friend=true,class="Mage",seen=50,bnet=true,ruleset="PvP",saved=true},
 ["mail buddy"]={name="Mail Buddy",friend=true,saved=true,sent=70,recent=true},
 ["old guild"]={name="Old Guild",guild=true,localContact=true},
 ["other rules"]={name="Other Rules",friend=true,bnet=true,ruleset="Normal",saved=true},
 ["no proof"]={name="No Proof",bnet=true,friendUnknown=true,sameRealm=true},
 ["hidden friend"]={name="Hidden Friend",friend=true},
 ["ignored friend"]={name="Ignored Friend",friend=true},
 ["second alt"]={name="Second Alt",guild=true},
}
local function hidden(n) return {[n:lower()]={name=n,friend=true}} end
local db={alts={
 ["Player-A"]=alt("Player-A","First Alt",1,"PvP","Horde"),
 ["Player-C"]=alt("Player-C","Normal Alt",1,"Normal","Horde"),
 ["Player-D"]=alt("Player-D","Other Side",1,"PvP","Alliance"),
 ["Player-E"]=alt("Player-E","Other Region",2,"PvP","Horde")},
 mailContacts={
 ["character:Player-A:Horde"]=mainBook,
 ["character:Player-B:Horde"]={
   ["old friend"]={name="Old Friend",guild=true,class="Rogue",seen=20,recent=true,sent=80,favoriteOverride=false},
   ["mail buddy"]={name="Mail Buddy",sent=10,seen=100,recent=true},
   ["mail only"]={name="Mail Only",recent=true,sent=90},
   ["former favorite"]={name="Former Favorite",recent=true,sent=80,saved=true}},
 ["character:Player-C:Horde"]=hidden("Normal Friend"),
 ["character:Player-D:Alliance"]=hidden("Alliance Friend"),
 ["character:Player-E:Horde"]=hidden("Remote Friend"),
 ["character:Player-F:Horde"]=hidden("Deferred Friend"),
 ["character:Player-A:Alliance"]=hidden("Mismatched Owner"),
 ["character:Unknown:Horde"]=hidden("Unknown Owner"),
 ["realmID:123:Horde"]=hidden("Other Realm"),
 ["PvP:Horde"]=hidden("Ambiguous Realm")},
 blockedContacts={["1:PvP:Horde"]={["hidden friend"]="Hidden Friend"}}}
local delayed=db.mailContacts["character:Player-F:Horde"]
delayed["old friend"]={name="Old Friend",friend=true,recent=true,sent=10,favoriteOverride=false}
delayed["Mail Only"]={name="Mail Only",recent=true,sent=10}
delayed["former favorite"]={name="Former Favorite",recent=true,sent=20,saved=true,favoriteOverride=true}
function GetRealmName() return realm end
function GetRealmID() return 0 end
function GetCurrentRegion() return region end
function UnitGUID() return guid end
function UnitName() return name end
function UnitFactionGroup() return faction end
function InCombatLockdown() return false end
function GetServerTime() return 200 end
function CreateFrame() return {RegisterEvent=function() end,SetScript=function(self,key,fn) self[key]=fn end} end
Enum={GameRule={HardcoreRuleset=1,PvPRuleset=2,RPRuleset=3},AutoCompletePriority={Friend=5}}
C_GameRules={IsGameRuleActive=function(id)
 if not rule then return nil end
 return rule=="PvP" and id==2
end}
C_FriendList={GetNumIgnores=function() return 1 end,GetIgnoreName=function() return "Ignored Friend" end}
local M
local function login()
 local p={isForever=true,Plain=function(v) return v end,DB=function() return db end,Say=function() end}
 assert(loadstring(source))("GrinMail",p)
 M=p.MailContacts
 M.Events:OnEvent("PLAYER_LOGIN")
end
local function has(address,tab)
 return #M.List(address,tab)==1 and #M.Complete(nil,address,6,#address,true)==1
end
login()
local book,scope=M.Store()
assert(scope=="1:PvP:Horde" and has("Old Friend","Friends") and not has("Old Friend","Guild"))
assert(book["old friend"].class=="Mage" and book["old friend"].sent==80 and book["old friend"].seen==50)
assert(book["old friend"].favoriteOverride==false and not book["old friend"].saved)
assert(book["mail buddy"].sent==70 and book["mail buddy"].seen==100 and has("Mail Buddy","Favorites"))
assert(not has("Old Guild") and has("Mail Only","Recent") and has("First Alt","Alts"))
for _,address in ipairs({"Other Rules","No Proof","Normal Friend","Alliance Friend","Remote Friend",
 "Deferred Friend","Mismatched Owner","Unknown Owner","Other Realm","Ambiguous Realm",
 "Hidden Friend","Ignored Friend","Second Alt"}) do
 assert(#M.List(address)==0 and #M.Complete(nil,address,6,#address,true)==0,address)
end
M.SetFavorite("Mail Buddy",false)
M.ClearHistory("Mail Buddy")
M.ClearHistory("Mail Only")
assert(has("Former Favorite","Favorites"))
M.SetFavorite("Former Favorite",false)
M.ClearHistory("Former Favorite")
assert(#M.List("Former Favorite")==0)
M.SetFavorite("Old Friend",true)
M.ClearHistory("Old Friend")
M.SetBlocked("Old Guild",true)
M.Remember("New Friend","friend",{class="Hunter"})
guid,name="Player-A","First Alt"
login()
assert(M.Store()==book and has("New Friend","Friends") and has("Second Alt","Alts"))
assert(not has("First Alt") and not has("Old Guild") and not has("Mail Only"))
assert(not book["mail buddy"].saved and not book["mail buddy"].sent and has("Mail Buddy","Friends"))
assert(mainBook["mail buddy"].saved and mainBook["mail buddy"].sent==70)
assert(db.contactImports["character:Player-F:Horde"]==nil)
M.SetBlocked("Old Guild",false)
M.SetFavorite("New Friend",true)
-- The same realm label alone is insufficient, including when switching regions.
realm="PvP"
assert(not has("Old Guild") and has("New Friend","Favorites"))
region=2
assert(has("Remote Friend") and not has("New Friend"))
region=1; faction="Alliance"
assert(has("Alliance Friend") and not has("New Friend"))
faction="Horde"; rule="Normal"
assert(has("Normal Friend") and not has("New Friend"))
rule="PvP"; realm=""; guid,name="Player-F","Late Alt"
login()
assert(has("Deferred Friend") and has("New Friend","Favorites"))
assert(has("Old Friend","Favorites") and not book["old friend"].sent and not book["old friend"].recent)
assert(not book["mail only"] and #M.List("Mail Only")==0)
assert(#M.List("Former Favorite")==0 and #M.Complete(nil,"Former Favorite",6,15,true)==0)
assert(not book["former favorite"].sent and not book["former favorite"].recent)
-- Optional Grinikth can be enabled after the first standalone migration.
local legacyKey="character:Player-A:Horde"
GrinikthDB={mailContacts={[legacyKey]={["extra contact"]={name="Extra Contact",friend=true},
 ["mail buddy"]={name="Mail Buddy",recent=true,sent=1,saved=true}}}}
GrinMailDB=db
SlashCmdList={}
function GetBuildInfo() return "","","",16001 end
local coreEnv={MailContacts=M}
assert(loadstring(core))("GrinMail",coreEnv)
coreEnv.MigrateLegacy()
assert(has("Extra Contact","Friends") and not book["mail buddy"].recent and not book["mail buddy"].saved)
assert(book["extra contact"]~=GrinikthDB.mailContacts[legacyKey]["extra contact"])
-- Identity can arrive after login. Only the matching character can promote
-- pending observations, and a missing ruleset is never treated as Normal.
rule=nil
assert(not has("New Friend"))
M.Remember("Pending Contact","recent")
M.Remember("Offline Friend","friendUnknown",{bnet=true,ruleset="PvP"})
M.Remember("Wrong Friend","friendUnknown",{bnet=true,ruleset="Normal"})
guid="Player-A"; assert(not has("Pending Contact"))
guid="Player-F"; region=2; rule="PvP"; assert(not has("Pending Contact"))
region=1; assert(has("Pending Contact","Recent"))
assert(has("Offline Friend","Friends") and #M.List("Wrong Friend")==0)
region=0; assert(not has("New Friend"))
M.Remember("Region Pending","friend")
rule="Normal"; region=1; assert(not has("Region Pending"))
rule="PvP"; assert(has("Region Pending"))
guid=nil; region=nil
M.Remember("Anonymous Session","friend")
login(); assert(not has("Anonymous Session"))
''',(ROOT/'src/MailContacts.lua').read_text(encoding='utf-8'),(ROOT/'src/Core.lua').read_text(encoding='utf-8'))
print('PASS: shared books, one-time import, offline friends, blocks, delayed identity and cross-group isolation')
lua.execute('P={isForever=false}; assert(loadstring(...))("Grinikth",P); assert(P.MailContacts==nil)', (ROOT/'src/MailContacts.lua').read_text(encoding='utf-8'))
print('PASS: contact merge/search, faction isolation, Battle.net realm filtering, manual selection, combat guard, successful-only history, failed/cancelled send, Retail gate')

source = (ROOT / "src" / "MailContacts.lua").read_text(encoding="utf-8")
LuaRuntime(unpack_returned_tuples=True).execute(r"""
local source = ...
local db, M, guid, name, guild, timers = {}, nil, nil, nil, nil, {}
local GREEN, BLUE, PURPLE, WHITE = "|cff40ff40", "|cff66b3ff", "|cffc4a7e7", "|cffffffff"
function UnitGUID() return guid end
function UnitName() return name end
function UnitFactionGroup() return "Horde" end
function GetRealmName() return "PvP" end
function GetCurrentRegion() return 1 end
function GetServerTime() return 200 end
function InCombatLockdown() return false end
function IsInGuild() return guild ~= nil end
Enum = {AutoCompletePriority={Friend=5}}
function CreateFrame()
    return {
        events={},
        RegisterEvent=function(self, event) self.events[event]=true end,
        SetScript=function(self, key, fn) self[key]=fn end,
    }
end
C_Timer={NewTimer=function(_, callback)
    local t={callback=callback, Cancel=function(self) self.cancelled=true end}
    timers[#timers+1]=t
    return t
end}
local rosters={
    [11]={"First Roster","Dual Role","Pinned Member","First Player","Charter Signer","Past Recipient"},
    [22]={"Second Roster","Second Player"},
}
local clubs={[11]="First Club", [22]="Second Club"}
function GetNumGuildMembers() return 1 end
function GetGuildRosterInfo() return "Departed Signer",nil,nil,nil,"Mage" end
C_Club={
    GetGuildClubId=function() return guild end,
    GetClubMembers=function(id)
        assert(id==guild)
        local members={719}
        for i=1,#rosters[id] do members[#members+1]=i end
        return members
    end,
    GetMemberInfo=function(id, member)
        assert(id==guild)
        if member~=719 then return {name=rosters[id][member],className="Mage"} end
        return {name=clubs[id],className="Rogue"}
    end,
}
local friends={"Single Friend","Dual Role","First Player"}
C_FriendList={
    GetNumFriends=function() return #friends end,
    GetFriendInfoByIndex=function(i) return {name=friends[i]} end,
}
WOW_PROJECT_ID=99
function BNGetNumFriends() return 1 end
C_BattleNet={
    GetFriendNumGameAccounts=function() return 1 end,
    GetFriendGameAccountInfo=function()
        return {characterName="Network Friend",isOnline=true,isInCurrentRegion=true,
                wowProjectID=99,realmName="PvP",factionName="Horde"}
    end,
}
local function fire(event,...)
    assert(M.Events.events[event],"Unregistered event "..event)
    M.Events:OnEvent(event,...)
    local queued=timers
    timers={}
    for _,t in ipairs(queued) do if not t.cancelled then t.callback() end end
end
local function login(id, player, club)
    guid,name,guild,timers=id,player,club,{}
    local p={isForever=true,Plain=function(v) return v end,DB=function() return db end,Say=function() end}
    assert(loadstring(source))("GrinMail",p)
    M=p.MailContacts
    fire("PLAYER_LOGIN")
end
local function defaults()
    for _,k in ipairs({"friends","guild","alts","recent"}) do
        assert(M.SourceEnabled(k),"Expected "..k.." enabled on "..name)
    end
    assert(not M.SourceEnabled("otherGuilds"),"Other guilds should default off on "..name)
end
local phase
local function tab(address,category,visible)
    local rows=M.List(address,category)
    assert(#rows==(visible and 1 or 0) and (not visible or rows[1].name==address),
        phase.." / "..category.." / "..address.." got "..#rows.." rows")
    return rows[1]
end
-- Check the panel, the individual tab, and the To field against the same expectation.
local function expect(address,color,category)
    local visible=color~=nil
    local row=tab(address,"All",visible)
    if category then tab(address,category,visible) end
    local results=M.Complete(nil,address,8,#address,true)
    local label=phase.." / "..address
    assert(#results==(visible and 1 or 0),label.." autocomplete count "..#results)
    if visible then
        assert(results[1].name==address,label.." wrong autocomplete name")
        assert(M.NameColor(row)==color,label.." panel color "..tostring(M.NameColor(row)))
        assert(results[1].grinMailColor==color,label.." autocomplete color "..tostring(results[1].grinMailColor))
    end
end

phase="initial guild"
-- An existing shared book from beta 0.1 can still contain unscoped guild flags.
db.sharedContacts={["1:PvP:Horde"]={
    ["old signer"]={name="Old Signer",guild=true,localContact=true},
    ["saved signer"]={name="Saved Signer",guild=true,localContact=true,saved=true,favoriteOverride=true},
    ["mailed signer"]={name="Mailed Signer",guild=true,localContact=true,recent=true,sent=12},
}}
login("Player-A","First Player",11)
defaults()
expect("Departed Signer",nil,"Guild")
expect("Old Signer",nil,"Guild")
assert(not M.Store()["old signer"])
expect("Saved Signer",WHITE,"Favorites")
tab("Saved Signer","Guild",false)
expect("Mailed Signer","|cffffb454","Recent")
tab("Mailed Signer","Guild",false)
M.Remember("History Only","recent")
M.Remember(name,"recent")
M.SetFavorite(name,true)
M.SetFavorite("Pinned Member",true)
expect("First Roster",GREEN,"Guild")
expect("First Club",GREEN,"Guild")
expect("Single Friend",BLUE,"Friends")
expect("Network Friend",BLUE,"Friends")
expect("Dual Role",BLUE,"Guild")
assert(M.Tag(M.List("Dual Role","Guild")[1]):find("Current guild",1,true))
local RECENT=M.NameColor(tab("History Only","Recent",true))
assert(RECENT and RECENT~=WHITE and RECENT~=GREEN and RECENT~=BLUE and RECENT~=PURPLE,
    "Recent-only names need their own color")
expect("History Only",RECENT,"Recent")
expect("First Player",nil,"Favorites")

phase="signers left, roster refreshed"
expect("Charter Signer",GREEN,"Guild")
local unchanged=M.List("","Guild")
fire("GUILD_ROSTER_UPDATE")
assert(unchanged==M.List("","Guild"))
expect("Past Recipient",GREEN,"Guild")
M.Remember("Past Recipient","recent")
rosters[11]={"First Roster","Dual Role","Pinned Member","First Player","New Member"}
fire("GUILD_ROSTER_UPDATE")
expect("Charter Signer",nil,"Guild")
expect("New Member",GREEN,"Guild")
expect("Past Recipient",RECENT,"Recent")
tab("Past Recipient","Guild",false)
M.SetSource("otherGuilds",true)
expect("Charter Signer",nil)
expect("Past Recipient",RECENT)
M.SetSource("otherGuilds",false)

phase="club removal and delayed roster"
local ready=true
C_Club.AreMembersReady=function() return ready end
GetGuildRosterInfo=function() return "New Member",nil,nil,nil,"Mage" end
fire("CLUB_MEMBER_REMOVED",22,5)
expect("New Member",GREEN,"Guild")
table.remove(rosters[11],5)
M.Events:OnEvent("CLUB_MEMBER_REMOVED",11,5)
expect("New Member",nil)
ready=false
fire("CLUB_MEMBERS_UPDATED",11)
expect("Pinned Member",WHITE,"Favorites")
expect("Dual Role",BLUE,"Friends")
expect("First Club",nil)
ready=true
fire("CLUB_MEMBERS_UPDATED",11)
expect("New Member",nil)
expect("Pinned Member",GREEN,"Guild")
expect("Dual Role",BLUE,"Guild")
expect("First Club",GREEN,"Guild")

phase="disabled friends"
M.SetSource("friends",false)
expect("Single Friend",nil,"Friends")
expect("Network Friend",nil,"Friends")
expect("Dual Role",GREEN,"Guild")
tab("Dual Role","Friends",false)
phase="disabled guild and history"
M.SetSource("guild",false)
M.SetSource("recent",false)
expect("First Roster",nil,"Guild")
expect("First Club",nil,"Guild")
expect("Dual Role",nil)
expect("History Only",nil,"Recent")
expect("Pinned Member",WHITE,"Favorites")
tab("Pinned Member","Guild",false)
expect("First Player",nil)
M.SetSource("friends",true)
expect("Dual Role",BLUE,"Friends")
tab("Dual Role","Guild",false)
M.SetSource("friends",false)

phase="different character, different guild"
login("Player-B","Second Player",22)
defaults()
expect("Second Player",nil)
expect("First Player",PURPLE,"Alts")
expect("First Roster",nil,"Guild")
expect("First Club",nil,"Guild")
expect("Second Roster",GREEN,"Guild")
expect("Second Club",GREEN,"Guild")
expect("History Only",RECENT,"Recent")
expect("Pinned Member",WHITE,"Favorites")
expect("Dual Role",BLUE,"Friends")
tab("Dual Role","Guild",false)
M.SetSource("friends",false)
expect("Dual Role",nil)
M.SetSource("otherGuilds",true)
phase="opted into shared guilds"
expect("First Roster",GREEN,"Guild")
assert(M.List("First Roster","Guild")[1].otherGuild)
expect("First Club",GREEN,"Guild")
expect("Dual Role",GREEN,"Guild")
expect("Second Roster",GREEN,"Guild")
expect("Second Player",nil)
expect("Charter Signer",nil)
expect("Past Recipient",RECENT,"Recent")
M.SetSource("guild",false)
expect("First Roster",nil,"Guild")
expect("First Club",nil,"Guild")
expect("Second Roster",nil,"Guild")
expect("Second Club",nil,"Guild")
M.SetSource("guild",true)
M.SetSource("otherGuilds",true)
M.SetBlocked("First Club",true)
expect("First Club",nil)
M.SetBlocked("First Club",false)
expect("First Club",GREEN)
M.SetSource("alts",false)
tab("First Player","Alts",false)

phase="first character settings restored"
login("Player-A","First Player",11)
for _,k in ipairs({"friends","guild","recent","otherGuilds"}) do
    assert(not M.SourceEnabled(k),"Expected "..k.." still off after login")
end
assert(M.SourceEnabled("alts"))
expect("Second Player",PURPLE,"Alts")
M.SetSource("alts",false)
expect("Second Player",nil,"Alts")
expect("First Player",nil)
expect("Pinned Member",WHITE,"Favorites")
M.SetFavorite("Pinned Member",false)
expect("Pinned Member",nil)
M.SetSource("guild",true)
expect("Pinned Member",GREEN,"Guild")
expect("First Club",GREEN,"Guild")
expect("Second Club",nil)
M.SetSource("recent",true)
expect("History Only",RECENT,"Recent")

phase="guild changed while logged in"
guild=22
fire("PLAYER_GUILD_UPDATE","player")
expect("First Roster",nil,"Guild")
expect("First Club",nil,"Guild")
expect("Second Roster",GREEN,"Guild")
expect("Second Club",GREEN,"Guild")
phase="left guild"
guild=nil
fire("PLAYER_GUILD_UPDATE","player")
expect("Second Roster",nil)
expect("Second Club",nil)
expect("First Club",nil)
expect("History Only",RECENT,"Recent")
phase="rejoined guild"
guild=11
fire("PLAYER_GUILD_UPDATE","player")
expect("First Roster",GREEN,"Guild")
expect("First Club",GREEN,"Guild")
expect("Second Roster",nil)

phase="second character preferences restored"
login("Player-B","Second Player",22)
assert(M.SourceEnabled("otherGuilds") and not M.SourceEnabled("alts") and not M.SourceEnabled("friends"))
expect("First Club",GREEN,"Guild")
expect("First Roster",GREEN,"Guild")
expect("Second Player",nil)
""", source)
print("PASS: per-character sources, departed signers, guild changes, mixed roles, colors, favorites and self")
