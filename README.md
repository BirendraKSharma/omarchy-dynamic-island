# Dynamic Island Bar

An in-bar Dynamic Island for the [Omarchy](https://omarchy.org) bar: a compact pill that lives in
your existing bar, follows the bar's theme, and opens the full Dynamic Island dashboard in a
themed popup.

This is a bar-widget fork of [Dynamic Island](https://github.com/ofa14-prog/omarchy-dynamic-island)
by Ömer Faruk Altıntaş. The upstream overlay, Liquid Glass shell and multi-monitor mini islands are
replaced by a native Omarchy bar widget (`crsstha.islandbar`): no extra layer-shell window, no
separate bar layout, and no duplicate clock.

## Features

- **In-bar compact pill** — idle shows the date, time and live weather (condition glyph, temperature,
  this hour's rain chance, and the small amber live dot), and live activities replace it with compact
  music, agent, timer or screen-recording pills. With `idleClock: false` it becomes a small island
  mark.
- **Themed dashboard popup** — opens inside Omarchy's own `PopupCard` using your current bar/popup
  colors and fonts. Pages: Home, Music, Calendar, AI agents (with permission approve/deny), Timer,
  Shelf and Weather.
- **Shared island header** — the open popup repeats the same date/time/weather line above plain text
  tabs, with shell restart and close at the right.
- **Home** — Do Not Disturb, idle-clock switch and shortcut management, live Omarchy notifications
  (dismiss, clear or run an action), a compact now-playing/timer card and a compact shortcut icon
  row (with the shortcut picker).
- **Calendar** — month grid with Japan and Nepal holidays, plus the selected day's Cronos-Calendar
  tasks (add, tick, delete) from the shared task store.
- **Weather** — the islands' status line reads Omarchy's configured weather location
  (`~/.local/state/omarchy/settings/weather.json`) directly, so no separate weather bar widget is
  needed. The Weather tab shows live conditions (Open-Meteo and wttr.in), a next-12-hour temperature
  and precipitation chart, sunrise/sunset/UV/precipitation, a six-day outlook and JMA warnings when
  the location is in Japan. Weather wording switches between 日本語 and English on the page and uses
  the same preferences file as the Weather Station plugin.
- **Music** — any MPRIS player: artwork, scrubber, transport and waveform.
- **Agents** — follows Omarchy's default agent (Claude Code, Codex, Antigravity CLI, OpenCode),
  with live sessions, permission prompts and the same agent hooks as upstream.
- **Timer, screen recording and shelf** — same as upstream, inside the popup.
- **Language** — English, Spanish, Russian and Turkish interface strings follow the `language`
  setting (the Weather page also has its own 日本語 / English switch).

## Controls

| Action | Result |
|---|---|
| Left-click the pill | Toggle the dashboard popup |
| Right-click | Open Home |
| Middle-click while music is active | Play / pause |
| Scroll while popup is open | Previous / next tab |
| Scroll while music is active and popup closed | Previous / next track |
| `Esc` | Close the popup |

## Install

```sh
omarchy plugin add https://github.com/BirendraKSharma/omarchy-dynamic-island.git --enable --yes
```

The plugin is `crsstha.islandbar` (a `bar-widget`). Add it from the bar's Manage Widgets menu or
with `omarchy plugin enable crsstha.islandbar` if it is installed but not enabled yet.

If you previously used the upstream overlay plugin (`io.github.ofa14-prog.dynamic-island`), disable
it so both do not answer `dynamicisland` IPC at the same time:

```sh
omarchy plugin disable io.github.ofa14-prog.dynamic-island
```

The `bin/` helper scripts for agent hooks are kept from upstream. Hooks record the absolute path
of the plugin they were installed from, so after installing this fork, reconnect your agents from
the fork's copy:

```sh
~/.config/omarchy/plugins/crsstha.islandbar/bin/dynamic-island-agent-setup --status
~/.config/omarchy/plugins/crsstha.islandbar/bin/dynamic-island-agent-setup claude codex
```

## Settings

Settings live in the same optional file as upstream, `~/.config/omarchy/dynamic-island.json`.
Changes apply live.

| Key | Default | Notes |
|---|---|---|
| `idleClock` | `true` | When `true`, the idle pill shows the date, time and live weather; when `false`, it becomes a small 42 px island mark. Toggled from the **Idle clock** switch on Home, which writes this key. |
| `clockFormat` | `"ddd d MMM  HH:mm"` | Format for the idle/header date and time |
| `locale` | `""` | Empty follows the selected language |
| `language` | `"en"` | `en`, `es`, `ru`, `tr` or `auto` |
| `priority` | `["agent","recording","timer","music"]` | Which live activity takes the compact pill first |
| `reduceMotion` | `false` | Short fades instead of springs |
| `hoverExpand` / `hoverDelay` | `false` / `380` | Reserved; the bar popup opens on click |
| `collapseDelay` | `650` | Reserved |
| `appearance` / `color` / `lightColor` | `"dark"` / `"#000000"` / `"#ffffff"` | Overlay palette; the bar widget follows the Omarchy theme instead |
| `expandedWidth` / `compactHeight` / `topOffset` | `500` / `"auto"` / `"auto"` | Overlay geometry; the bar widget uses its bar's size |
| `glass` / `glassOpacity` / `glassOpacityLight` | `false` / `0.56` / `0.26` | Ignored by the bar widget |
| `screen` / `miniIslands` / `hideOnFullscreen` | `""` / `true` / `true` | Overlay-only; ignored by the bar widget |
| `autoExpandPermission` | `true` | Open the popup page on an agent permission request |
| `shortcuts` | `[]` | Home launch shortcuts, same format as upstream |
| `agent` | `""` | Agent style; empty follows `omarchy default agent` |
| `agentQuietSeconds` | `180` | Busy turn with no sign of life for this long shows as quiet |

## Upstream

- Original project: <https://github.com/ofa14-prog/omarchy-dynamic-island>
- Fork: <https://github.com/BirendraKSharma/omarchy-dynamic-island>

## Credits and license

MIT — see [LICENSE](LICENSE). Original work copyright (c) 2026 Ömer Faruk Altıntaş; bar-widget
adaptation and idle pill options in this fork. Calendar task store/model helpers and Japan/Nepal
holiday data are vendored from [Cronos-Calendar](https://github.com/angelherman0130-cell/omarchy-cronos-calendar),
MIT — see [LICENSE-Cronos-Calendar](LICENSE-Cronos-Calendar). Weather helpers, seasonal calendar and
JMA warning client are vendored from [Weather Station · Japan](https://github.com/HakataMike/omarchy-weather-japan)
(MIT, © 2026 HakataMike) — see [LICENSE-Weather-Japan](LICENSE-Weather-Japan). Weather data is
provided by [Open-Meteo](https://open-meteo.com), [wttr.in](https://wttr.in) and the
[Japan Meteorological Agency](https://www.jma.go.jp/bosai/warning/).
