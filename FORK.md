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

Our builds ship as **Private Island** (working name). Our island's hub and edge run on
hetzner-main; MagicDNS names are `<name>.i.bdut.ch`.

Upstream intro issue for all our planned PRs: https://github.com/purplenoodlesoop/island/issues/1
