# Fork workflow

This is a thin fork of [purplenoodlesoop/island](https://github.com/purplenoodlesoop/island).
Forgejo (git.borodutch.com/backmeupplz/island) is the source of truth; it
push-mirrors every branch to github.com/backmeupplz/island, the GitHub fork
that upstream PRs come from. Board project: `island` on agentboard.

Branches:

- `upstream`: exactly purplenoodlesoop/island `main`. Never commit to it by hand.
- `main`: `upstream` plus our fork-only changes. Catch up through
  `upstream-sync` (no rebase, no force-push).
- `upstream-sync`: `.forgejo/workflows/upstream-sync.yml` fast-forwards
  `upstream` every hour, merges `main` and then `upstream` into this branch
  (started from `main`) and opens the `upstream-sync` → `main` PR. Merge that
  PR with a merge commit, never squash, so the next sync starts from it. On a
  conflict the job fails: `git switch -c upstream-sync origin/upstream-sync`
  (or `origin/main` if the branch is gone), `git merge origin/main`,
  `git merge origin/upstream`, resolve, push.

Never open a Forgejo PR whose head lacks `.forgejo/` (`upstream` or a branch
cut from it): Forgejo then runs upstream's `.github/workflows` on our runners.

Two kinds of change:

1. **Upstreamable** (fixes, simplification, speed, iOS, anything generic):
   branch from `upstream`, follow CONTRIBUTING.md (small PR, SPEC.md updated
   in the same PR, `nix run .#fmt`, `nix flake check` green), push to Forgejo,
   then open the upstream PR with
   `gh pr create --repo purplenoodlesoop/island --base main --head backmeupplz:<branch>`.
   Commits and PR text on these branches carry **no** Claude attribution
   (third-party repo). To get it before upstream merges, open the Forgejo PR
   into `main` from `fork/<branch>`
   (`git switch -c fork/<branch> origin/main && git merge --no-edit <branch>`),
   never from `<branch>` itself.
2. **Fork-only** (`.forgejo/`, our app names, bundle ids, signing, this
   file): branch from `main`, Forgejo PR only. Keep this set as small as
   possible; prefer making things configurable upstream over patching here.

Our builds ship as **Private Island** (privateisland.app). Our island's hub runs on
hetzner-main and its edge on a Hetzner Cloud VPS; MagicDNS names are `<name>.i.bdut.ch`.

Upstream intro issue for all our planned PRs: https://github.com/purplenoodlesoop/island/issues/1

## Releases

Hub, edge and every app run one pinned upstream release (board #1142 records
the pin; it starts at `v0.1.0`), so apps are never built from `main`, which
runs ahead of it.

- **Identity:** `.forgejo/app.env` holds our id and name (`app.privateisland`,
  Private Island; the Mac's extension is `app.privateisland.tunnel.system`).
  Upstream's build tasks read them (`ISLAND_APP_ID`, `ISLAND_APP_NAME`).
- **Release branch:** `release/<pin>` is the pinned upstream tag plus, cherry-picked,
  the upstreamable commits our build needs that the pin lacks and our fork-only
  commits from `main`. Tag it `pi-<pin>` (`pi-v0.1.0`; a rebuild of the same pin
  adds `.N`: `pi-v0.1.0.1`). The tag runs `.forgejo/workflows/pi-release.yml`, which
  attaches the signed APK and the Linux app to the Forgejo release of that tag.
- **Mac:** on the Mac with Xcode signed in to team ACWP4F58HZ, from the tag:
  `set -a; . .forgejo/app.env; set +a; ISLAND_DEVELOPMENT_TEAM=ACWP4F58HZ nix run .#macos-release`,
  then attach `mobile/build/macos/island-macos.dmg` to the same release as
  `private-island-macos.dmg` and replace the release's `SHA256SUMS` with one
  that has its line too (a re-run of the tag workflow rewrites `SHA256SUMS`
  without it, so add it again after one). Developer ID signing needs an Account Holder's Apple
  ID in Xcode (the team's App Store Connect key is refused cloud Developer ID
  signing).
- **Android key:** Vaultwarden "Private Island: Android release keystore"
  (notes = base64 PKCS12, password = store and key password, alias
  `privateisland`, certificate SHA-256 `21:1F:8B:A5:…:CD:17:BA`). The repo
  secrets `ISLAND_KEYSTORE_BASE64` and `ISLAND_KEYSTORE_PASSWORD` are copies.
  Losing it means no in-place updates, ever.
