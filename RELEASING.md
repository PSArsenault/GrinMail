# Release channels

| Branch / trigger | CurseForge channel |
| --- | --- |
| `alpha` push | Alpha, experimental |
| `beta` push | Beta, candidate for user testing |
| `main` push | Validation only |
| `vX.Y.Z` tag on a commit included in `main` | Release, stable |

All uploads wait for the offline Lua tests, selective scan regression benchmark,
release tests and six-file ZIP verification. CurseForge moderation still applies.
Feature branches should use pull requests; they never publish automatically.
The repository secret `CF_API_TOKEN` authenticates uploads to project 1844707.
Manual workflow runs validate only and do not upload.

Work on feature branches, then merge into `alpha` for experimental testing.
Promote reviewed changes with a PR from `alpha` to `beta`, then `beta` to `main`.
Avoid squash merges between these long-lived branches so shared ancestry survives.
Keep the source version at the last stable version during development: alpha/beta
packages increment its patch and append the channel, run number and attempt,
without modifying the source files. Example: source 1.0.6 produces 1.0.7-beta.42.1.
Before a stable release, update Core.lua, GrinMail.toc, README.txt and CHANGELOG.txt
to the intended stable version, merge to main, then push its matching tag:

```sh
git switch main
git pull --ff-only
git tag v1.0.7
git push origin v1.0.7
```

Use the actual prepared version. Tags with a mismatched version or commits outside
main fail. Do not move published tags. After release, merge main back into beta
and alpha to carry the version bump forward. This starts the next patch cycle.

Check the Actions run and CurseForge file page after uploading. A successful upload
does not mean moderation has approved it. Failed upload jobs can be rerun; first
check CurseForge for an already-uploaded file to avoid duplicates after a timeout.
Artifacts contain no SavedVariables, contacts, local configuration or credentials.

API reference: https://support.curseforge.com/support/solutions/articles/9000197321-curseforge-upload-api
