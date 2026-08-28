# Git hygiene inventory implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Extend community.git-hygiene with local branch/remote inventory, a two-level panel, and opt-in fetch, on stacked fork branches with no upstream PRs.

**Architecture:** Keep all parse/command construction in `model/GitHygieneModel.js`. The QML widget owns one reusable `git` Process and a small phase machine (status → remote → for-each-ref, later fetch). Badge rules stay porcelain-only. UI drill-in and fetch land on later branches.

**Tech Stack:** QML/Quickshell, dependency-free JS (Node tests), `omarchy plugin validate`, `qmllint`.

**Spec:** `docs/superpowers/specs/2026-08-27-git-hygiene-inventory-design.md`

## Global Constraints

- Plugin id stays `community.git-hygiene`. Kind `bar-widget`. Entry `GitHygieneWidget.qml`.
- Three `Process` objects only: find, reusable git, xdg-open.
- Fixed argv arrays. No `bash -c`, `sh -c`, or `execDetached` for git.
- Badge attention: dirty working tree or current-branch ahead of upstream. Local-only, remote-only, behind, remote count are display-only.
- Ambient scans do not fetch unless `fetchOnScan` is `On` (default `Off`).
- Work on fork branches `feat/scan-refs`, `feat/repo-detail`, `feat/optional-fetch`, merge to `run/local`. Do not `gh pr create` against `devmobasa`.
- Verify with `OMARCHY_PATH=/home/joseph/code/omarchy ./test/all` from the plugin root.
- Never start implementation on `main` without a feature branch.

## File map

- Modify: `model/GitHygieneModel.js` — commands, parsers, status line, exports
- Modify: `GitHygieneWidget.qml` — sequential git phases, later panel levels and fetch
- Modify: `test/model.test.js` — fixtures for remotes/refs/status line
- Modify: `test/contract.test.js` — argv, parse hooks, later keybindings
- Modify: `manifest.json` — `fetchOnScan` schema on the fetch branch
- Modify: `README.md` — inventory, panel keys, fetch setting

---

### Task 1: Remote and ref parsers (feat/scan-refs)

**Files:**
- Modify: `model/GitHygieneModel.js`
- Modify: `test/model.test.js`

**Interfaces:**
- Produces:
  - `statusCommand(path) -> ["git","-C",path,"status","--porcelain=v2","--branch"]`
  - `remoteCommand(path) -> ["git","-C",path,"remote"]`
  - `forEachRefCommand(path) -> ["git","-C",path,"for-each-ref","--format","%(refname)\t%(objectname:short)\t%(upstream)\t%(upstream:trackshort)","refs/heads","refs/remotes"]`
  - `parseRemotes(text) -> string[]`
  - `parseRefs(text, currentBranch) -> { localBranches: [{name, current, tracks, onRemote, ahead, behind}], remoteOnly: [{remote, name}] }`
  - `emptyRepo(path) -> { path, remotes: [], status: null, localBranches: [], remoteOnly: [] }`
  - `assembleRepo(path, status, remotes, refs) -> repo record`

- [ ] **Step 1: Write failing model tests** for commands and parsers.

Append to `test/model.test.js`:

```js
assert.deepEqual(model.statusCommand('/r/a'),
  ['git', '-C', '/r/a', 'status', '--porcelain=v2', '--branch'])
assert.deepEqual(model.remoteCommand('/r/a'),
  ['git', '-C', '/r/a', 'remote'])
assert.deepEqual(model.forEachRefCommand('/r/a')[0], 'git')
assert.ok(model.forEachRefCommand('/r/a').indexOf('for-each-ref') !== -1)
assert.ok(model.forEachRefCommand('/r/a').indexOf('refs/heads') !== -1)
assert.ok(model.forEachRefCommand('/r/a').indexOf('refs/remotes') !== -1)

assert.deepEqual(model.parseRemotes('origin\nupstream\n\n'), ['origin', 'upstream'])
assert.deepEqual(model.parseRemotes(''), [])

const refsText = [
  'refs/heads/main\tabc\trefs/remotes/origin/main\t[ahead 2]',
  'refs/heads/feat/x\tdef\t\t',
  'refs/heads/tracked-missing\tghi\trefs/remotes/origin/tracked-missing\t[gone]',
  'refs/remotes/origin/main\tabc\t\t',
  'refs/remotes/origin/HEAD\txyz\t\t',
  'refs/remotes/origin/dependabot/foo\tzzz\t\t',
  ''
].join('\n')
const refs = model.parseRefs(refsText, 'main')
assert.equal(refs.localBranches.length, 3)
const byName = {}
refs.localBranches.forEach(function (b) { byName[b.name] = b })
assert.equal(byName.main.current, true)
assert.equal(byName.main.tracks, 'origin/main')
assert.equal(byName.main.onRemote, true)
assert.equal(byName.main.ahead, 2)
assert.equal(byName.main.behind, 0)
assert.equal(byName['feat/x'].onRemote, false)
assert.equal(byName['feat/x'].tracks, '')
assert.equal(byName['tracked-missing'].onRemote, false)
assert.equal(byName['tracked-missing'].tracks, 'origin/tracked-missing')
assert.deepEqual(refs.remoteOnly, [{ remote: 'origin', name: 'dependabot/foo' }])

const assembled = model.assembleRepo('/r/a', model.parseStatus('# branch.head main\n'), ['origin'], refs)
assert.equal(assembled.path, '/r/a')
assert.deepEqual(assembled.remotes, ['origin'])
assert.equal(assembled.status.branch, 'main')
assert.equal(model.emptyRepo('/r/b').status, null)
```

- [ ] **Step 2: Run tests, confirm they fail** because the functions are missing.

Run: `node test/model.test.js`

Expected: FAIL, `statusCommand is not a function` (or similar).

- [ ] **Step 3: Implement the functions in `GitHygieneModel.js` and export them.**

Rules:
- Skip `refs/remotes/*/HEAD` in remote-only.
- `onRemote` is true when any `refs/remotes/<remote>/<same short name>` exists.
- `tracks` is `origin/main` form (strip `refs/remotes/` or `refs/heads/`).
- Parse `[ahead N]`, `[behind N]`, `[ahead N, behind M]`, `[gone]` (ahead/behind 0).
- `current` is `name === currentBranch`. Detached HEAD means no `current: true`.

- [ ] **Step 4: Re-run `node test/model.test.js`. Expect `ok - git hygiene model`.**

- [ ] **Step 5: Commit on `feat/scan-refs`.**

```bash
git checkout -b feat/scan-refs
git add model/GitHygieneModel.js test/model.test.js
git commit -m "Add local remote and ref inventory parsers."
```

---

### Task 2: Status line counts without changing attention (feat/scan-refs)

**Files:**
- Modify: `model/GitHygieneModel.js` `repoStatusLine`
- Modify: `test/model.test.js` existing status-line assertions and new cases

**Interfaces:**
- Consumes: repo `{ status, remotes, localBranches, remoteOnly }`
- Produces: `repoStatusLine` always includes `<n> remotes` (or `1 remote`). Appends `N local-only` / `N remote-only` only when N > 0. Attention functions ignore those fields.

- [ ] **Step 1: Update existing status-line assertions and add inventory cases.**

Existing messy line becomes:
`'3 staged · 2 modified · 1 conflicted · 2 untracked · 2 ahead · 1 behind · feature · 0 remotes'`

Existing clean line becomes:
`'Clean · master · 0 remotes'`

Add:

```js
const inventoryRepo = {
  path: '/r/omarchy',
  status: cleanStatus,
  remotes: ['origin', 'upstream'],
  localBranches: [
    { name: 'main', current: true, tracks: 'origin/main', onRemote: true, ahead: 0, behind: 0 },
    { name: 'feat/x', current: false, tracks: '', onRemote: false, ahead: 0, behind: 0 }
  ],
  remoteOnly: [{ remote: 'origin', name: 'dependabot/foo' }]
}
assert.equal(model.repoStatusLine(inventoryRepo),
  'Clean · master · 2 remotes · 1 local-only · 1 remote-only')
assert.equal(model.repoNeedsAttention(inventoryRepo), false)
const onlyInventory = model.summarize([inventoryRepo])
assert.equal(onlyInventory.attention, false)
assert.equal(onlyInventory.dirtyCount, 0)
```

- [ ] **Step 2: Run `node test/model.test.js`. Expect FAIL on the old Clean/messy strings.**

- [ ] **Step 3: Extend `repoStatusLine` to append remote/local-only/remote-only counts. Count local-only as `onRemote === false`.**

- [ ] **Step 4: Run `node test/model.test.js`. Expect pass. Confirm `repoNeedsAttention` still true for `messyStatus`.**

- [ ] **Step 5: Commit.**

```bash
git add model/GitHygieneModel.js test/model.test.js
git commit -m "Show remote and branch counts on the repo status line."
```

---

### Task 3: Sequential git phases in the widget (feat/scan-refs)

**Files:**
- Modify: `GitHygieneWidget.qml`
- Modify: `test/contract.test.js`

**Interfaces:**
- Consumes: `statusCommand`, `remoteCommand`, `forEachRefCommand`, `parseStatus`, `parseRemotes`, `parseRefs`, `assembleRepo`, `emptyRepo`
- Produces: each scanned repo has remotes/localBranches/remoteOnly. Failed status uses `emptyRepo`. Failed remote/refs keep porcelain and empty lists.

- [ ] **Step 1: Write failing contract assertions** (keep Process count 3, click still opens folder):

```js
assert.match(widget, /GitHygieneModel\.statusCommand/)
assert.match(widget, /GitHygieneModel\.remoteCommand/)
assert.match(widget, /GitHygieneModel\.forEachRefCommand/)
assert.match(widget, /GitHygieneModel\.parseRemotes/)
assert.match(widget, /GitHygieneModel\.parseRefs/)
assert.match(widget, /GitHygieneModel\.assembleRepo/)
assert.doesNotMatch(widget, /"git", "-C", next, "status"/)
```

Keep:
```
assert.match(widget, /onClicked: root\.openRepo\(repoRow\.modelData\.path\)/)
assert.equal((widget.match(/\bProcess\s*\{/g) || []).length, 3)
```

- [ ] **Step 2: Run `node test/contract.test.js`. Expect FAIL on `statusCommand`.**

- [ ] **Step 3: Replace per-repo status-only scan with a phase machine on the existing git Process.**

On `onStreamFinished`, stash stdout. On `onExited(exitCode)`:
- `status` non-zero: concat `emptyRepo(path)`, `scanNextRepo`
- `status` zero: parse status, run `remoteCommand`
- `remote` non-zero: remotes `[]`, run `forEachRefCommand`
- `remote` zero: `parseRemotes`, run `forEachRefCommand`
- `refs` done: `parseRefs(text, status.branch)`, `assembleRepo`, concat, `scanNextRepo`

Start-failure on git still aborts the whole scan.

- [ ] **Step 4: Run `OMARCHY_PATH=/home/joseph/code/omarchy ./test/all`. Expect all ok.**

- [ ] **Step 5: Commit.**

```bash
git add GitHygieneWidget.qml test/contract.test.js
git commit -m "Scan remotes and refs sequentially after porcelain status."
```

- [ ] **Step 6: Update README settings/scripting notes for the richer list line. Commit.**

```bash
git add README.md
git commit -m "Document remote and branch counts on the list row."
```

---

### Task 4: Two-level panel (feat/repo-detail)

**Files:**
- Modify: `GitHygieneWidget.qml`
- Modify: `test/contract.test.js`
- Modify: `README.md`

Branch from `feat/scan-refs`: `git checkout -b feat/repo-detail`

**Interfaces:**
- Produces: `panelLevel` `"list"` | `"detail"`. Enter/click drills in. `o` opens folder. Esc on detail returns to list. No checkout.

- [ ] **Step 1: Rewrite contract keybinding assertions.**

Remove `onClicked: root.openRepo(...)`. Require:
```js
assert.match(widget, /function drillIn\(/)
assert.match(widget, /function backToList\(/)
assert.match(widget, /event\.text === "o"/)
assert.match(widget, /event\.text === "h"/)
assert.match(widget, /onClicked: root\.drillIn\(/)
assert.match(widget, /panelLevel/)
assert.doesNotMatch(widget, /checkout/)
assert.match(widget, /\["xdg-open", path\]/)
assert.match(widget, /if \(!allowed\) return/)
```

- [ ] **Step 2: Run contract test. Expect FAIL.**

- [ ] **Step 3: Implement list vs detail in the existing KeyboardPanel.**

List: current list UI, Enter/Space/click → `drillIn(index)`, `o` → `openRepo` (do not close on `o` from list? Spec: `o` opens folder; current `openRepo` closes panel. Spec list table says `o` opens selected folder, does not say close. Detail `o` closes. List `o`: open folder, leave panel? Spec list: "`o` | `xdg-open` the selected path". Detail: "Open this repo folder and close the panel". List `o` should open and can close for consistency with today's openRepo, except spec only requires close on detail. Keep close on `o` in both places so file manager is the next thing you see.

Detail view: Back button, Open folder, remotes / local branches / remote-only sections. `h` / Esc / Back → `backToList`. Chip click still closes.

Help text list: `Enter opens repo · o opens folder · R refreshes`
Help text detail: `Esc/h back · o opens folder · R refreshes`

- [ ] **Step 4: `./test/all` passes.**

- [ ] **Step 5: Commit widget, contract, README.**

```bash
git commit -m "Add a two-level repo detail panel."
```

---

### Task 5: Optional fetch (feat/optional-fetch)

**Files:**
- Modify: `model/GitHygieneModel.js`
- Modify: `GitHygieneWidget.qml`
- Modify: `manifest.json`
- Modify: `test/model.test.js`
- Modify: `test/contract.test.js`
- Modify: `README.md`

Branch from `feat/repo-detail`: `git checkout -b feat/optional-fetch`

**Interfaces:**
- Produces: `fetchCommand(path) -> ["git","-C",path,"fetch","--all","--prune"]`
- `fetchOnScan` enum Off/On default Off
- Fetch this repo (detail) and Fetch all (list)

- [ ] **Step 1: Failing tests** for `fetchCommand`, `normalizeFetchOnScan('On') === true`, default false.

- [ ] **Step 2: Confirm fail. Implement command + normalizer.**

- [ ] **Step 3: Contract:** `fetch --all --prune`, `GIT_TERMINAL_PROMPT=0` on the git Process environment, `fetchOnScan`, Fetch buttons, interval path does not call `fetchCommand` when Off.

Set Process environment:
```
environment: ({ GIT_TERMINAL_PROMPT: "0" })
```
(Quickshell Process `environment` if available; if not, prefix is forbidden, so document that we set it on Process.)

If Quickshell `Process` has no `environment`, use `command: ["git","-c","credential.helper=","-C",path,"fetch","--all","--prune"]` plus `GIT_TERMINAL_PROMPT` via wrapping is forbidden. Check `Process` docs in Quickshell. Prefer:

```
Process {
  environment: ({ GIT_TERMINAL_PROMPT: "0" })
}
```

If the property is missing, still run fetch argv; do not introduce a shell.

- [ ] **Step 4: Phase: when fetching, run fetch first then status/remote/refs. Fetch all walks every scanned path. Non-zero fetch sets `repo.fetchError` and still re-runs local commands.**

Interval `requestScan`: if fetchOnScan On, each repo starts at fetch phase; else status.

- [ ] **Step 5: `./test/all`. Commit.**

```bash
git commit -m "Add opt-in fetch on scan and panel Fetch actions."
```

---

### Task 6: Integration branch and local install

- [ ] **Step 1: Create `run/local` from `feat/optional-fetch` (or merge the three feat branches).**

```bash
git checkout -b run/local feat/optional-fetch
```

- [ ] **Step 2: Symlink and enable.**

```bash
ln -sfn /home/joseph/code/omarchy-git-hygiene ~/.config/omarchy/plugins/community.git-hygiene
omarchy plugin validate ~/.config/omarchy/plugins/community.git-hygiene
omarchy plugin enable community.git-hygiene --yes
```

- [ ] **Step 3: Live pass: chip, list line with remotes, Enter drill-in, Esc back, `o` opens folder, Fetch does not run on the 10-minute timer.**

- [ ] **Step 4: Push fork branches to origin. Do not open a PR to upstream.**

```bash
git push -u origin feat/scan-refs feat/repo-detail feat/optional-fetch run/local
```

---

## Spec coverage

| Spec item | Task |
| --- | --- |
| parse remotes / for-each-ref / assemble | 1 |
| status line counts, attention unchanged | 2 |
| sequential git, failed status null, 3 Processes | 3 |
| two-level panel, keys, no checkout | 4 |
| fetchOnScan Off, Fetch this/all, GIT_TERMINAL_PROMPT | 5 |
| run/local + symlink install | 6 |
| no upstream PR | 6 |
| discovery unchanged | none (keep findCommand) |
