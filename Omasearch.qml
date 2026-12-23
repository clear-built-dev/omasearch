import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "OmasearchSearch.js" as OmasearchSearch

Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null

  readonly property string homeDir: Quickshell.env("HOME")
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (homeDir + "/.local/state")) + "/omarchy"
  readonly property string statePath: stateDir + "/clearbuilt-omasearch-state.json"
  readonly property string defaultMenuPath: omarchyPath + "/default/omarchy/omarchy-menu.jsonc"
  readonly property string userMenuPath: (Quickshell.env("XDG_CONFIG_HOME") || (homeDir + "/.config")) + "/omarchy/extensions/omarchy-menu.jsonc"

  readonly property var appLibrary: root.shell ? root.shell.appLibrary : null

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  property bool opened: false
  property string filterText: ""
  property int selectedIndex: 0
  property bool cursorActive: true
  property bool showEmptySuggestions: false
  property bool actionsOpen: false
  property int actionIndex: 0
  property var actionItem: null
  property var currentActions: []
  property bool confirmOpen: false
  property string pendingActionId: ""
  property var pendingActionItem: null
  property string confirmMessage: ""

  // Cached backend data
  property var menuDefaultActions: []
  property var menuUserActions: []
  property var menuActions: []
  property bool defaultMenuSettled: false
  property bool userMenuSettled: false
  property var whenResults: ({})
  property var checkedResults: ({})
  property var disabledResults: ({})
  property bool guardsPending: false
  property double guardLastCompletedAt: 0
  readonly property int guardCacheTtlMs: 5000

  property var openWindows: []
  property var frecencyMap: ({})
  property var learnedMap: ({})
  property var searchHistory: []
  property var calcHistory: []
  property int historyCursor: -1
  property bool stateLoaded: false

  // Async query results
  property int searchSerial: 0
  property var fdResults: []
  property var plocateResults: []
  property var dirResults: []
  property var grepResults: []
  property string calcResult: ""
  property string calcExpr: ""
  property bool asyncBusy: fdProc.running || plocateProc.running || dirProc.running || qalcProc.running || rgProc.running

  // Theme tokens aligned with Omarchy's menu surface
  property color background: Commons.Color.menu.background
  property color foreground: Commons.Color.menu.text
  property color border: Commons.Color.menu.border
  property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  property color scrim: Commons.Color.menu.scrim
  property color selectedBackground: Commons.Color.menu.selectedBackground
  property color selectedText: Commons.Color.menu.selectedText
  property color selectedBorder: Commons.Color.menu.selectedBorder
  property var selectedBorderSpec: Border.surfaceSpec("menu", "selected-border", selectedBorder, 0)
  readonly property real rowReservedBorderLeft: Border.left(selectedBorderSpec)
  readonly property real rowReservedBorderRight: Border.right(selectedBorderSpec)
  readonly property int cornerRadius: Style.cornerRadius
  property string fontFamily: Style.font.menuFamily

  property int contentMargin: Style.spacing.panelPadding
  property int contentSpacing: Style.spacing.sm
  property int headerHeight: Math.max(Style.space(40), Style.font.heading + Style.spacing.controlPaddingY * 2)
  property int rowHeight: Math.max(Style.space(52), Style.font.heading + Style.font.caption + Style.spacing.rowPaddingX * 2)
  property int actionRowHeight: Math.max(Style.space(42), Style.font.body + Style.spacing.rowPaddingX * 2)
  property int actionHeaderHeight: Style.space(26)
  property int rowSpacing: Style.spacing.xs
  property int footerHeight: Math.max(Style.space(24), Style.font.caption + Style.spacing.sm * 2)
  property int maxVisibleRows: 8

  property int cardWidth: Math.min(Style.space(690), panel.width - Style.gapsOut * 2)
  property int maxCardHeight: Math.min(
    contentMargin * 2 + headerHeight + contentSpacing * 2 + footerHeight + maxVisibleRows * rowHeight + (maxVisibleRows - 1) * rowSpacing,
    panel.height - Style.gapsOut * 2
  )

  readonly property var parsedQuery: OmasearchSearch.parseQuery(root.filterText, root.homeDir)
  readonly property bool showingEmptyState: !root.actionsOpen && displayModel.count === 0 && root.filterText.trim().length > 0 && !root.asyncBusy
  readonly property int emptyStateHeight: Style.space(76)
  readonly property int listAreaHeight: {
    if (root.actionsOpen) {
      var ah = currentActions.length * actionRowHeight + Math.max(0, currentActions.length - 1) * rowSpacing
      return Math.min(ah, maxVisibleRows * rowHeight)
    }
    if (displayModel.count > 0) {
      var shown = Math.min(displayModel.count, maxVisibleRows)
      return shown * rowHeight + Math.max(0, shown - 1) * rowSpacing
    }
    if (root.showingEmptyState) return emptyStateHeight
    return 0
  }
  readonly property int minConfirmHeight: root.confirmOpen ? Style.space(180) : 0
  readonly property int cardHeight: Math.min(
    Math.max(
      minConfirmHeight,
      contentMargin * 2 + headerHeight + footerHeight + contentSpacing
        + (listAreaHeight > 0 ? contentSpacing + listAreaHeight : 0)
        + (root.actionsOpen ? actionHeaderHeight + contentSpacing : 0)
    ),
    panel.height - Style.gapsOut * 2
  )

  ListModel { id: displayModel }
  property var currentRows: []

  onFilterTextChanged: {
    if (filterInput.text !== root.filterText) filterInput.text = root.filterText
  }

  // ---------------------------------------------------------------- lifecycle

  function open(payloadJson) {
    root.stopAsyncSearches()
    root.actionsOpen = false
    root.confirmOpen = false
    root.pendingActionId = ""
    root.pendingActionItem = null
    root.actionItem = null
    root.currentActions = []
    root.showEmptySuggestions = false
    root.historyCursor = -1
    root.fdResults = []
    root.plocateResults = []
    root.dirResults = []
    root.grepResults = []
    root.calcResult = ""
    root.calcExpr = ""
    root.selectedIndex = 0
    root.cursorActive = true
    root.filterText = ""
    root.opened = true
    pointerGate.reset()

    if (root.appLibrary) root.appLibrary.refreshIcons()
    hyprctlProc.running = false
    hyprctlProc.running = true
    if (root.menuActions.length > 0 && (Date.now() - root.guardLastCompletedAt > root.guardCacheTtlMs))
      root.evaluateGuards()

    root.rebuildDisplay()
    Qt.callLater(function() { filterInput.forceActiveFocus() })
  }

  function close() {
    root.opened = false
    root.actionsOpen = false
    root.confirmOpen = false
    root.stopAsyncSearches()
    asyncDebounce.stop()
  }

  function dismiss() {
    root.close()
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "clearbuilt.omasearch")
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function ping() { return "ok" }

  function stopAsyncSearches() {
    fdProc.running = false
    plocateProc.running = false
    dirProc.running = false
    qalcProc.running = false
    rgProc.running = false
    grepTimeout.stop()
  }

  // ---------------------------------------------------------- data loading

  FileView {
    id: defaultMenuFile
    path: root.defaultMenuPath
    watchChanges: true
    onLoaded: {
      root.menuDefaultActions = OmasearchSearch.parseMenuActions(text())
      root.defaultMenuSettled = true
      root.rebuildMenuCatalog()
    }
    onFileChanged: reload()
  }

  FileView {
    id: userMenuFile
    path: root.userMenuPath
    watchChanges: true
    printErrors: false
    onLoaded: {
      root.menuUserActions = OmasearchSearch.parseMenuActions(text())
      root.userMenuSettled = true
      root.rebuildMenuCatalog()
    }
    onLoadFailed: {
      root.menuUserActions = []
      root.userMenuSettled = true
      root.rebuildMenuCatalog()
    }
    onFileChanged: reload()
  }

  FileView {
    id: stateFile
    path: root.statePath
    printErrors: false
    onLoaded: {
      if (root.stateLoaded) return
      root.stateLoaded = true
      try {
        var parsed = JSON.parse(text() || "{}")
        if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
          root.frecencyMap = (parsed.frecency && typeof parsed.frecency === "object") ? parsed.frecency : ({})
          root.learnedMap = (parsed.learned && typeof parsed.learned === "object") ? parsed.learned : ({})
          root.searchHistory = Array.isArray(parsed.history) ? parsed.history : []
          root.calcHistory = Array.isArray(parsed.calcHistory) ? parsed.calcHistory : []
        }
      } catch (e) {
        root.frecencyMap = ({})
        root.learnedMap = ({})
        root.searchHistory = []
        root.calcHistory = []
      }
    }
    onLoadFailed: root.stateLoaded = true
  }

  function rebuildMenuCatalog() {
    var merged = {}
    var i
    for (i = 0; i < root.menuDefaultActions.length; i++)
      merged[root.menuDefaultActions[i].id] = root.menuDefaultActions[i]
    for (i = 0; i < root.menuUserActions.length; i++)
      merged[root.menuUserActions[i].id] = root.menuUserActions[i]
    var out = []
    for (var k in merged) out.push(merged[k])
    root.menuActions = out
    root.guardLastCompletedAt = 0
    if (root.defaultMenuSettled && root.userMenuSettled) root.evaluateGuards()
    if (root.opened) root.rebuildDisplay()
  }

  function evaluateGuards() {
    if (guardProc.running) {
      root.guardsPending = true
      return
    }
    root.guardsPending = false
    var script = OmasearchSearch.buildGuardScript(root.menuActions)
    if (!script) {
      root.whenResults = ({})
      root.checkedResults = ({})
      root.disabledResults = ({})
      return
    }
    guardProc.collected = ""
    guardProc.command = ["bash", "-lc", script]
    guardProc.running = true
  }

  Process {
    id: guardProc
    property string collected: ""
    stdout: SplitParser {
      onRead: function(data) { guardProc.collected += data + "\n" }
    }
    onExited: function(exitCode, exitStatus) {
      if (exitCode !== 0 || exitStatus !== 0) {
        if (root.guardsPending) Qt.callLater(function() { root.evaluateGuards() })
        return
      }
      var nextWhen = ({})
      var nextChecked = ({})
      var nextDisabled = ({})
      var lines = guardProc.collected.split("\n")
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i]
        if (line.length < 5) continue
        var prefix = line.slice(0, 2)
        var eq = line.lastIndexOf("=")
        if (eq <= 2) continue
        var id = line.slice(2, eq)
        var val = line.slice(eq + 1) === "1"
        if (prefix === "W:") nextWhen[id] = val
        else if (prefix === "C:") nextChecked[id] = val
        else if (prefix === "D:") nextDisabled[id] = val
      }
      root.whenResults = nextWhen
      root.checkedResults = nextChecked
      root.disabledResults = nextDisabled
      root.guardLastCompletedAt = Date.now()
      if (root.opened) root.rebuildDisplay()
      if (root.guardsPending) Qt.callLater(function() { root.evaluateGuards() })
    }
  }

  Connections {
    target: root.appLibrary
    function onAppsChanged() {
      if (root.opened) root.rebuildDisplay()
    }
  }

  Process {
    id: hyprctlProc
    command: ["hyprctl", "clients", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var clients = JSON.parse(text || "[]")
          if (!Array.isArray(clients)) clients = []
          var list = []
          for (var i = 0; i < clients.length; i++) {
            var c = clients[i]
            if (!c || !c.address || !c.mapped) continue
            list.push({
              address: String(c.address),
              title: String(c.title || c.initialTitle || c.class || "Window"),
              appClass: String(c.class || ""),
              initialClass: String(c.initialClass || ""),
              workspace: (c.workspace && c.workspace.name) ? String(c.workspace.name) : String((c.workspace && c.workspace.id) || "")
            })
          }
          root.openWindows = list
          if (root.opened) root.rebuildDisplay()
        } catch (e) {
          root.openWindows = []
        }
      }
    }
  }

  Process {
    id: fdProc
    property int mySerial: 0
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (fdProc.mySerial !== root.searchSerial) return
        var lines = String(text || "").split("\n")
        var out = []
        for (var i = 0; i < lines.length; i++) {
          var p = lines[i].trim()
          if (!p) continue
          var isDir = p.charAt(p.length - 1) === "/"
          var clean = isDir ? p.slice(0, -1) : p
          out.push({ path: clean, isDir: isDir })
          if (out.length >= 35) break
        }
        root.fdResults = out
        root.rebuildDisplay()

        var q = root.parsedQuery
        if (out.length < 10 && (q.mode === "files" || (q.mode === "all" && q.term.length >= 2))) {
          root.launchPlocate(q.term, fdProc.mySerial)
        }
      }
    }
  }

  Process {
    id: plocateProc
    property int mySerial: 0
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (plocateProc.mySerial !== root.searchSerial) return
        var lines = String(text || "").split("\n")
        var out = []
        for (var i = 0; i < lines.length; i++) {
          var line = lines[i]
          if (!line) continue
          var tab = line.indexOf("\t")
          var isDir = false
          var p = line
          if (tab === 1 && (line.charAt(0) === "d" || line.charAt(0) === "f")) {
            isDir = line.charAt(0) === "d"
            p = line.slice(2)
          }
          p = p.replace(/\r$/, "")
          if (!p) continue
          out.push({ path: p, isDir: isDir })
          if (out.length >= 30) break
        }
        root.plocateResults = out
        root.rebuildDisplay()
      }
    }
  }

  Process {
    id: dirProc
    property int mySerial: 0
    property string baseDir: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (dirProc.mySerial !== root.searchSerial) return
        var lines = String(text || "").split("\n")
        var out = []
        var prefix = dirProc.baseDir === "/" ? "/" : (dirProc.baseDir + "/")
        for (var i = 0; i < lines.length; i++) {
          var line = lines[i]
          if (!line) continue
          var tab = line.indexOf("\t")
          if (tab < 0) continue
          var typeChar = line.slice(0, tab)
          var name = line.slice(tab + 1)
          if (!name) continue
          out.push({
            path: prefix + name,
            name: name,
            isDir: typeChar === "d"
          })
        }
        out.sort(function(a, b) {
          if (a.isDir !== b.isDir) return a.isDir ? -1 : 1
          return a.name.toLowerCase().localeCompare(b.name.toLowerCase())
        })
        root.dirResults = out
        root.rebuildDisplay()
      }
    }
  }

  Process {
    id: qalcProc
    property int mySerial: 0
    property string expr: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (qalcProc.mySerial !== root.searchSerial) return
        var res = String(text || "").trim()
        if (res && res.indexOf("error:") !== 0 && res.indexOf("warning:") !== 0) {
          var lines = res.split("\n")
          var val = lines[lines.length - 1].trim()
          if (val && val !== qalcProc.expr) {
            root.calcExpr = qalcProc.expr
            root.calcResult = val
            root.rebuildDisplay()
            return
          }
        }
        if (!OmasearchSearch.tryInstantDateCalc(qalcProc.expr)) root.calcResult = ""
        root.rebuildDisplay()
      }
    }
  }

  Timer {
    id: grepTimeout
    interval: 1500
    repeat: false
    onTriggered: {
      if (rgProc.running) rgProc.running = false
    }
  }

  // Streams rg output line by line and stops the process once the result
  // limit is reached, so a broad search never buffers its full output.
  Process {
    id: rgProc
    property int mySerial: 0
    property var collected: []
    stdout: SplitParser {
      onRead: function(data) {
        if (rgProc.mySerial !== root.searchSerial) return
        if (rgProc.collected.length >= OmasearchSearch.GREP_RESULT_LIMIT) return
        var hit = OmasearchSearch.parseGrepLine(data)
        if (!hit) return
        var next = rgProc.collected.slice()
        next.push(hit)
        rgProc.collected = next
        if (next.length >= OmasearchSearch.GREP_RESULT_LIMIT) rgProc.running = false
      }
    }
    onExited: function(exitCode, exitStatus) {
      if (rgProc.mySerial !== root.searchSerial) return
      root.grepResults = rgProc.collected
      root.rebuildDisplay()
    }
  }

  // History is handed to the writer over stdin, never argv, so it does not
  // show up in process listings.
  property bool stateSaveQueued: false

  Process {
    id: stateWriter
    property string payload: ""
    stdinEnabled: true
    command: [
      "python3", "-c",
      "import os, sys, tempfile\n" +
      "path = sys.argv[1]\n" +
      "data = sys.stdin.buffer.read()\n" +
      "if not data:\n" +
      "  sys.exit(1)\n" +
      "d = os.path.dirname(path)\n" +
      "os.makedirs(d, exist_ok=True)\n" +
      "fd, tmp = tempfile.mkstemp(dir=d, prefix='.omasearch-')\n" +
      "try:\n" +
      "  os.chmod(tmp, 0o600)\n" +
      "  with os.fdopen(fd, 'wb') as f:\n" +
      "    f.write(data)\n" +
      "  os.replace(tmp, path)\n" +
      "except BaseException:\n" +
      "  try:\n" +
      "    os.unlink(tmp)\n" +
      "  except OSError:\n" +
      "    pass\n" +
      "  raise\n",
      root.statePath
    ]
    onStarted: {
      write(payload)
      payload = ""
      stdinEnabled = false
    }
    onExited: function(exitCode, exitStatus) {
      stdinEnabled = true
      if (root.stateSaveQueued) {
        root.stateSaveQueued = false
        root.persistState()
      }
    }
  }

  function persistState() {
    if (stateWriter.running) {
      root.stateSaveQueued = true
      return
    }
    stateWriter.payload = JSON.stringify({
      frecency: root.frecencyMap,
      learned: root.learnedMap,
      history: root.searchHistory,
      calcHistory: root.calcHistory
    })
    stateWriter.running = true
  }

  function recordUsage(item) {
    var dirty = false
    if (item && item.frecencyKey) {
      var nextF = ({})
      for (var k in root.frecencyMap) nextF[k] = root.frecencyMap[k]
      var prev = nextF[item.frecencyKey] || { count: 0, lastUsed: 0 }
      nextF[item.frecencyKey] = { count: (prev.count || 0) + 1, lastUsed: Date.now() }
      var keys = Object.keys(nextF)
      if (keys.length > 400) {
        keys.sort(function(a, b) { return (nextF[b].lastUsed || 0) - (nextF[a].lastUsed || 0) })
        var trimmed = ({})
        for (var i = 0; i < 300; i++) trimmed[keys[i]] = nextF[keys[i]]
        nextF = trimmed
      }
      root.frecencyMap = nextF
      dirty = true

      var qNorm = root.filterText.trim().toLowerCase()
      if (qNorm && qNorm.length >= 1 && qNorm.length <= 24 && root.parsedQuery.mode === "all") {
        var nextL = ({})
        for (var lk in root.learnedMap) nextL[lk] = root.learnedMap[lk]
        nextL[qNorm] = item.frecencyKey
        var lKeys = Object.keys(nextL)
        if (lKeys.length > 300) delete nextL[lKeys[0]]
        root.learnedMap = nextL
      }
    }

    var rawQ = root.filterText.trim()
    if (rawQ) {
      var nextH = [rawQ]
      for (var hi = 0; hi < root.searchHistory.length && nextH.length < 30; hi++) {
        if (root.searchHistory[hi] !== rawQ) nextH.push(root.searchHistory[hi])
      }
      root.searchHistory = nextH
      dirty = true
    }

    if (item && item.kind === "calc" && item.calcExpr && item.calcValue) {
      var nextC = [{ expr: item.calcExpr, value: item.calcValue }]
      for (var ci = 0; ci < root.calcHistory.length && nextC.length < 25; ci++) {
        var c = root.calcHistory[ci]
        if (c && c.expr !== item.calcExpr) nextC.push(c)
      }
      root.calcHistory = nextC
      dirty = true
    }

    if (dirty) root.persistState()
  }

  // ---------------------------------------------------------- search dispatch

  Timer {
    id: asyncDebounce
    interval: 75
    repeat: false
    onTriggered: root.dispatchAsyncSearches()
  }

  function setFilter(nextFilter) {
    root.filterText = nextFilter
    root.actionsOpen = false
    root.confirmOpen = false
    root.actionItem = null
    root.selectedIndex = 0
    root.cursorActive = true
    if (nextFilter.trim().length > 0) root.showEmptySuggestions = false

    root.searchSerial += 1
    root.stopAsyncSearches()
    root.fdResults = []
    root.plocateResults = []
    root.dirResults = []
    root.grepResults = []
    root.calcResult = ""
    root.calcExpr = ""

    // Instant JS calc (dates/unix) before qalc finishes
    var q = root.parsedQuery
    if ((q.mode === "calc" || (q.mode === "all" && q.isMath)) && q.term) {
      var instant = OmasearchSearch.tryInstantDateCalc(q.term)
      if (instant) {
        root.calcExpr = instant.expr
        root.calcResult = instant.value
      }
    }

    root.rebuildDisplay()
    asyncDebounce.restart()
  }

  function launchPlocate(term, serial) {
    if (!term || term.length < 2) return
    plocateProc.running = false
    plocateProc.mySerial = serial
    plocateProc.command = [
      "bash", "-c",
      "plocate -i -l 40 -0 -- \"$1\" | while IFS= read -r -d '' p; do " +
      "if [ -d \"$p\" ]; then printf 'd\\t%s\\n' \"$p\"; " +
      "elif [ -e \"$p\" ]; then printf 'f\\t%s\\n' \"$p\"; fi; done",
      "bash", term
    ]
    plocateProc.running = true
  }

  function dispatchAsyncSearches() {
    var q = root.parsedQuery
    var serial = root.searchSerial

    if (q.mode === "path") {
      dirProc.running = false
      dirProc.mySerial = serial
      dirProc.baseDir = q.pathDir || "/"
      dirProc.command = ["find", dirProc.baseDir, "-maxdepth", "1", "-mindepth", "1", "-printf", "%y\t%f\n"]
      dirProc.running = true
      return
    }

    if (q.mode === "calc" || (q.mode === "all" && q.isMath)) {
      if (q.term.length > 0 && !OmasearchSearch.tryInstantDateCalc(q.term)) {
        qalcProc.running = false
        qalcProc.mySerial = serial
        qalcProc.expr = q.term
        qalcProc.command = ["qalc", "-t", "--", q.term]
        qalcProc.running = true
      }
      if (q.mode === "calc") return
    }

    if (q.mode === "grep") {
      if (q.term.length >= 2) {
        rgProc.running = false
        rgProc.mySerial = serial
        rgProc.collected = []
        rgProc.command = [
          "rg", "--no-heading", "--line-number", "--smart-case",
          "--max-count", "2", "--max-filesize", "512K", "--max-depth", "5",
          "--max-columns", "200", "--max-columns-preview",
          "--glob", "!.git", "--glob", "!node_modules", "--glob", "!.cache",
          "--", q.term, root.homeDir
        ]
        rgProc.running = true
        grepTimeout.restart()
      }
      return
    }

    if (q.mode === "files") {
      if (q.term.length >= 1) {
        fdProc.running = false
        fdProc.mySerial = serial
        fdProc.command = [
          "fd", "--max-results", "35", "--max-depth", "7", "--hidden",
          "--exclude", ".git", "--exclude", "node_modules", "--exclude", ".cache",
          "--exclude", ".local/share/Steam", "--color=never",
          "--", q.term, root.homeDir
        ]
        fdProc.running = true
      } else {
        dirProc.running = false
        dirProc.mySerial = serial
        dirProc.baseDir = root.homeDir
        dirProc.command = ["find", root.homeDir, "-maxdepth", "1", "-mindepth", "1", "-printf", "%y\t%f\n"]
        dirProc.running = true
      }
      return
    }

    if (q.mode === "all" && q.term.length >= 2) {
      fdProc.running = false
      fdProc.mySerial = serial
      fdProc.command = [
        "fd", "--max-results", "25", "--max-depth", "5",
        "--exclude", ".git", "--exclude", "node_modules", "--exclude", ".cache",
        "--exclude", ".local/share/Steam", "--color=never",
        "--", q.term, root.homeDir
      ]
      fdProc.running = true
    }
  }

  // ---------------------------------------------------------- result building

  function makeRow(fields) {
    return {
      itemId: String(fields.itemId || ""),
      frecencyKey: String(fields.frecencyKey || ""),
      kind: String(fields.kind || ""),
      badge: String(fields.badge || ""),
      icon: String(fields.icon || ""),
      appIcon: String(fields.appIcon || ""),
      desktopId: String(fields.desktopId || ""),
      label: String(fields.label || ""),
      detail: String(fields.detail || ""),
      path: String(fields.path || ""),
      address: String(fields.address || ""),
      command: String(fields.command || ""),
      url: String(fields.url || ""),
      ipcTarget: String(fields.ipcTarget || ""),
      ipcPayload: String(fields.ipcPayload || ""),
      calcExpr: String(fields.calcExpr || ""),
      calcValue: String(fields.calcValue || ""),
      grepLine: String(fields.grepLine || ""),
      actionMenuId: String(fields.actionMenuId || ""),
      disabled: fields.disabled === true,
      score: Number(fields.score || 0)
    }
  }

  function rebuildDisplay() {
    pointerGate.reset()
    displayModel.clear()
    var q = root.parsedQuery
    var rows = []
    var term = q.term
    var rawQuery = root.filterText
    var i

    if (!root.filterText.trim() && !root.showEmptySuggestions) {
      root.currentRows = []
      root.selectedIndex = 0
      return
    }

    // 1. Path mode
    if (q.mode === "path") {
      var pf = q.pathFilter.toLowerCase()
      for (i = 0; i < root.dirResults.length; i++) {
        var d = root.dirResults[i]
        if (pf && d.name.toLowerCase().indexOf(pf) < 0) continue
        if (!pf && d.name.charAt(0) === ".") continue
        var s = pf ? OmasearchSearch.scoreText(d.name, d.name, pf) : (d.isDir ? 5000 : 3000)
        rows.push(root.makeRow({
          itemId: "path:" + d.path,
          frecencyKey: "path:" + d.path,
          kind: d.isDir ? "folder" : "file",
          badge: d.isDir ? strings.t("kind.folder") : strings.t("kind.file"),
          icon: OmasearchSearch.fileIconFor(d.name, d.isDir),
          label: d.name + (d.isDir ? "/" : ""),
          detail: OmasearchSearch.shortenPath(d.path, root.homeDir),
          path: d.path,
          score: s + (d.isDir ? 200 : 0)
        }))
      }
      rows.sort(function(a, b) {
        if (b.score !== a.score) return b.score - a.score
        return a.label.toLowerCase().localeCompare(b.label.toLowerCase())
      })
      if (rows.length > 50) rows = rows.slice(0, 50)
      root.commitRows(rows)
      return
    }

    // 2. Shell command mode
    if (q.mode === "shell") {
      if (term) {
        rows.push(root.makeRow({
          itemId: "shell:" + term,
          kind: "shell",
          badge: strings.t("kind.shell"),
          icon: "󰆍",
          label: term,
          detail: strings.t("detail.runInTerminal").arg(term),
          command: term,
          score: 20000
        }))
      }
      root.commitRows(rows)
      return
    }

    // 3. Explicit web prefix mode
    if (q.mode === "web" && q.webTarget) {
      var engineName = strings.t(q.webTarget.labelKey)
      var searchUrl = q.webTarget.url + encodeURIComponent(term)
      rows.push(root.makeRow({
        itemId: "web:" + searchUrl,
        kind: "web",
        badge: strings.t("kind.web"),
        icon: q.webTarget.icon,
        label: term ? (engineName + ": " + term) : engineName,
        detail: term ? strings.t("detail.webSearch").arg(engineName).arg(term) : q.webTarget.url,
        url: term ? searchUrl : q.webTarget.url.split("?")[0],
        score: 20000
      }))
      root.commitRows(rows)
      return
    }

    // 4. Calculator result & Calc History when `=` alone
    if (q.mode === "calc" && !term) {
      for (i = 0; i < root.calcHistory.length; i++) {
        var ch = root.calcHistory[i]
        rows.push(root.makeRow({
          itemId: "calchist:" + i,
          kind: "calc",
          badge: strings.t("kind.calc"),
          icon: "󰃬",
          label: ch.expr + " = " + ch.value,
          detail: strings.t("detail.calcHistory").arg(ch.value),
          calcExpr: ch.expr,
          calcValue: ch.value,
          score: 10000 - i
        }))
      }
      root.commitRows(rows)
      return
    }
    if (root.calcResult && (q.mode === "calc" || q.mode === "all")) {
      rows.push(root.makeRow({
        itemId: "calc:" + root.calcExpr,
        kind: "calc",
        badge: strings.t("kind.calc"),
        icon: "󰃬",
        label: "= " + root.calcResult,
        detail: strings.t("detail.calcHint").arg(root.calcResult) + "  ·  " + root.calcExpr,
        calcExpr: root.calcExpr,
        calcValue: root.calcResult,
        score: 28000
      }))
      if (q.mode === "calc") {
        root.commitRows(rows)
        return
      }
    } else if (q.mode === "calc") {
      root.commitRows(rows)
      return
    }

    // 5. Grep mode
    if (q.mode === "grep") {
      for (i = 0; i < root.grepResults.length; i++) {
        var g = root.grepResults[i]
        var gName = OmasearchSearch.baseName(g.path)
        rows.push(root.makeRow({
          itemId: "grep:" + g.path + ":" + g.line,
          frecencyKey: "path:" + g.path,
          kind: "grep",
          badge: strings.t("kind.grep"),
          icon: "󰈮",
          label: gName + ":" + g.line + "  " + g.snippet,
          detail: OmasearchSearch.shortenPath(g.path, root.homeDir),
          path: g.path,
          grepLine: g.line,
          score: 10000 - i * 10
        }))
      }
      root.commitRows(rows)
      return
    }

    // 6. Open Hyprland windows
    if (q.mode === "windows" || q.mode === "all") {
      for (i = 0; i < root.openWindows.length; i++) {
        var w = root.openWindows[i]
        var wHay = w.title + " " + w.appClass + " " + w.workspace
        var wScore = term ? OmasearchSearch.scoreText(w.title, wHay, term) : 8500
        if (wScore < 0) continue
        var fKeyW = "win:" + w.appClass
        rows.push(root.makeRow({
          itemId: "win:" + w.address,
          frecencyKey: fKeyW,
          kind: "window",
          badge: strings.t("kind.window"),
          icon: "󰖯",
          label: w.title,
          detail: (w.appClass ? w.appClass + "  ·  " : "") + strings.t("detail.workspace").arg(w.workspace),
          address: w.address,
          score: wScore + (q.mode === "windows" ? 5000 : 1000)
            + OmasearchSearch.frecencyBonus(root.frecencyMap, fKeyW)
            + OmasearchSearch.learnedBonus(root.learnedMap, rawQuery, fKeyW)
        }))
      }
      if (q.mode === "windows") {
        rows.sort(function(a, b) { return b.score - a.score })
        root.commitRows(rows)
        return
      }
    }

    // 7. Applications (with focus-existing-window matching!)
    if (q.mode === "all" && root.appLibrary) {
      var apps = root.appLibrary.sortedEntries("")
      var appHits = []
      for (i = 0; i < apps.length; i++) {
        var entry = apps[i].entry
        if (!entry) continue
        var aName = root.appLibrary.entryName(entry)
        var aSub = root.appLibrary.entrySubtext(entry)
        var keywords = ""
        try { if (entry.keywords && typeof entry.keywords.join === "function") keywords = entry.keywords.join(" ") } catch (e) {}
        var aHay = [aName, aSub, entry.comment || "", keywords, entry.id].join(" ")
        var aScore = term ? OmasearchSearch.scoreText(aName, aHay, term) : 7000
        if (aScore < 0) continue
        var matchedWin = OmasearchSearch.matchWindowForApp(entry.id, aName, root.openWindows)
        var fKeyA = "app:" + entry.id
        appHits.push(root.makeRow({
          itemId: "app:" + entry.id,
          frecencyKey: fKeyA,
          kind: "app",
          badge: matchedWin ? strings.t("kind.running") : strings.t("kind.app"),
          appIcon: entry.icon || "",
          desktopId: entry.id,
          address: matchedWin ? matchedWin.address : "",
          label: aName,
          detail: matchedWin
            ? strings.t("detail.runningApp").arg(matchedWin.workspace)
            : (aSub || entry.id),
          score: aScore + (term ? 2200 : 0) + (matchedWin ? 400 : 0)
            + OmasearchSearch.frecencyBonus(root.frecencyMap, fKeyA)
            + OmasearchSearch.learnedBonus(root.learnedMap, rawQuery, fKeyA)
        }))
      }
      appHits.sort(function(a, b) { return b.score - a.score })
      var appCap = term ? 16 : 8
      for (i = 0; i < appHits.length && i < appCap; i++) rows.push(appHits[i])
    }

    // 8. Built-in Omarchy commands (Clipboard, Emojis, Theme, Background, Menu)
    if (q.mode === "all") {
      var builtins = OmasearchSearch.builtInCommands(strings)
      for (i = 0; i < builtins.length; i++) {
        var b = builtins[i]
        var bScore = term ? OmasearchSearch.scoreText(b.label, b.searchText, term) : 6500
        if (bScore < 0) continue
        rows.push(root.makeRow({
          itemId: b.id,
          frecencyKey: b.id,
          kind: "builtin",
          badge: strings.t("kind.builtin"),
          icon: b.icon,
          label: b.label,
          detail: b.detail,
          ipcTarget: b.ipcTarget,
          ipcPayload: b.ipcPayload,
          score: bScore + (term ? 1400 : 0)
            + OmasearchSearch.frecencyBonus(root.frecencyMap, b.id)
            + OmasearchSearch.learnedBonus(root.learnedMap, rawQuery, b.id)
        }))
      }
    }

    // 9. Omarchy menu actions (live when/checked/disabled!)
    if (q.mode === "all" && term) {
      var actHits = []
      for (i = 0; i < root.menuActions.length; i++) {
        var m = root.menuActions[i]
        if (m.when && root.whenResults[m.id] === false) continue
        var mScore = OmasearchSearch.scoreText(m.label, m.searchText, term)
        if (mScore < 0) continue
        var isChecked = m.checked && root.checkedResults[m.id] === true
        var isDisabled = m.disabled && root.disabledResults[m.id] === true
        var fKeyM = "action:" + m.id
        actHits.push(root.makeRow({
          itemId: "action:" + m.id,
          frecencyKey: fKeyM,
          kind: "action",
          badge: strings.t("kind.action"),
          icon: m.icon || "󰘳",
          label: m.label + (isChecked ? "  ✓" : ""),
          detail: m.detail,
          command: m.action,
          actionMenuId: m.id,
          disabled: isDisabled,
          score: mScore + 800 - (isDisabled ? 1500 : 0)
            + OmasearchSearch.frecencyBonus(root.frecencyMap, fKeyM)
            + OmasearchSearch.learnedBonus(root.learnedMap, rawQuery, fKeyM)
        }))
      }
      actHits.sort(function(a, b) { return b.score - a.score })
      for (i = 0; i < actHits.length && i < 8; i++) rows.push(actHits[i])
    }

    // 10. Files & Folders
    if (q.mode === "files" || q.mode === "all") {
      if (q.mode === "files" && !term) {
        for (i = 0; i < root.dirResults.length; i++) {
          var hd = root.dirResults[i]
          if (hd.name.charAt(0) === ".") continue
          var fKeyH = "path:" + hd.path
          rows.push(root.makeRow({
            itemId: "file:" + hd.path,
            frecencyKey: fKeyH,
            kind: hd.isDir ? "folder" : "file",
            badge: hd.isDir ? strings.t("kind.folder") : strings.t("kind.file"),
            icon: OmasearchSearch.fileIconFor(hd.name, hd.isDir),
            label: hd.name,
            detail: OmasearchSearch.shortenPath(hd.path, root.homeDir),
            path: hd.path,
            score: (hd.isDir ? 4000 : 3000) + OmasearchSearch.frecencyBonus(root.frecencyMap, fKeyH)
          }))
        }
      } else {
        var seenPaths = {}
        var combinedFiles = root.fdResults.concat(root.plocateResults)
        for (i = 0; i < combinedFiles.length; i++) {
          var f = combinedFiles[i]
          if (!f || !f.path || seenPaths[f.path]) continue
          seenPaths[f.path] = true
          var base = OmasearchSearch.baseName(f.path)
          var fScore = OmasearchSearch.scoreText(base, f.path, term)
          if (fScore < 0) fScore = 2500
          var fKeyF = "path:" + f.path
          var depthPenalty = Math.min(800, f.path.split("/").length * 40)
          rows.push(root.makeRow({
            itemId: "file:" + f.path,
            frecencyKey: fKeyF,
            kind: f.isDir ? "folder" : "file",
            badge: f.isDir ? strings.t("kind.folder") : strings.t("kind.file"),
            icon: OmasearchSearch.fileIconFor(base, f.isDir),
            label: base,
            detail: OmasearchSearch.shortenPath(f.path, root.homeDir),
            path: f.path,
            score: fScore - depthPenalty + (q.mode === "files" ? 4000 : 0)
              + OmasearchSearch.frecencyBonus(root.frecencyMap, fKeyF)
              + OmasearchSearch.learnedBonus(root.learnedMap, rawQuery, fKeyF)
          }))
        }
      }
    }

    rows.sort(function(a, b) {
      if (b.score !== a.score) return b.score - a.score
      return a.label.toLowerCase().localeCompare(b.label.toLowerCase())
    })
    if (rows.length > 40) rows = rows.slice(0, 40)

    // 11. Direct URL or Google fallback
    if (q.mode === "all" && term) {
      if (q.isUrl) {
        var targetUrl = /^https?:\/\//i.test(term) ? term : ("https://" + term)
        rows.unshift(root.makeRow({
          itemId: "url:" + targetUrl,
          kind: "web",
          badge: strings.t("kind.web"),
          icon: "󰖟",
          label: term,
          detail: strings.t("detail.openUrl").arg(targetUrl),
          url: targetUrl,
          score: 18000
        }))
      } else {
        rows.push(root.makeRow({
          itemId: "web-fallback:" + term,
          kind: "web",
          badge: strings.t("kind.web"),
          icon: "󰊭",
          label: strings.t("web.google") + ": " + term,
          detail: strings.t("detail.webSearch").arg(strings.t("web.google")).arg(term),
          url: "https://www.google.com/search?q=" + encodeURIComponent(term),
          score: 1
        }))
      }
    }

    root.commitRows(rows)
  }

  function commitRows(rows) {
    root.currentRows = rows
    if (rows.length > 0) displayModel.append(rows)
    if (displayModel.count === 0) selectedIndex = 0
    else if (selectedIndex >= displayModel.count) selectedIndex = displayModel.count - 1
    else if (selectedIndex < 0) selectedIndex = 0
    cursorActive = displayModel.count > 0
    Qt.callLater(function() {
      if (displayModel.count > 0) resultList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
    })
  }

  // ---------------------------------------------------------- navigation & actions

  function handleUpKey() {
    if (!root.actionsOpen && !root.filterText && !root.showEmptySuggestions && root.searchHistory.length > 0) {
      root.historyCursor = 0
      root.setFilter(root.searchHistory[0])
      return
    }
    if (!root.actionsOpen && root.historyCursor >= 0 && root.searchHistory.length > 1 && root.selectedIndex === 0) {
      var nextIdx = Math.min(root.historyCursor + 1, root.searchHistory.length - 1)
      if (nextIdx !== root.historyCursor) {
        root.historyCursor = nextIdx
        root.setFilter(root.searchHistory[nextIdx])
        return
      }
    }
    root.select(-1)
  }

  function select(delta) {
    if (!root.actionsOpen && !root.filterText.trim() && !root.showEmptySuggestions) {
      root.showEmptySuggestions = true
      root.rebuildDisplay()
      return
    }
    var count = root.actionsOpen ? root.currentActions.length : displayModel.count
    if (count === 0) return
    pointerGate.reset()
    if (root.actionsOpen) {
      actionIndex = (actionIndex + delta + count) % count
      actionList.positionViewAtIndex(actionIndex, ListView.Contain)
    } else {
      selectedIndex = (selectedIndex + delta + count) % count
      cursorActive = true
      resultList.positionViewAtIndex(selectedIndex, ListView.Contain)
    }
  }

  function openActionDrawer(index) {
    if (index < 0 || index >= root.currentRows.length) return
    var item = root.currentRows[index]
    var actions = OmasearchSearch.buildActionsForItem(item, strings)
    if (actions.length === 0) return
    root.actionItem = item
    root.currentActions = actions
    root.actionIndex = 0
    root.actionsOpen = true
    pointerGate.reset()
  }

  function closeActionDrawer() {
    root.actionsOpen = false
    root.actionItem = null
    root.currentActions = []
    root.actionIndex = 0
  }

  function handleTabKey(forceDrawer) {
    if (root.actionsOpen) {
      root.closeActionDrawer()
      return
    }
    if (root.currentRows.length === 0) return
    var item = root.currentRows[root.selectedIndex]
    if (!forceDrawer && root.parsedQuery.mode === "path" && item && item.kind === "folder") {
      root.setFilter(OmasearchSearch.shortenPath(item.path, root.homeDir) + "/")
      return
    }
    root.openActionDrawer(root.selectedIndex)
  }

  function copyToClipboard(text) {
    if (!text) return
    Util.execArgv(["wl-copy", "--", String(text)])
  }

  function requestOrExecuteAction(actionId, item) {
    if (!item || item.disabled) return
    if (OmasearchSearch.isDestructiveAction(item.actionMenuId, actionId)) {
      root.pendingActionId = actionId
      root.pendingActionItem = item
      root.confirmMessage = strings.t("confirm.title").arg(item.label.replace(/\s+✓$/, ""))
      root.confirmOpen = true
      return
    }
    root.executeSecondaryAction(actionId, item)
  }

  function cancelConfirm() {
    root.confirmOpen = false
    root.pendingActionId = ""
    root.pendingActionItem = null
    Qt.callLater(function() { filterInput.forceActiveFocus() })
  }

  function runConfirmed() {
    var aId = root.pendingActionId
    var item = root.pendingActionItem
    root.confirmOpen = false
    root.pendingActionId = ""
    root.pendingActionItem = null
    if (aId && item) root.executeSecondaryAction(aId, item)
  }

  function executeSecondaryAction(actionId, item) {
    if (!item || item.disabled) return
    root.recordUsage(item)
    if (actionId === "launch") {
      root.dismiss()
      if (root.appLibrary) root.appLibrary.launch(item.desktopId, item.label)
    } else if (actionId === "copy-id") {
      root.copyToClipboard(item.desktopId)
      root.dismiss()
    } else if (actionId === "focus-window") {
      root.dismiss()
      Util.execArgv(["hyprctl", "dispatch", "focuswindow", "address:" + item.address])
    } else if (actionId === "close-window") {
      Util.execArgv(["hyprctl", "dispatch", "closewindow", "address:" + item.address])
      root.dismiss()
    } else if (actionId === "open-path") {
      root.dismiss()
      if (item.kind === "grep" && /^\d+$/.test(item.grepLine || "")) root.launchEditorAtLine(item.path, item.grepLine)
      else if (item.kind === "folder") Util.execArgv(["folio", item.path])
      else Util.execArgv(["xdg-open", item.path])
    } else if (actionId === "reveal-folio") {
      root.dismiss()
      Util.execArgv(["folio", OmasearchSearch.parentDir(item.path)])
    } else if (actionId === "open-editor") {
      root.dismiss()
      if (item.kind === "grep" && /^\d+$/.test(item.grepLine || "")) root.launchEditorAtLine(item.path, item.grepLine)
      else Util.execArgv(["omarchy-launch-editor", item.path])
    } else if (actionId === "open-terminal") {
      var targetDir = item.kind === "folder" ? item.path : OmasearchSearch.parentDir(item.path)
      root.dismiss()
      Util.execArgv(["bash", "-lc", "cd -- \"$1\" && exec xdg-terminal-exec", "bash", targetDir])
    } else if (actionId === "copy-path") {
      root.copyToClipboard(item.path)
      root.dismiss()
    } else if (actionId === "copy-name") {
      root.copyToClipboard(OmasearchSearch.baseName(item.path))
      root.dismiss()
    } else if (actionId === "copy-calc") {
      root.copyToClipboard(item.calcValue)
      root.dismiss()
    } else if (actionId === "copy-equation") {
      root.copyToClipboard(item.calcExpr + " = " + item.calcValue)
      root.dismiss()
    } else if (actionId === "run-action") {
      root.dismiss()
      Util.execDetached(item.command)
    } else if (actionId === "run-builtin") {
      root.dismiss()
      Util.execArgv(["omarchy-shell", "shell", "summon", item.ipcTarget, item.ipcPayload])
    } else if (actionId === "copy-command") {
      root.copyToClipboard(item.command)
      root.dismiss()
    } else if (actionId === "run-terminal") {
      root.dismiss()
      Util.execArgv([
        "xdg-terminal-exec", "-e", "bash", "-lc",
        item.command + "; printf '\\n[Press Enter to close]'; read -r _"
      ])
    } else if (actionId === "run-background") {
      root.dismiss()
      Util.execDetached(item.command)
    } else if (actionId === "open-url") {
      root.dismiss()
      Util.execArgv(["omarchy-launch-browser", item.url])
    } else if (actionId === "copy-url") {
      root.copyToClipboard(item.url)
      root.dismiss()
    }
  }

  function activatePrimary(index, modifiers) {
    if (index < 0 || index >= root.currentRows.length) return
    var item = root.currentRows[index]
    if (item.disabled) return
    var altMod = !!(modifiers & Qt.AltModifier)
    var shiftMod = !!(modifiers & Qt.ShiftModifier)

    if (shiftMod && item.kind === "app") {
      root.requestOrExecuteAction("launch", item)
      return
    }
    if (altMod) {
      if (item.kind === "file" || item.kind === "grep") root.requestOrExecuteAction("reveal-folio", item)
      else if (item.kind === "folder") root.requestOrExecuteAction("open-terminal", item)
      else if (item.kind === "shell") root.requestOrExecuteAction("run-background", item)
      else if (item.kind === "calc") root.requestOrExecuteAction("copy-equation", item)
      else root.openActionDrawer(index)
      return
    }
    var actions = OmasearchSearch.buildActionsForItem(item, strings)
    if (actions.length > 0) root.requestOrExecuteAction(actions[0].id, item)
  }

  function launchEditorAtLine(filePath, lineNum) {
    var line = String(lineNum || "")
    if (!/^\d+$/.test(line)) {
      Util.execArgv(["omarchy-launch-editor", filePath])
      return
    }
    Util.execArgv([
      "bash", "-c",
      "file=\"$1\"; line=\"$2\"\n" +
      "def=\"$HOME/.local/state/omarchy/defaults/editor\"\n" +
      "editor=plain\n" +
      "[ -f \"$def\" ] && IFS= read -r editor <\"$def\"\n" +
      "[ \"$editor\" = sublime_text ] && editor=subl\n" +
      "command -v \"$editor\" >/dev/null 2>&1 || editor=nvim\n" +
      "base=\"${editor##*/}\"\n" +
      "case \"$base\" in\n" +
      "  nvim|vim|vi|nano) exec omarchy-launch-tui \"$editor\" \"+$line\" -- \"$file\" ;;\n" +
      "  micro|hx|helix) exec omarchy-launch-tui \"$editor\" \"$file:$line\" ;;\n" +
      "  zed|subl) exec setsid uwsm-app -- \"$editor\" \"$file:$line\" ;;\n" +
      "  code|code-oss|codium|cursor|windsurf) exec setsid uwsm-app -- \"$editor\" --goto \"$file:$line\" ;;\n" +
      "  emacs|emacsclient) exec setsid uwsm-app -- \"$editor\" \"+$line\" -- \"$file\" ;;\n" +
      "  *) exec omarchy-launch-editor \"$file\" ;;\n" +
      "esac",
      "bash", filePath, line
    ])
  }

  function copySelectedPrimary() {
    if (root.actionsOpen) {
      if (root.actionIndex < 0 || root.actionIndex >= root.currentActions.length) return
      var act = root.currentActions[root.actionIndex]
      if (!act) return
      var value = act.detail || act.label
      if (!value) return
      root.copyToClipboard(value)
      root.dismiss()
      return
    }
    if (root.currentRows.length === 0) return
    var item = root.currentRows[root.selectedIndex]
    if (!item) return
    if (item.path) root.copyToClipboard(item.path)
    else if (item.calcValue) root.copyToClipboard(item.calcValue)
    else if (item.url) root.copyToClipboard(item.url)
    else if (item.command) root.copyToClipboard(item.command)
    else if (item.desktopId) root.copyToClipboard(item.desktopId)
    else root.copyToClipboard(item.label)
    root.dismiss()
  }

  function modeBadgeLabel() {
    return strings.t("mode." + root.parsedQuery.mode)
  }

  function headerGlyph() {
    var m = root.parsedQuery.mode
    if (m === "files" || m === "path") return "󰉋"
    if (m === "windows") return "󰖯"
    if (m === "calc") return "󰃬"
    if (m === "grep") return "󰈮"
    if (m === "shell") return "󰆍"
    if (m === "web") return "󰖟"
    return "󰍉"
  }

  // ---------------------------------------------------------- UI

  PointerMoveGate {
    id: pointerGate
    referenceItem: card
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "clearbuilt-omasearch"

    Rectangle {
      anchors.fill: parent
      color: root.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: card
      width: root.cardWidth
      height: root.cardHeight
      x: Math.round((panel.width - width) / 2)
      y: Math.max(Style.gapsOut, Math.min(Math.round((panel.height - root.maxCardHeight) * 0.28), panel.height - height - Style.gapsOut))
      radius: root.cornerRadius
      color: root.background
      borderSpec: root.borderSpec
      padding: root.contentMargin

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: keyCatcher
        anchors.fill: parent
        z: root.confirmOpen ? 20 : 0
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          if (root.confirmOpen) {
            if (confirmDialog.handleKey(event)) event.accepted = true
            return
          }

          if (event.key === Qt.Key_Escape) {
            if (root.actionsOpen) root.closeActionDrawer()
            else if (root.filterText) { root.historyCursor = -1; root.setFilter("") }
            else root.dismiss()
            event.accepted = true
          } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            if (event.key === Qt.Key_Backtab && root.actionsOpen) root.closeActionDrawer()
            else root.handleTabKey(false)
            event.accepted = true
          } else if (event.key === Qt.Key_K && event.modifiers === Qt.ControlModifier) {
            root.handleTabKey(true)
            event.accepted = true
          } else if (!root.actionsOpen && event.modifiers === Qt.ControlModifier && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
            var qIdx = event.key - Qt.Key_1
            if (qIdx < root.currentRows.length) {
              root.selectedIndex = qIdx
              root.activatePrimary(qIdx, 0)
            }
            event.accepted = true
          } else if ((event.key === Qt.Key_C) && (event.modifiers === Qt.ControlModifier || event.modifiers === (Qt.ControlModifier | Qt.ShiftModifier))) {
            root.copySelectedPrimary()
            event.accepted = true
          } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_P && event.modifiers === Qt.ControlModifier)) {
            root.handleUpKey()
            event.accepted = true
          } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_N && event.modifiers === Qt.ControlModifier)) {
            root.select(1)
            event.accepted = true
          } else if (event.key === Qt.Key_PageUp) {
            root.select(-6)
            event.accepted = true
          } else if (event.key === Qt.Key_PageDown) {
            root.select(6)
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (root.actionsOpen) {
              if (root.actionIndex >= 0 && root.actionIndex < root.currentActions.length)
                root.requestOrExecuteAction(root.currentActions[root.actionIndex].id, root.actionItem)
            } else {
              root.activatePrimary(root.selectedIndex, event.modifiers)
            }
            event.accepted = true
          } else if (!root.actionsOpen && Util.editsFilter(event, root.filterText)) {
            root.historyCursor = -1
            root.setFilter(Util.editedFilter(event, root.filterText))
            event.accepted = true
          }
        }

        ConfirmDialog {
          id: confirmDialog
          anchors.fill: parent
          opened: root.confirmOpen
          z: 10
          message: root.confirmMessage
          confirmText: strings.t("confirm.run")
          background: root.background
          foreground: root.foreground
          scrim: root.scrim
          selectedBackground: root.selectedBackground
          selectedText: root.selectedText
          fontFamily: root.fontFamily
          cornerRadius: root.cornerRadius
          onCanceled: root.cancelConfirm()
          onConfirmed: root.runConfirmed()
        }
      }

      Column {
        id: contentColumn
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        spacing: root.contentSpacing

        // Search Header
        Item {
          width: parent.width
          height: root.headerHeight

          OpticalGlyph {
            id: searchIcon
            width: Style.space(28)
            height: parent.height
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: root.headerGlyph()
            fontFamily: root.fontFamily
            fontSize: Style.font.iconLarge
            color: root.selectedText
          }

          Rectangle {
            id: modePill
            visible: root.parsedQuery.mode !== "all" || root.asyncBusy
            height: Style.space(22)
            width: modeLabel.implicitWidth + Style.spacing.md * 2
            radius: Math.min(root.cornerRadius, Style.space(6))
            color: Util.alpha(root.selectedText, 0.14)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter

            Text {
              id: modeLabel
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: root.parsedQuery.mode !== "all" ? root.modeBadgeLabel() : "…"
              color: root.selectedText
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }

          FilterInput {
            id: filterInput
            anchors.left: searchIcon.right
            anchors.leftMargin: Style.spacing.sm
            anchors.right: modePill.visible ? modePill.left : parent.right
            anchors.rightMargin: modePill.visible ? Style.spacing.sm : 0
            anchors.verticalCenter: parent.verticalCenter
            keyHandler: keyCatcher
            readOnly: root.actionsOpen || root.confirmOpen
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.heading
            onTextChanged: if (text !== root.filterText) {
              root.historyCursor = -1
              root.setFilter(text)
            }
          }

          Text {
            textFormat: Text.PlainText
            anchors.fill: filterInput
            verticalAlignment: Text.AlignVCenter
            visible: !root.filterText && !filterInput.preeditText
            text: strings.t("placeholder")
            color: root.foreground
            opacity: 0.5
            font.family: root.fontFamily
            font.pixelSize: Style.font.heading
            elide: Text.ElideRight
          }
        }

        // Action drawer subheader
        Item {
          visible: root.actionsOpen
          width: parent.width
          height: root.actionsOpen ? root.actionHeaderHeight : 0

          Text {
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.actionItem ? strings.t("actions.header").arg(root.actionItem.label) : ""
            color: root.selectedText
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: true
            elide: Text.ElideRight
          }
        }

        // Results OR Actions OR Empty State
        Item {
          width: parent.width
          height: root.listAreaHeight
          visible: root.listAreaHeight > 0

          ListView {
            id: resultList
            visible: !root.actionsOpen && displayModel.count > 0
            anchors.fill: parent
            model: displayModel
            clip: true
            spacing: root.rowSpacing
            boundsBehavior: Flickable.StopAtBounds

            WheelHandler {
              acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
              target: null
              onWheel: function(event) { Util.wheelScroll(resultList, event, root.rowHeight * 2) }
            }

            delegate: BorderSurface {
              id: row
              required property int index
              required property string itemId
              required property string kind
              required property string badge
              required property string icon
              required property string appIcon
              required property string desktopId
              required property string label
              required property string detail
              required property bool disabled

              readonly property bool hasCursor: root.cursorActive && row.index === root.selectedIndex
              readonly property bool isApp: row.kind === "app"

              width: ListView.view.width
              height: root.rowHeight
              opacity: row.disabled ? 0.42 : 1.0
              radius: root.cornerRadius
              color: row.hasCursor ? root.selectedBackground : "transparent"
              borderSpec: row.hasCursor ? root.selectedBorderSpec : Border.none()

              OpticalGlyph {
                id: rowGlyph
                visible: !row.isApp
                width: Style.space(32)
                height: Style.space(32)
                anchors.left: parent.left
                anchors.leftMargin: root.rowReservedBorderLeft + Style.spacing.md
                anchors.verticalCenter: parent.verticalCenter
                text: row.icon
                fontFamily: root.fontFamily
                fontSize: Style.font.iconLarge
                color: row.hasCursor ? root.selectedText : root.foreground
              }

              Image {
                visible: row.isApp
                width: Style.font.iconLarge + Style.space(4)
                height: Style.font.iconLarge + Style.space(4)
                fillMode: Image.PreserveAspectFit
                sourceSize.width: width * Screen.devicePixelRatio
                sourceSize.height: height * Screen.devicePixelRatio
                source: row.isApp && root.appLibrary ? root.appLibrary.iconSource(row.appIcon) : ""
                asynchronous: true
                anchors.left: parent.left
                anchors.leftMargin: root.rowReservedBorderLeft + Style.spacing.md + (Style.space(32) - width) / 2
                anchors.verticalCenter: parent.verticalCenter
              }

              Row {
                id: trailingMeta
                spacing: Style.spacing.sm
                anchors.right: parent.right
                anchors.rightMargin: root.rowReservedBorderRight + Style.spacing.md
                anchors.verticalCenter: parent.verticalCenter

                Text {
                  textFormat: Text.PlainText
                  visible: row.index < 9
                  text: "^" + String(row.index + 1)
                  color: row.hasCursor ? root.selectedText : root.foreground
                  opacity: row.hasCursor ? 0.75 : 0.35
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  anchors.verticalCenter: parent.verticalCenter
                }

                Rectangle {
                  height: Style.space(20)
                  width: badgeLabel.implicitWidth + Style.spacing.md * 2
                  radius: Math.min(root.cornerRadius, Style.space(5))
                  color: row.hasCursor ? Util.alpha(root.selectedText, 0.16) : Util.alpha(root.foreground, 0.08)

                  Text {
                    id: badgeLabel
                    textFormat: Text.PlainText
                    anchors.centerIn: parent
                    text: row.badge
                    color: row.hasCursor ? root.selectedText : Util.alpha(root.foreground, 0.72)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }
              }

              Column {
                anchors.left: rowGlyph.right
                anchors.leftMargin: Style.spacing.md
                anchors.right: trailingMeta.left
                anchors.rightMargin: Style.spacing.md
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  text: row.label
                  color: row.hasCursor ? root.selectedText : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.weight: Font.Medium
                  elide: Text.ElideRight
                }

                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  visible: row.detail.length > 0
                  text: row.detail
                  color: row.hasCursor ? Util.alpha(root.selectedText, 0.85) : Util.alpha(root.foreground, 0.6)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideMiddle
                }
              }

              MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPositionChanged: function(mouse) {
                  if (!pointerGate.moved(rowMouse, mouse)) return
                  root.cursorActive = true
                  root.selectedIndex = row.index
                }
                onClicked: function(mouse) {
                  root.cursorActive = true
                  root.selectedIndex = row.index
                  if (mouse.button === Qt.RightButton) root.openActionDrawer(row.index)
                  else root.activatePrimary(row.index, mouse.modifiers)
                }
              }
            }
          }

          ListView {
            id: actionList
            visible: root.actionsOpen
            anchors.fill: parent
            model: root.currentActions
            clip: true
            spacing: root.rowSpacing
            boundsBehavior: Flickable.StopAtBounds

            delegate: BorderSurface {
              id: actRow
              required property int index
              required property var modelData

              readonly property bool hasCursor: actRow.index === root.actionIndex

              width: ListView.view.width
              height: root.actionRowHeight
              radius: root.cornerRadius
              color: actRow.hasCursor ? root.selectedBackground : "transparent"
              borderSpec: actRow.hasCursor ? root.selectedBorderSpec : Border.none()

              OpticalGlyph {
                id: actGlyph
                width: Style.space(28)
                height: Style.space(28)
                anchors.left: parent.left
                anchors.leftMargin: root.rowReservedBorderLeft + Style.spacing.md
                anchors.verticalCenter: parent.verticalCenter
                text: actRow.modelData.icon
                fontFamily: root.fontFamily
                fontSize: Style.font.icon
                color: actRow.hasCursor ? root.selectedText : root.foreground
              }

              Text {
                id: actShortcut
                textFormat: Text.PlainText
                visible: !!actRow.modelData.shortcut
                text: actRow.modelData.shortcut || ""
                color: actRow.hasCursor ? root.selectedText : root.foreground
                opacity: actRow.hasCursor ? 0.85 : 0.45
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                anchors.right: parent.right
                anchors.rightMargin: root.rowReservedBorderRight + Style.spacing.md
                anchors.verticalCenter: parent.verticalCenter
              }

              Column {
                anchors.left: actGlyph.right
                anchors.leftMargin: Style.spacing.md
                anchors.right: actShortcut.visible ? actShortcut.left : parent.right
                anchors.rightMargin: actShortcut.visible ? Style.spacing.md : (root.rowReservedBorderRight + Style.spacing.md)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(1)

                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  text: actRow.modelData.label
                  color: actRow.hasCursor ? root.selectedText : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.weight: Font.Medium
                  elide: Text.ElideRight
                }

                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  visible: actRow.modelData.detail.length > 0
                  text: actRow.modelData.detail
                  color: Util.alpha(root.foreground, 0.55)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideMiddle
                }
              }

              MouseArea {
                id: actMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPositionChanged: function(mouse) {
                  if (!pointerGate.moved(actMouse, mouse)) return
                  root.actionIndex = actRow.index
                }
                onClicked: {
                  root.actionIndex = actRow.index
                  root.requestOrExecuteAction(actRow.modelData.id, root.actionItem)
                }
              }
            }
          }

          Column {
            visible: root.showingEmptyState
            anchors.centerIn: parent
            width: parent.width
            spacing: Style.space(4)

            Text {
              textFormat: Text.PlainText
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              text: root.parsedQuery.mode === "calc" && !root.parsedQuery.term
                ? strings.t("calc.emptyTitle")
                : strings.t("results.emptyTitle")
              color: root.foreground
              opacity: 0.78
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.weight: Font.Medium
            }

            Text {
              textFormat: Text.PlainText
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              text: root.parsedQuery.mode === "calc" && !root.parsedQuery.term
                ? strings.t("calc.emptyHint")
                : strings.t("results.emptyHint")
              color: root.foreground
              opacity: 0.52
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }
        }

        Rectangle {
          width: parent.width
          height: Style.spacing.hairline
          color: Util.alpha(root.foreground, 0.14)
        }

        Item {
          width: parent.width
          height: root.footerHeight

          Text {
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.right: countLabel.visible ? countLabel.left : parent.right
            anchors.rightMargin: countLabel.visible ? Style.spacing.md : 0
            anchors.verticalCenter: parent.verticalCenter
            text: root.actionsOpen
              ? strings.t("footer.actions")
              : (root.filterText.trim() || root.showEmptySuggestions ? strings.t("footer.main") : strings.t("tips.strip"))
            color: root.foreground
            opacity: 0.55
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          Text {
            id: countLabel
            textFormat: Text.PlainText
            visible: !root.actionsOpen && displayModel.count > 0
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: strings.tn("results.count", displayModel.count).arg(Commons.I18n.formatNumber(displayModel.count))
            color: root.foreground
            opacity: 0.55
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }
}
