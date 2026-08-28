# Git hygiene inventory

Date: 2026-08-27
Status: draft, pending review
Repo: https://github.com/calledtoconstruct/omarchy-git-hygiene
Upstream: https://github.com/devmobasa/omarchy-git-hygiene

This fork extends community.git-hygiene so a scan of project roots reports
local branches, remotes, and remote-tracking refs, not only dirty files and
ahead-of-upstream on HEAD. We implement and test on the fork. We do not open
pull requests against devmobasa unless we decide to later.

## Problem

The plugin already walks `roots` (default `~/code`, depth 3) every 10 minutes,
runs `git status --porcelain=v2 --branch`, and lights the bar chip when a repo
is dirty or the current branch is ahead of its upstream. Clicking opens a list.
Enter opens the folder.

That misses the rest of local project state: every local branch, whether a
same-named ref exists on a remote, how many remotes there are, and remote
branches that were fetched but have no local branch. GitPulse is GitHub PRs
and notifications via `gh`. It does not scan disks.

## Decisions already made

- Fork and stacked feature branches. A `run/local` branch merges what we
  actually enable in the shell.
- Ambient scans stay local. `git fetch` is a setting (default off) and a
  panel action.
- Two-level panel. List of repos, then drill into one repo.
- The chip still lights only for dirty working trees or current-branch
  unpushed. Local-only and remote-only branches are display-only.
- Enter drills in. `o` opens the folder. No checkout in this work.
- No upstream PRs as part of this work.

## Non-goals

- Checking out, pushing, pulling, or creating branches from the panel.
- `ls-remote` or any other network git besides opt-in `fetch --all --prune`.
- Opening lazygit or a terminal. Folder open via `xdg-open` stays.
- Changing discovery (`find`, max depth 3, default `~/code`).
- A first-party Omarchy plugin. Id stays `community.git-hygiene`.
- Counting a branch with no upstream as unpushed.

## Branch layout

| Branch | Adds | Depends on |
| --- | --- | --- |
| `main` | Tracks upstream | — |
| `feat/scan-refs` | Local inventory + richer list row | `main` |
| `feat/repo-detail` | Two-level panel | `feat/scan-refs` |
| `feat/optional-fetch` | `fetchOnScan` default Off, Fetch this repo, Fetch all | `feat/repo-detail` |
| `run/local` | Merge of the feat branches we run | the feat branches |

Each feat branch stays independently testable. `run/local` is what the
symlink checkout uses. Feature branches can be pushed to origin. Do not
`gh pr create` against `devmobasa`.

## Runtime shape

Unchanged host contract. Manifest id `community.git-hygiene`, kind
`bar-widget`, entry `GitHygieneWidget.qml`.

Logic that can be unit-tested lives in `model/GitHygieneModel.js` with the
existing `module.exports` guard. QML only runs processes, holds selection,
and renders.

Three `Process` objects stay: `find`, one reusable `git`, `xdg-open`. The git
process runs commands one after another. No `bash -c`, no `execDetached` for
git, no hex colors.

## Scan pipeline

1. `find` over normalized `roots` for `.git` files or directories,
   `-maxdepth 3`, `-printf %h\\n`.
2. For each repo path, in order:
   1. `git -C <repo> status --porcelain=v2 --branch`
   2. `git -C <repo> remote`
   3. `git -C <repo> for-each-ref --format='%(refname)\t%(objectname:short)\t%(upstream)\t%(upstream:trackshort)' refs/heads refs/remotes`
3. Parse through the model. Replace `scannedRepos`. `summarize` for the chip.

`feat/optional-fetch` inserts `git -C <repo> fetch --all --prune` with
`GIT_TERMINAL_PROMPT=0` before those three commands when the setting is On,
or when the user triggers Fetch. Interval scans do not fetch unless the
setting is On.

## Record per repo

```
{
  path,
  remotes: ["origin"],
  status: {
    branch, hasUpstream, ahead, behind,
    staged, unstaged, unmerged, untracked
  } | null,
  localBranches: [
    { name, current, tracks, onRemote, ahead, behind }
  ],
  remoteOnly: [
    { remote, name }
  ]
}
```

`status` is still the only input to `isDirty`, `isUnpushed`,
`repoNeedsAttention`, and the chip.

### Meanings

| Term | Definition |
| --- | --- |
| Dirty | staged + unstaged + unmerged + untracked > 0 on the working tree |
| Unpushed | current branch `hasUpstream` and `ahead > 0` |
| Remote count | `git remote` names, including remotes with no fetched refs |
| Local branch | `refs/heads/<name>` |
| Tracks | `%(upstream)` if set, else empty |
| On a remote | some `refs/remotes/<remote>/<name>` with the same short name |
| Local-only | local branch with no `refs/remotes/*/<name>` |
| Remote-only | `refs/remotes/<remote>/<name>` with no `refs/heads/<name>` |
| Ahead/behind on a non-HEAD branch | `%(upstream:trackshort)` when tracking exists, else 0 |

`onRemote` is about a same-named remote-tracking ref, not about whether
tracking is configured. A local `feat/x` that does not track
`origin/feat/x` is still `onRemote` if `refs/remotes/origin/feat/x` exists.

HEAD detached: `status.branch` is the porcelain `branch.head` value
(often `(detached)`). No local branch has `current: true`. Show the
detached state on the detail header, not as a fake local branch.

## List row

One line, built by `repoStatusLine` so tests pin it.

Pattern when not clean:
`<dirty bits> · <ahead/behind if tracking> · <branch> · <n> remote(s) · <n> local-only · <n> remote-only`

Omit zero counts for local-only and remote-only. Always show remote count
(`0 remotes` included, because that is a real fact).

Clean:
`Clean · <branch> · <n> remote(s)` plus local-only/remote-only counts if
non-zero.

`repoNeedsAttention` does not use local-only, remote-only, behind, or
remote count. Urgent color on the row follows that function.

## Panel

Chip: git glyph, active when `summary.attention`, dim otherwise. Tooltip is
`summaryLine` plus "click to browse". Left click toggles. Right click
rescans. Middle click unused.

### List

Title "Git repositories", summary, Refresh. Rows sorted by path. Selection
with arrows, `j`/`k`, wheel, PgUp/PgDn, Home/End.

| Input | Action |
| --- | --- |
| Enter, Space, left click on row | Drill into that repo |
| `o` | `xdg-open` the selected path if it is in `scannedRepos` |
| `r` | Rescan all |
| Esc or click chip | Close |

Clicking a row no longer opens the folder. That is the behavior change in
`feat/repo-detail`. `feat/scan-refs` keeps today's click-opens-folder so the
branch is still useful alone.

### Detail

Header: back control, repo label, current branch, dirty/ahead one-liner,
remote count. Buttons: Back, Open folder. Refresh is still a full rescan.

Sections, omitting empties:

- Remotes. Names from `git remote`.
- Local branches. `*` on HEAD. Annotation is `tracks origin/main`,
  `local-only`, and ahead/behind when tracking exists.
- Remote-only. `origin/foo`.

Focus starts on the local-branch list. `j`/`k` move in that list. No third
level. Enter on a branch does nothing.

| Input | Action |
| --- | --- |
| Esc, Back, `h` | Return to list. Panel stays open. |
| `o` | Open this repo folder and close the panel |
| `r` | Rescan all. Stay on this repo if the path still exists. |

`feat/optional-fetch` adds Fetch on the detail header (this repo) and
Fetch all on the list header. After a successful fetch, re-run
status/remote/for-each-ref for the fetched repo or repos. Interval scans
fetch every repo only when `fetchOnScan` is On.

IPC `scan` and `status` stay. `status` JSON may grow fields. Existing keys
`dirtyCount`, `unpushedCount`, `attention`, `dirty`, `unpushed`, `total`
keep today's meaning.

## Settings

Existing, still honored:

- `roots` default `["~/code"]`
- `scanIntervalMinutes` default `10`, `0` disables the timer, floor 1 minute

`feat/optional-fetch` adds `fetchOnScan` as an enum `Off` / `On`, default
`Off`. Omarchy plugin schema has no boolean type (nightlight-style enums are
the pattern). Put it on `barWidget.schema` and `defaults`.

## Errors

- `find` or `git` cannot start. Abort the scan. Existing error string.
- `status` non-zero for one repo. `status: null` for that repo. Skip it for
  attention. Continue the scan.
- `remote` or `for-each-ref` non-zero. Empty remotes/branches. Keep porcelain
  if it succeeded.
- `xdg-open` non-zero. Set `openError`. Do not close the panel.
- Fetch non-zero. Keep the last local snapshot. Show the error on that
  repo's detail header, and on the list row if Fetch all failed for it.
  No credential prompts (`GIT_TERMINAL_PROMPT=0`). Do not abort the rest
  of a Fetch all.

## Tests

`./test/all` remains the gate: Node tests, `omarchy plugin validate .`,
`qmllint` with `-I "$OMARCHY_PATH/shell"`.

`feat/scan-refs` extends `test/model.test.js` with fixtures for:

- two remotes
- local-only branch
- remote-only branch
- same short name on a remote without tracking config (`onRemote` true)
- tracking config whose remote ref is missing (`onRemote` false)
- `summarize` / `repoNeedsAttention` unchanged when only local-only or
  remote-only differ
- `repoStatusLine` includes the new counts

Contract test pins the extra git argv arrays and that parse functions live
in the model. Process count stays 3. Click-opens-folder still asserted on
this branch.

`feat/repo-detail` updates the contract: Enter/click drills in, `o` and the
Open button call `xdg-open`, Esc on detail returns to the list, no checkout
strings. The scanned-list allowlist for `xdg-open` stays.

`feat/optional-fetch` pins `fetch --all --prune`, default Off, and that the
interval timer does not start fetch when Off.

No compositor tests. After install, a live pass on this machine: chip,
richer list line, drill-in, `o`, Esc back, Refresh.

## Install for this machine

Clone is `/home/joseph/code/omarchy-git-hygiene`. `origin` is the fork.
`upstream` is `devmobasa/omarchy-git-hygiene`.

Symlink the checkout to
`~/.config/omarchy/plugins/community.git-hygiene` so saves reload. Check out
`run/local` in that tree when using the bar. Then:

```
omarchy plugin validate ~/.config/omarchy/plugins/community.git-hygiene
omarchy plugin enable community.git-hygiene
```

Place it on the right section if enable does not. Default `roots` already
covers `~/code`.

## Risks

Sequential git times three per repo. A dozen repos under `~/code` is fine
every 10 minutes. Hundreds would hitch the shell's process queue. Keep
commands sequential. Do not fan out.

Remote-only data is only as fresh as the last fetch. The panel must not
imply it is live remote state until Fetch has run.

Worktrees share a `.git` file. Discovery already treats `.git` files as
repos. `for-each-ref` in a worktree sees that worktree's HEAD. Accept that.

Bare repos and unusual layouts are out of scope.

## Implementation order

1. Fork (done), spec (this file), review.
2. `feat/scan-refs` with tests, then live list-line check.
3. `feat/repo-detail` with contract updates, then live panel check.
4. `feat/optional-fetch` with tests, Fetch once on a repo we care about.
5. Merge those three into `run/local` and leave the bar on that branch.
