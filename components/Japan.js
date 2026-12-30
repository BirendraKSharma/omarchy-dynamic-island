// Japanese seasonal calendar and theming helpers.
//
// 二十四節気 (24 solar terms) and 七十二候 (72 micro-seasons) follow the sun's
// apparent ecliptic longitude: a term every 15°, a micro-season every 5°,
// starting from 立春 at 315°. The low-precision solar formula below is good to
// about 0.01°, i.e. transitions land within roughly a quarter hour.

var SEKKI = [
  ["立春", "りっしゅん", "Beginning of Spring"], ["雨水", "うすい", "Rain Water"], ["啓蟄", "けいちつ", "Awakening of Insects"],
  ["春分", "しゅんぶん", "Spring Equinox"], ["清明", "せいめい", "Pure Brightness"], ["穀雨", "こくう", "Grain Rain"],
  ["立夏", "りっか", "Beginning of Summer"], ["小満", "しょうまん", "Lesser Fullness"], ["芒種", "ぼうしゅ", "Grain in Ear"],
  ["夏至", "げし", "Summer Solstice"], ["小暑", "しょうしょ", "Lesser Heat"], ["大暑", "たいしょ", "Greater Heat"],
  ["立秋", "りっしゅう", "Beginning of Autumn"], ["処暑", "しょしょ", "End of Heat"], ["白露", "はくろ", "White Dew"],
  ["秋分", "しゅうぶん", "Autumn Equinox"], ["寒露", "かんろ", "Cold Dew"], ["霜降", "そうこう", "Frost Descent"],
  ["立冬", "りっとう", "Beginning of Winter"], ["小雪", "しょうせつ", "Lesser Snow"], ["大雪", "たいせつ", "Greater Snow"],
  ["冬至", "とうじ", "Winter Solstice"], ["小寒", "しょうかん", "Lesser Cold"], ["大寒", "だいかん", "Greater Cold"]
]

// 略本暦 names and readings, with short English renderings.
var KOU = [
  ["東風解凍", "はるかぜこおりをとく", "East wind melts the ice"],
  ["黄鶯睍睆", "うぐいすなく", "Bush warblers start singing"],
  ["魚上氷", "うおこおりをいずる", "Fish rise from the ice"],
  ["土脉潤起", "つちのしょううるおいおこる", "Rain moistens the soil"],
  ["霞始靆", "かすみはじめてたなびく", "Mist starts to linger"],
  ["草木萌動", "そうもくめばえいずる", "Grass sprouts, trees bud"],
  ["蟄虫啓戸", "すごもりむしとをひらく", "Hibernating insects surface"],
  ["桃始笑", "ももはじめてさく", "First peach blossoms"],
  ["菜虫化蝶", "なむしちょうとなる", "Caterpillars become butterflies"],
  ["雀始巣", "すずめはじめてすくう", "Sparrows start to nest"],
  ["桜始開", "さくらはじめてひらく", "First cherry blossoms"],
  ["雷乃発声", "かみなりすなわちこえをはっす", "Distant thunder"],
  ["玄鳥至", "つばめきたる", "Swallows return"],
  ["鴻雁北", "こうがんきたへかえる", "Wild geese fly north"],
  ["虹始見", "にじはじめてあらわる", "First rainbows"],
  ["葭始生", "あしはじめてしょうず", "First reeds sprout"],
  ["霜止出苗", "しもやんでなえいづる", "Last frost, rice seedlings grow"],
  ["牡丹華", "ぼたんはなさく", "Peonies bloom"],
  ["蛙始鳴", "かわずはじめてなく", "Frogs start singing"],
  ["蚯蚓出", "みみずいづる", "Worms surface"],
  ["竹笋生", "たけのこしょうず", "Bamboo shoots sprout"],
  ["蚕起食桑", "かいこおきてくわをはむ", "Silkworms feast on mulberry"],
  ["紅花栄", "べにばなさかう", "Safflowers bloom"],
  ["麦秋至", "むぎのときいたる", "Wheat ripens"],
  ["螳螂生", "かまきりしょうず", "Praying mantises hatch"],
  ["腐草為蛍", "くされたるくさほたるとなる", "Fireflies rise from the grass"],
  ["梅子黄", "うめのみきばむ", "Plums turn yellow"],
  ["乃東枯", "なつかれくさかるる", "Self-heal withers"],
  ["菖蒲華", "あやめはなさく", "Irises bloom"],
  ["半夏生", "はんげしょうず", "Crow-dipper sprouts"],
  ["温風至", "あつかぜいたる", "Warm winds blow"],
  ["蓮始開", "はすはじめてひらく", "First lotus blossoms"],
  ["鷹乃学習", "たかすなわちわざをなす", "Young hawks learn to fly"],
  ["桐始結花", "きりはじめてはなをむすぶ", "Paulownia trees bear seeds"],
  ["土潤溽暑", "つちうるおうてむしあつし", "Damp earth, humid air"],
  ["大雨時行", "たいうときどきにふる", "Great rains sometimes fall"],
  ["涼風至", "すづかぜいたる", "Cool winds blow"],
  ["寒蝉鳴", "ひぐらしなく", "Evening cicadas sing"],
  ["蒙霧升降", "ふかききりまとう", "Thick fog descends"],
  ["綿柎開", "わたのはなしべひらく", "Cotton bolls open"],
  ["天地始粛", "てんちはじめてさむし", "The heat starts to die down"],
  ["禾乃登", "こくものすなわちみのる", "Rice ripens"],
  ["草露白", "くさのつゆしろし", "White dew on the grass"],
  ["鶺鴒鳴", "せきれいなく", "Wagtails sing"],
  ["玄鳥去", "つばめさる", "Swallows leave"],
  ["雷乃収声", "かみなりすなわちこえをおさむ", "Thunder falls silent"],
  ["蟄虫坏戸", "むしかくれてとをふさぐ", "Insects close their burrows"],
  ["水始涸", "みずはじめてかる", "Fields are drained"],
  ["鴻雁来", "こうがんきたる", "Wild geese return"],
  ["菊花開", "きくのはなひらく", "Chrysanthemums bloom"],
  ["蟋蟀在戸", "きりぎりすとにあり", "Crickets chirp by the door"],
  ["霜始降", "しもはじめてふる", "First frost"],
  ["霎時施", "こさめときどきふる", "Light rains sometimes fall"],
  ["楓蔦黄", "もみじつたきばむ", "Maples and ivy turn"],
  ["山茶始開", "つばきはじめてひらく", "Camellias bloom"],
  ["地始凍", "ちはじめてこおる", "The land starts to freeze"],
  ["金盞香", "きんせんかさく", "Daffodils bloom"],
  ["虹蔵不見", "にじかくれてみえず", "Rainbows hide"],
  ["朔風払葉", "きたかぜこのはをはらう", "North wind strips the leaves"],
  ["橘始黄", "たちばなはじめてきばむ", "Tachibana citrus turns yellow"],
  ["閉塞成冬", "そらさむくふゆとなる", "Cold skies, winter sets in"],
  ["熊蟄穴", "くまあなにこもる", "Bears retreat to their dens"],
  ["鱖魚群", "さけのうおむらがる", "Salmon gather upstream"],
  ["乃東生", "なつかれくさしょうず", "Self-heal sprouts"],
  ["麋角解", "おおしかのつのおつる", "Deer shed their antlers"],
  ["雪下出麦", "ゆきわたりてむぎいづる", "Wheat sprouts under the snow"],
  ["芹乃栄", "せりすなわちさかう", "Parsley flourishes"],
  ["水泉動", "しみずあたたかをふくむ", "Springs thaw"],
  ["雉始雊", "きじはじめてなく", "Pheasants start to call"],
  ["款冬華", "ふきのはなさく", "Butterburs bud"],
  ["水沢腹堅", "さわみずこおりつめる", "Ice thickens on streams"],
  ["鶏始乳", "にわとりはじめてとやにつく", "Hens start to lay"]
]

function solarLongitude(ms) {
  var d = Number(ms) / 86400000 + 2440587.5 - 2451545.0
  var rad = Math.PI / 180
  var g = (357.529 + 0.98560028 * d) * rad
  var q = 280.459 + 0.98564736 * d
  var l = q + 1.915 * Math.sin(g) + 0.020 * Math.sin(2 * g)
  return ((l % 360) + 360) % 360
}

// Current term and micro-season; index 0 is 立春 / 東風解凍.
function season(ms) {
  var offset = (solarLongitude(ms) - 315 + 360) % 360
  var term = Math.floor(offset / 15) % 24, kou = Math.floor(offset / 5) % 72
  return {
    term: term, kou: kou,
    termJa: SEKKI[term][0], termKana: SEKKI[term][1], termEn: SEKKI[term][2],
    kouJa: KOU[kou][0], kouKana: KOU[kou][1], kouEn: KOU[kou][2],
    phase: ["初候", "次候", "末候"][kou % 3]
  }
}

function seasonLabel(ms, lang) {
  var s = season(ms)
  return lang === "ja" ? s.termJa + " · " + s.phase + " " + s.kouJa + "（" + s.kouKana + "）"
                       : s.termEn + " " + s.termJa + " · " + s.kouEn
}

// Backdrop mode: live weather wins, otherwise the season (by JST month).
function skyMode(code, ms) {
  var c = parseInt(String(code), 10)
  if (c >= 95 && c <= 99) return "thunder"
  if ((c >= 71 && c <= 77) || c === 85 || c === 86) return "snow"
  if ((c >= 51 && c <= 67) || (c >= 80 && c <= 82)) return "rain"
  if (c === 45 || c === 48) return "fog"
  var month = new Date(Number(ms) + 9 * 3600000).getUTCMonth() + 1
  if (month >= 3 && month <= 5) return "sakura"
  if (month >= 6 && month <= 8) return "fireflies"
  if (month >= 9 && month <= 11) return "momiji"
  return "yuki"
}

// Single kanji for the hanko seal.
function conditionKanji(code) {
  var c = parseInt(String(code), 10)
  if (isNaN(c)) return "天"
  if (c >= 95) return "雷"
  if ((c >= 71 && c <= 77) || c === 85 || c === 86) return "雪"
  if (c >= 51) return "雨"
  if (c === 45 || c === 48) return "霧"
  if (c === 3) return "曇"
  return "晴"
}

// Romaji reading and English meaning for each seal kanji.
var SEAL_MEANINGS = {
  "晴": ["hare", "clear"], "曇": ["kumori", "cloudy"], "雨": ["ame", "rain"], "雪": ["yuki", "snow"],
  "雷": ["kaminari", "thunder"], "霧": ["kiri", "fog"], "天": ["ten", "sky"]
}
function sealCaption(kanji) {
  var m = SEAL_MEANINGS[kanji]
  return m ? m[0] + " · " + m[1] : ""
}

// Deterministic 0..1 noise so particles differ without Math.random churn.
function noise(index, salt) {
  var x = Math.sin((Number(index) + 1) * 12.9898 + Number(salt || 0) * 78.233) * 43758.5453
  return x - Math.floor(x)
}

if (typeof module !== "undefined") module.exports = { SEKKI, KOU, solarLongitude, season, seasonLabel, skyMode, conditionKanji, sealCaption, noise }

// ---- Moon phase (Meeus, low precision: age within about 0.1 day).
// Classical names cover the famous nights after full moon (十六夜 … 更待月).
var MOON_NAMES = [
  [1.5, "新月", "New moon"], [4.5, "三日月", "Crescent · mikazuki"], [8.5, "上弦の月", "First quarter"],
  [11.5, "十日月", "Waxing gibbous · tōkazuki"], [12.5, "十三夜", "Thirteenth night · jūsanya"],
  [13.5, "小望月", "Almost full · komochizuki"], [14.8, "満月", "Full moon"], [15.8, "十六夜", "Izayoi · waning"],
  [16.8, "立待月", "Standing-wait moon · tachimachi"], [17.8, "居待月", "Sitting-wait moon · imachi"],
  [18.8, "寝待月", "Lying-wait moon · nemachi"], [19.8, "更待月", "Late-night moon · fukemachi"],
  [21.5, "二十日月", "Waning gibbous · hatsukazuki"], [23.5, "下弦の月", "Last quarter"],
  [28.0, "有明月", "Dawn moon · ariake"], [30, "新月", "New moon"]
]
function moonPhase(ms) {
  var rad = Math.PI / 180
  var t = (Number(ms) / 86400000 + 2440587.5 - 2451545) / 36525
  var d = (297.8501921 + 445267.1114034 * t) * rad
  var m = (357.5291092 + 35999.0502909 * t) * rad
  var mp = (134.9633964 + 477198.8675055 * t) * rad
  var i = 180 - d / rad - 6.289 * Math.sin(mp) + 2.100 * Math.sin(m) - 1.274 * Math.sin(2 * d - mp)
          - 0.658 * Math.sin(2 * d) - 0.214 * Math.sin(2 * mp) - 0.110 * Math.sin(d)
  var elongation = (((180 - i) % 360) + 360) % 360
  var age = elongation / 360 * 29.530589
  var name = MOON_NAMES[MOON_NAMES.length - 1]
  for (var k = 0; k < MOON_NAMES.length; k++) if (age < MOON_NAMES[k][0]) { name = MOON_NAMES[k]; break }
  return { age: age, phase: elongation / 360, fraction: (1 - Math.cos(elongation * rad)) / 2,
           waxing: elongation < 180, ja: name[1], en: name[2] }
}
if (typeof module !== "undefined") module.exports.moonPhase = moonPhase
