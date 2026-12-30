import QtQuick
import Quickshell
import Quickshell.Io
import "../components"
import "../components/WeatherModel.js" as Model
import "../components/Japan.js" as Japan

// Weather: live conditions and forecast for the configured Omarchy weather
// location. Data comes from the same public sources as the Weather Station
// plugin: Open-Meteo (current, hourly, daily), wttr.in (location/fallback) and
// JMA (warnings and advisories). Weather strings can be switched between
// Japanese and English right on the page; the island's own UI strings use I18n.
Page {
  id: page

  property var island

  readonly property string settingsDir: island.home + "/.local/state/omarchy/settings"
  readonly property string weatherFile: settingsDir + "/weather.json"
  readonly property string prefsFile: settingsDir + "/hakatamike-weather.json"

  property var locationState: ({ name: "", latitude: null, longitude: null })
  property var report: null                 // wttr.in j1 (fallback + area)
  property var dailyReport: null            // Open-Meteo forecast
  property double updatedAt: 0
  property double clockNow: Date.now()
  property double lastForecastAttempt: 0
  property double lastWarningAttempt: 0
  property int forecastAttempts: 0
  property int dailyAttempts: 0
  property var warningReport: null
  property bool warningFailed: false
  property string weatherLang: "en"
  property bool weatherAnimationsPref: true

  readonly property bool hasCoordinates: {
    var lat = parseFloat(String(locationState.latitude))
    var lon = parseFloat(String(locationState.longitude))
    return !isNaN(lat) && !isNaN(lon)
  }
  readonly property string locationQuery: Model.wttrLocationQuery(locationState.name, locationState.latitude, locationState.longitude)
  readonly property var areaInfo: report && report.nearest_area && report.nearest_area[0] ? report.nearest_area[0] : null
  readonly property var current: {
    var om = Model.openMeteoCurrentCondition(dailyReport)
    if (om) return om
    if (report && report.current_condition && report.current_condition[0]) return report.current_condition[0]
    return null
  }
  readonly property string todayLocal: Model.localDate(dailyReport || { utc_offset_seconds: 9 * 3600 }, clockNow)
  readonly property var hours: Model.hourlyRows(dailyReport, clockNow, false)
  readonly property var outlookDays: Model.outlookDays(report, dailyReport, todayLocal)

  readonly property real colWidth: Math.max(1, width - 8)
  readonly property real hourColW: colWidth / 12

  // Padded hourly list so the chart always has twelve columns, even while
  // loading or when an hour is missing.
  readonly property var hourlyView: {
    var out = []
    var list = hours || []
    for (var i = 0; i < 12; i++) {
      out.push(list[i] ? list[i] : { time: "", temp: null, rain: null })
    }
    return out
  }

  // Six-day strip, fixed to six slots.
  readonly property var outlookView: {
    var out = []
    var list = outlookDays || []
    for (var i = 0; i < list.length && i < 6; i++) out.push(list[i])
    return out
  }

  // ---- hero fields
  readonly property string reportLocation: {
    var n = String(locationState.name || "").trim()
    if (!n && areaInfo && areaInfo.areaName && areaInfo.areaName[0]) n = String(areaInfo.areaName[0].value || "")
    if (!n && report && report.nearest_area && report.nearest_area[0] && report.nearest_area[0].areaName && report.nearest_area[0].areaName[0])
      n = String(report.nearest_area[0].areaName[0].value || "")
    if (!n) return ""
    return n.charAt(0).toUpperCase() + n.slice(1)
  }
  readonly property string seasonText: {
    var s = Japan.season(clockNow)
    return s.termJa + " " + s.termEn
  }
  readonly property string headerTitle: reportLocation !== "" ? reportLocation + " · " + seasonText : seasonText

  function titleCase(text) {
    var s = String(text || "")
    if (s === "" || page.weatherLang === "ja") return s
    return s.charAt(0).toUpperCase() + s.slice(1).toLowerCase()
  }

  readonly property string tempText: {
    if (!current) return "—"
    var t = Math.round(Number(current.temp_C))
    return isNaN(t) ? "—" : t + "°"
  }
  readonly property string conditionText: {
    if (!current) return page.weatherLang === "ja" ? "天気を取得中…" : I18n.t("Hava durumu bekleniyor…")
    return page.titleCase(Model.conditionName(current, page.weatherLang))
  }
  readonly property string feelsText: {
    if (!current) return ""
    var f = Math.round(Number(current.FeelsLikeC))
    if (isNaN(f)) return ""
    return page.weatherLang === "ja" ? ("体感 " + f + "°C") : I18n.t("Hissedilen %1°C").arg(f)
  }
  readonly property real windDegrees: {
    if (dailyReport && dailyReport.current && dailyReport.current.wind_direction_10m !== undefined && dailyReport.current.wind_direction_10m !== null)
      return Number(dailyReport.current.wind_direction_10m)
    var w = report && report.current_condition && report.current_condition[0]
    var d = w ? parseFloat(w.winddirDegree) : NaN
    return isNaN(d) ? NaN : d
  }
  readonly property string windText: {
    if (!current) return ""
    var kmh = Math.round(Number(current.windspeedKmph))
    if (isNaN(kmh)) return ""
    var dir = Model.compass(windDegrees, page.weatherLang === "ja" ? "ja" : "en")
    if (page.weatherLang === "ja") return "風 " + dir + " " + kmh + " km/h"
    return I18n.t("Rüzgar %1 %2 km/h").arg(dir).arg(kmh)
  }
  readonly property string humidityText: {
    if (!current || current.humidity === undefined || current.humidity === null || current.humidity === "") return ""
    if (page.weatherLang === "ja") return "湿度 " + current.humidity + "%"
    return I18n.t("Nem %1%").arg(current.humidity)
  }

  // ---- daily statistics
  function dailyValue(key) {
    var d = page.dailyReport && page.dailyReport.daily
    if (!d || !d.time) return null
    var i = d.time.indexOf(page.todayLocal)
    if (i < 0) i = 0
    if (d[key] === undefined || i >= d[key].length) return null
    var v = d[key][i]
    return v === undefined || v === null || v === "" ? null : v
  }
  readonly property string sunriseText: {
    var v = dailyValue("sunrise")
    return v ? String(v).slice(11, 16) : "—"
  }
  readonly property string sunsetText: {
    var v = dailyValue("sunset")
    return v ? String(v).slice(11, 16) : "—"
  }
  readonly property string uvText: {
    var v = dailyValue("uv_index_max")
    return v === null ? "—" : Number(v).toFixed(1)
  }
  readonly property string precipText: {
    var v = dailyValue("precipitation_probability_max")
    return v === null ? "—" : Math.round(Number(v)) + "%"
  }

  function statLabel(key) {
    var ja = page.weatherLang === "ja"
    if (key === "sunrise") return ja ? "日の出" : I18n.t("Gün doğumu")
    if (key === "sunset") return ja ? "日の入り" : I18n.t("Gün batımı")
    if (key === "uv") return ja ? "UV最大" : I18n.t("UV maks")
    return ja ? "降水確率" : I18n.t("Yağış")
  }
  readonly property var statsModel: [
    { key: "sunrise", label: page.statLabel("sunrise"), value: page.sunriseText },
    { key: "sunset", label: page.statLabel("sunset"), value: page.sunsetText },
    { key: "uv", label: page.statLabel("uv"), value: page.uvText },
    { key: "precip", label: page.statLabel("precip"), value: page.precipText }
  ]

  // ---- next 6 h precipitation outlook, computed from the real hourly data
  readonly property var rainOutlook: {
    var r = page.dailyReport
    if (!r || !r.hourly || !r.hourly.time) return null
    var offset = Number(r.utc_offset_seconds || 0) * 1000
    var hour = Math.floor((page.clockNow + offset) / 3600000) * 3600000
    var rows = []
    for (var i = 0; i < 6; i++) {
      var stamp = new Date(hour + i * 3600000).toISOString().slice(0, 16)
      var idx = r.hourly.time.indexOf(stamp)
      var rain = idx < 0 ? null : Model.numberOrNull(r.hourly.precipitation_probability && r.hourly.precipitation_probability[idx])
      if (rain === null) return null
      rows.push({ time: stamp.slice(11, 16), rain: Math.round(Math.max(0, Math.min(100, rain))) })
    }
    var values = rows.map(function(row) { return row.rain })
    var min = Math.min.apply(null, values)
    var max = Math.max.apply(null, values)
    var best = -1
    var score = Infinity
    for (var j = 1; j < 5; j++) {
      var peak = Math.max(rows[j].rain, rows[j + 1].rain)
      var sum = rows[j].rain + rows[j + 1].rain
      if (peak <= 30 && sum < score) { best = j; score = sum }
    }
    var window = ""
    if (best >= 0) {
      var end = new Date(hour + (best + 2) * 3600000).toISOString().slice(11, 16)
      window = rows[best].time + "–" + end
    }
    return { min: min, max: max, window: window, rows: rows }
  }
  readonly property string rainSummaryText: {
    var ja = page.weatherLang === "ja"
    if (!dailyReport || !dailyReport.hourly) return ja ? "1時間ごとの降水予報を待っています…" : I18n.t("Saatlik yağış tahmini bekleniyor…")
    var o = page.rainOutlook
    if (!o) return ja ? "1時間ごとの降水予報が不完全です。" : I18n.t("Saatlik yağış tahmini eksik.")
    if (o.max === 0) return ja ? "今後6時間は雨・雪の予報はありません。" : I18n.t("Önümüzdeki 6 saatte yağmur/kar yok.")
    var text = ja
      ? "今後6時間の雨・雪 " + o.min + "〜" + o.max + "%"
      : I18n.t("Önümüzdeki 6 saatte yağmur/kar %1–%2.").arg(o.min).arg(o.max)
    if (o.max > 20 && o.window !== "") text += " " + (ja ? "雨が少なめの時間帯: " + o.window + "。" : I18n.t("Daha düşük olasılık: %1.").arg(o.window))
    return text
  }

  // ---- JMA warnings for the configured point (Japan only)
  readonly property var jmaPoint: {
    var lat = parseFloat(String(locationState.latitude))
    var lon = parseFloat(String(locationState.longitude))
    if ((isNaN(lat) || isNaN(lon)) && areaInfo) {
      lat = parseFloat(String(areaInfo.latitude || ""))
      lon = parseFloat(String(areaInfo.longitude || ""))
    }
    return isNaN(lat) || isNaN(lon) ? null : { latitude: lat, longitude: lon }
  }
  readonly property bool jmaCovered: !!jmaPoint && Model.inJapan(jmaPoint.latitude, jmaPoint.longitude)
  readonly property string jmaKey: jmaPoint ? jmaPoint.latitude.toFixed(4) + "," + jmaPoint.longitude.toFixed(4) : ""
  readonly property string jmaHelper: decodeURIComponent(Qt.resolvedUrl("../components/weather_jma.py").toString().replace("file://", ""))
  readonly property int warningLevel: jmaCovered ? Model.maxWarningLevel(warningReport) : 0
  readonly property color warningColor: warningLevel >= 30 ? Theme.red : warningLevel >= 20 ? Theme.yellow : Theme.secondary
  readonly property string warningSummaryText: {
    var ja = page.weatherLang === "ja"
    if (!jmaCovered) return ja ? "JMA の対象外" : I18n.t("JMA kapsamı dışında")
    if (warningFailed) return ja ? "警報・注意報を取得できません" : I18n.t("Uyarılar alınamadı")
    if (!warningReport) return ja ? "警報・注意報を確認中…" : I18n.t("Uyarılar yükleniyor…")
    var items = warningReport.items || []
    if (!items.length) return ja ? "警報・注意報はありません" : I18n.t("Uyarı veya tavsiye yok")
    var labels = []
    for (var i = 0; i < items.length; i++) labels.push(Model.warningLabel(items[i], page.weatherLang))
    return labels.join(ja ? "、" : ", ")
  }

  // ---- six-day labels
  function dayTitle(day) {
    if (!day) return ""
    if (day.isToday) return page.weatherLang === "ja" ? "今日" : I18n.t("Bugün")
    var d = new Date(day.date + "T12:00:00")
    if (isNaN(d.getTime())) return ""
    if (page.weatherLang === "ja") return ["日", "月", "火", "水", "木", "金", "土"][d.getDay()] + "曜"
    return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d.getDay()]
  }
  function shortCondition(code) {
    var c = parseInt(String(code), 10)
    var ja = page.weatherLang === "ja"
    if (isNaN(c)) return "—"
    if (ja) {
      if (c === 0) return "晴れ"
      if (c <= 2) return "晴れ時々曇り"
      if (c === 3) return "曇り"
      if (c === 45 || c === 48) return "霧"
      if (c >= 51 && c <= 57) return "霧雨"
      if (c >= 61 && c <= 67) return "雨"
      if (c >= 71 && c <= 77) return "雪"
      if (c >= 80 && c <= 82) return "にわか雨"
      if (c === 85 || c === 86) return "雪"
      if (c >= 95) return "雷雨"
      return "—"
    }
    if (c === 0) return "Clear"
    if (c <= 2) return "Partly cloudy"
    if (c === 3) return "Cloudy"
    if (c === 45 || c === 48) return "Fog"
    if (c >= 51 && c <= 57) return "Drizzle"
    if (c >= 61 && c <= 67) return "Rain"
    if (c >= 71 && c <= 77) return "Snow"
    if (c >= 80 && c <= 82) return "Showers"
    if (c === 85 || c === 86) return "Snow"
    if (c >= 95) return "Thunder"
    return "—"
  }
  function dayRange(day) {
    if (!day) return "—"
    var high = Model.bareTempForDay(day, "max", false)
    var low = Model.bareTempForDay(day, "min", false)
    if (high === "" && low === "") return "—"
    return (high || "—") + "  " + (low || "—")
  }
  function dayRain(day) {
    if (!day || day.rain === null || day.rain === undefined) return "—"
    return Math.round(Number(day.rain)) + "%"
  }

  readonly property string updatedLabel: {
    if (!updatedAt) return page.weatherLang === "ja" ? "天気を取得中…" : I18n.t("Hava durumu bekleniyor…")
    var time = Qt.formatTime(new Date(updatedAt), "HH:mm")
    return page.weatherLang === "ja" ? "更新 " + time : I18n.t("Güncellendi %1").arg(time)
  }
  readonly property string timezoneLabel: {
    if (jmaCovered) return "JST"
    var abbr = dailyReport && dailyReport.timezone_abbreviation ? String(dailyReport.timezone_abbreviation) : ""
    return abbr || I18n.t("yerel saat")
  }
  readonly property string sourceLabel: jmaCovered
    ? "Open-Meteo / wttr.in · JMA · " + timezoneLabel
    : "Open-Meteo / wttr.in · " + timezoneLabel
  readonly property color chartColor: Theme.sky

  // ---- fetching
  function refreshIfStale(force) {
    var now = Date.now()
    if (!force && now - page.lastForecastAttempt < 120000 && (page.report || page.dailyReport)) return
    page.refresh()
  }
  function refresh() {
    page.lastForecastAttempt = Date.now()
    page.forecastAttempts = 0
    page.dailyAttempts = 0
    if (!forecastProc.running) forecastProc.running = true
    page.refreshDailyForecast(null)
    page.refreshWarnings(true)
  }
  function refreshDailyForecast(sourceReport) {
    if (dailyProc.running) return
    var lat = parseFloat(String(page.locationState.latitude))
    var lon = parseFloat(String(page.locationState.longitude))
    if (isNaN(lat) || isNaN(lon)) {
      var area = sourceReport && sourceReport.nearest_area && sourceReport.nearest_area[0] ? sourceReport.nearest_area[0] : page.areaInfo
      if (!area) return
      lat = parseFloat(String(area.latitude || ""))
      lon = parseFloat(String(area.longitude || ""))
    }
    if (isNaN(lat) || isNaN(lon)) return
    var url = "https://api.open-meteo.com/v1/forecast"
      + "?latitude=" + encodeURIComponent(String(lat))
      + "&longitude=" + encodeURIComponent(String(lon))
      + "&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_probability_max,precipitation_sum,rain_sum,showers_sum,snowfall_sum,precipitation_hours,wind_speed_10m_max,wind_gusts_10m_max,wind_direction_10m_dominant"
      + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,wind_direction_10m,wind_gusts_10m,precipitation,weather_code,is_day"
      + "&hourly=temperature_2m,precipitation_probability,weather_code,is_day,wind_speed_10m,wind_direction_10m,wind_gusts_10m"
      + "&forecast_days=6"
      + "&timezone=auto"
    dailyProc.command = Model.curlCommand(12, url)
    dailyProc.running = true
  }
  function refreshWarnings(force) {
    if (!page.jmaCovered || !page.jmaPoint) return
    var now = Date.now()
    if (!force && now - page.lastWarningAttempt < 300000 && page.warningReport) return
    if (warningProc.running) return
    page.lastWarningAttempt = now
    warningProc.command = ["python3", page.jmaHelper, "warnings", String(page.jmaPoint.latitude), String(page.jmaPoint.longitude)]
    warningProc.running = true
  }

  function openJma() {
    Quickshell.execDetached(["xdg-open", "https://www.jma.go.jp/bosai/warning/"])
  }
  function setWeatherLang(code) {
    if (code !== "ja" && code !== "en") return
    page.weatherLang = code
    page.savePreferences()
  }
  function savePreferences() {
    weatherPrefsFile.setText(JSON.stringify({ language: page.weatherLang, animations: page.weatherAnimationsPref }, null, 2) + "\n")
  }
  function fileText(file) {
    try {
      if (typeof file.text === "function") return String(file.text())
      if (typeof file.text === "string") return file.text
    } catch (e) {}
    return ""
  }
  function applyPreferences(raw) {
    try {
      var prefs = JSON.parse(String(raw || "{}"))
      if (prefs && (prefs.language === "ja" || prefs.language === "en")) page.weatherLang = prefs.language
      if (prefs && typeof prefs.animations === "boolean") page.weatherAnimationsPref = prefs.animations
    } catch (e) {}
  }

  FileView {
    id: locationFile
    path: page.weatherFile
    watchChanges: true
    printErrors: false
    onLoaded: page.locationState = Model.parseLocationFile(page.fileText(locationFile))
    onLoadFailed: page.locationState = Model.parseLocationFile("")
    onFileChanged: reload()
  }
  FileView {
    id: weatherPrefsFile
    path: page.prefsFile
    watchChanges: true
    printErrors: false
    onLoaded: page.applyPreferences(page.fileText(weatherPrefsFile))
    onFileChanged: reload()
  }

  Process {
    id: forecastProc
    command: Model.curlCommand(10, "https://wttr.in/" + page.locationQuery + "?format=j1")
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        var ok = false
        if (raw !== "") {
          try {
            var parsed = JSON.parse(raw)
            if (parsed && parsed.current_condition) {
              page.report = parsed
              if (!page.dailyReport) page.updatedAt = Date.now()
              ok = true
              if (!page.hasCoordinates) page.refreshDailyForecast(parsed)
              if (page.lastWarningAttempt === 0) page.refreshWarnings(true)
            }
          } catch (e) {}
        }
        if (!ok && !page.report && page.forecastAttempts < 2) {
          page.forecastAttempts++
          forecastRetry.restart()
        }
      }
    }
  }
  Timer {
    id: forecastRetry
    interval: 2500
    onTriggered: if (!forecastProc.running) forecastProc.running = true
  }

  Process {
    id: dailyProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "").trim()
        var ok = false
        if (raw !== "") {
          try {
            var parsed = JSON.parse(raw)
            if (parsed && parsed.daily && parsed.hourly && Model.openMeteoCurrentCondition(parsed)) {
              page.dailyReport = parsed
              page.updatedAt = Date.now()
              page.clockNow = Date.now()
              ok = true
            }
          } catch (e) {}
        }
        if (!ok && !page.dailyReport && page.dailyAttempts < 2) {
          page.dailyAttempts++
          dailyRetry.restart()
        }
      }
    }
  }
  Timer {
    id: dailyRetry
    interval: 2500
    onTriggered: page.refreshDailyForecast(null)
  }

  Process {
    id: warningProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var parsed = JSON.parse(String(text || ""))
          if (parsed && parsed.items) {
            page.warningReport = parsed
            page.warningFailed = false
          } else if (parsed && parsed.outside) {
            page.warningReport = null
            page.warningFailed = false
          } else {
            page.warningFailed = true
          }
        } catch (e) {
          page.warningFailed = true
        }
      }
    }
  }

  Timer {
    id: minuteTick
    interval: 60000
    repeat: true
    running: page.shown
    triggeredOnStart: true
    onTriggered: page.clockNow = Date.now()
  }
  Timer {
    id: refreshTimer
    interval: 15 * 60 * 1000
    repeat: true
    running: true
    onTriggered: if (page.shown) page.refresh()
  }

  onLocationQueryChanged: {
    // A different place means the previous report no longer belongs here.
    forecastProc.running = false
    dailyProc.running = false
    page.report = null
    page.dailyReport = null
    page.updatedAt = 0
    page.warningReport = null
    page.warningFailed = false
    page.lastWarningAttempt = 0
    page.forecastAttempts = 0
    page.dailyAttempts = 0
    Qt.callLater(function() { page.refresh() })
  }
  onJmaKeyChanged: {
    page.warningReport = null
    page.warningFailed = false
    page.lastWarningAttempt = 0
    Qt.callLater(function() { page.refreshWarnings(true) })
  }
  onShownChanged: {
    if (!shown) return
    page.clockNow = Date.now()
    page.refreshIfStale(false)
    page.refreshWarnings(false)
  }
  Component.onCompleted: Qt.callLater(function() {
    page.clockNow = Date.now()
    page.refreshIfStale(true)
  })

  implicitHeight: col.implicitHeight + 12

  onHourlyViewChanged: tempCanvas.requestPaint()

  Column {
    id: col
    x: 4
    y: 4
    width: parent.width - 8
    spacing: 12

    // ---- header: place + season, and the 日本語 / English switch
    Item {
      width: parent.width
      height: 20

      Label {
        id: headerLabel
        anchors.left: parent.left
        anchors.right: langSwitch.left
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        text: page.headerTitle
        font.pixelSize: 13
        color: Theme.secondary
      }

      Row {
        id: langSwitch
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 14

        Item {
          width: jaLabel.implicitWidth
          height: 20
          Label {
            id: jaLabel
            anchors.centerIn: parent
            text: "日本語"
            font.pixelSize: 13
            strong: page.weatherLang === "ja"
            color: page.weatherLang === "ja" ? Theme.fg : Theme.secondary
          }
          MouseArea {
            anchors.fill: parent
            anchors.margins: -4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: page.setWeatherLang("ja")
          }
          Accessible.role: Accessible.Button
          Accessible.name: "日本語"
          Accessible.onPressAction: page.setWeatherLang("ja")
        }
        Item {
          width: enLabel.implicitWidth
          height: 20
          Label {
            id: enLabel
            anchors.centerIn: parent
            text: "English"
            font.pixelSize: 13
            strong: page.weatherLang === "en"
            color: page.weatherLang === "en" ? Theme.fg : Theme.secondary
          }
          MouseArea {
            anchors.fill: parent
            anchors.margins: -4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: page.setWeatherLang("en")
          }
          Accessible.role: Accessible.Button
          Accessible.name: "English"
          Accessible.onPressAction: page.setWeatherLang("en")
        }
      }
    }

    // ---- hero: big temperature, condition and feels; wind and humidity
    Item {
      width: parent.width
      height: 76

      Label {
        id: tempBig
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        text: page.tempText
        font.family: Theme.font
        font.pixelSize: 64
        font.weight: Font.Medium
        tabular: true
        color: Theme.fg
      }

      Column {
        anchors.left: tempBig.right
        anchors.leftMargin: 22
        anchors.right: heroRight.left
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 7

        Label {
          width: parent.width
          text: page.conditionText
          font.pixelSize: 16
          color: Theme.fg
        }
        Label {
          width: parent.width
          visible: text !== ""
          text: page.feelsText
          font.pixelSize: 14
          color: Theme.secondary
        }
      }

      Column {
        id: heroRight
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Label {
          anchors.right: parent.right
          text: page.windText
          font.pixelSize: 14
          tabular: true
          color: Theme.secondary
        }
        Label {
          anchors.right: parent.right
          text: page.humidityText
          font.pixelSize: 14
          tabular: true
          color: Theme.secondary
        }
      }
    }

    // ---- rain outlook and JMA warnings
    Rectangle {
      width: parent.width
      height: summaryCol.implicitHeight + 22
      radius: 16
      color: Theme.fill

      Column {
        id: summaryCol
        x: 14
        y: 11
        width: parent.width - 28
        spacing: 6

        Label {
          width: parent.width
          text: page.rainSummaryText
          font.pixelSize: 13
          color: Theme.fg
          wrapMode: Text.Wrap
          maximumLineCount: 2
        }
        Item {
          width: parent.width
          height: 18

          TextMetrics { id: jmaMetrics; font.family: Theme.font; font.pixelSize: 13; text: " · JMA ↗" }
          Label {
            id: warningLabel
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, parent.width - (page.jmaCovered ? jmaMetrics.advanceWidth : 0)))
            text: page.warningSummaryText
            font.pixelSize: 13
            color: page.warningColor
          }
          Label {
            id: jmaLink
            anchors.left: warningLabel.right
            anchors.verticalCenter: parent.verticalCenter
            visible: page.jmaCovered
            text: " · JMA ↗"
            font.pixelSize: 13
            color: jmaMouse.containsMouse ? Theme.fg : Theme.blue
          }
          MouseArea {
            id: jmaMouse
            anchors.left: jmaLink.left
            anchors.verticalCenter: parent.verticalCenter
            width: jmaLink.implicitWidth
            height: parent.height
            enabled: page.jmaCovered
            hoverEnabled: true
            cursorShape: page.jmaCovered ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: page.openJma()
          }
          Accessible.role: Accessible.Button
          Accessible.name: "JMA"
          Accessible.onPressAction: page.openJma()
          Accessible.ignored: !page.jmaCovered
        }
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Theme.hairline
    }

    // ---- next 12 hours: temperatures, trend line and rain chance bars
    Item {
      width: parent.width
      height: hoursCol.implicitHeight

      Column {
        id: hoursCol
        width: parent.width
        spacing: 0

        Item {
          width: parent.width
          height: 22
          Label {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: page.weatherLang === "ja" ? "次の12時間" : I18n.t("Sonraki 12 saat")
            font.pixelSize: 13
            color: Theme.secondary
          }
          Label {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: "°C / %"
            font.pixelSize: 12
            color: Theme.secondary
          }
        }

        Item {
          width: parent.width
          height: 22
          Row {
            id: tempRow
            width: parent.width
            Repeater {
              model: page.hourlyView
              delegate: Item {
                required property var modelData
                width: page.hourColW
                height: 22
                Label {
                  anchors.centerIn: parent
                  text: modelData.temp !== null && modelData.temp !== undefined ? modelData.temp + "°" : "—"
                  font.pixelSize: 13
                  strong: true
                  tabular: true
                  color: Theme.fg
                }
              }
            }
          }
        }

        Canvas {
          id: tempCanvas
          width: hoursCol.width
          height: 44
          onWidthChanged: requestPaint()
          Component.onCompleted: requestPaint()
          onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            var list = page.hourlyView
            var points = []
            for (var i = 0; i < list.length; i++) {
              var h = list[i]
              if (!h || h.temp === null || h.temp === undefined) continue
              var t = Number(h.temp)
              if (isNaN(t)) continue
              points.push({ index: i, temp: t })
            }
            if (points.length < 2) return
            var minT = points[0].temp, maxT = points[0].temp
            for (var k = 1; k < points.length; k++) {
              minT = Math.min(minT, points[k].temp)
              maxT = Math.max(maxT, points[k].temp)
            }
            if (minT === maxT) { minT -= 1; maxT += 1 }
            var pad = 6
            ctx.strokeStyle = page.chartColor
            ctx.lineWidth = 1.6
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            ctx.beginPath()
            for (var j = 0; j < points.length; j++) {
              var x = page.hourColW * (points[j].index + 0.5)
              var y = pad + (1 - (points[j].temp - minT) / (maxT - minT)) * (height - pad * 2)
              if (j === 0) ctx.moveTo(x, y)
              else ctx.lineTo(x, y)
            }
            ctx.stroke()
          }
        }

        Item {
          width: parent.width
          height: 38
          Row {
            id: barRow
            width: parent.width
            height: 38
            Repeater {
              model: page.hourlyView
              delegate: Item {
                required property var modelData
                width: page.hourColW
                height: 38
                Rectangle {
                  anchors.horizontalCenter: parent.horizontalCenter
                  anchors.bottom: parent.bottom
                  width: Math.min(22, Math.max(8, page.hourColW - 16))
                  height: modelData.rain === null || modelData.rain === undefined ? 0
                    : Number(modelData.rain) <= 0 ? 2
                    : Math.max(3, Math.round(Number(modelData.rain) / 100 * 34))
                  radius: 1
                  color: page.chartColor
                  opacity: (modelData.rain || 0) > 0 ? 0.75 : 0.3
                }
              }
            }
          }
        }

        Item {
          width: parent.width
          height: 17
          Row {
            id: rainRow
            width: parent.width
            Repeater {
              model: page.hourlyView
              delegate: Item {
                required property var modelData
                width: page.hourColW
                height: 17
                Label {
                  anchors.centerIn: parent
                  text: modelData.rain !== null && modelData.rain !== undefined ? modelData.rain + "%" : "—"
                  font.pixelSize: 11
                  tabular: true
                  color: (modelData.rain || 0) >= 20 ? Theme.blue : Theme.secondary
                }
              }
            }
          }
        }

        Item {
          width: parent.width
          height: 17
          Row {
            id: timeRow
            width: parent.width
            Repeater {
              model: page.hourlyView
              delegate: Item {
                required property var modelData
                required property int index
                width: page.hourColW
                height: 17
                Label {
                  anchors.centerIn: parent
                  text: index % 2 === 0 ? modelData.time : ""
                  font.pixelSize: 11
                  tabular: true
                  color: Theme.secondary
                }
              }
            }
          }
        }
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Theme.hairline
    }

    // ---- sunrise, sunset, UV and precipitation
    Item {
      width: parent.width
      height: 54
      Row {
        id: statsRow
        width: parent.width
        Repeater {
          model: page.statsModel
          delegate: Item {
            required property var modelData
            width: statsRow.width / 4
            height: 54
            Column {
              width: parent.width
              anchors.centerIn: parent
              spacing: 6
              Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: modelData.label
                font.pixelSize: 12
                color: Theme.secondary
              }
              Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: modelData.value
                font.pixelSize: 22
                tabular: true
                color: Theme.fg
              }
            }
          }
        }
      }
    }

    Rectangle {
      width: parent.width
      height: 1
      color: Theme.hairline
    }

    // ---- six-day outlook
    Item {
      width: parent.width
      height: 90
      Row {
        id: forecastRow
        width: parent.width
        spacing: 4
        Repeater {
          model: page.outlookView
          delegate: Rectangle {
            required property var modelData
            required property int index
            width: (forecastRow.width - forecastRow.spacing * 5) / 6
            height: 90
            radius: 14
            color: modelData.isToday ? Theme.fill : "transparent"

            Column {
              anchors.centerIn: parent
              spacing: 4

              Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.dayTitle(modelData)
                font.pixelSize: 13
                strong: true
                color: Theme.fg
              }
              Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.shortCondition(modelData.openMeteoWeatherCode)
                font.pixelSize: 11
                color: Theme.secondary
              }
              Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.dayRange(modelData)
                font.pixelSize: 12
                tabular: true
                color: Theme.fg
              }
              Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.dayRain(modelData)
                font.pixelSize: 11
                tabular: true
                color: Theme.blue
              }
            }
            Accessible.role: Accessible.ListItem
            Accessible.name: page.dayTitle(modelData) + ", " + page.shortCondition(modelData.openMeteoWeatherCode) + ", " + page.dayRange(modelData) + ", " + page.dayRain(modelData)
          }
        }
      }
    }

    // ---- sources and freshness
    Item {
      width: parent.width
      height: 15

      Label {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        text: page.sourceLabel
        font.pixelSize: 11
        color: Theme.secondary
      }
      Label {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: page.updatedLabel
        font.pixelSize: 11
        tabular: true
        color: Theme.secondary
      }
    }
  }
}
