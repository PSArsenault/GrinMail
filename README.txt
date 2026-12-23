GrinMail 1.0.10

A standalone mail contact helper for World of Warcraft: Forever (interface 16001).
No required addon dependencies. English interface.

INSTALL
Extract the ZIP so Interface/AddOns/GrinMail/GrinMail.toc exists.
Enable GrinMail on the desired character, then reload/restart as needed.
Open the mailbox's Send Mail tab. Type a name in To for autocomplete, or click
the small down-arrow between the recipient field and Postage to open contacts.
Use arrows and Enter or click to select a GrinMail suggestion in the native dropdown.
Blizzard's suggestion provider is disabled for this recipient field while GrinMail
is installed there, preventing unknown native cross-ruleset suggestions.

CONTACTS
Characters on the same WoW account share friends, favorites and recent mail
recipients within a region, ruleset and faction. Your current character stays
hidden. Favorites and history changes apply to the whole group.

Click Sources beside Help to choose which friends, guildmates, alts and recent
recipients appear in contacts and To suggestions on this character. Changes save
automatically. Click Back to contacts at the top or bottom to return. Hiding a
source keeps your history and manual favorites. A person with multiple roles
can still appear through another enabled source.

Guild shows your current guild by default. Each roster refresh replaces the
previous membership list, so anyone who leaves loses their guild label.
Enable "Include alts' other guilds" to also see the last roster learned on
matching alts. Log into those alts to refresh their guilds.

After updating, GrinMail combines older character lists automatically when it
can identify their owners. If a list is missing, log into that character once
and log out normally before returning to your alt. Unidentified lists stay
separate. Original lists are retained for rollback.

Name colors in priority order are lavender for alts, blue for friends, green
for guildmates and amber for recent recipients. Other favorites appear in white.
Recent tracks successful mail sends only. GrinMail never imports recent players.
Click a dim star to favorite a contact, or its gold star to remove the favorite.
Class icons and colored class details help distinguish characters.
All seven tabs stay visible in two balanced rows:
All, Favorites, Friends, Guild / Alts, Recent, Blocked.
Mouse wheel or scrollbar moves
the list without pages. Search matches names or classes within the selected tab.
Up/Down in search highlights a contact and scrolls it into view; Enter fills the
recipient with the highlighted name. Escape clears search, then closes
the pane. The header shows the visible range and total. Rulesets are in tooltips.
The footer identifies the current To recipient; its actions are disabled when blank.
Favorite pins the recipient. Clear history removes its recent-send history only;
favorites, friends, guildmates and alts remain. All is the default after login or
reload; tab choices persist between mailbox visits within that session.
Hover Help beside the title for controls and color help.
Saved names sort first, then recent sends, then the other names alphabetically.
Successful sends are remembered. Failed and cancelled sends are not.

ALTS AND BLOCKLIST
Log into each character with GrinMail enabled to learn its name and class.
Version 0.3.10 fixes surnames: log into each alt again to repair old first-name-only
records. Legacy incomplete records are hidden from Alts until relearned.
Alts are shared through account-wide SavedVariables, filtered to the same region,
ruleset and faction; the current character is omitted. No filesystem scan occurs.
Alt tooltips show their last recorded login. In Alts, Shift-right-click removes
an old/deleted character from the cache; logging into it with GrinMail adds it again.
Right-click a contact or click Hide to hide it from all suggestion sources.
An immediate Undo button restores the last contact hidden during this session.
Restoring that contact through Blocked also clears the Undo message.
Blocked lists manual blocks and character Social ignores. Undo removes manual
blocks; Social ignores must be removed in the game's Social pane. History and
favorites remain intact. Blocks share across characters in the same region,
ruleset and faction when those identifiers are known, otherwise stay local.
Battle.net block account names are not treated as character names: no reliable
blocked-account-to-character mapping is available in the inspected client API.
This filters GrinMail suggestions, not mail manually typed and sent by the user.
Account-wide caches become available to other clients after normal saved-data
writes/loads; simultaneous clients may overwrite each other's SavedVariables.

COMMANDS
/grinmail          Open/close contacts while Send Mail is visible.
/grinmail status   Show the address book group and roster/filter diagnostics.

LIMITATIONS
Battle.net character names are learned when their game accounts are exposed
online in the same project, region and faction. Offline friends may only appear
if previously cached. Battle.net entries without verified matching ruleset/realm
are hidden. Autocomplete uses only GrinMail's eligible contact list; unknown native
names are not included. You can still enter a recipient manually.
If your region or ruleset is unavailable, new names stay on that character
until GrinMail can verify the group. Guild names may take a moment to appear
while the roster loads. A former friend may keep a cached friend label.
No guaranteed compatibility with addons that replace the entire send-mail UI.

GRINIKTH USERS
Use Grinikth 2.1.34 or newer: the old embedded mail module has been removed.
If Grinikth is enabled, GrinMail copies its old contacts once on first load.
The copy goes into GrinMailDB; GrinikthDB is not modified. This is not ongoing sync.
Other Grinikth settings and modules remain independent. Do not use GrinMail with
Grinikth 2.1.33 or earlier, which would load duplicate mail interfaces.

PRIVACY AND BEHAVIOR
Roster data is refreshed at login and when opening the mailbox. Social changes
while closed are grouped into a single scan after 30 seconds; while open the delay
is one second. No repeating scan runs when social data is idle. Combat defers work
until afterward. Each batch reads only the changed sources (Battle.net, character
friends, guild or ignores), while mailbox opening refreshes all sources.
Scrolling, searching and autocomplete reuse a sorted list while the mailbox is
open. GrinMail releases that list when you close the mailbox. Changing zones
alone does not trigger a full roster scan.
Very short sessions or unavailable API data can still be missed.
/grinmail status explicitly refreshes data and reports the scan count.
Contacts are stored locally in GrinMailDB. No analytics, external communication,
automatic mail sending, item attachment or confirmation acceptance.
User performs every send. The addon only supplies recipient suggestions.

STATUS
GrinMail began as the mail module in Grinikth 2.1.33.
