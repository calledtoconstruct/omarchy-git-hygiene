const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')

const root = path.resolve(__dirname, '..')
function read(relative) {
  return fs.readFileSync(path.join(root, relative), 'utf8')
}

const manifest = JSON.parse(read('manifest.json'))
assert.equal(manifest.schemaVersion, 1)
assert.equal(manifest.id, 'community.git-hygiene')
assert.deepEqual(manifest.kinds, ['bar-widget'])
assert.equal(manifest.entryPoints.barWidget, 'GitHygieneWidget.qml')
assert.equal(manifest.license, 'MIT')
assert.match(read('LICENSE'), /MIT License/)

const widget = read('GitHygieneWidget.qml')

// Bar-widget contract.
assert.match(widget, /^BarWidget \{/m)
assert.match(widget, /moduleName: "community\.git-hygiene"/)
assert.match(widget, /implicitWidth: button\.implicitWidth/)
assert.match(widget, /bar: root\.bar/)

// Scan pipeline: everything parses through the tested model, and the git
// invocations are sequential (one reusable process), never a fan-out.
assert.match(widget, /GitHygieneModel\.findCommand/, 'discovery command built by the model')
assert.match(widget, /GitHygieneModel\.parseFindOutput/, 'discovery parses through the model')
assert.match(widget, /GitHygieneModel\.parseStatus/, 'status parses through the model')
assert.match(widget, /GitHygieneModel\.summarize/, 'the badge state comes from the model')
assert.match(widget, /GitHygieneModel\.normalizeRoots/, 'roots validate through the model')
assert.match(widget, /"git", "-C", next, "status", "--porcelain=v2", "--branch"/,
  'per-repo status is a fixed argument array')
assert.equal((widget.match(/\bProcess\s*\{/g) || []).length, 2,
  'one find process and one reusable git process, nothing else')
assert.match(widget, /if \(scanning \|\| roots\.length === 0\) return/, 'scans are serialized')
assert.equal((widget.match(/could not be started/g) || []).length, 2,
  'both processes have start-failure guards')

// Cadence: the interval is user-configurable, floored at one minute, and
// zero disables it entirely.
assert.match(widget, /running: root\.intervalMs > 0/)
assert.match(widget, /Math\.max\(60000, root\.intervalMs\)/)
assert.match(widget, /GitHygieneModel\.scanIntervalMs/)

assert.doesNotMatch(widget, /execDetached|bash -c|sh -c/)
assert.doesNotMatch(widget, /#[0-9a-fA-F]{6}/)

assert.match(widget, /IpcHandler \{/)
assert.match(widget, /target: "community\.git-hygiene"/)

console.log('ok - git hygiene contract')
