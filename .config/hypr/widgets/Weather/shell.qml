import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

PanelWindow {
    id: weatherWindow

    anchors { top: true; right: true }
    margins { top: 180; right: 10 }
    implicitWidth: 220
    implicitHeight: 360
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Bottom

    // --- VERİ ---
    property string location: "Istanbul"
    property string temp: "--°C"
    property string feelsLike: "--°C"
    property string condition: "Yükleniyor..."
    property string humidity: "--%"
    property string wind: "-- km/sa"
    property string windDir: ""
    property real   windDirDegree: 0
    property string pressure: "---- hPa"
    property string uvIndex: "--"
    property string weatherIcon: "❓"
    property string lastUpdate: "--:--"
    property string sunrise: "--:--"
    property string sunset: "--:--"
    property string precipChance: "--%"
    property string moonPhase: "--"
    property string moonIcon: "🌙"
    property string moonIllum: "--"
    property var    forecast: []
    property var    warnings: []
    property string yesterdayText: ""
    property string yesterdayColor: "#FFF"
    property var    history: null
    property real   todayAvg: 0
    property bool   loading: false
    property bool   hasError: false
    property int    retryCount: 0
    property int    maxRetries: 3

    property bool   isNight: false

    // --- YARDIMCILAR ---
    function pad2(n) { return n < 10 ? "0" + n : "" + n; }

    function getTodayStr() {
        var d = new Date();
        return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate());
    }

    function getYesterdayStr() {
        var d = new Date();
        d.setDate(d.getDate() - 1);
        return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate());
    }

    function to24(t) {
        if (!t) return "--:--";
        var m = ("" + t).match(/(\d+):(\d+)\s*(AM|PM)/i);
        if (!m) return t;
        var h = parseInt(m[1]);
        var min = m[2];
        var ap = m[3].toUpperCase();
        if (ap === "PM" && h < 12) h += 12;
        if (ap === "AM" && h === 12) h = 0;
        return pad2(h) + ":" + min;
    }

    function updateNight() {
        if (!sunset || sunset === "--:--" || !sunrise || sunrise === "--:--") {
            isNight = false;
            return;
        }
        var d = new Date();
        var nowMin = d.getHours() * 60 + d.getMinutes();
        var sp = sunset.split(":");
        var sm = parseInt(sp[0]) * 60 + parseInt(sp[1]);
        var rp = sunrise.split(":");
        var rm = parseInt(rp[0]) * 60 + parseInt(rp[1]);
        isNight = (nowMin >= sm || nowMin < rm);
    }

    function weatherEmoji(code) {
        var c = parseInt(code);
        if (c === 113) return "☀️";
        if (c === 116) return "⛅";
        if (c === 119 || c === 122) return "☁️";
        if (c === 143 || c === 248 || c === 260) return "🌫️";
        if (c === 200 || c === 386 || c === 389 || c === 392 || c === 395) return "⛈️";
        if ((c >= 227 && c <= 230) || (c >= 323 && c <= 338) || (c >= 368 && c <= 377)) return "🌨️";
        if ((c >= 176 && c <= 185) || (c >= 263 && c <= 302) || (c >= 305 && c <= 321) || (c >= 353 && c <= 359)) return "🌧️";
        return "🌤️";
    }

    function windDirTr(p) {
        var m = {
            "N":"K","NNE":"KKD","NE":"KD","ENE":"DKD",
            "E":"D","ESE":"DGD","SE":"GD","SSE":"GGD",
            "S":"G","SSW":"GGB","SW":"GB","WSW":"BGB",
            "W":"B","WNW":"BKB","NW":"KB","NNW":"KKB"
        };
        return m[p] || p;
    }

    function dayLabel(s) {
        if (!s) return "";
        var p = s.split("-");
        var d = new Date(parseInt(p[0]), parseInt(p[1]) - 1, parseInt(p[2]));
        var names = ["Paz","Pzt","Sal","Çar","Per","Cum","Cmt"];
        if (d.toDateString() === new Date().toDateString()) return "Bugün";
        return names[d.getDay()];
    }

    function uvLabel(uv) {
        var u = parseFloat(uv);
        if (isNaN(u)) return "--";
        if (u <= 2) return "Düşük";
        if (u <= 5) return "Orta";
        if (u <= 7) return "Yüksek";
        if (u <= 10) return "Çok Yük.";
        return "Aşırı";
    }

    function uvColor(uv) {
        var u = parseFloat(uv);
        if (isNaN(u)) return "#ffd4dd";
        if (u <= 2) return "#a6e3a1";
        if (u <= 5) return "#f9e2af";
        if (u <= 7) return "#fab387";
        return "#f38ba8";
    }

    function tempColor(t) {
        var v = parseFloat(t);
        if (isNaN(v)) return "#FFF";
        if (v <= 0)  return "#89b4fa";
        if (v <= 10) return "#89dceb";
        if (v <= 18) return "#a6e3a1";
        if (v <= 25) return "#f9e2af";
        if (v <= 32) return "#fab387";
        return "#f38ba8";
    }

    function trCondition(en) {
        var m = {
            "Sunny": "Güneşli",
            "Clear": "Açık",
            "Partly cloudy": "Parçalı bulutlu",
            "Partly Cloudy": "Parçalı bulutlu",
            "Cloudy": "Bulutlu",
            "Overcast": "Kapalı",
            "Mist": "Puslu",
            "Fog": "Sisli",
            "Freezing fog": "Dondurucu sis",
            "Patchy rain possible": "Yer yer yağmur olası",
            "Patchy rain nearby": "Yakında yağmur",
            "Light drizzle": "Hafif çisenti",
            "Patchy light drizzle": "Yer yer hafif çisenti",
            "Light rain": "Hafif yağmur",
            "Moderate rain": "Orta şiddetli yağmur",
            "Heavy rain": "Şiddetli yağmur",
            "Light rain shower": "Hafif sağanak",
            "Moderate or heavy rain shower": "Orta/şiddetli sağanak",
            "Torrential rain shower": "Şiddetli sağanak",
            "Light snow": "Hafif kar",
            "Moderate snow": "Orta kar",
            "Heavy snow": "Yoğun kar",
            "Blizzard": "Kar fırtınası",
            "Blowing snow": "Tipi",
            "Patchy light snow": "Yer yer hafif kar",
            "Thundery outbreaks possible": "Gök gürültülü sağanak olası",
            "Patchy light rain with thunder": "Gök gürültülü hafif yağmur",
            "Moderate or heavy rain with thunder": "Gök gürültülü orta/şiddetli yağmur"
        };
        return m[en] || en;
    }

    function moonInfo(phase) {
        var p = (phase || "").toLowerCase();
        if (p.indexOf("new") >= 0)              return { icon: "🌑", text: "Yeni Ay" };
        if (p.indexOf("waxing crescent") >= 0)  return { icon: "🌒", text: "Büyüyen Hilal" };
        if (p.indexOf("first quarter") >= 0)    return { icon: "🌓", text: "İlk Dördün" };
        if (p.indexOf("waxing gibbous") >= 0)   return { icon: "🌔", text: "Büyüyen Şişkin" };
        if (p.indexOf("full") >= 0)             return { icon: "🌕", text: "Dolunay" };
        if (p.indexOf("waning gibbous") >= 0)   return { icon: "🌖", text: "Küçülen Şişkin" };
        if (p.indexOf("last quarter") >= 0 || p.indexOf("third quarter") >= 0)
            return { icon: "🌗", text: "Son Dördün" };
        if (p.indexOf("waning crescent") >= 0)  return { icon: "🌘", text: "Küçülen Hilal" };
        return { icon: "🌙", text: "Bilinmiyor" };
    }

    function compareWithHistory() {
        if (!history || !history.date || history.avgTemp === undefined) return;
        if (history.date !== getYesterdayStr()) return;

        var diff = todayAvg - history.avgTemp;
        var s = Math.abs(diff).toFixed(1).replace(".", ",");
        if (diff > 0.2) {
            yesterdayText  = "Düne göre +" + s + "° daha sıcak";
            yesterdayColor = "#fab387";
        } else if (diff < -0.2) {
            yesterdayText  = "Düne göre " + s + "° daha soğuk";
            yesterdayColor = "#89b4fa";
        } else {
            yesterdayText  = "Dün ile aynı sıcaklıkta";
            yesterdayColor = "#FFF";
        }
    }

    onHistoryChanged: if (todayAvg > 0) compareWithHistory()
    onTodayAvgChanged: if (history) compareWithHistory()

    function buildWarnings(cur, precip, uvNum) {
        var w = [];
        var code = parseInt(cur.weatherCode) || 0;
        var wk   = parseFloat(cur.windspeedKmph) || 0;
        var tc   = parseFloat(cur.temp_C) || 0;
        var uv   = parseFloat(uvNum) || 0;
        var pr   = parseInt(precip) || 0;

        if (code === 200 || code === 386 || code === 389 || code === 392 || code === 395)
            w.push("⛈ Gök gürültülü fırtına");
        if (code === 230 || code === 338 || code === 377)
            w.push("❄ Yoğun kar yağışı");
        if (wk >= 50)      w.push("💨 Kuvvetli rüzgâr (" + Math.round(wk) + " km/sa)");
        else if (wk >= 35) w.push("💨 Rüzgâr (" + Math.round(wk) + " km/sa)");
        if (tc >= 38)      w.push("🔥 Aşırı sıcak");
        else if (tc >= 35) w.push("🌡 Yüksek sıcaklık");
        if (tc <= -10)     w.push("🥶 Aşırı soğuk");
        else if (tc <= -3) w.push("🧊 Don riski");
        if (uv >= 9)       w.push("☀ Çok yüksek UV");
        else if (uv >= 7)  w.push("☀ Yüksek UV");
        if (pr >= 90)      w.push("🌧 Kuvvetli yağış olasılığı");
        else if (pr >= 75) w.push("🌧 Yağış olasılığı yüksek");
        return w;
    }

    function loadHistory() {
        try {
            var txt = historyFile.text || "";
            if (txt && txt.length > 0) {
                var h = JSON.parse(txt);
                if (h && h.date) weatherWindow.history = h;
            }
        } catch (e) {
            weatherWindow.history = null;
        }
    }

    function saveHistory(data) {
        var safe = ("" + data).replace(/'/g, "'\\''");
        saveProcess.running = false;
        saveProcess.command = ["sh", "-c",
        "printf '%s' '" + safe + "' > /tmp/noctalia-weather-history.json"];
        saveProcess.running = true;
    }

    FileView {
        id: historyFile
        path: "/tmp/noctalia-weather-history.json"
        printErrors: false
        onLoaded: loadHistory()
    }

    Process {
        id: saveProcess
        command: []
        running: false
    }

    function fetchWeather() {
        loading = true;
        hasError = false;

        var xhr = new XMLHttpRequest();
        xhr.open("GET", "https://wttr.in/" + location + "?format=j1&lang=tr");
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            weatherWindow.loading = false;

            if (xhr.status !== 200) {
                weatherWindow.hasError = true;
                weatherWindow.condition = "Bağlantı hatası";
                weatherWindow.maybeRetry();
                return;
            }

            try {
                var json = JSON.parse(xhr.responseText);
                var cur = json.current_condition[0];

                weatherWindow.temp          = cur.temp_C + "°C";
                weatherWindow.feelsLike     = cur.FeelsLikeC + "°C";
                weatherWindow.humidity      = cur.humidity + "%";
                weatherWindow.wind          = cur.windspeedKmph + " km/sa";
                weatherWindow.windDir       = windDirTr(cur.winddir16Point);
                weatherWindow.windDirDegree = parseFloat(cur.winddirDegree);
                weatherWindow.pressure      = cur.pressure + " hPa";
                weatherWindow.uvIndex       = cur.uvIndex;
                weatherWindow.weatherIcon   = weatherEmoji(cur.weatherCode);

                if (cur.lang_tr && cur.lang_tr[0] && cur.lang_tr[0].value) {
                    weatherWindow.condition = cur.lang_tr[0].value;
                } else {
                    weatherWindow.condition = trCondition(cur.weatherDesc[0].value);
                }

                var astro = json.weather[0].astronomy[0];
                weatherWindow.sunrise = to24(astro.sunrise);
                weatherWindow.sunset  = to24(astro.sunset);

                var mi = moonInfo(astro.moon_phase);
                weatherWindow.moonIcon  = mi.icon;
                weatherWindow.moonPhase = mi.text;
                weatherWindow.moonIllum = astro.moon_illumination || "--";

                var hrs = json.weather[0].hourly, mp = 0;
                for (var i = 0; i < hrs.length; i++) {
                    var p = parseInt(hrs[i].chanceofrain);
                    if (p > mp) mp = p;
                }
                weatherWindow.precipChance = mp + "%";

                var tMax = parseFloat(json.weather[0].maxtempC);
                var tMin = parseFloat(json.weather[0].mintempC);
                weatherWindow.todayAvg = (tMax + tMin) / 2;

                if (weatherWindow.history) weatherWindow.compareWithHistory();

                weatherWindow.saveHistory(JSON.stringify({
                    date: weatherWindow.getTodayStr(),
                    avgTemp: weatherWindow.todayAvg,
                    maxC: tMax,
                    minC: tMin,
                    currentTemp: parseFloat(cur.temp_C)
                }));

                weatherWindow.warnings = buildWarnings(cur, mp, cur.uvIndex);

                var days = [];
                for (var j = 0; j < 3 && j < json.weather.length; j++) {
                    var d = json.weather[j];
                    var noon = d.hourly[4];
                    var desc = (noon.lang_tr && noon.lang_tr[0] && noon.lang_tr[0].value)
                    ? noon.lang_tr[0].value
                    : trCondition(noon.weatherDesc[0].value);
                    days.push({
                        date: d.date,
                        minC: d.mintempC,
                        maxC: d.maxtempC,
                        icon: weatherEmoji(noon.weatherCode),
                              desc: desc
                    });
                }
                weatherWindow.forecast = days;

                var now = new Date();
                weatherWindow.lastUpdate = pad2(now.getHours()) + ":" + pad2(now.getMinutes());
                weatherWindow.retryCount = 0;

                weatherWindow.updateNight();
            } catch (e) {
                weatherWindow.hasError = true;
                weatherWindow.condition = "Veri hatası";
                weatherWindow.maybeRetry();
            }
        }
        xhr.send();
    }

    function maybeRetry() {
        if (retryCount < maxRetries) {
            retryCount++;
            retryTimer.start();
        }
    }

    Component.onCompleted: {
        loadHistory();
        fetchWeather();
    }

    Timer {
        interval: 900000; running: true; repeat: true
        onTriggered: fetchWeather()
    }

    Timer {
        interval: 60000; running: true; repeat: true
        onTriggered: weatherWindow.updateNight()
    }

    Timer {
        id: retryTimer
        interval: 5000
        onTriggered: weatherWindow.fetchWeather()
    }

    // --- KART ---
    Rectangle {
        id: card
        anchors.fill: parent
        radius: 16
        color: "#A00"
        border.color: "#FFF"
        border.width: 3
        opacity: weatherWindow.loading ? 0.85 : 1.0
        Behavior on opacity { NumberAnimation { duration: 200 } }

        Column {
            anchors.centerIn: parent
            spacing: 3
            width: parent.width - 24

            // 1) Şehir
            Text {
                text: weatherWindow.location.toUpperCase()
                color: "#ff8ba8"
                font.pixelSize: 14
                font.bold: true
                font.letterSpacing: 1.5
                anchors.horizontalCenter: parent.horizontalCenter
            }

            // 2) İkon + Sıcaklık
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6
                Text {
                    visible: !weatherWindow.isNight
                    text: weatherWindow.weatherIcon
                    font.pixelSize: 35
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    visible: weatherWindow.isNight && weatherWindow.moonPhase !== "--"
                    text: weatherWindow.moonIcon
                    font.pixelSize: 35
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: weatherWindow.temp
                    color: weatherWindow.tempColor(weatherWindow.temp)
                    font.pixelSize: 35
                    font.bold: true
                    anchors.verticalCenter: parent.verticalCenter

                    Behavior on color {
                        ColorAnimation {
                            duration: 300
                        }
                    }
                }
            }
            // 3) AY'IN DURUMU — sabit yükseklikli sarmalayıcı (kayma yok)
            Item {
                width: parent.width
                height: 18
                Row {
                    anchors.centerIn: parent
                    Text {
                        text: weatherWindow.moonPhase + " · %" + weatherWindow.moonIllum
                        color: "#ffd4dd"
                        font.pixelSize: 11
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            // 4) Durum — sabit genişlik + elide, dikey oynama yok
            Text {
                text: weatherWindow.condition
                color: "#FFF"
                font.pixelSize: 12
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
            }

            // 5) Hissedilen
            Text {
                text: "Hissedilen: " + weatherWindow.feelsLike
                color: "#ffd4dd"
                font.pixelSize: 10
                anchors.horizontalCenter: parent.horizontalCenter
            }

            // 6) Dün karşılaştırması — sabit yükseklikli sarmalayıcı
            Item {
                width: parent.width
                height: 14
                Text {
                    anchors.centerIn: parent
                    visible: weatherWindow.yesterdayText !== ""
                    text: weatherWindow.yesterdayText
                    color: weatherWindow.yesterdayColor
                    font.pixelSize: 10
                    font.bold: true
                }
            }

            // 7) Uyarılar
            Rectangle {
                visible: weatherWindow.warnings.length > 0
                width: parent.width - 10
                height: warnColumn.implicitHeight + 14
                radius: 8
                color: "#00000050"
                border.color: "#fab387"
                border.width: 1
                anchors.horizontalCenter: parent.horizontalCenter

                Column {
                    id: warnColumn
                    anchors.centerIn: parent
                    spacing: 2

                    Repeater {
                        model: weatherWindow.warnings
                        delegate: Text {
                            text: modelData
                            color: "#fab387"
                            font.pixelSize: 10
                            font.bold: true
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                    }
                }
            }

            // Ayırıcı
            Rectangle {
                width: parent.width - 10; height: 1
                color: "#FFF"; opacity: 0.3
                anchors.horizontalCenter: parent.horizontalCenter
            }

            // 8) Detay Izgarası — sabit genişlikli hücreler (yatay kayma yok)
            Grid {
                columns: 2
                columnSpacing: 8
                rowSpacing: 6
                anchors.horizontalCenter: parent.horizontalCenter

                Row { // Nem
                    width: 94; height: 18
                    spacing: 4
                    Text {
                        text: "💧"
                        font.pixelSize: 17
                        font.family: "Noto Color Emoji"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: weatherWindow.humidity
                        color: "#FFF"
                        font.pixelSize: 11
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                Row { // Rüzgâr
                    width: 94; height: 18
                    spacing: 4
                    Text {
                        text: "↑"
                        color: "#ff8ba8"
                        font.pixelSize: 17
                        rotation: weatherWindow.windDirDegree
                        transformOrigin: Item.Center
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: weatherWindow.wind + " " + weatherWindow.windDir
                        color: "#FFF"
                        font.pixelSize: 11
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        width: parent.width - 21
                    }
                }
                Row { // Basınç
                    width: 94; height: 18
                    spacing: 4
                    Text {
                        text: "🧭"
                        font.pixelSize: 17
                        font.family: "Noto Color Emoji"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: weatherWindow.pressure
                        color: "#FFF"
                        font.pixelSize: 11
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                Row { // UV
                    width: 94; height: 18
                    spacing: 4
                    Text {
                        text: "☀️"
                        font.pixelSize: 17
                        font.family: "Noto Color Emoji"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: "UV " + weatherWindow.uvIndex + " · "
                        + weatherWindow.uvLabel(weatherWindow.uvIndex)
                        color: weatherWindow.uvColor(weatherWindow.uvIndex)
                        font.pixelSize: 11
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        width: parent.width - 21
                    }
                }
                Row { // Yağış ihtimali
                    width: 94; height: 18
                    spacing: 4
                    Text {
                        text: "🌧"
                        font.pixelSize: 17
                        font.family: "Noto Color Emoji"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: weatherWindow.precipChance
                        color: parseInt(weatherWindow.precipChance) >= 60 ? "#f9e2af" : "#FFF"
                        font.pixelSize: 11
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            // Ayırıcı
            Rectangle {
                width: parent.width - 10; height: 1
                color: "#FFF"; opacity: 0.3
                anchors.horizontalCenter: parent.horizontalCenter
            }

            // 9) Gün doğumu / batımı
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 18
                Row {
                    spacing: 5
                    Text {
                        text: "🌄"
                        font.pixelSize: 17
                        font.family: "Noto Color Emoji"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: weatherWindow.sunrise
                        color: "#ffd4dd"
                        font.pixelSize: 11
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                Row {
                    spacing: 5
                    Text {
                        text: "🌆"
                        font.pixelSize: 17
                        font.family: "Noto Color Emoji"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: weatherWindow.sunset
                        color: "#ffd4dd"
                        font.pixelSize: 11
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            // Ayırıcı
            Rectangle {
                width: parent.width - 10; height: 1
                color: "#FFF"; opacity: 0.3
                anchors.horizontalCenter: parent.horizontalCenter
            }

            // 10) 3 Günlük Tahmin — sabit yükseklikli sarmalayıcı
            Item {
                width: parent.width
                height: 50
                Row {
                    anchors.centerIn: parent
                    spacing: 6
                    Repeater {
                        model: weatherWindow.forecast
                        delegate: Rectangle {
                            width: 50; height: 50
                            radius: 8
                            color: "#00000030"
                            border.color: "#FFFFFF30"
                            border.width: 1

                            Column {
                                anchors.centerIn: parent
                                spacing: 2

                                Text {
                                    text: weatherWindow.dayLabel(modelData.date)
                                    color: "#ff8ba8"
                                    font.pixelSize: 10
                                    font.bold: true
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                                Text {
                                    text: modelData.icon
                                    font.pixelSize: 18
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                                Row {
                                    spacing: 3
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    Text {
                                        text: modelData.maxC + "°"
                                        color: "#FFF"
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                    Text {
                                        text: modelData.minC + "°"
                                        color: "#ffd4dd"
                                        font.pixelSize: 10
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 11) Son güncelleme
            Text {
                text: (weatherWindow.hasError && weatherWindow.retryCount > 0
                ? "Yeniden deneniyor (" + weatherWindow.retryCount
                + "/" + weatherWindow.maxRetries + ")"
                : "Son güncelleme: " + weatherWindow.lastUpdate)
                color: "#ffd4dd"
                font.pixelSize: 9
                opacity: 0.75
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: weatherWindow.fetchWeather()
        }
    }
}
