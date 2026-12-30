import QtQuick
import Quickshell
import Quickshell.Io
import "WeatherModel.js" as Model

// Lightweight live weather for the compact pill and the expanded header.
// It reads the same weather.json location as the Weather page, resolves the
// place through Open-Meteo's geocoder (falling back to wttr.in), and keeps
// only what the status line needs: current temperature, weather glyph and
// this hour's rain chance. The full forecast lives in pages/WeatherPage.qml.
Item {
  id: feed

  visible: false
  width: 0
  height: 0

  readonly property string settingsDir: (Quickshell.env("HOME") || "") + "/.local/state/omarchy/settings"
  readonly property string weatherFile: settingsDir + "/weather.json"

  property var locationState: ({ name: "", latitude: null, longitude: null })
  property var dailyReport: null
  property var wttrReport: null
  property double updatedAt: 0
  property double clockNow: Date.now()
  property double lastAttempt: 0
  property int attempts: 0
  property bool geocodeRunning: false
  property bool forecastRunning: false
  property bool wttrRunning: false
  readonly property bool busy: geocodeRunning || forecastRunning || wttrRunning
  property bool locationLoaded: false
  property int generation: 0
  property int geocodeGen: 0
  property int forecastGen: 0
  property int wttrGen: 0
  property real pendingLat: NaN
  property real pendingLon: NaN

  readonly property var current: {
    var om = Model.openMeteoCurrentCondition(dailyReport)
    if (om) return om
    if (wttrReport && wttrReport.current_condition && wttrReport.current_condition[0])
      return wttrReport.current_condition[0]
    return null
  }
  readonly property string tempText: {
    if (!current) return ""
    var n = parseFloat(String(current.temp_C))
    return isNaN(n) ? "" : Math.round(n) + "°"
  }
  readonly property string iconGlyph: current ? Model.currentIcon(current, "") : ""
  readonly property real rainPercent: {
    var rows = Model.rainHours(dailyReport, clockNow)
    if (rows && rows[0] && rows[0].rain !== null && rows[0].rain !== undefined) return rows[0].rain
    // While Open-Meteo loads (or if it fails), use wttr.in's nearest 3-hour
    // slot in the desktop's local time; Open-Meteo corrects it with the
    // configured location's timezone.
    if (wttrReport && wttrReport.weather && wttrReport.weather[0] && wttrReport.weather[0].hourly) {
      var hour = new Date(clockNow).getHours()
      var key = String(Math.floor(hour / 3) * 3) + "00"
      var slots = wttrReport.weather[0].hourly
      for (var i = 0; i < slots.length; i++) {
        if (String(slots[i].time) !== key) continue
        var rain = parseFloat(String(slots[i].chanceofrain || ""))
        var snow = parseFloat(String(slots[i].chanceofsnow || ""))
        if (isNaN(rain)) rain = 0
        if (isNaN(snow)) snow = 0
        return Math.max(0, Math.min(100, Math.max(rain, snow)))
      }
    }
    return null
  }
  readonly property string rainText: rainPercent === null || rainPercent === undefined
    ? "" : Math.round(rainPercent) + "%"
  readonly property string rainGlyph: String.fromCharCode(0xe318)
  readonly property string inlineWeather: tempText === ""
    ? ""
    : iconGlyph + " " + tempText + (rainText !== "" ? "  " + rainGlyph + " " + rainText : "")
  readonly property bool ready: tempText !== ""

  function fileText(file) {
    try {
      if (typeof file.text === "function") return String(file.text())
      if (typeof file.text === "string") return file.text
    } catch (e) {}
    return ""
  }

  function refresh(force) {
    var now = Date.now()
    if (busy) return
    if (!force && now - lastAttempt < 60000) return
    lastAttempt = now
    attempts = 0
    resolve()
  }

  function resolve() {
    var lat = parseFloat(String(locationState.latitude))
    var lon = parseFloat(String(locationState.longitude))
    if (!isNaN(lat) && !isNaN(lon)) { fetchForecast(lat, lon); return }
    var name = String(locationState.name || "").trim()
    // Ask wttr.in and the Open-Meteo geocoder together: wttr gives a quick
    // provisional reading (temperature, glyph, rain chance), while the
    // geocoder unlocks the precise hourly Open-Meteo forecast.
    fetchWttr()
    if (name !== "") fetchGeocode(name)
  }

  function fetchGeocode(name) {
    geocodeRunning = true
    geocodeGen = generation
    geocodeProc.command = Model.curlCommand(10,
      "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(name) + "&count=1&language=en&format=json")
    geocodeProc.running = true
  }

  function fetchWttr() {
    wttrRunning = true
    wttrGen = generation
    var q = Model.wttrLocationQuery(locationState.name, locationState.latitude, locationState.longitude)
    wttrProc.command = Model.curlCommand(10, "https://wttr.in/" + q + "?format=j1")
    wttrProc.running = true
  }

  function fetchForecast(lat, lon) {
    if (forecastRunning) return
    forecastRunning = true
    forecastGen = generation
    pendingLat = lat
    pendingLon = lon
    var url = "https://api.open-meteo.com/v1/forecast"
      + "?latitude=" + encodeURIComponent(String(lat))
      + "&longitude=" + encodeURIComponent(String(lon))
      + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"
      + "&hourly=temperature_2m,precipitation_probability,weather_code,is_day"
      + "&forecast_days=2"
      + "&timezone=auto"
    forecastProc.command = Model.curlCommand(10, url)
    forecastProc.running = true
  }

  function applyLocation(raw) {
    var next = Model.parseLocationFile(raw)
    var first = !locationLoaded
    locationLoaded = true
    if (!first && next.name === locationState.name
        && next.latitude === locationState.latitude && next.longitude === locationState.longitude) return
    locationState = next
    generation++
    if (geocodeProc.running) geocodeProc.running = false
    if (forecastProc.running) forecastProc.running = false
    if (wttrProc.running) wttrProc.running = false
    geocodeRunning = false
    forecastRunning = false
    wttrRunning = false
    dailyReport = null
    wttrReport = null
    updatedAt = 0
    attempts = 0
    refresh(true)
  }

  FileView {
    id: weatherFile
    path: feed.weatherFile
    watchChanges: true
    printErrors: false
    onLoaded: feed.applyLocation(feed.fileText(weatherFile))
    onLoadFailed: feed.applyLocation("")
    onFileChanged: reload()
  }

  Process {
    id: geocodeProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (feed.geocodeGen !== feed.generation) return
        var lat = NaN
        var lon = NaN
        try {
          var parsed = JSON.parse(String(text || ""))
          var r = parsed && parsed.results && parsed.results[0]
          if (r) {
            lat = parseFloat(r.latitude)
            lon = parseFloat(r.longitude)
          }
        } catch (e) {}
        feed.geocodeRunning = false
        if (!isNaN(lat) && !isNaN(lon) && !feed.forecastRunning && !feed.dailyReport)
          feed.fetchForecast(lat, lon)
      }
    }
  }

  Process {
    id: forecastProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (feed.forecastGen !== feed.generation) return
        var raw = String(text || "").trim()
        var ok = false
        if (raw !== "") {
          try {
            var parsed = JSON.parse(raw)
            if (parsed && parsed.current && parsed.hourly && Model.openMeteoCurrentCondition(parsed)) {
              feed.dailyReport = parsed
              feed.clockNow = Date.now()
              feed.updatedAt = Date.now()
              feed.attempts = 0
              ok = true
            }
          } catch (e) {}
        }
        feed.forecastRunning = false
        if (!ok && feed.attempts < 2) {
          feed.attempts++
          forecastRetry.restart()
        }
      }
    }
  }
  Timer {
    id: forecastRetry
    interval: 3000
    onTriggered: feed.fetchForecast(feed.pendingLat, feed.pendingLon)
  }

  Process {
    id: wttrProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (feed.wttrGen !== feed.generation) return
        var raw = String(text || "").trim()
        var ok = false
        if (raw !== "") {
          try {
            var parsed = JSON.parse(raw)
            if (parsed && parsed.current_condition && parsed.current_condition[0]) {
              feed.wttrReport = parsed
              feed.clockNow = Date.now()
              if (!feed.dailyReport) feed.updatedAt = Date.now()
              ok = true
            }
          } catch (e) {}
        }
        feed.wttrRunning = false
        if (ok && !feed.dailyReport && !feed.forecastRunning) {
          var area = feed.wttrReport.nearest_area && feed.wttrReport.nearest_area[0]
          var lat = area ? parseFloat(String(area.latitude || "")) : NaN
          var lon = area ? parseFloat(String(area.longitude || "")) : NaN
          if (!isNaN(lat) && !isNaN(lon)) feed.fetchForecast(lat, lon)
        }
      }
    }
  }

  Timer {
    interval: 60000
    repeat: true
    running: true
    onTriggered: feed.clockNow = Date.now()
  }
  Timer {
    interval: 15 * 60 * 1000
    repeat: true
    running: true
    onTriggered: feed.refresh(false)
  }
  Timer {
    interval: 1800
    running: !feed.locationLoaded
    onTriggered: if (!feed.locationLoaded) feed.applyLocation("")
  }
}
