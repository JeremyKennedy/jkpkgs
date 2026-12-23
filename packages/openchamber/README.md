# OpenChamber package

Built from the fork `jeremy/openchamber` on Forgejo
(`https://git.jeremyk.net/jeremy/openchamber`), pinned to a `jk/v<release>-<n>`
tag: an upstream release plus one commit per local change. The fork's
`openchamber-fork-workflow` skill (`.agents/skills/openchamber-fork-workflow/SKILL.md`
on its `jk` branch) is the procedure for a change, a review fix, a tag cut, a
release rebase, retiring a change and an upstream pull request. This file covers
what jkpkgs does with the pin.

## The pin

`flake.nix` declares the `openchamber` input as the tag over SSH,
`git+ssh://forgejo@git.jeremyk.net/jeremy/openchamber.git?ref=refs/tags/jk/v<release>-<n>&shallow=1`,
like the other private inputs. Every builder needs read access to the fork:
workstations through their user key, Buildbot through the `buildbot-worker-navi`
deploy key, Cedar and Hemlock through their bot accounts as collaborators, and
the Android jobs through the `bee-runner` deploy key. A tag is never moved or
deleted, so every lock that names one stays fetchable after the `jk` branch is
rebased.

The fork checks Windows scripts out with LF (its `git-input-eol` commit). Nix
leaves `eol=crlf` files with LF in a Git input and Lix on Cedar converts them, so
a CRLF rule locks one commit to two NAR hashes and Cedar refuses the lock.

To move it: change the tag in the URL, run
`nix flake lock --update-input openchamber`, and build `.#openchamber`. A hash
mismatch on `bunDeps` means the tag changed `bun.lock`; put the reported hash in
`hashes.json`. The `bun` pin in `hashes.json` follows the release's
`packageManager`, and evaluation fails by name when they differ.

dotman's jkpkgs refresh still registers openchamber as an upstream-tagged
input (`TagRef: "v{version}"`). Until that registry entry changes, a new upstream
release makes the refresh fail on openchamber, and the failure stops the whole
run: a release is a rebase on the fork, never a lock bump here.

## Checks

- `checks.<system>.openchamber-types` runs the repository's own `bun run type-check`
  on the pinned source and the core's dependency tree. Vite builds without
  type-checking, so a change that calls a helper it never imported builds green and
  throws at runtime; this check catches that on the pull request.
- `checks.<system>.openchamber-mobile-markers` runs upstream's
  `prepare-web-assets.mjs` on the core's web build and greps the result for every
  string in `markers.json` (`scripts/assert-openchamber-markers.sh`). Every change
  on the tag has an entry, keyed by its commit slug: `client` with the strings its
  built code contains, or `server`, `desktop`, `logic` or `tooling` with `why` it
  has none. The Android build runs the same script on the real APK tree.
- `scripts/assert-openchamber-marker-coverage.mjs`, run by `just check`, fails
  when a change on the pinned tag has no `markers.json` entry or an entry names
  no change on it. The pinned source carries no history, so this reads the
  commits from the fork (a shallow fetch of only the commits above the release)
  and cannot run in the flake checks' sandbox.
- The package's own tests (`--help`, a foreground serve that answers 200) run as
  `checks.<system>.openchamber`.

All three are part of buildbot/nix-build, a required status on pull requests.

## Measuring a change or a release rebase

Four things that read as failures but are not, all of them hit during the
v2.7.3 port and each costing time to re-diagnose:

- **A fresh worktree with its own frozen install, every time.** Never copy
  `node_modules` between worktrees to save an install: the typecheck resolves
  typescript through the tree it runs in and then reports errors that belong to
  the copy. That produced a "164 pre-existing errors" report on a tag that is
  actually clean.
- **The tag is the baseline, not a zero target.** Measure the bare tag first and
  record the number, then compare. A lower count is not automatically a pass
  either: say so when the port incidentally fixes an upstream error rather than
  banking it as progress.
- **Server tests are vitest, not `bun test`.** `bun test` on
  `server/lib/notifications` reports around eighty failures per file because
  vitest's API (`vi.unstubAllGlobals`) is absent. Run
  `bunx vitest run <paths>` from `packages/web`.
- **Batch runs lie about UI suites.** The full `bun test` in `packages/ui`
  fails hundreds of tests in both trees (641 on the v2.7.3 port, 990 on the
  bare tag), so the raw count says nothing. Compare the failing-name sets
  between the two trees and re-run each name that differs on its own; on that
  bump 16 names differed and every one passed individually. Batch contamination
  is the cause: the files share process state.

And one habit worth keeping: before describing a code change as a behaviour fix,
revert it and watch the tests. A fix whose reversal leaves the suite green was
arity or naming, not behaviour, and the commit message should say so.

## Proving a change before it is deployed

A change earns its place by changing what the running app does, not by being right in isolation.
Before it is tagged and deployed:

1. Reproduce the problem in the app the change is for, and write the number down first: a request
   count, a boot count, a latency percentile, whatever the change is supposed to move. It becomes the commit's `Measured` trailer.
2. Apply it, deploy, and measure the same number the same way. No difference means no commit.
3. If the number cannot be measured (a client bundle cached by the browser, a path only a rare
   event reaches), the change is a draft upstream, not a commit on `jk`.

The 2026-11-24 reconnect patch is the example to keep: it removed a per-directory reconnect loop
that was correct to remove, but a deployed build still booted 268 locations after an OpenCode
restart, so the effect could not be shown. It was reverted and its upstream pull
request closed. The same night's message-search patch had its effect measured (MCP servers per
location 4 to 2) and stayed.

A second trap from the same night: a 404 is not proof that an endpoint is unsupported. On OpenCode
2.4.1 `/api/form` and `/api/permission/request` answer 200 for a loaded location and 404
(`LocationNotFoundError`) for a directory whose location was unloaded. Caching that as
"unsupported" would have disabled pending-form reads for the whole runtime; the test that stayed
red was right and the design was wrong.
## Rolling back

Point the input at the previous `jk/v*` tag and deploy. The patch queue that
built OpenChamber before the fork is in this repository's history: the last
commit with `packages/openchamber/patches/` and `applyPatches` in `source.nix` is
the parent of the commit that introduced the fork pin, and reverting that commit
restores the patch-based build.

## When a deployed build breaks the app

On Navi the desktop window does not serve its own UI. The `openchamber-desktop`
launcher from dotfiles (`home-manager/modules/cli/ai-dev/openchamber.nix`) sets
`OPENCHAMBER_SKIP_LOCAL_SERVER=1` and
`OPENCHAMBER_DATA_DIR=~/.local/share/openchamber`, and the window loads its UI
from `openchamber.service`, which runs the core package's `packages/web/dist`.
That shapes the recovery:

1. Roll back first, with `dotman deploy rollback navi --list` and then
   `dotman deploy rollback navi --generation <n>`. That restores the last
   working service and window together. Fix forward afterwards through a
   jkpkgs pull request.
2. Start the window only through `openchamber-desktop` on PATH. A Nix store
   path's own `bin/openchamber-desktop` skips the wrapper: it starts a second
   server and reads the desktop shell's default data directory,
   `~/.config/openchamber`. Projects, chats and saved hosts then look gone
   although nothing was lost.
3. Editing files inside the desktop package changes nothing the window shows.
   The UI comes from the service's core package.

The 2026-12-01 break is the example. The v2.8.2 re-export of
`dictation-recovery` called `dictationErrorText` in `ComposerDictation.tsx`
without importing it. Vite builds without type-checking, so the build passed
and every composer render threw `ReferenceError`. Searching the built
`dist/assets` for the bare name confirms that kind of break: a correct bundle
contains no patched helper under its source name.
