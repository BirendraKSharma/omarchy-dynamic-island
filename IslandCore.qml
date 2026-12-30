import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import Quickshell.Services.UPower
import "components"
import "services"
import "pages"
import "components/Agents.js" as Agents

// Dynamic Island for the Omarchy bar.
//
// One black shape, three sizes:
//   compact  – sits in the bar; idle clock or a live activity's leading/trailing
//   peek     – a brief wider banner (track change, agent finished, charging…)
//   expanded – the full card; pages for home, music, calendar, agent, timer and shelf
// Alerts (an agent permission request, a finished timer) expand on their own
// and hold the island open until answered.
//
// ═══════════════════════════════════════════════ WHAT THE ISLAND REACTS TO
//
//   trigger                                  island reaction
//   ──────────────────────────────────────────────────────────────────────
//   agent permission request                 opens on the permission page
//                                            (autoExpandPermission) or banner;
//                                            stays open until answered
//   permission answered on the island        closes + "Allowed" / "Denied" banner
//   permission answered in the terminal      closes quietly
//   agent turn finished (Stop)               "<agent> finished" banner
//                                            (peekOnAgentDone), ✓ in compact for 8 s
//   agent turn failed (StopFailure)          "<agent> stopped on an error" banner
//   agent waiting for you (question,         "<agent> is waiting for you" banner,
//   elicitation, idle prompt)                pulsing dot in compact until you act
//   Antigravity at its permission prompt     same as a permission request: the
//                                            island opens on it; answers are
//                                            pressed as keys in agy's terminal
//   agent turn interrupted / quiet           no banner; compact falls back
//   timer finished                           opens on the timer, shakes, chimes
//   new track (settled 1.5 s, playing)       banner (peekOnTrackChange)
//   charger plugged in (settled 1.5 s)       "Charging" banner
//   screen recording starts/stops            red activity appears/disappears
//   file dragged over the island             opens the shelf
//   message typed on the agent page          sent to the session's prompt
//                                            (tmux, or its terminal is focused
//                                            and typed into); banner after
//   music playing                            ambient glow in the artwork's
//                                            colors, moving with the sound
//                                            when cava is installed
//   shell (re)start                          hidden until the bar's size has
//                                            settled (it grows in steps),
//                                            then drops in as a circle and
//                                            springs open (intro)
//   files on the shelf                       shelf bubble (count + fill ring);
//                                            Ctrl+V on the open shelf shelves
//                                            the clipboard
//   pointer hover                            grows slightly (opens only with
//                                            hoverExpand); click opens
//   pointer leaves (opened by pointer)       closes after collapseDelay
//
//   Agent session states and the events behind them are documented in
//   services/AgentBridge.qml.
Item {
  id: island

  // Host injection (unused but accepted so the shell can hand them over).
  property var shell: null
  property var manifest: null
  property string omarchyPath: ""

  // Embedded in an Omarchy bar widget instead of a layer-shell overlay.
  property var hostScreen: null
  property int hostBarHeight: 28
  property bool hostLight: false
  property color hostBackground: "#141416"
  property color hostForeground: "#ffffff"
  property string hostFont: ""
  property bool hostPopupOpen: false
  signal popupOpenRequested(string name)
  signal popupCloseRequested()

  onHostPopupOpenChanged: {
    if (!hostPopupOpen && mode === "expanded") {
      springMode = "close"
      pageSlide = 0
      mode = "compact"
    }
  }

  Binding { target: Theme; property: "font"; value: island.hostFont || Theme.font }

  readonly property string pluginDir: {
    var u = String(Qt.resolvedUrl("."))
    return u.indexOf("file://") === 0 ? decodeURIComponent(u.substring(7)).replace(/\/$/, "") : u
  }
  readonly property string home: Quickshell.env("HOME") || ""

  // ================================================================ config

  readonly property var defaults: ({
    hoverExpand: false,     // true: also open on hover (default: hover only grows; click opens)
    hoverDelay: 380,
    collapseDelay: 650,
    reduceMotion: false,
    // Clock at rest, like the upstream Dynamic Island. Set false to let the
    // pill stay a small island mark when there is no live activity (useful
    // when another bar widget already shows the time).
    idleClock: true,
    clockFormat: "ddd d MMM  HH:mm",
    language: "en",         // en | es | ru | tr | auto (follow the system)
    locale: "",
    priority: ["agent", "recording", "timer", "music"],
    compactHeight: "auto",
    topOffset: "auto",
    expandedWidth: 500,
    appearance: "dark",     // dark | light
    color: "#000000",       // island color, dark appearance
    lightColor: "#ffffff",  // island color, light appearance
    glassOpacityLight: 0.26, // how milky the light glass is (0..1; low = clear)
    screen: "",
    peekOnTrackChange: true,
    peekOnAgentDone: true,
    autoExpandPermission: true,
    hideOnFullscreen: true,
    miniIslands: true,      // a small island on every other screen (time, music, timer, notifications)
    hidden: false,          // put away by the eye button / hide IPC; a faint handle brings it back
    glass: false,           // the bar widget keeps Omarchy's own surfaces
    glassOpacity: 0.56,     // how dark the glass is (0..1)
    ambient: true,          // artwork-colored glow around the island while music plays
    ambientAudio: true,     // …breathing with the sound (needs cava)
    shortcuts: [],
    agent: "",
    agentQuietSeconds: 180
  })
  property var userConfig: ({})
  function cfg(key) { return userConfig[key] !== undefined ? userConfig[key] : defaults[key] }

  function fileText(file) {
    try {
      if (typeof file.text === "function") return String(file.text())
      if (typeof file.text === "string") return file.text
    } catch (e) {}
    return ""
  }

  FileView {
    id: configFile
    path: island.home + "/.config/omarchy/dynamic-island.json"
    atomicWrites: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var raw = island.fileText(configFile)
      if (!raw) { island.userConfig = ({}); return }
      try { island.userConfig = JSON.parse(raw) || {} } catch (e) { console.warn("dynamic-island: bad config", e) }
    }
    onLoadFailed: island.userConfig = ({})
  }

  Binding { target: Theme; property: "reduceMotion"; value: island.cfg("reduceMotion") === true }

  // English unless set; "auto" follows the system language when the island
  // has it (en, es, ru, tr) and falls back to English.
  readonly property string language: {
    var l = String(cfg("language") || "en")
    if (l === "auto") {
      var sys = (Quickshell.env("LC_MESSAGES") || Quickshell.env("LANG") || "").substring(0, 2)
      l = sys
    }
    return I18n.codes.indexOf(l) !== -1 ? l : "en"
  }
  Binding { target: I18n; property: "lang"; value: island.language }
  readonly property string localeName: cfg("locale") || I18n.localeFor(language)

  // Saves one setting to the user's config file (only on an explicit choice
  // in the UI, such as the language picker); every other key is kept.
  function setConfig(key, value) {
    var next = {}
    for (var k in userConfig) next[k] = userConfig[k]
    next[key] = value
    userConfig = next
    configFile.setText(JSON.stringify(next, null, 2) + "\n")
  }
  readonly property bool lightMode: island.hostLight
  Binding { target: Theme; property: "light"; value: island.lightMode }
  Binding { target: Theme; property: "bg"; value: island.hostBackground }
  Binding { target: Theme; property: "glass"; value: false }
  Binding { target: Theme; property: "overrideInk"; value: island.hostPopupOpen ? "transparent" : island.hostForeground }

  // Text follows the Omarchy system font (omarchy font set …).
  Process {
    id: fontProbe
    command: ["omarchy-font-current"]
    running: true
    stdout: StdioCollector {
      onStreamFinished: { var f = text.trim(); if (f && !island.hostFont) Theme.font = f }
    }
  }

  // Omarchy's default agent, unless the island's own `agent` setting overrides it.
  property string omarchyAgent: ""
  readonly property string agentId: cfg("agent") || omarchyAgent
  FileView {
    id: defaultAgentFile
    path: island.home + "/.config/omarchy/defaults/agent"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: island.omarchyAgent = island.fileText(defaultAgentFile).trim()
  }
  // ---- agents installed here (the ones the island connects to), for the
  // usage cards on Home.
  property var installedAgents: []
  Process {
    id: agentProbe
    running: true
    command: ["sh", "-c", "for a; do id=${a%%:*}; bin=${a#*:}; command -v \"$bin\" >/dev/null 2>&1 && echo \"$id\"; done", "sh"]
      .concat(Agents.connectable.map(id => id + ":" + Agents.get(id).bin))
    stdout: StdioCollector { onStreamFinished: island.installedAgents = text.split("\n").filter(l => l !== "") }
  }
  Timer { interval: 120000; repeat: true; running: true; onTriggered: if (!agentProbe.running) agentProbe.running = true }
  // Usage cards: running agents first (most urgent first), then the other
  // installed ones, then the island's own agent if it is neither.
  readonly property var usageAgents: {
    var out = runningAgents.slice()
    installedAgents.forEach(id => { if (out.indexOf(id) === -1) out.push(id) })
    if (agentId && out.indexOf(agentId) === -1) out.push(agentId)
    return out
  }

  // ---- agents that are running right now (a live session), most urgent
  // first: waiting on you, then working, then idle. They drive the AI tab's
  // label, the agent bar on its page and the split compact island.
  readonly property var runningAgents: {
    void agents.revision
    var rank = id => {
      var mine = agents.sessionList.filter(x => x.agent === id)
      if (agents.pending.some(r => r.agent === id) || mine.some(x => agents.needsYou(x))) return 0
      if (mine.some(x => agents.isBusy(x))) return 1
      return 2
    }
    var ids = []
    agents.sessionList.forEach(x => { if (x.agent && ids.indexOf(x.agent) === -1) ids.push(x.agent) })
    return ids.sort((a, b) => rank(a) - rank(b))
  }
  // Agents with a turn in progress (or waiting on you): two or more split
  // the compact island in half, one agent per side.
  readonly property var workingAgents: {
    void agents.revision
    return runningAgents.filter(id => agents.pending.some(r => r.agent === id)
      || agents.sessionList.some(x => x.agent === id && (agents.isBusy(x) || agents.needsYou(x))))
  }
  readonly property bool splitIsland: workingAgents.length >= 2 && primary === "agent"
  // Which agent sits on which half. An agent keeps its side for as long as
  // it works; a newcomer takes the free side. Never more than two.
  property var splitOrder: []
  onWorkingAgentsChanged: {
    var keep = splitOrder.filter(id => workingAgents.indexOf(id) !== -1)
    workingAgents.forEach(id => { if (keep.indexOf(id) === -1) keep.push(id) })
    keep = keep.slice(0, 2)
    if (JSON.stringify(keep) !== JSON.stringify(splitOrder)) splitOrder = keep
  }
  // The gap between the two halves springs open and closed; while it is
  // open the island is drawn as two pills (CompactView's halves) instead of
  // one shape. Only in compact: opening the island always starts whole.
  property real splitGap: splitIsland && mode === "compact" && introDone ? 8 : 0
  Behavior on splitGap {
    enabled: !Theme.reduceMotion
    SpringAnimation { spring: 4; damping: 0.38; epsilon: 0.05 }
  }
  readonly property bool halvesOn: mode === "compact" && (splitIsland || splitGap > 0.05)
  // The agent the AI page shows: the one picked in its bar while it still
  // runs, else the most urgent running one, else the island's agent.
  property string viewAgent: ""
  onModeChanged: {
    if (mode === "compact") viewAgent = ""
    // Default apps re-read at most once a minute, after the opening spring
    // (a process start must not cost it a frame).
    if (mode === "expanded") appsTouch.restart()
    glassModeMotion()
  }
  // The agents the AI page's bar offers: the running ones; with none
  // running, every installed agent (so you can still pick one, see its
  // usage, connect it or start a session of it).
  // Every installed agent stays reachable: running ones first (most urgent
  // first), then the rest.
  readonly property var barAgents: {
    var out = runningAgents.slice()
    usageAgents.forEach(id => { if (out.indexOf(id) === -1) out.push(id) })
    return out
  }
  // Which agent the AI page shows. Nobody is favoured:
  //   the one you picked in its bar or overview (until the island closes);
  //   else the agent that is working or waiting on you (most urgent);
  //   else the only agent with a live session;
  //   else "" — the neutral overview of every agent.
  readonly property string pageAgent: {
    if (viewAgent && barAgents.indexOf(viewAgent) !== -1) return viewAgent
    if (workingAgents.length) return workingAgents[0]
    if (runningAgents.length === 1) return runningAgents[0]
    return ""
  }
  function showAgent(id) {
    viewAgent = id || ""
    openPage(agents.pending.some(r => r.agent === id) ? "permission" : "agent", "pointer")
  }

  // The agent Omarchy launches by default shapes the agent page: its name,
  // mark, colors and spinner. Sessions of other agents keep their own look.
  readonly property var agent: profile(agentId)
  readonly property string agentName: agentId ? agent.name : I18n.t("Ajan")
  readonly property string agentProduct: agentId ? agent.product : I18n.t("Ajan")
  readonly property color agentColor: agent.color
  readonly property string agentLogo: logoFor(agentId || "claude")
  // Profile with real colors (Agents.js stores them as strings).
  function profile(id) {
    var p = Agents.get(id || agentId || "claude")
    var out = {}
    for (var k in p) out[k] = p[k]
    out.color = Qt.lighter(p.color, 1.0)
    out.glow = Qt.lighter(p.glow, 1.0)
    // Near-white brand colors (Codex, OpenCode…) vanish on a white island:
    // in light mode they turn near-black.
    if (Theme.light && out.color.hslLightness > 0.82) { out.color = "#1d1d1f"; out.glow = "#6e6e73" }
    return out
  }
  // White marks (OpenAI, OpenCode, Antigravity…) have a near-black twin
  // for the light island, where white would vanish.
  readonly property var whiteLogos: ["antigravity", "cursor", "githubcopilot", "openai", "opencode", "x"]
  function logoFor(id) {
    var p = Agents.get(id)
    if (!p.logo) return ""
    var dark = Theme.light && whiteLogos.indexOf(p.logo) !== -1
    return Qt.resolvedUrl("icons/brand/" + p.logo + (dark ? "-dark" : "") + ".svg")
  }

  readonly property var editorLabels: ({
    code: "Code", cursor: "Cursor", zed: "Zed", sublime_text: "Sublime", nvim: "Neovim",
    vim: "Vim", helix: "Helix", hx: "Helix", emacs: "Emacs"
  })

  // Built-in shortcuts follow the system defaults (agent, editor, browser,
  // file manager, terminal) and show each app's own icon. `shortcuts` in the
  // config replaces them.
  // ---- bar center
  // The island sits over the middle of the bar. Omarchy's stock layout keeps
  // widgets there (clock, indicators, weather…), so the Home page offers to
  // move them to the right (bin/dynamic-island-bar-setup: `omarchy bar move`,
  // backed up, `--undo` restores). Nothing moves until that button is pressed.
  // It is designed with the Islands bar (lobo.islands); on another bar the
  // same card offers that setup ("--recommended"), which the user can undo.
  property int barCenterCount: 0
  property string activeBar: ""
  readonly property bool onIslandsBar: false
  readonly property bool barHint: false
  Process {
    id: barCenterProbe
    running: false
    command: ["sh", "-c",
      "f=\"$HOME/.config/omarchy/shell.json\"; [ -f \"$f\" ] || f=\"${OMARCHY_PATH:-/usr/share/omarchy}/config/omarchy/shell.json\"; " +
      "printf '%s\\n' \"$(jq -r '.bar.layout.center | length' \"$f\" 2>/dev/null)\"; " +
      "omarchy plugin list --json 2>/dev/null | jq -r '[.[] | select(.enabled and ((.kinds // []) | index(\"bar\")))][0].id // \"\"' | head -c 256"]
    stdout: StdioCollector {
      onStreamFinished: {
        var lines = text.split("\n")
        island.barCenterCount = parseInt(lines[0]) || 0
        island.activeBar = (lines[1] || "").trim()
      }
    }
  }
  Process {
    id: barSetup
    onExited: barCenterProbe.running = true
  }
  function makeRoomInBar() {}

  // ---- shortcuts
  // The Home page's cards. `shortcuts` in the config lists them in order:
  //   { "action": "browser" }   a built-in (editor, browser, files, terminal,
  //                             agent, screenshot, record)
  //   { "app": "org.gnome.Nautilus" }   any installed app, by desktop id
  //   { "label": "…", "command": [...], "icon": "…" }   a command of your own
  // Empty or missing: the defaults below. The picker on the Home page edits it.
  readonly property var builtinShortcuts: ["browser", "files", "terminal", "editor", "agent", "screenshot", "record"]
  readonly property var defaultShortcuts: [{ action: "browser" }, { action: "files" }, { action: "terminal" },
    { action: "editor" }, { action: "screenshot" }, { action: "record" }]
  function builtinInfo(action) {
    if (action === "agent") return { label: agentName, image: agentLogo, icon: "sparkles", entry: null }
    if (action === "editor") return { label: editorLabels[apps.editor] || apps.editorName || I18n.t("Editör"), image: apps.editorIcon, icon: "code", entry: apps.editorEntry }
    if (action === "browser") return { label: apps.browserEntry ? apps.browserEntry.name : I18n.t("Tarayıcı"), image: apps.browserIcon, icon: "globe", entry: apps.browserEntry }
    if (action === "files") return { label: I18n.t("Dosyalar"), image: apps.filesIcon, icon: "folder", entry: apps.filesEntry }
    if (action === "terminal") return { label: I18n.t("Terminal"), image: apps.terminalIcon, icon: "terminal", entry: apps.terminalEntry }
    if (action === "screenshot") return { label: I18n.t("Ekran görüntüsü"), image: "", icon: "camera", entry: null, tone: "#0A84FF" }
    if (action === "record") return { label: I18n.t("Ekran kaydı"), image: "", icon: "video", entry: null, tone: "#FF453A" }
    return null
  }
  function shortcutKey(item) {
    if (!item) return ""
    if (item.app) return "app:" + item.app
    if (item.action) return "action:" + item.action
    return "cmd:" + (item.label || "") + "|" + JSON.stringify(item.command || "")
  }
  function resolveShortcut(item) {
    if (!item) return null
    var out = {}
    for (var k in item) out[k] = item[k]
    out.key = shortcutKey(item)
    if (item.app) {
      var e = apps.all.length ? (DesktopEntries.byId(String(item.app)) || DesktopEntries.heuristicLookup(String(item.app))) : null
      if (!e && !item.label) return null
      out.entry = e
      out.label = item.label || (e ? e.name : String(item.app))
      out.image = item.image || apps.iconOf(e)
      out.icon = item.icon || "arrow-up-right"
    } else if (item.action && builtinInfo(item.action)) {
      var b = builtinInfo(item.action)
      out.entry = b.entry
      out.label = item.label || b.label
      out.image = item.image !== undefined ? item.image : b.image
      out.icon = item.icon || b.icon
      out.tone = b.tone || ""
    } else {
      out.entry = null
      out.label = item.label || ""
      out.icon = item.icon || "arrow-up-right"
      out.image = item.image || ""
    }
    return out
  }
  readonly property var shortcutConfig: {
    var list = cfg("shortcuts")
    if (!list || !list.length) return defaultShortcuts
    var out = []
    for (var i = 0; i < list.length; i++) if (list[i]) out.push(list[i])
    return out
  }
  readonly property var shortcuts: {
    void apps.all.length
    var out = []
    for (var i = 0; i < shortcutConfig.length; i++) {
      var r = resolveShortcut(shortcutConfig[i])
      if (r) out.push(r)
    }
    return out
  }
  function hasShortcut(item) {
    var key = shortcutKey(item)
    return shortcutConfig.some(x => shortcutKey(x) === key)
  }
  function toggleShortcut(item) {
    var key = shortcutKey(item)
    var list = shortcutConfig.filter(x => shortcutKey(x) !== key)
    if (list.length === shortcutConfig.length) list.push(item.app ? { app: item.app } : { action: item.action })
    setConfig("shortcuts", list)
  }
  function moveShortcut(from, to) {
    var list = shortcutConfig.slice()
    if (from < 0 || from >= list.length || to < 0 || to >= list.length || from === to) return
    var it = list.splice(from, 1)[0]
    list.splice(to, 0, it)
    setConfig("shortcuts", list)
  }
  // Open windows, by app id: a card whose app is open shows it.
  readonly property var openAppIds: {
    var out = {}
    var list = ToplevelManager.toplevels ? ToplevelManager.toplevels.values : []
    for (var i = 0; i < list.length; i++) {
      var id = String(list[i].appId || "").toLowerCase()
      if (id) out[id] = true
    }
    return out
  }
  function isOpen(item) {
    if (!item || !item.entry) return false
    var e = item.entry
    var ids = [String(e.id || ""), String(e.startupClass || ""), String(e.id || "").split(".").pop()]
    for (var i = 0; i < ids.length; i++) if (ids[i] && openAppIds[ids[i].toLowerCase()]) return true
    return false
  }
  function launchEntry(e) {
    if (!e) return
    if (e.runInTerminal) {
      var cmd = (e.command || []).map(w => String(w)).filter(w => !/^%[a-zA-Z]$/.test(w))
      if (cmd.length) { Quickshell.execDetached(["omarchy-launch-tui"].concat(cmd)); return }
    }
    Quickshell.execDetached(["uwsm-app", "--", "gtk-launch", "--", String(e.id) + ".desktop"])
  }

  // Models hand nested arrays to JS as list wrappers, not Arrays; copy.
  function argv(value) {
    if (!value) return []
    if (typeof value === "string") return ["sh", "-c", value]
    var out = []
    for (var i = 0; i < value.length; i++) out.push(String(value[i]))
    return out
  }

  // A second click on the same shortcut while its app is still starting
  // would open it twice: ignore repeats for a moment.
  property string lastShortcut: ""
  property double lastShortcutAt: 0

  function runShortcut(item) {
    if (!item) return
    var action = item.action || ""
    var key = action + "|" + (item.label || "")
    if (key === lastShortcut && Date.now() - lastShortcutAt < 2000) return
    lastShortcut = key
    lastShortcutAt = Date.now()
    if (action === "stopwatch") { timer.startStopwatch(); openPage("timer"); return }
    if (action === "timer") { timer.startCountdown(Number(item.seconds) || 300); openPage("timer"); return }
    if (action.indexOf("page:") === 0) { openPage(action.substring(5)); return }
    if (item.app) {
      if (!item.entry) { console.warn("dynamic-island: app not installed:", item.app); return }
      launchEntry(item.entry)
    }
    else if (action === "agent") agents.newSession()
    else if (action === "editor") apps.openEditor()
    else if (action === "browser") apps.openBrowser()
    else if (action === "files") apps.openFiles()
    else if (action === "terminal") apps.openTerminal()
    else if (action === "screenshot") { captureThen(["omarchy-capture-screenshot"]); return }
    else if (action === "record") {
      if (recording.active) { recording.stop(); collapse(); return }
      captureThen(["omarchy-capture-screenrecording"]); return
    }
    else {
      var cmd = argv(item.command)
      if (!cmd.length) { console.warn("dynamic-island: shortcut has no action or command:", JSON.stringify(item)); return }
      Quickshell.execDetached(cmd)
    }
    collapse()
    // Apps take a second or two to show up; say it's coming.
    if (action !== "screenshot" && action !== "record")
      peek(item.image ? "app:" + item.image : (item.icon || "arrow-up-right"), I18n.t("Açılıyor"), item.label || "", Theme.fg, 1600)
  }

  // ---- screen capture
  // Omasnap freezes the screen the moment it starts, and the recorder's
  // region picker draws over it: an island caught mid-close would be frozen
  // into the shot. So the island leaves at once (its surface is unmapped, no
  // fade), the tool starts a few frames later, and the island comes back
  // when the tool's own layer closes. The same happens for captures started
  // from Omarchy's hotkeys: the island steps aside while their layer is up.
  property bool captureHidden: false
  property var captureArgv: []
  function captureThen(argv) {
    captureArgv = argv
    captureHidden = true
    peekTimer.stop()
    mode = "compact"
    pageSlide = 0
    collapseTimer.stop()
    captureStart.restart()
    captureFallback.restart()
  }
  Timer {
    id: captureStart
    interval: 140
    onTriggered: Quickshell.execDetached(island.captureArgv)
  }
  // The tool never showed its layer (cancelled, missing): come back anyway.
  Timer {
    id: captureFallback
    interval: 2500
    onTriggered: if (!island.captureLayerUp) island.captureHidden = false
  }
  property bool captureLayerUp: false
  readonly property var captureLayers: ["omasnap", "selection", "slurp"]
  Timer {
    id: captureShow
    interval: 220
    onTriggered: if (!island.captureLayerUp) island.captureHidden = false
  }
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name !== "openlayer" && event.name !== "closelayer") return
      var ns = String(event.data || "").trim()
      if (island.captureLayers.indexOf(ns) === -1) return
      if (event.name === "openlayer") {
        island.captureLayerUp = true
        island.captureHidden = true
        captureFallback.stop()
      } else {
        island.captureLayerUp = false
        captureShow.restart()
        if (ns === "omasnap") shotProbe.look(3)
      }
    }
  }
  // A screenshot was saved: the island shows it (bounded thumbnail from
  // ArtCache) with its name; a click opens it. Omasnap saves a moment after
  // its overlay closes, so the folder is asked a few times.
  Process {
    id: shotProbe
    property int tries: 0
    function look(n) { tries = n; shotRetry.restart() }
    command: ["sh", "-c",
      "d=\"${OMASNAP_SCREENSHOT_DIR:-${OMARCHY_SCREENSHOT_DIR:-}}\"; " +
      "[ -n \"$d\" ] || d=\"$(xdg-user-dir PICTURES 2>/dev/null || echo \"$HOME/Pictures\")/Screenshots\"; " +
      "find \"$d\" -maxdepth 1 -type f \\( -name '*.png' -o -name '*.jpg' \\) -newermt '-12 seconds' -printf '%T@ %p\\n' 2>/dev/null | sort -n | tail -n 1 | cut -d' ' -f2- | head -c 4096"]
    stdout: StdioCollector {
      onStreamFinished: {
        var path = text.trim()
        if (path && path.indexOf("/") === 0) {
          var url = "file://" + path.split("%").join("%25").split("#").join("%23").split("?").join("%3F")
          ArtCache.request(url)
          island.peek("shot:" + url, I18n.t("Ekran görüntüsü kaydedildi"), path.replace(/^.*\//, ""), Theme.fg, 3200, "open:" + path)
        } else if (shotProbe.tries > 0) shotRetry.restart()
      }
    }
  }
  Timer {
    id: shotRetry
    interval: 450
    onTriggered: { shotProbe.tries--; if (!shotProbe.running) shotProbe.running = true }
  }
  // Recording starts and stops: a short banner, as on iOS.
  Connections {
    target: recordingSvc
    function onActiveChanged() {
      if (!recordingSvc.probed) return
      if (recordingSvc.active) island.peek("video", I18n.t("Kayıt başladı"), I18n.t("Durdurmak için tıkla"), Theme.red, 1800, "home")
      else island.peek("check", I18n.t("Ekran kaydı kaydedildi"), "", Theme.green, 2600)
    }
  }

  // ================================================================ services

  AgentBridge {
    id: agentsSvc
    pluginDir: island.pluginDir
    defaultAgent: island.agentId
    omarchyAgent: island.omarchyAgent
    usageAgent: island.pageAgent
    usageAgents: island.usageAgents
    quietAfterMs: Math.max(20, Number(island.cfg("agentQuietSeconds")) || 180) * 1000
    onPermissionArrived: request => {
      if (island.cfg("autoExpandPermission")) {
        island.openPage("permission", "alert")
      } else {
        island.peek("agent:" + request.agent, I18n.t("%1 izin istiyor").arg(island.profile(request.agent).name), request.project + " · " + request.tool, island.profile(request.agent).color, 3500)
      }
    }
    onKeyAnswerFailed: sessionId => {
      // The key never reached agy's prompt; the request is back in the queue.
      island.peek("x", I18n.t("Yanıt iletilemedi"), I18n.t("Terminalden yanıtla"), Theme.red, 3500)
    }
    onPermissionResolved: (requestId, how) => {
      if (pending.length > 0) return
      if (island.page === "permission") {
        island.collapse()
        if (how === "allow" || how === "always") island.peek("check", I18n.t("İzin verildi"), "", Theme.green, 1300)
        else if (how === "deny") island.peek("x", I18n.t("Reddedildi"), "", Theme.red, 1300)
      }
    }
    onSessionFailed: s => {
      if (island.mode !== "expanded") {
        island.peek("agent:" + s.agent, I18n.t("%1 bir hatayla durdu").arg(island.profile(s.agent).name), s.project + (s.error ? " · " + s.error : ""), Theme.red, 3600, "agent")
      }
    }
    onSessionFinished: s => {
      if (island.cfg("peekOnAgentDone") !== false && island.cfg("peekOnClaudeDone") !== false && island.mode !== "expanded")
        island.peek("agent:" + s.agent, I18n.t("%1 bitirdi").arg(island.profile(s.agent).name), s.project + (s.lastDuration ? " · " + island.duration(s.lastDuration) : ""), island.profile(s.agent).color, 2600, "agent")
    }
    onSessionNeedsInput: (s, message) => {
      if (island.mode === "expanded") return
      var title = (s.state === "notice" ? I18n.t("%1 izin istiyor") : message ? I18n.t("%1 soruyor") : I18n.t("%1 seni bekliyor")).arg(island.profile(s.agent).name)
      var detail = s.state === "notice" ? (s.title || s.project) : (message || s.project)
      island.peek("agent:" + s.agent, title, detail, island.profile(s.agent).color, 4000, "agent")
    }
  }

  MusicService {
    id: musicSvc
    tracking: island.mode === "expanded" && island.page === "music"
    light: island.lightMode
    onTrackChanged: {
      if (island.cfg("peekOnTrackChange") && island.mode === "compact" && island.primary === "music")
        island.peek("music", music.title, music.artist, Theme.fg, 2400, "music")
    }
  }

  TimerService {
    id: timerSvc
    onFinished: {
      island.openPage("timer", "alert")
      island.shake()
      Quickshell.execDetached(["notify-send", "-a", "Dynamic Island", "-i", "alarm-symbolic", I18n.t("Süre doldu"), timer.label || I18n.t("Zamanlayıcı bitti")])
    }
  }

  Connections {
    target: agentsSvc
    function onMessageSent(sessionId, ok) {
      var s = agentsSvc.sessions[sessionId]
      var name = s ? (s.project || island.profile(s.agent).name) : ""
      if (ok) island.peek("agent:" + (s ? s.agent : island.agentId), I18n.t("Mesaj gönderildi"), name, Theme.green, 1500)
      else island.peek("terminal", I18n.t("Gönderilemedi"), I18n.t("Oturumun terminal penceresi bulunamadı"), Theme.red, 2600)
    }
  }

  VolumeWheel { id: volumeWheel }

  ShelfService {
    id: shelfSvc
    onEvicted: n => island.peek("shelf", I18n.t("Raf dolu"), I18n.t("En eski %1 öğe çıkarıldı").arg(n), Theme.orange, 2600, "shelf")
    onPasted: (added, what) => {
      if (added > 0) {
        island.bounce()
        island.peek("shelf", what === "image" ? I18n.t("Görsel rafa eklendi") : what === "text" ? I18n.t("Metin rafa eklendi")
          : added === 1 ? I18n.t("Rafa eklendi") : I18n.t("%1 dosya rafa eklendi").arg(added),
          I18n.t("Rafta: %1").arg(I18n.count(shelfSvc.count, "item")), Theme.blue, 1600, "shelf")
      } else if (what === "known") {
        island.peek("shelf", I18n.t("Zaten rafta"), "", Theme.secondary, 1300, "shelf")
      } else {
        island.openPage("shelf", "pointer")
      }
    }
  }
  DefaultApps { id: appsSvc }
  RecordingService { id: recordingSvc }
  WeatherFeed { id: weatherFeedSvc }
  AudioLevel {
    id: audioSvc
    active: false
    wanted: false
  }
  readonly property alias audio: audioSvc
  readonly property bool ambientOn: false

  readonly property alias agents: agentsSvc
  readonly property alias music: musicSvc
  readonly property alias timer: timerSvc
  readonly property alias shelf: shelfSvc
  readonly property alias apps: appsSvc
  readonly property alias recording: recordingSvc
  readonly property alias weatherFeed: weatherFeedSvc

  // Charging peek, the same moment iOS shows the green battery.
  readonly property var battery: UPower.displayDevice
  readonly property bool hasBattery: battery && battery.isLaptopBattery
  readonly property real batteryPercent: hasBattery ? (battery.percentage <= 1 ? battery.percentage * 100 : battery.percentage) : 0
  readonly property bool batteryCharging: hasBattery && !UPower.onBattery
  property bool lastOnBattery: true
  // Debounced: a loose cable or a dock can flap the power state.
  Connections {
    target: UPower
    function onOnBatteryChanged() { chargeSettle.restart() }
  }
  Timer {
    id: chargeSettle
    interval: 1500
    onTriggered: {
      if (!island.hasBattery) return
      if (!UPower.onBattery && island.lastOnBattery)
        island.peek("battery-charge", I18n.t("Şarj oluyor"), Math.round(island.batteryPercent) + "%", Theme.green, 2200)
      island.lastOnBattery = UPower.onBattery
    }
  }
  Component.onCompleted: lastOnBattery = UPower.onBattery

  // ================================================================ clock

  property double nowMs: Date.now()
  Timer {
    interval: 1000
    repeat: true
    running: true
    onTriggered: island.nowMs = Date.now()
  }
  readonly property string clockText: Qt.locale(localeName).toString(new Date(nowMs), cfg("clockFormat"))

  function duration(ms) {
    var s = Math.max(0, Math.floor(ms / 1000))
    if (s < 60) return s + I18n.t(" sn")
    var m = Math.floor(s / 60)
    if (m < 60) return m + ":" + ((s % 60) < 10 ? "0" : "") + (s % 60)
    return Math.floor(m / 60) + I18n.t(" sa ") + (m % 60) + I18n.t(" dk")
  }

  // ================================================================ activities

  // Music is a live activity only while it plays: pausing or closing the
  // player removes it from the island at once.
  readonly property bool musicLive: music.available && music.playing
  readonly property var live: {
    // "claude" is the pre-1.1 name of the agent activity.
    var order = (cfg("priority") || []).map(k => k === "claude" ? "agent" : k)
    var out = []
    for (var i = 0; i < order.length; i++) {
      var k = order[i]
      if (k === "agent" && (agents.live || recentlyFinished)) out.push(k)
      else if (k === "timer" && timer.active) out.push(k)
      else if (k === "music" && musicLive) out.push(k)
      else if (k === "recording" && recording.active) out.push(k)
    }
    // Activities missing from a user's custom priority still show, last.
    // The shelf is not a live activity in the bar: its count lives on the
    // Shelf tab badge and the resting pill keeps the clock (which is often
    // the bar's only clock now).
    var all = ["agent", "recording", "timer", "music"]
    for (var j = 0; j < all.length; j++) {
      var a = all[j]
      if (out.indexOf(a) !== -1 || order.indexOf(a) !== -1) continue
      if ((a === "agent" && (agents.live || recentlyFinished)) || (a === "timer" && timer.active)
          || (a === "music" && musicLive) || (a === "recording" && recording.active)) out.push(a)
    }
    return out
  }
  // A finished agent turn lingers in compact for a moment with a checkmark.
  // A turn that just ended (done, stopped or failed) lingers in compact for a
  // moment so you see how it ended.
  readonly property bool recentlyFinished: agents.revision >= 0 && agents.focusSession !== null
    && ["done", "interrupted", "error"].indexOf(agents.focusSession.state) !== -1
    && nowMs - (agents.focusSession.finishedAt || 0) < 8000
  // ---- slots: [center pill, right bubble, left bubble]
  // By default activities fill the slots in priority order. Double-clicking
  // a bubble swaps it with the center, and that arrangement is kept: an
  // activity that ends just leaves its slot (the others close up), a new one
  // takes the next free slot. Once nothing is live the arrangement resets.
  property var arrangement: []
  // The shelf is a side bubble in the overlay; in the bar widget there are no
  // side bubbles, so it is a normal compact activity when it is the only one.
  readonly property var slots: {
    var out = arrangement.filter(k => live.indexOf(k) !== -1)
    for (var i = 0; i < live.length; i++) if (out.indexOf(live[i]) === -1) out.push(live[i])
    return out
  }
  onLiveChanged: if (live.length === 0 && arrangement.length) arrangement = []

  function swapToCenter(kind) {
    var s = slots.slice()
    var i = s.indexOf(kind)
    if (i <= 0) return
    s[i] = s[0]
    s[0] = kind
    arrangement = s
  }

  readonly property string primary: slots.length ? slots[0] : "idle"
  readonly property string secondary: slots.length > 1 && slots[1] !== "idle" ? slots[1] : ""
  readonly property string tertiary: slots.length > 2 && slots[2] !== "idle" ? slots[2] : ""

  // ================================================================ state

  property string mode: "compact"      // compact | peek | expanded
  property string page: "home"
  property string openedBy: "pointer"  // pointer | key | alert
  property bool pointerVisited: false
  property bool dragHover: false
  readonly property bool alertActive: agents.pending.length > 0 || timer.ringing
  property bool feedExpanded: false    // the agent page's live feed, taller
  property bool composing: false       // a message is being typed on the agent page
  readonly property bool locked: (page === "permission" && agents.pending.length > 0) || (page === "timer" && timer.ringing) || dragHover || composing

  readonly property var pages: {
    var list = ["home"]
    if (music.available) list.push("music")
    list.push("calendar", "agent", "timer", "shelf", "weather")
    return list
  }

  function defaultPage() {
    if (agents.pending.length > 0) return "permission"
    if (timer.ringing) return "timer"
    return primary === "idle" || primary === "recording" ? "home" : primary
  }

  // -1 / +1 while switching tabs in the open island (pages slide), 0 when the
  // island itself opens (pages blur-morph). Set before `page` changes so the
  // outgoing and incoming page agree on it.
  property int pageSlide: 0
  function setPage(name) {
    if (!name || name === page) return
    var from = pages.indexOf(page), to = pages.indexOf(name)
    pageSlide = hostPopupOpen && from !== -1 && to !== -1 ? (to > from ? 1 : -1) : 0
    springMode = "resize"
    page = name
  }

  // Wheel over the open island steps through its tabs: down/right is the
  // next tab, up/left the previous. It follows the scroll: every notch (or
  // the same distance on a touchpad) is one tab, so a slow scroll moves one
  // at a time and a fast or long one moves several. Stops at the ends.
  // Parts with a scroll of their own (the live feed) keep it.
  property real wheelSum: 0
  Timer { id: wheelDecay; interval: 260; onTriggered: island.wheelSum = 0 }
  function wheelTabs(wheel) {
    if (mode !== "expanded" || composing || page === "permission") return
    var d = Math.abs(wheel.angleDelta.y) >= Math.abs(wheel.angleDelta.x) ? wheel.angleDelta.y : wheel.angleDelta.x
    if (d === 0 && wheel.pixelDelta) d = (Math.abs(wheel.pixelDelta.y) >= Math.abs(wheel.pixelDelta.x) ? wheel.pixelDelta.y : wheel.pixelDelta.x) * 2
    if (d === 0) return
    wheelDecay.restart()
    // A turn of direction starts over, so the first notch back counts.
    if (wheelSum !== 0 && (wheelSum < 0) !== (d < 0)) wheelSum = 0
    wheelSum += d
    var steps = Math.trunc(wheelSum / 120)
    if (steps === 0) return
    wheelSum -= steps * 120
    var i = pages.indexOf(page)
    if (i === -1) return
    var next = Math.max(0, Math.min(pages.length - 1, i - steps))
    if (next === i) { wheelSum = 0; return }
    setPage(pages[next])
  }

  function openPage(name, by) {
    peekTimer.stop()
    if (name === "claude") name = "agent"
    if (name === "permission" && agents.pending.length === 0) name = "agent"
    name = name || defaultPage()
    collapseTimer.stop()
    if (mode !== "expanded") {
      pageSlide = 0
      springMode = "open"
      mode = "expanded"
      page = name
    } else {
      setPage(name)
    }
    openedBy = by || openedBy
    popupOpenRequested(name)
  }

  // ---- refresh
  // Quick: clears stuck agent sessions and requests, alerts, banners and
  // motion, and returns to compact. Nothing else on the desktop is touched.
  function resetIsland() {
    agents.reset()
    timer.dismissRing()
    peekTimer.stop()
    hoverTimer.stop()
    collapseTimer.stop()
    shakeAnim.stop(); shakeX = 0
    bounceAnim.stop(); bounceY = 0
    arrangement = []
    dragHover = false
    springMode = "close"
    pageSlide = 0
    page = "home"
    mode = "compact"
    popupCloseRequested()
    peek("restart", I18n.t("Ada yenilendi"), "", Theme.green, 1500)
    if (minisLaunched) minisReplay.restart()
  }

  // Full: restarts the whole Omarchy shell (bar included), which reloads the
  // island from disk; it then drops back in (intro). Uses Omarchy's own
  // `omarchy-restart-shell`, in its own session so it outlives the shell it
  // restarts.
  function restartShell() {
    Quickshell.execDetached(["setsid", "omarchy-restart-shell"])
  }

  function toggle() {
    if (hostPopupOpen || mode === "expanded") collapse()
    else openPage(defaultPage(), "key")
  }

  function collapse() {
    collapseTimer.stop()
    springMode = "close"
    pageSlide = 0
    mode = "compact"
    popupCloseRequested()
  }

  function cyclePage(delta) {
    if (page === "permission") return
    var i = pages.indexOf(page)
    if (i === -1) i = 0
    setPage(pages[(i + delta + pages.length) % pages.length])
  }

  // ---- peek
  property var peekData: ({ icon: "", title: "", subtitle: "", tint: "#ffffff", target: "" })
  function peek(icon, title, subtitle, tint, ms, target) { return }

  Timer {
    id: peekTimer
    onTriggered: if (island.mode === "peek" && !false) island.collapse(); else if (island.mode === "peek") restart()
  }

  // ---- motion helpers
  property string springMode: "open"     // open | close | resize
  readonly property real springK: springMode === "open" ? Theme.openSpring : springMode === "close" ? Theme.closeSpring : Theme.resizeSpring
  readonly property real springD: springMode === "open" ? Theme.openDamping : springMode === "close" ? Theme.closeDamping : Theme.resizeDamping
  property real shakeX: 0
  function shake() {
    if (Theme.reduceMotion) return
    shakeAnim.restart()
  }
  SequentialAnimation {
    id: shakeAnim
    NumberAnimation { target: island; property: "shakeX"; to: -11; duration: 55; easing.type: Easing.OutSine }
    NumberAnimation { target: island; property: "shakeX"; to: 10; duration: 80; easing.type: Easing.InOutSine }
    NumberAnimation { target: island; property: "shakeX"; to: -8; duration: 75; easing.type: Easing.InOutSine }
    NumberAnimation { target: island; property: "shakeX"; to: 6; duration: 70; easing.type: Easing.InOutSine }
    NumberAnimation { target: island; property: "shakeX"; to: -3; duration: 65; easing.type: Easing.InOutSine }
    NumberAnimation { target: island; property: "shakeX"; to: 0; duration: 60; easing.type: Easing.OutSine }
  }

  // A soft vertical "drop" for alerts: the shape dips and springs back.
  property real bounceY: 0
  function bounce() {
    if (Theme.reduceMotion) return
    bounceAnim.restart()
  }
  SequentialAnimation {
    id: bounceAnim
    NumberAnimation { target: island; property: "bounceY"; to: 4; duration: 110; easing.type: Easing.OutQuad }
    SpringAnimation { target: island; property: "bounceY"; to: 0; spring: 5; damping: 0.22; epsilon: 0.05 }
  }

  // ================================================================ geometry

  // ---- fit the bar in use. Measured from the bar's layer surface so the
  // island lines up with the stock 26 px bar, floating island bars, or any
  // replacement bar, unless compactHeight / topOffset are set explicitly.
  property var barGeom: null    // { y, h } of a top bar on the island's monitor
  property int barStable: 0     // probes in a row that saw the same size
  property bool barSettled: false
  Process {
    id: barProbe
    property string monitor: ""
    command: ["hyprctl", "layers", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var data = JSON.parse(text)
          var found = null
          var targetMon = barProbe.monitor || (island.hostScreen ? island.hostScreen.name : "") || (island.focusedMonitor ? island.focusedMonitor.name : "")
          for (var mon in data) {
            if (targetMon && mon !== targetMon) continue
            var levels = data[mon].levels || {}
            for (var lv in levels) {
              var list = levels[lv]
              for (var i = 0; i < list.length; i++) {
                var l = list[i]
                if (l.namespace === "omarchy-bar" && l.w > l.h && l.y <= 4) found = { y: l.y, h: l.h }
              }
            }
          }
          if (!found) {
            for (var mon in data) {
              var levels = data[mon].levels || {}
              for (var lv in levels) {
                var list = levels[lv]
                for (var i = 0; i < list.length; i++) {
                  var l = list[i]
                  if (l.namespace === "omarchy-bar" && l.w > l.h && l.y <= 4) { found = { y: l.y, h: l.h }; break }
                }
                if (found) break
              }
              if (found) break
            }
          }
          // A bar that is reloading is briefly missing: keep the last fit
          // rather than snapping to the fallback size.
          if (!found) return
          // A freshly started bar grows in steps (26 → 30 → its real size,
          // over about half a second): only call it settled once the same
          // size comes back three times in a row.
          var same = island.barGeom && island.barGeom.y === found.y && island.barGeom.h === found.h
          island.barStable = same ? island.barStable + 1 : 0
          if (!same) island.barGeom = found
          if (island.barStable >= 2) island.barSettled = true
        } catch (e) {}
      }
    }
  }
  Timer {
    // The host bar gives the widget its height: no probe needed.
    interval: island.barSettled ? 10000 : 250
    repeat: true
    running: false
    triggeredOnStart: true
    onTriggered: {
      barProbe.monitor = island.hostScreen ? island.hostScreen.name : ""
      if (!barProbe.running) barProbe.running = true
    }
  }

  // The Islands bar draws its pills from 6 px below the surface's top edge to
  // its bottom (islandEdgeGap): the closed island takes exactly that band, so
  // it is as tall as the pills on its left and right and lines up with them.
  readonly property int islandsEdgeGap: 6
  readonly property int compactH: {
    var v = cfg("compactHeight")
    if (typeof v === "number" && v > 0) return v
    return Math.max(20, hostBarHeight - 4)
  }
  readonly property int topY: {
    var v = cfg("topOffset")
    if (typeof v === "number" && v >= 0) return v
    if (!barGeom) return onIslandsBar ? islandsEdgeGap : 6
    if (onIslandsBar || barGeom.h >= 36) return barGeom.y + barGeom.h - compactH
    return barGeom.y + Math.max(0, Math.round((barGeom.h - compactH) / 2))
  }
  // ---- Liquid Glass
  // The island is a translucent glass body (components/LiquidGlass.qml) on
  // a backdrop blur only behind its own layer (bin/dynamic-island-glass,
  // runtime only, undone with "glass": false or Hyprland's reload). It moves
  // like liquid: the glass flexes ("jelly") on opening, closing and touch,
  // lights up when touched ("energy"), and its specular edge follows the
  // pointer.
  readonly property bool glassOn: false
  onGlassOnChanged: glassSetup.run()
  QtObject {
    id: glassSetup
    function run() {
      blurProc.command = [island.pluginDir + "/bin/dynamic-island-glass", island.glassOn ? "on" : "off"]
      blurProc.running = true
    }
  }
  Process { id: blurProc }
  Timer { running: false; interval: 50; onTriggered: glassSetup.run() }
  // Hyprland reloads its config (and drops runtime rules) on every save.
  Connections {
    target: Hyprland
    enabled: false
    function onRawEvent(event) {}
  }

  // HyprGlass (a Hyprland plugin) loaded: the compositor draws real
  // refracting glass behind the island's layer, and the island drops its
  // own smoky / milky tint, rim and shadow so nothing covers it. Checked
  // now and then, so loading or unloading the plugin is picked up live.
  // HyprGlass's layer glass is off unless the island turns it on: only
  // while it runs with the Liquid Glass theme. Off again when the theme is
  // switched off or the island goes away.
  property bool hyprGlass: false
  readonly property bool hyprGlassOn: hyprGlass && glassOn
  onHyprGlassOnChanged: hyprGlassSetup.run()
  onLightModeChanged: hyprGlassSetup.run()
  QtObject {
    id: hyprGlassSetup
    function run() {
      if (!island.hyprGlass) return
      hyprGlassProc.command = island.hyprGlassOn
        ? [island.pluginDir + "/bin/dynamic-island-hyprglass", "on", island.lightMode ? "light" : "dark"]
        : [island.pluginDir + "/bin/dynamic-island-hyprglass", "off"]
      hyprGlassProc.running = true
    }
  }
  Component.onDestruction: if (hyprGlass) Quickshell.execDetached([pluginDir + "/bin/dynamic-island-hyprglass", "off"])
  Process { id: hyprGlassProc }
  Process {
    id: hyprGlassProbe
    command: [island.pluginDir + "/bin/dynamic-island-hyprglass", "status"]
    stdout: StdioCollector { onStreamFinished: island.hyprGlass = text.trim() === "active" }
  }
  // Only while Liquid Glass is on (HyprGlass is irrelevant otherwise); a config reload re-probes at once.
  Timer { running: island.glassOn; repeat: true; triggeredOnStart: true; interval: 60000; onTriggered: hyprGlassProbe.running = true }

  property real jelly: 0
  // The jelly stretched the glass on its own (an underdamped spring, several
  // swings) while the content stayed put: on every open, close, peek and
  // press it read as the closed island flickering and jumping. Kept off; the
  // springs on the island's size give the motion.
  function wobble(amount) {}
  SequentialAnimation {
    id: jellyAnim
    property real amount: 0
    NumberAnimation { target: island; property: "jelly"; to: jellyAnim.amount; duration: 110; easing.type: Easing.OutQuad }
    SpringAnimation { target: island; property: "jelly"; to: 0; spring: 2.6; damping: 0.16; epsilon: 0.0005 }
  }
  // The pointer's pull on the glass. Its position trails the pointer on a
  // soft spring (liquid lag) and its strength fades in and out, so leaving
  // lets the glass flow back.
  property real pullX: 0
  property real pullY: 0
  property real pullAmp: 0
  // Stiff and quick: it answers the pointer at once, with just enough
  // trail to read as liquid. Rises in 90 ms; lets go a little softer.
  Behavior on pullX { enabled: !Theme.reduceMotion; SpringAnimation { spring: 16; damping: 0.75; epsilon: 0.1 } }
  Behavior on pullY { enabled: !Theme.reduceMotion; SpringAnimation { spring: 16; damping: 0.75; epsilon: 0.1 } }
  Behavior on pullAmp {
    enabled: !Theme.reduceMotion
    NumberAnimation { duration: island.pullAmp > 0.1 && !false ? 260 : 90; easing.type: Easing.OutCubic }
  }
  property real glassEnergy: 0
  function flash() {
    if (!glassOn || Theme.reduceMotion) return
    flashAnim.restart()
  }
  SequentialAnimation {
    id: flashAnim
    NumberAnimation { target: island; property: "glassEnergy"; to: 1; duration: 90; easing.type: Easing.OutQuad }
    NumberAnimation { target: island; property: "glassEnergy"; to: 0; duration: 520; easing.type: Easing.OutCubic }
  }
  function glassModeMotion() {
    if (mode === "expanded") { wobble(0.035); flash() }
    else if (mode === "peek") wobble(0.03)
    else wobble(-0.025)
  }
  onSplitIslandChanged: wobble(splitIsland ? 0.03 : -0.02)
  // The light: from the top-left at rest; toward the pointer over the
  // island, so the edge highlight slides around as you move.
  property real lightX: -0.55
  property real lightY: -0.83
  Behavior on lightX { enabled: !Theme.reduceMotion; SpringAnimation { spring: 3; damping: 0.5; epsilon: 0.002 } }
  Behavior on lightY { enabled: !Theme.reduceMotion; SpringAnimation { spring: 3; damping: 0.5; epsilon: 0.002 } }
  readonly property point glassLight: {
    var l = Math.sqrt(lightX * lightX + lightY * lightY) || 1
    return Qt.point(lightX / l, lightY / l)
  }

  // ---- intro
  // The island stays hidden until it knows where the bar is (so it never
  // shows at a wrong, squashed size), then drops in from above the screen as
  // a small circle and springs open into the island.
  //   hidden → drop (circle falls into place) → done (morphs to full width)
  readonly property bool geometryKnown: barSettled
    || (typeof cfg("compactHeight") === "number" && typeof cfg("topOffset") === "number")
  property string intro: "done"
  readonly property bool introDone: intro === "done"
  property real introY: 0
  onGeometryKnownChanged: if (geometryKnown) introStart.restart()
  Timer {
    // Bar never found or never still (none, or a different one): start anyway.
    interval: 4000
    running: island.intro === "hidden"
    onTriggered: introStart.restart()
  }
  Timer {
    id: introStart
    interval: 120          // let the size settle on the measured bar first
    onTriggered: {
      if (island.intro !== "hidden") return
      if (Theme.reduceMotion) { island.intro = "done"; return }
      introDrop.from = -(island.topY + island.compactH + 16)
      island.intro = "drop"
      introDrop.restart()
    }
  }
  SequentialAnimation {
    id: introDrop
    property real from: -60
    SpringAnimation { target: island; property: "introY"; from: introDrop.from; to: 0; spring: 3.2; damping: 0.32; epsilon: 0.2 }
    PauseAnimation { duration: 60 }
    ScriptAction { script: island.intro = "done" }
  }

  // ---- mini islands
  // Every other screen gets a small island of its own (pages/MiniIsland.qml):
  // the time, what is playing, a running timer, and for a moment the
  // island's notifications and what was just copied. At start-up, once the
  // island has landed, a drop of glass buds off each side that has a screen
  // beyond it, pinches off, flies out over the screen's edge and lands on
  // the next screen, where it grows into that screen's mini island.
  readonly property bool miniOn: false
  readonly property var screenObj: island.hostScreen
  readonly property string screenName: island.hostScreen ? island.hostScreen.name : ""
  // Directions are "left", "right", "up", "down": where another screen
  // lies from this one, by the larger of the offsets between their middles
  // (so the drop follows how the screens are actually arranged).
  signal launchMinis(bool fly)                // start-up (fly: the drops are on their way)
  signal budLaunched(string dir)              // a drop has left the island
  signal dropCrossed(string dir, real speed)  // …and gone over that screen's edge (px/ms)
  property bool minisLaunched: false
  // The bud: 0..1 along its way out of the island, per direction.
  property real budLeft: 0
  property real budRight: 0
  property real budUp: 0
  property real budDown: 0
  function budProgress(dir) { return dir === "right" ? budRight : dir === "left" ? budLeft : dir === "down" ? budDown : budUp }
  readonly property int budMs: 460
  readonly property real budR0: Math.max(9, Math.round(compactH * 0.34))
  readonly property real budRun: 40
  // Where the drop's centre is, past the island's end, as it buds (t 0..0.62,
  // swelling out with a neck of glass) and then breaks away (t 0.62..1,
  // speeding up, the neck snapping).
  function budDist(t) {
    var u = Math.min(1, t / 0.62), e = 1 - Math.pow(1 - u, 3)
    var v = Math.max(0, (t - 0.62) / 0.38)
    return -budR0 * 0.9 + e * (budR0 * 0.9 + 20) + v * v * budRun
  }
  function budRadius(t) {
    var u = Math.min(1, t / 0.62)
    return budR0 * (0.3 + 0.7 * (1 - Math.pow(1 - u, 3)))
  }
  // How far from the island's middle the drop sets off: its end, or the
  // outer side of a bubble on that side.
  function budEnd(side) {
    var b = side > 0 ? rightBubble : leftBubble
    if (b.visible && b.opacity > 0.3) {
      var c = stage.mapFromItem(b, side > 0 ? b.width : 0, 0)
      return Math.max(shape.width / 2, Math.abs(c.x - shape.width / 2))
    }
    return shape.width / 2
  }
  // Its speed as it leaves, px/ms: the flight on goes on from it.
  readonly property real budExitV: 2 * budRun / (0.38 * budMs)
  function dirTo(from, to) {
    if (!from || !to) return "right"
    var dx = (to.x + to.width / 2) - (from.x + from.width / 2)
    var dy = (to.y + to.height / 2) - (from.y + from.height / 2)
    return Math.abs(dx) >= Math.abs(dy) ? (dx > 0 ? "right" : "left") : (dy > 0 ? "down" : "up")
  }
  function dirHasScreen(dir) {
    var me = island.hostScreen
    if (!me) return false
    var all = Quickshell.screens
    for (var i = 0; i < all.length; i++)
      if (all[i].name !== me.name && dirTo(me, all[i]) === dir) return true
    return false
  }

  // The drop flies every time the island starts: with Hyprland, after the
  // shell restarts (the restart button), and after "reset island" (the
  // restart button's right click). IPC `minisDrop` plays it too.
  onIntroDoneChanged: if (introDone && !minisLaunched) minisLaunch.restart()
  Timer {
    id: minisLaunch
    interval: 280
    onTriggered: if (!island.minisLaunched) island.startMinis(true)
  }
  // After a reset: once its notice has gone and the island is closed.
  Timer {
    id: minisReplay
    interval: 1900
    onTriggered: {
      if (island.mode === "compact") island.startMinis(true)
      else if (island.mode === "peek") restart()
    }
  }
  function startMinis(fly) {
    fly = fly && miniOn && Quickshell.screens.length > 1 && !Theme.reduceMotion && mode === "compact" && !fullscreenHidden
    // Told first, so the screens waiting for a drop do not just pop in.
    launchMinis(fly)
    minisLaunched = true
    if (!fly) return
    flash()
    if (dirHasScreen("right")) budAnimRight.restart()
    if (dirHasScreen("left")) budAnimLeft.restart()
    if (dirHasScreen("down")) budAnimDown.restart()
    if (dirHasScreen("up")) budAnimUp.restart()
  }
  SequentialAnimation {
    id: budAnimRight
    NumberAnimation { target: island; property: "budRight"; from: 0.001; to: 1; duration: island.budMs }
    ScriptAction { script: { island.budRight = 0; island.budLaunched("right") } }
  }
  SequentialAnimation {
    id: budAnimLeft
    NumberAnimation { target: island; property: "budLeft"; from: 0.001; to: 1; duration: island.budMs }
    ScriptAction { script: { island.budLeft = 0; island.budLaunched("left") } }
  }
  SequentialAnimation {
    id: budAnimDown
    NumberAnimation { target: island; property: "budDown"; from: 0.001; to: 1; duration: island.budMs }
    ScriptAction { script: { island.budDown = 0; island.budLaunched("down") } }
  }
  SequentialAnimation {
    id: budAnimUp
    NumberAnimation { target: island; property: "budUp"; from: 0.001; to: 1; duration: island.budMs }
    ScriptAction { script: { island.budUp = 0; island.budLaunched("up") } }
  }
  // The glass of the closed island, for the mini islands to match.
  readonly property color compactTint: hyprGlassOn ? Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.04)
    : !glassOn ? Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 1)
    : Theme.light ? Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, Math.max(0.08, Math.min(0.95, (Number(cfg("glassOpacityLight")) || 0.26) + 0.10)))
    : Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, Math.max(0.36, Math.min(0.95, Number(cfg("glassOpacity")) || 0.56)))

  // What was just copied, for the mini islands: kind (text, image, files,
  // secret) and a count (characters or files). Never the contents.
  signal copied(string kind, int count)
  Process {
    id: copyWatch
    property double startedAt: 0
    property double lastAt: 0
    running: island.miniOn && Quickshell.screens.length > 1
    onRunningChanged: if (running) startedAt = Date.now()
    // Only the kind and a size ever leave this script, never the content.
    // Every read is bounded in time and bytes (a clipboard owner may send
    // endlessly): text is counted up to 1 MiB, a file list read up to 64 KiB,
    // and an image or a secret is not read at all.
    command: ["wl-paste", "--watch", "sh", "-c", `
t=$(timeout 1 wl-paste --list-types 2>/dev/null | head -c 8192)
case "$t" in
  *x-kde-passwordManagerHint*) echo "secret 0" ;;
  *image/*) echo "image 0" ;;
  *text/uri-list*) echo "files $(timeout 1 wl-paste --type text/uri-list 2>/dev/null | head -c 65536 | grep -c '^file:')" ;;
  *) echo "text $(timeout 1 head -c 1048576 | wc -m | tr -d ' ')" ;;
esac`]
    stdout: SplitParser {
      onRead: line => {
        var now = Date.now()
        // The first event is the clipboard as it was at start; and some
        // clipboard managers take a copy over again right after.
        if (now - copyWatch.startedAt < 1500 || now - copyWatch.lastAt < 400) return
        copyWatch.lastAt = now
        var p = String(line).trim().split(" ")
        var n = Number(p[1]) || 0
        if (p[0] === "text" && n === 0) return
        island.copied(p[0], n)
      }
    }
  }

  readonly property int expandedW: {
    var v = cfg("expandedWidth")
    var base = typeof v === "number" && v >= 320 && v <= 800 ? v : 500
    if (island.hostScreen && island.hostScreen.width > 0) return Math.min(base, island.hostScreen.width - 32)
    return base
  }

  // The layer surface is only as big as the island can get: its open width
  // plus room for the shadow, shake and jelly, and short while closed, tall
  // only while open (and a moment after, for the closing spring). Anything
  // that composites the surface (Hyprland's blur, HyprGlass) then works on
  // that area instead of a full-width 720 px band.
  readonly property bool expandedNow: mode === "expanded"
  onExpandedNowChanged: if (!expandedNow) tallHold.restart()
  Timer { id: tallHold; interval: 900 }
  Timer { id: appsTouch; interval: 700; onTriggered: appsSvc.touch() }
  readonly property int surfaceW: expandedW + 180
  // Not tall on hover: resizing the surface under the pointer made the
  // closed island flicker and lose height under HyprGlass.
  readonly property int surfaceH: expandedNow || tallHold.running || !introDone ? 720
    : Math.max(topY, 0) + Math.max(compactH, 64) + 72
  readonly property bool hovered: false
  // Split in two, each half reacts on its own: no whole-island grow or lean;
  // the half under the pointer lights up and hovering opens its agent.
  readonly property int hoveredHalf: halvesOn && hovered ? (hover.point.position.x < stage.width / 2 ? 0 : 1) : -1
  readonly property string hoveredAgent: hoveredHalf >= 0 ? (splitOrder[hoveredHalf] || "") : ""
  readonly property int hoverGrowW: mode === "compact" && hovered && !halvesOn ? 12 : 0
  readonly property int hoverGrowH: mode === "compact" && hovered && !halvesOn ? 2 : 0

  readonly property int idleW: cfg("idleClock") ? Math.max(130, Math.ceil(clockMetrics.advanceWidth) + 44) : 42
  readonly property int liveW: {
    if (splitIsland) return 352
    if (primary === "agent") return 300
    if (primary === "timer") return 236
    if (primary === "music") return 268
    if (primary === "recording") return 210
    return idleW
  }

  readonly property int expandedChromeH: page === "permission" ? 0 : 52
  readonly property int pageH: pageStack.currentHeight
  readonly property int targetW: !introDone ? compactH
    : mode === "expanded" ? expandedW
    : mode === "peek" ? Math.min(expandedW, Math.max(320, Math.ceil(peekMetrics.advanceWidth) + 130))
    : liveW + hoverGrowW
  readonly property int targetH: !introDone ? compactH
    : mode === "expanded" ? expandedChromeH + pageH + 16
    : mode === "peek" ? 64
    : compactH + hoverGrowH
  readonly property real targetR: !introDone ? compactH / 2
    : mode === "expanded" ? 34 : mode === "peek" ? 32 : (compactH + hoverGrowH) / 2

  TextMetrics {
    id: clockMetrics
    font.family: Theme.font
    font.pixelSize: 14
    font.weight: Font.DemiBold
    text: island.clockText
  }
  TextMetrics {
    id: peekMetrics
    font.family: Theme.font
    font.pixelSize: 15
    font.weight: Font.DemiBold
    text: island.peekData.title.length > island.peekData.subtitle.length ? island.peekData.title : island.peekData.subtitle
  }

  // ================================================================ timers

  Timer {
    id: hoverTimer
    interval: island.cfg("hoverDelay")
    onTriggered: {
      if (!false || island.mode === "expanded") return
      // Over one half of a split island: that half's agent.
      if (island.hoveredAgent) island.showAgent(island.hoveredAgent)
      else island.openPage(island.defaultPage(), "pointer")
    }
  }

  Timer {
    id: collapseTimer
    interval: island.cfg("collapseDelay")
    onTriggered: if (!island.hostPopupOpen && !island.locked && island.mode === "expanded") island.collapse()
  }

  onHoveredChanged: {
    if (hovered) {
      pointerVisited = true
      collapseTimer.stop()
      if (mode !== "expanded" && cfg("hoverExpand")) hoverTimer.restart()
    } else {
      hoverTimer.stop()
      if (mode === "expanded" && !locked && (openedBy === "pointer" || pointerVisited)) collapseTimer.restart()
    }
  }
  onLockedChanged: if (!island.hostPopupOpen && !locked && mode === "expanded" && !hovered && (pointerVisited || openedBy === "pointer")) collapseTimer.restart()

  // ================================================================ fullscreen

  readonly property var focusedMonitor: Hyprland.focusedMonitor
  // Hidden over a fullscreen window on the island's own screen (not the
  // focused one: the island can be pinned to another screen), notifications
  // included; an alert (a permission request) still shows, and so does the
  // island opened on purpose.
  readonly property bool fullscreenHidden: !!cfg("hideOnFullscreen") && !alertActive && mode !== "expanded"
    && fullscreenOn[screenName] === true

  // ================================================================ hidden at will
  // The eye button in the open island's tab bar, the IPC (hide / show /
  // toggleHidden, for a key binding) or the handle put the island away
  // until it is brought back; it stays away across restarts. Hidden, only
  // a faint handle is left at the top (hover it to see it, click it to bring
  // the island back); notifications wait, but an alert (a permission
  // request, the timer ringing) still shows and so does the island opened on
  // purpose. The mini islands go with it.
  readonly property bool userHidden: !!cfg("hidden")
  readonly property bool tuckedAway: userHidden && !alertActive && mode !== "expanded"
  function setHidden(on) {
    if (!!on === userHidden) return
    setConfig("hidden", !!on)
    if (on && mode === "expanded") collapse()
  }
  // Screen name → a real fullscreen window (not just maximized) on the
  // workspace it shows (or its open special workspace). Read from hyprctl:
  // Quickshell's hasFullscreen counts maximized windows and is not kept up
  // to date for unfocused screens. The mini islands use it too.
  property var fullscreenOn: ({})
  Process {
    id: fullscreenProbe
    command: ["sh", "-c", `c=$(hyprctl -j clients 2>/dev/null) || exit 0
hyprctl -j monitors 2>/dev/null | jq -c --argjson c "$c" 'map({key: .name, value: ([.activeWorkspace.id, (.specialWorkspace.id // 0)] as $ids | any($c[]; .fullscreen >= 2 and (.workspace.id as $w | $ids | index($w) != null)))}) | from_entries'`]
    stdout: SplitParser {
      onRead: line => {
        try {
          var m = JSON.parse(line)
          if (JSON.stringify(m) !== JSON.stringify(island.fullscreenOn)) island.fullscreenOn = m
        } catch (e) {}
      }
    }
  }
  Timer {
    id: fullscreenRefresh
    interval: 60
    onTriggered: if (!fullscreenProbe.running) fullscreenProbe.running = true; else restart()
  }
  // Now and then as well, in case an event was missed.
  Timer { running: false; repeat: true; interval: 4000; triggeredOnStart: true; onTriggered: fullscreenRefresh.restart() }
  Connections {
    target: Hyprland
    enabled: false
    function onRawEvent(event) {}
  }

  // ================================================================ IPC

  IpcHandler {
    target: "dynamicisland"
    function toggle(): string { island.toggle(); return "ok" }
    function reset(): string { island.resetIsland(); return "ok" }
    function restartShell(): string { island.restartShell(); return "ok" }
    function open(page: string): string { island.openPage(page || island.defaultPage(), "key"); return "ok" }
    function close(): string { island.collapse(); return "ok" }
    function hide(): string { island.setHidden(true); return "hidden" }
    function show(): string { island.setHidden(false); return "shown" }
    function toggleHidden(): string { island.setHidden(!island.userHidden); return island.userHidden ? "hidden" : "shown" }
    function approve(): string { return island.agents.respond("", "allow") ? "ok" : "no-request" }
    function always(): string { return island.agents.respond("", "always") ? "ok" : "no-request" }
    function deny(): string { return island.agents.respond("", "deny") ? "ok" : "no-request" }
    function timer(seconds: string): string { island.timer.startCountdown(Number(seconds) || 300); island.peek("timer", I18n.t("Zamanlayıcı"), island.timer.display, Theme.orange, 1600); return "ok" }
    function stopwatch(): string { island.timer.startStopwatch(); return "ok" }
    function timerStop(): string { island.timer.cancel(); return "ok" }
    function shelfAdd(path: string): string { return island.shelf.addUrls([path]) > 0 ? "ok" : "invalid" }
    function minisDrop(): string { if (!island.minisLaunched) return "not-ready"; island.startMinis(true); return "ok" }
    function notify(title: string, subtitle: string): string { island.peek("bell", title, subtitle, Theme.fg, 3000); return "ok" }
    function shortcut(index: string): string { island.runShortcut(island.shortcuts[Number(index)]); return "ok" }
    function events(): string {
      var out = []
      var log = island.agents.eventLog
      for (var i = 0; i < log.length; i++) {
        var e = log[i], s = island.agents.sessions[Object.keys(island.agents.sessions).filter(k => k.indexOf(e.session) === 0)[0]]
        out.push(new Date(e.at).toISOString().substring(11, 23) + " " + e.agent + " " + e.session + " " + e.event + (e.tool ? "(" + e.tool + ")" : "") + " entry=" + e.entry + " ts=" + e.ts + " was=" + e.before + (e.note ? "  ← " + e.note : ""))
      }
      return out.join("\n")
    }
    function sessions(): string {
      return JSON.stringify(island.agents.sessionList.map(s => ({ id: s.id.substring(0, 8), agent: s.agent, state: island.agents.displayState(s), tool: s.tool, project: s.project, lastTs: s.lastTs, transcript: s.transcript, turnStartedAt: s.turnStartedAt })))
    }
    function status(): string {
      return JSON.stringify({ agent: island.agentId, mode: island.mode, page: island.page, primary: island.primary, secondary: island.secondary, tertiary: island.tertiary,
        pending: agents.pending.length, sessions: agents.sessionList.length, listening: agents.listening,
        running: island.runningAgents, working: island.workingAgents, split: island.splitIsland, pageAgent: island.pageAgent,
        usage: island.agents.usage,
        ambient: island.ambientOn, audio: island.audio.active ? Math.round(island.audio.level * 100) / 100 : -1 })
    }
  }

  // Stand-ins for overlay-only objects the core still references.
  QtObject {
    id: hover
    property bool hovered: false
    property var point: ({ position: ({ x: 0, y: 0 }) })
  }
  Item { id: focusScope; visible: false; width: 0; height: 0 }
  Item { id: stage; visible: false; width: 0; height: 0 }
  Item { id: shape; visible: false; width: 0; height: 0 }
  Item { id: rightBubble; visible: false; width: 0; height: 0 }
  Item { id: leftBubble; visible: false; width: 0; height: 0 }
}
