local _, P = ...
P.VERSION = "1.0.10"
local _, _, _, interface = GetBuildInfo()
P.isForever = interface == 16001

function P.Plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    local kind=type(value)
    if kind=="string" or kind=="number" or kind=="boolean" then return value end
end
function P.Say(message)
    print("|cff66b3ffGrinMail:|r "..message)
end
function P.DB()
    GrinMailDB=GrinMailDB or {schema=1}
    return GrinMailDB
end

-- Grinikth is optional only to load its old contact cache before this one-time copy.
local function migrate()
    local db=P.DB()
    if db.legacyContactsImported then return end
    local legacy=GrinikthDB and GrinikthDB.mailContacts
    if type(legacy)~="table" then return end
    db.mailContacts=db.mailContacts or {}
    for scope,contacts in pairs(legacy) do
        if type(scope)=="string" and type(contacts)=="table" then
            db.mailContacts[scope]=db.mailContacts[scope] or {}
            local group=db.contactImports and db.contactImports[scope]
            local additions=group and {}
            for key,entry in pairs(contacts) do
                if type(key)=="string" and type(entry)=="table" and type(entry.name)=="string" and not db.mailContacts[scope][key] then
                    local copy={}
                    for _,field in ipairs({"name","saved","recent","friend","friendUnknown","guild","seen","sent"}) do
                        copy[field]=P.Plain(entry[field])
                    end
                    db.mailContacts[scope][key]=copy
                    if additions then additions[key]=copy end
                end
            end
            if additions and next(additions) then P.MailContacts.ImportAdditional(group,additions) end
        end
    end
    db.legacyContactsImported=true
end
P.MigrateLegacy=migrate
local startup=CreateFrame("Frame")
startup:RegisterEvent("ADDON_LOADED")
startup:SetScript("OnEvent",function(self,event,name)
    if name=="GrinMail" then
        if P.isForever then migrate() end
        self:UnregisterEvent("ADDON_LOADED")
    end
end)

SLASH_GRINMAIL1="/grinmail"
SlashCmdList.GRINMAIL=function(message)
    if not P.isForever then P.Say("This build supports WoW Forever only."); return end
    local command=(message or ""):lower():match("^%s*(.-)%s*$")
    if command=="status" then P.MailContacts.Status()
    elseif command=="" or command=="contacts" then P.MailContacts.Toggle()
    else P.Say("/grinmail opens contacts at a mailbox. /grinmail status shows roster diagnostics.") end
end
