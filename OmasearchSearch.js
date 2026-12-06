.pragma library

function stripJsonc(raw) {
  return String(raw || "")
    .replace(/^\s*\/\/[^\n]*(\n|$)/gm, "")
    .replace(/,(\s*[}\]])/g, "$1")
}

function parseMenuActions(raw) {
  var stripped = stripJsonc(raw)
  if (!stripped.trim()) return []
  var parsed
  try {
    parsed = JSON.parse(stripped)
  } catch (e) {
    return []
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return []
  var source = (parsed.items && typeof parsed.items === "object" && !Array.isArray(parsed.items))
    ? parsed.items : parsed
  var byId = {}
  for (var id in source) {
    var entry = source[id]
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) continue
    byId[id] = entry
  }
  var out = []
  for (var key in byId) {
    var item = byId[key]
    if (!item.action) continue
    var parts = key.split(".")
    var breadcrumb = []
    for (var i = 0; i < parts.length - 1; i++) {
      var prefix = parts.slice(0, i + 1).join(".")
      var parent = byId[prefix]
      breadcrumb.push((parent && parent.label) ? String(parent.label) : parts[i])
    }
    var aliases = Array.isArray(item.aliases) ? item.aliases.join(" ") : String(item.aliases || "")
    out.push({
      id: key,
      label: String(item.label || key),
      icon: String(item.icon || "󰘳"),
      action: String(item.action || ""),
      when: String(item.when || ""),
      checked: String(item.checked || ""),
      disabled: String(item.disabled || ""),
      detail: breadcrumb.length > 0 ? breadcrumb.join(" › ") : "Omarchy",
      searchText: [item.label || "", item.description || "", aliases, breadcrumb.join(" "), key].join(" ").toLowerCase()
    })
  }
  return out
}

function buildGuardScript(actions) {
  if (!actions || actions.length === 0) return ""
  var lines = []
  for (var i = 0; i < actions.length; i++) {
    var a = actions[i]
    if (!a) continue
    if (a.when) {
      lines.push("if (" + a.when + ") >/dev/null 2>&1; then printf 'W:%s=1\\n' " + shellQuote(a.id) + "; else printf 'W:%s=0\\n' " + shellQuote(a.id) + "; fi")
    }
    if (a.checked) {
      lines.push("if (" + a.checked + ") >/dev/null 2>&1; then printf 'C:%s=1\\n' " + shellQuote(a.id) + "; else printf 'C:%s=0\\n' " + shellQuote(a.id) + "; fi")
    }
    if (a.disabled) {
      lines.push("if (" + a.disabled + ") >/dev/null 2>&1; then printf 'D:%s=1\\n' " + shellQuote(a.id) + "; else printf 'D:%s=0\\n' " + shellQuote(a.id) + "; fi")
    }
  }
  return lines.join("\n")
}

function shellQuote(value) {
  return "'" + String(value || "").replace(/'/g, "'\\''") + "'"
}

function isDestructiveAction(id, kind) {
  if (kind === "close-window") return true
  var k = String(id || "")
  return k === "system.shutdown" || k === "system.reboot" || k === "system.firmware"
    || k === "system.logout" || k === "system.hibernate"
}

function builtInCommands(strings) {
  return [
    {
      id: "builtin.clipboard",
      label: strings.t("builtin.clipboard"),
      detail: strings.t("builtin.clipboardDesc"),
      icon: "󰅌",
      searchText: "clipboard history paste copy clip",
      ipcTarget: "omarchy.clipboard",
      ipcPayload: "{}"
    },
    {
      id: "builtin.emojis",
      label: strings.t("builtin.emojis"),
      detail: strings.t("builtin.emojisDesc"),
      icon: "󰞅",
      searchText: "emoji symbols emoticon reaction picker",
      ipcTarget: "omarchy.emojis",
      ipcPayload: "{}"
    },
    {
      id: "builtin.theme",
      label: strings.t("builtin.theme"),
      detail: strings.t("builtin.themeDesc"),
      icon: "󰸌",
      searchText: "theme switch appearance colorscheme look",
      ipcTarget: "omarchy.image-picker",
      ipcPayload: "{\"source\":\"themes\"}"
    },
    {
      id: "builtin.background",
      label: strings.t("builtin.background"),
      detail: strings.t("builtin.backgroundDesc"),
      icon: "󰸉",
      searchText: "background wallpaper desktop picture",
      ipcTarget: "omarchy.image-picker",
      ipcPayload: "{\"source\":\"backgrounds\"}"
    },
    {
      id: "builtin.menu",
      label: strings.t("builtin.menu"),
      detail: strings.t("builtin.menuDesc"),
      icon: "󰍜",
      searchText: "omarchy menu root commands settings",
      ipcTarget: "omarchy.menu",
      ipcPayload: "{\"menu\":\"root\"}"
    }
  ]
}

function tryInstantDateCalc(raw) {
  var q = String(raw || "").trim().toLowerCase()
  if (!q) return null
  var nowMs = Date.now()
  var nowSec = Math.floor(nowMs / 1000)
  if (q === "now to unix" || q === "unix now" || q === "now unix" || q === "epoch") {
    return { expr: raw.trim(), value: String(nowSec) }
  }
  var unixMatch = q.match(/^(?:unix\s+(\d{9,13})|(\d{9,13})\s+to\s+date)$/)
  if (unixMatch) {
    var digits = unixMatch[1] || unixMatch[2]
    var ts = Number(digits)
    if (!isFinite(ts)) return null
    if (digits.length <= 10) ts *= 1000
    var d = new Date(ts)
    if (isNaN(d.getTime())) return null
    return { expr: raw.trim(), value: d.toISOString().replace("T", " ").replace(/\.\d{3}Z$/, " UTC") }
  }
  var daysMatch = q.match(/^(\d+)\s+days?\s+(?:from\s+now|ahead|later)$/)
  if (daysMatch) {
    var days = Number(daysMatch[1])
    var target = new Date(nowMs + days * 86400000)
    return { expr: raw.trim(), value: target.toDateString() }
  }
  return null
}

function looksLikeMath(raw) {
  var q = String(raw || "").trim()
  if (q.length < 2) return false
  if (tryInstantDateCalc(q) !== null) return true
  if (/^[0-9.(+\-]/.test(q) && /[+\-*/%^()]/.test(q) && /[0-9]/.test(q)) return true
  if (/^[0-9.,]+\s+[a-zA-Z°]{1,10}\s+(?:to|in|as)\s+[a-zA-Z°]{1,10}$/i.test(q)) return true
  if (/^(?:sin|cos|tan|sqrt|log|ln|abs|hex|bin|oct)\s*\(/i.test(q)) return true
  if (/^\d+\s+to\s+(?:hex|bin|oct)$/i.test(q)) return true
  return false
}

function looksLikeUrl(raw) {
  var q = String(raw || "").trim()
  if (/^https?:\/\/\S+$/i.test(q)) return true
  if (/^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+(:\d+)?(\/\S*)?$/.test(q) && !/\s/.test(q)) {
    var tld = q.split("/")[0].split(":")[0].split(".").pop().toLowerCase()
    var knownFileExts = {
      txt: 1, md: 1, json: 1, jsonc: 1, js: 1, ts: 1, py: 1, qml: 1, sh: 1,
      lua: 1, toml: 1, yaml: 1, yml: 1, css: 1, html: 1, xml: 1, log: 1,
      conf: 1, ini: 1, rs: 1, go: 1, c: 1, cpp: 1, h: 1, pdf: 1, png: 1,
      jpg: 1, jpeg: 1, svg: 1, zip: 1, tar: 1, gz: 1
    }
    return !knownFileExts[tld]
  }
  return false
}

var WEB_SHORTCUTS = {
  "g":   { labelKey: "web.google",     url: "https://www.google.com/search?q=", icon: "󰊭" },
  "ddg": { labelKey: "web.duckduckgo", url: "https://duckduckgo.com/?q=",       icon: "󰇥" },
  "gh":  { labelKey: "web.github",     url: "https://github.com/search?q=",     icon: "󰊤" },
  "aw":  { labelKey: "web.archwiki",   url: "https://wiki.archlinux.org/index.php?search=", icon: "󰣇" },
  "yt":  { labelKey: "web.youtube",    url: "https://www.youtube.com/results?search_query=", icon: "󰗃" }
}

function parseQuery(raw, homeDir) {
  var text = String(raw || "")
  var trimmed = text.trim()

  if (!trimmed) {
    return { mode: "all", term: "", raw: text, isMath: false, isUrl: false, webTarget: null, pathDir: "", pathFilter: "" }
  }

  if (text.charAt(0) === "/" || text.indexOf("~/") === 0 || text === "~") {
    var expanded = text === "~" ? (homeDir + "/") : (text.indexOf("~/") === 0 ? homeDir + text.slice(1) : text)
    var lastSlash = expanded.lastIndexOf("/")
    var dir = lastSlash <= 0 ? "/" : expanded.slice(0, lastSlash)
    var filter = expanded.slice(lastSlash + 1)
    return {
      mode: "path",
      term: expanded,
      raw: text,
      isMath: false,
      isUrl: false,
      webTarget: null,
      pathDir: dir,
      pathFilter: filter
    }
  }

  if (text.charAt(0) === "'") {
    return { mode: "files", term: text.slice(1).trim(), raw: text, isMath: false, isUrl: false, webTarget: null, pathDir: "", pathFilter: "" }
  }

  var spaceIdx = text.indexOf(" ")
  if (spaceIdx > 0) {
    var prefix = text.slice(0, spaceIdx).toLowerCase()
    var rest = text.slice(spaceIdx + 1).trim()
    if (prefix === "f") return { mode: "files", term: rest, raw: text, isMath: false, isUrl: false, webTarget: null, pathDir: "", pathFilter: "" }
    if (prefix === "w") return { mode: "windows", term: rest, raw: text, isMath: false, isUrl: false, webTarget: null, pathDir: "", pathFilter: "" }
    if (prefix === ">") return { mode: "shell", term: rest, raw: text, isMath: false, isUrl: false, webTarget: null, pathDir: "", pathFilter: "" }
    if (prefix === "=") return { mode: "calc", term: rest, raw: text, isMath: rest.length > 0, isUrl: false, webTarget: null, pathDir: "", pathFilter: "" }
    if (prefix === "?") return { mode: "grep", term: rest, raw: text, isMath: false, isUrl: false, webTarget: null, pathDir: "", pathFilter: "" }
    if (WEB_SHORTCUTS[prefix]) {
      return { mode: "web", term: rest, raw: text, isMath: false, isUrl: false, webTarget: WEB_SHORTCUTS[prefix], pathDir: "", pathFilter: "" }
    }
  }

  if (text.charAt(0) === "=") {
    return { mode: "calc", term: text.slice(1).trim(), raw: text, isMath: text.length > 1, isUrl: false, webTarget: null, pathDir: "", pathFilter: "" }
  }
  if (text.charAt(0) === ">" && text.length > 1) {
    return { mode: "shell", term: text.slice(1).trim(), raw: text, isMath: false, isUrl: false, webTarget: null, pathDir: "", pathFilter: "" }
  }
  if (text.charAt(0) === "?" && text.length > 1) {
    return { mode: "grep", term: text.slice(1).trim(), raw: text, isMath: false, isUrl: false, webTarget: null, pathDir: "", pathFilter: "" }
  }

  return {
    mode: "all",
    term: trimmed,
    raw: text,
    isMath: looksLikeMath(trimmed),
    isUrl: looksLikeUrl(trimmed),
    webTarget: null,
    pathDir: "",
    pathFilter: ""
  }
}

function shortenPath(path, homeDir) {
  var p = String(path || "")
  if (homeDir && p.indexOf(homeDir + "/") === 0) return "~" + p.slice(homeDir.length)
  if (homeDir && p === homeDir) return "~"
  return p
}

function parentDir(path) {
  var p = String(path || "").replace(/\/+$/, "")
  var idx = p.lastIndexOf("/")
  if (idx <= 0) return "/"
  return p.slice(0, idx)
}

function baseName(path) {
  var p = String(path || "").replace(/\/+$/, "")
  var idx = p.lastIndexOf("/")
  return idx >= 0 ? p.slice(idx + 1) : p
}

function isSubsequence(needle, haystack) {
  var j = 0
  for (var i = 0; i < haystack.length && j < needle.length; i++) {
    if (haystack.charCodeAt(i) === needle.charCodeAt(j)) j++
  }
  return j === needle.length
}

// Fast 1-edit Damerau-Levenshtein check for typo tolerance on short words
function isWithinOneTypo(a, b) {
  var la = a.length
  var lb = b.length
  if (la < 3 || Math.abs(la - lb) > 1) return false
  if (a === b) return true
  if (la === lb) {
    var diffs = []
    for (var i = 0; i < la; i++) {
      if (a.charCodeAt(i) !== b.charCodeAt(i)) {
        diffs.push(i)
        if (diffs.length > 2) return false
      }
    }
    if (diffs.length === 1) return true
    if (diffs.length === 2 && diffs[1] === diffs[0] + 1) {
      return a.charCodeAt(diffs[0]) === b.charCodeAt(diffs[1]) && a.charCodeAt(diffs[1]) === b.charCodeAt(diffs[0])
    }
    return false
  }
  var s = la < lb ? a : b
  var l = la < lb ? b : a
  var si = 0
  var li = 0
  var skipped = false
  while (si < s.length && li < l.length) {
    if (s.charCodeAt(si) === l.charCodeAt(li)) {
      si++; li++
    } else if (!skipped) {
      skipped = true
      li++
    } else {
      return false
    }
  }
  return true
}

function wordBoundaryIndex(text, needle) {
  var words = text.split(/[^a-z0-9]+/)
  for (var i = 0; i < words.length; i++) {
    if (words[i] && words[i].indexOf(needle) === 0) return i
  }
  return -1
}

function acronymOf(text) {
  var words = text.split(/[^a-z0-9]+/)
  var out = ""
  for (var i = 0; i < words.length; i++) {
    if (words[i]) out += words[i].charAt(0)
  }
  return out
}

function scoreText(label, haystack, query) {
  var q = String(query || "").trim().toLowerCase()
  if (!q) return 100
  var l = String(label || "").toLowerCase()
  var h = String(haystack || l).toLowerCase()
  var terms = q.split(/\s+/)

  if (terms.length === 1) {
    var t = terms[0]
    if (l === t) return 12000
    if (l.indexOf(t) === 0) return 10000 - l.length
    var wb = wordBoundaryIndex(l, t)
    if (wb >= 0) return 9200 - wb * 30 - l.length
    var idx = l.indexOf(t)
    if (idx > 0) return 8000 - idx * 8 - l.length
    var acr = acronymOf(l)
    if (t.length >= 2 && t.length <= 6 && acr.indexOf(t) >= 0) return 6800 - acr.indexOf(t) * 20
    var hIdx = h.indexOf(t)
    if (hIdx >= 0) return 6000 - Math.min(2000, hIdx)
    if (t.length >= 3 && isSubsequence(t, l)) return 4600 - l.length
    var lWords = l.split(/[^a-z0-9]+/)
    for (var wi = 0; wi < lWords.length; wi++) {
      if (lWords[wi] && isWithinOneTypo(t, lWords[wi])) return 3200 - l.length
    }
    return -1
  }

  // Multi-term: every term must match via substring, subsequence, or typo
  var total = 0
  for (var i = 0; i < terms.length; i++) {
    var term = terms[i]
    if (!term) continue
    if (l.indexOf(term) >= 0) total += 2000
    else if (h.indexOf(term) >= 0) total += 1200
    else if (term.length >= 3 && isSubsequence(term, l)) total += 700
    else return -1
  }
  return 4000 + total - l.length
}

function learnedBonus(learnedMap, rawQuery, itemKey) {
  if (!learnedMap || !rawQuery || !itemKey) return 0
  var q = String(rawQuery || "").trim().toLowerCase()
  if (!q) return 0
  return learnedMap[q] === itemKey ? 15000 : 0
}

function frecencyBonus(frecencyMap, key) {
  if (!frecencyMap || !key) return 0
  var rec = frecencyMap[key]
  if (!rec || !rec.count) return 0
  var now = Date.now()
  var ageHours = Math.max(0, (now - (rec.lastUsed || 0)) / 3600000)
  var recencyWeight = ageHours < 1 ? 4.0 : (ageHours < 24 ? 2.5 : (ageHours < 168 ? 1.5 : 1.0))
  return Math.min(3500, Math.round(Math.log(rec.count + 1) * 900 * recencyWeight))
}

function matchWindowForApp(desktopId, appName, openWindows) {
  if (!openWindows || openWindows.length === 0) return null
  var idLower = String(desktopId || "").toLowerCase().replace(/\.desktop$/, "")
  var tail = idLower.split(".").pop()
  var nameLower = String(appName || "").toLowerCase()
  var normId = idLower.replace(/[^a-z0-9]/g, "")
  var normName = nameLower.replace(/[^a-z0-9]/g, "")

  for (var i = 0; i < openWindows.length; i++) {
    var w = openWindows[i]
    var cls = String(w.appClass || "").toLowerCase()
    var initCls = String(w.initialClass || "").toLowerCase()
    var normCls = cls.replace(/[^a-z0-9]/g, "")
    var normInit = initCls.replace(/[^a-z0-9]/g, "")
    if (!cls && !initCls) continue
    if (cls === idLower || initCls === idLower || cls === tail || initCls === tail) return w
    if (normId && (normCls === normId || normInit === normId)) return w
    if (normName && (normCls === normName || normInit === normName)) return w
    // Web apps (chrome-example.com__-Default)
    if (idLower.indexOf("webapp") >= 0 || cls.indexOf("chrome-") === 0 || cls.indexOf("brave-") === 0) {
      if (nameLower && String(w.title || "").toLowerCase().indexOf(nameLower) >= 0) return w
    }
  }
  return null
}

function fileIconFor(name, isDir) {
  if (isDir) return "󰉋"
  var lower = String(name || "").toLowerCase()
  if (/\.(png|jpe?g|webp|gif|svg|bmp|avif)$/.test(lower)) return "󰋩"
  if (/\.(mp4|mkv|webm|mov|avi)$/.test(lower)) return "󰕧"
  if (/\.(mp3|flac|wav|ogg|m4a|opus)$/.test(lower)) return "󰎈"
  if (/\.(pdf|epub)$/.test(lower)) return "󰈦"
  if (/\.(zip|tar|gz|xz|zst|7z|rar)$/.test(lower)) return "󰗄"
  if (/\.(md|txt|org|rst)$/.test(lower)) return "󰈙"
  if (/\.(js|ts|jsx|tsx|py|rb|go|rs|c|cpp|h|qml|lua|sh|json|jsonc|toml|yaml|yml|css|html)$/.test(lower)) return "󰈮"
  return "󰈔"
}

function buildActionsForItem(item, strings) {
  if (!item) return []
  var actions = []
  var kind = item.kind
  if (kind === "app") {
    if (item.address) {
      actions.push({ id: "focus-window", icon: "󰖯", label: strings.t("action.focusApp"), detail: item.label, shortcut: "⏎" })
      actions.push({ id: "launch", icon: "󰀻", label: strings.t("action.launchApp"), detail: item.desktopId, shortcut: "⇧⏎" })
    } else {
      actions.push({ id: "launch", icon: "󰀻", label: strings.t("action.launchApp"), detail: item.desktopId, shortcut: "⏎" })
    }
    actions.push({ id: "copy-id", icon: "󰆏", label: strings.t("action.copyDesktopId"), detail: item.desktopId, shortcut: "^C" })
  } else if (kind === "window") {
    actions.push({ id: "focus-window", icon: "󰖯", label: strings.t("action.focusWindow"), detail: item.label, shortcut: "⏎" })
    actions.push({ id: "close-window", icon: "󰅖", label: strings.t("action.closeWindow"), detail: item.address, shortcut: "" })
  } else if (kind === "folder") {
    actions.push({ id: "open-path", icon: "󰉋", label: strings.t("action.open"), detail: item.path, shortcut: "⏎" })
    actions.push({ id: "open-terminal", icon: "󰆍", label: strings.t("action.openTerminal"), detail: item.path, shortcut: "⌥⏎" })
    actions.push({ id: "open-editor", icon: "󰷈", label: strings.t("action.openEditor"), detail: item.path, shortcut: "" })
    actions.push({ id: "copy-path", icon: "󰆏", label: strings.t("action.copyPath"), detail: item.path, shortcut: "^C" })
    actions.push({ id: "copy-name", icon: "󰗧", label: strings.t("action.copyName"), detail: baseName(item.path), shortcut: "" })
  } else if (kind === "file" || kind === "grep") {
    actions.push({ id: "open-path", icon: "󰏌", label: strings.t("action.open"), detail: item.path, shortcut: "⏎" })
    actions.push({ id: "reveal-folio", icon: "󰉋", label: strings.t("action.revealFolio"), detail: parentDir(item.path), shortcut: "⌥⏎" })
    actions.push({ id: "open-editor", icon: "󰷈", label: strings.t("action.openEditor"), detail: item.path, shortcut: "" })
    actions.push({ id: "open-terminal", icon: "󰆍", label: strings.t("action.openTerminal"), detail: parentDir(item.path), shortcut: "" })
    actions.push({ id: "copy-path", icon: "󰆏", label: strings.t("action.copyPath"), detail: item.path, shortcut: "^C" })
    actions.push({ id: "copy-name", icon: "󰗧", label: strings.t("action.copyName"), detail: baseName(item.path), shortcut: "" })
  } else if (kind === "calc") {
    actions.push({ id: "copy-calc", icon: "󰆏", label: strings.t("action.copyResult"), detail: item.calcValue, shortcut: "⏎" })
    actions.push({ id: "copy-equation", icon: "󰃬", label: strings.t("action.copyEquation"), detail: item.calcExpr + " = " + item.calcValue, shortcut: "⌥⏎" })
  } else if (kind === "action") {
    actions.push({ id: "run-action", icon: "󱓞", label: strings.t("action.runAction"), detail: item.command, shortcut: "⏎" })
    actions.push({ id: "copy-command", icon: "󰆏", label: strings.t("action.copyCommand"), detail: item.command, shortcut: "^C" })
  } else if (kind === "builtin") {
    actions.push({ id: "run-builtin", icon: item.icon || "󰘳", label: strings.t("action.open"), detail: item.detail, shortcut: "⏎" })
  } else if (kind === "shell") {
    actions.push({ id: "run-terminal", icon: "󰆍", label: strings.t("action.runInTerminal"), detail: item.command, shortcut: "⏎" })
    actions.push({ id: "run-background", icon: "󱓞", label: strings.t("action.runBackground"), detail: item.command, shortcut: "⌥⏎" })
    actions.push({ id: "copy-command", icon: "󰆏", label: strings.t("action.copyCommand"), detail: item.command, shortcut: "^C" })
  } else if (kind === "web") {
    actions.push({ id: "open-url", icon: "󰖟", label: strings.t("action.openBrowser"), detail: item.url, shortcut: "⏎" })
    actions.push({ id: "copy-url", icon: "󰆏", label: strings.t("action.copyUrl"), detail: item.url, shortcut: "^C" })
  }
  return actions
}
