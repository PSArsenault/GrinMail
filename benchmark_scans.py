"""Synthetic API-call benchmark, offline only; not an in-game CPU measurement."""
import runpy
from pathlib import Path
from time import perf_counter
env=runpy.run_path(str(Path(__file__).with_name('test_mail.py')))
lua=env['lua']
lua.execute('''
combat=false
calls={battle=0,guild=0,friend=0,ignore=0}
BNGetNumFriends=function() return 180 end
C_BattleNet.GetFriendNumGameAccounts=function() return 1 end
C_BattleNet.GetFriendAccountInfo=function() return {isFavorite=false} end
C_BattleNet.GetFriendGameAccountInfo=function(i)
 calls.battle=calls.battle+1
 return {isOnline=true,isInCurrentRegion=true,wowProjectID=99,factionName="Horde",
 characterName="Benchmark "..i,richPresence="Forever - Normal - Orgrimmar"}
end
C_FriendList.GetNumFriends=function() return 10 end
C_FriendList.GetFriendInfoByIndex=function(i) calls.friend=calls.friend+1; return {name="Local "..i} end
C_FriendList.GetNumIgnores=function() return 20 end
C_FriendList.GetIgnoreName=function(i) calls.ignore=calls.ignore+1; return "Ignored "..i end
GetNumGuildMembers=function() return 500 end
GetGuildRosterInfo=function(i) calls.guild=calls.guild+1; return "Guild "..i end
C_Club=nil
''')
start=perf_counter()
lua.execute('for i=1,100 do M.Collect({battle=true}) end')
print('100 Battle.net change scans: %.3fs (synthetic)'%(perf_counter()-start))
print(dict(lua.globals().calls))
lua.execute('''
assert(calls.battle==18000 and calls.guild==0 and calls.friend==0 and calls.ignore==0)
M.Collect({guild=true}); assert(calls.guild==500 and calls.battle==18000)
M.Collect({friend=true,ignore=true}); assert(calls.friend==10 and calls.ignore==20 and calls.guild==500)
M.Collect(); assert(calls.guild==1000 and calls.battle==18180 and calls.friend==20 and calls.ignore==40)
''')
print('PASS: selective sources and full refresh read the expected rosters')

# Count work instead of imposing hardware-dependent timing thresholds.
lua.execute('''
db={alts={}}
realm="PvP"
for i=1,20 do
 db.alts[i]={name="Alt "..i,guid="alt"..i,region=1,faction="Horde",ruleset="PvP",nameFormat=2,alt=true}
end
GetNumGuildMembers=function() return 800 end
C_FriendList.GetNumFriends=function() return 0 end
C_BattleNet.GetFriendGameAccountInfo=function(i)
 calls.battle=calls.battle+1
 return {isOnline=true,isInCurrentRegion=true,wowProjectID=99,factionName="Horde",
         characterName="Benchmark "..i,richPresence="Forever - PvP - Orgrimmar"}
end
local sort=table.sort
sorts=0
table.sort=function(...) sorts=sorts+1; return sort(...) end
ruleCalls=0
C_GameRules.IsGameRuleActive=function(rule) ruleCalls=ruleCalls+1; return rule==2 end
event("MAIL_SHOW")
assert(sorts==0 and not view:IsShown())
initialReads={guild=calls.guild,battle=calls.battle,friend=calls.friend,ignore=calls.ignore}
M.Toggle()
assert(#M.List("")==1000 and sorts==1)
local list=M.List
listCalls=0
M.List=function(...) listCalls=listCalls+1; return list(...) end
SendMailNameEditBox:SetText("Benchmark")
assert(listCalls==0 and view.recipient:GetText():find("Benchmark",1,true))
ruleCalls=0
''')
start=perf_counter()
lua.execute('''
for i=1,100 do
 M.MoveSelection(1)
 view.scroll:SetValue(i)
 assert(#M.Complete(nil,"Benchmark",6,9,true)==6)
 assert(#M.Complete(nil,"Missing",6,7,true)==0)
end
assert(sorts==1 and listCalls<=200 and ruleCalls<=1200)
for source,count in pairs(initialReads) do assert(calls[source]==count,source) end
''')
print('PASS: 1,000 contacts, 400 navigation/autocomplete operations, no additional sorts or roster reads (%.3fs synthetic)'%(perf_counter()-start))
