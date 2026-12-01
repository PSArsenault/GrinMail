from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parent
sys.path.insert(0,str(ROOT.parent/'test-runtime'))
from lupa.lua51 import LuaRuntime

for interface in (16001,120105):
    lua=LuaRuntime(unpack_returned_tuples=True)
    lua.globals().interface=interface
    lua.execute('''
P={}; SlashCmdList={}; messages={}
function GetBuildInfo() return "","","",interface end
function print(message) messages[#messages+1]=message end
function CreateFrame()
 return {RegisterEvent=function() end,UnregisterEvent=function() end,
 SetScript=function(self,key,fn) self[key]=fn end}
end
''')
    lua.execute('assert(loadstring(...))("GrinMail",P)',(ROOT/'src/Core.lua').read_text())
    if interface==16001:
        lua.execute('''
assert(P.isForever and GrinMailDB==nil)
P.MigrateLegacy(); assert(not GrinMailDB.legacyContactsImported)
GrinikthDB={mailContacts={test={alice={name="Alice",saved=true,friend=true,secretExtra="excluded"}}}}
P.MigrateLegacy()
assert(GrinMailDB.legacyContactsImported)
assert(GrinMailDB.mailContacts.test.alice.saved)
assert(GrinMailDB.mailContacts.test.alice.secretExtra==nil)
GrinMailDB.mailContacts.test.alice.name="Local"
assert(GrinikthDB.mailContacts.test.alice.name=="Alice")
GrinikthDB.mailContacts.test.bob={name="Bob"}; P.MigrateLegacy()
assert(GrinMailDB.mailContacts.test.bob==nil)
P.MailContacts={Toggle=function() toggled=true end,Status=function() status=true end}
SlashCmdList.GRINMAIL("");assert(toggled)
SlashCmdList.GRINMAIL("status");assert(status)
''')
    else:
        lua.execute('SlashCmdList.GRINMAIL(""); assert(not P.isForever and #messages==1 and GrinMailDB==nil)')
print('PASS: independent startup, commands, Retail gate, one-time legacy copy, no shared tables or writeback.')
