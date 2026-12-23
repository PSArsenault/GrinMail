# GrinMail

Lightweight mail contacts and recipient autocomplete for World of Warcraft: Forever.

Search friends, guildmates, alts and recent recipients; pin favorites and hide unwanted suggestions. No required addon dependencies.

Your characters share friends, favorites and recent mail recipients within the same WoW account, region, ruleset and faction. GrinMail combines older character lists automatically when it can verify the group.

**Sources** controls which names appear in contacts and autocomplete for each character. Guildmates come from the current guild roster by default. When someone leaves, they disappear on the next roster refresh unless another source still applies. You can also include the last known guild rosters of your matching alts. Recent lists successful mail recipients only.

## Downloads

Install packaged releases from [CurseForge](https://www.curseforge.com/wow/addons/grinmail). Stable, beta and alpha channels are available; see [RELEASING.md](RELEASING.md) for the publishing workflow.

See [README.txt](README.txt) for installation, controls, compatibility and limitations, and [CHANGELOG.txt](CHANGELOG.txt) for release notes.

## Build and offline checks

Python 3 is required. The tests also require Lupa with its Lua 5.1 runtime (`python -m pip install lupa`).

```sh
python test_core.py
python test_mail.py
python benchmark_scans.py
python build.py
```

The build creates `dist/GrinMail-<version>.zip` containing only the six release files. Tests use mock game APIs; they do not operate a game client or replace in-game verification.

The benchmark simulates Battle.net updates with 180 friends and 500 guildmates and checks that unchanged roster sources are not queried. Its elapsed time is an offline comparison, not an in-game CPU measurement.

## Bug reports

Use GitHub Issues for actionable reports; CurseForge comments are for casual feedback. Include addon and game versions, ruleset, other mail/UI addons, reproduction steps, expected/actual results and any Lua error. Remove private names, BattleTags and mail contents. Do not upload SavedVariables or contact databases.

## License

Copyright (c) 2026 Grinikth. All Rights Reserved. Source is public for inspection; publication does not grant redistribution or reuse rights. Personal gameplay use is allowed. See [LICENSE.txt](LICENSE.txt).

## Report a problem or request help

Use the [issue forms](https://github.com/PSArsenault/GrinMail/issues/new/choose) for bugs, feature requests and questions. See [support guidance](.github/SUPPORT.md) for details and privacy precautions. CurseForge comments are for casual feedback.
