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
  `git merge origin/upstream`, resolve, push. It also fails when upstream
  changes `.forgejo/`, since that push would run upstream's workflows with our
  secrets: review the change, then merge by hand the same way.

Never open a Forgejo PR whose head lacks `.forgejo/` (`upstream` or a branch
cut from it): Forgejo then runs upstream's `.github/workflows` on our runners.

Two kinds of change:

1. **Upstreamable** (fixes, simplification, speed, iOS, anything generic):
   branch from `upstream`, follow CONTRIBUTING.md (small PR, DESIGN.md updated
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

Hub, edge and every app run one pinned commit of `main` (board #1142 records
the pin), because apps and an island of different versions may refuse each
other (enrolment changed its seal after `v0.1.0`). `main` is upstream `main`
plus fork-only commits, so the pin is just a `main` commit.

- **Identity:** `.forgejo/app.env` holds our id and name (`app.privateisland`,
  Private Island; the Mac's extension is `app.privateisland.tunnel.system`).
  Upstream's build tasks read them (`ISLAND_APP_ID`, `ISLAND_APP_NAME`).
- **Tag:** tag the pinned `main` commit `pi-v<version>`, the version in its
  `mobile/pubspec.yaml` without the build number (`0.3.1+10` → `pi-v0.3.1`); a
  rebuild, or a newer pin with the same version, adds `.N`: `pi-v0.3.1.1`. The tag runs
  `.forgejo/workflows/pi-release.yml` from the tagged commit, so the pin must
  include it (any `main` from its merge on), and attaches the signed APK, the
  Linux app and `SHA256SUMS` to the Forgejo release of that tag. That workflow
  gets the keystore, so a protected-tag rule lets only `backmeupplz` push
  `pi-v*`, the upstream sync refuses upstream changes to `.forgejo/` (see
  Branches), and the keystore secrets have fork-only names that upstream's
  `.github/workflows` never read. Forgejo has no per-branch secrets, though:
  any writer (`renovate` included) can push a branch whose workflow reads them.
  Upstream's build code still runs with the keystore in reach: choosing a pin
  trusts it.
- **Mac:** no public DMG (Nikita, 2026-12-02): we have no Developer ID
  certificate. On a Mac with Xcode signed in to team ACWP4F58HZ, from the tag:
  `set -a; . .forgejo/app.env; set +a; ISLAND_DEVELOPMENT_TEAM=ACWP4F58HZ nix run .#macos-app`
  builds a development-signed app that runs only on Macs registered to the team.
- **Android key:** Plaintext, AI agents vault, "Private Island: Android release
  keystore" (notes = base64 PKCS12, password = store and key password, alias
  `privateisland`, certificate SHA-256 `21:1F:8B:A5:…:CD:17:BA`). The repo
  secrets `PI_KEYSTORE_BASE64` and `PI_KEYSTORE_PASSWORD` are copies.
  Losing it means no in-place updates, ever.
