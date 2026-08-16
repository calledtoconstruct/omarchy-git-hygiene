import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "model/GitHygieneModel.js" as GitHygieneModel

// Git repo hygiene badge: counts dirty and unpushed repos across configured
// roots. Scans on load, on click, and on a configurable interval; each scan
// is one `find` plus one sequential `git status` per discovered repo, all
// fixed argument arrays. The badge takes the bar's active color when
// something needs attention and dims when everything is clean.
BarWidget {
  id: root
  moduleName: "community.git-hygiene"

  readonly property var roots: GitHygieneModel.normalizeRoots(
    setting("roots", GitHygieneModel.DEFAULT_ROOTS), Quickshell.env("HOME"))
  readonly property real intervalMs: GitHygieneModel.scanIntervalMs(
    setting("scanIntervalMinutes", GitHygieneModel.DEFAULT_SCAN_MINUTES))

  property bool scanning: false
  property var pendingRepos: []
  property var scannedRepos: []
  property var summary: GitHygieneModel.summarize([])
  property string scanError: ""

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function requestScan() {
    if (scanning || roots.length === 0) return
    scanning = true
    scanError = ""
    findProcess.command = GitHygieneModel.findCommand(roots)
    runProcess(findProcess)
  }

  function finishScan(message) {
    scanning = false
    scanError = message || ""
    summary = GitHygieneModel.summarize(scannedRepos)
  }

  function scanNextRepo() {
    if (pendingRepos.length === 0) {
      finishScan("")
      return
    }
    var next = pendingRepos[0]
    pendingRepos = pendingRepos.slice(1)
    statusProcess.repoPath = next
    statusProcess.command = ["git", "-C", next, "status", "--porcelain=v2", "--branch"]
    runProcess(statusProcess)
  }

  // Quickshell emits no `exited` when a binary cannot be started, only
  // runningChanged — an exit that was never seen is a start failure.
  function runProcess(proc) {
    proc.exitSeen = false
    proc.running = true
  }

  Process {
    id: findProcess
    property bool exitSeen: false
    command: ["find", "/nonexistent", "-maxdepth", "1", "-name", ".git"]
    onRunningChanged: if (!running && !exitSeen) root.finishScan("find could not be started")

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        findProcess.exitSeen = true
        root.pendingRepos = GitHygieneModel.parseFindOutput(text)
        root.scannedRepos = []
        root.scanNextRepo()
      }
    }
  }

  Process {
    id: statusProcess
    property bool exitSeen: false
    property string repoPath: ""
    command: ["git", "--version"]
    onRunningChanged: if (!running && !exitSeen) root.finishScan("git could not be started")

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        statusProcess.exitSeen = true
        root.scannedRepos = root.scannedRepos.concat([{
          path: statusProcess.repoPath,
          status: GitHygieneModel.parseStatus(text)
        }])
        root.scanNextRepo()
      }
    }
  }

  // Interval rescan (weather-style ambient cadence); 0 disables it. The
  // initial scan fires once shortly after load.
  Timer {
    running: root.intervalMs > 0
    interval: Math.max(60000, root.intervalMs)
    repeat: true
    onTriggered: root.requestScan()
  }

  Timer {
    running: true
    interval: 3000
    repeat: false
    onTriggered: root.requestScan()
  }

  IpcHandler {
    target: "community.git-hygiene"

    function scan(): string {
      root.requestScan()
      return "scanning"
    }

    function status(): string {
      return JSON.stringify(root.summary)
    }
  }

  WidgetButton {
    id: button
    bar: root.bar
    text: "󰊢"
    active: root.summary.attention
    dimmed: !root.summary.attention && !root.scanning
    tooltipText: root.scanError !== ""
      ? "Git hygiene: " + root.scanError
      : (root.scanning ? "Scanning repos…"
        : GitHygieneModel.summaryLine(root.summary) + " — click to rescan")
    onPressed: root.requestScan()
  }
}
