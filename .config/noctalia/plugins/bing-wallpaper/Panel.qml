// =============================================================================
// Noctalia Panel - Bing Wallpaper
// Dosya: BingWallpaper/Panel.qml
// Açıklama: Noctalia'nın durum çubuğundaki (BarWidget) kapsüle tıklandığında
// açılan; günün görselini, geçmiş 8 günü, detayları ve ayarları sunan zengin panel.
// =============================================================================

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Widgets

Item {
    id: root

    // Noctalia Panel Standart Context Özellikleri
    property var pluginApi: null
    property var screen: null

    implicitWidth: 360
    implicitHeight: 520

    // --- REAKTİF ÖZELLİKLER VE DURUM YÖNETİMİ ---
    property var imageList: []             // Bing'den çekilen 8 günlük liste
    property int currentIndex: 0           // Seçili görsel indeksi (0: Bugün)
    property var currentImage: (imageList && imageList.length > currentIndex && currentIndex >= 0) ? imageList[currentIndex] : null

    // Meta veriler
    property string imageTitle: currentImage ? (currentImage.title || (currentImage.copyright ? currentImage.copyright.replace(/\s*[\(\（].*?[\)\）]\s*/g, "") : "Bing Duvar Kağıdı")) : "Yükleniyor..."
    property string copyrightText: currentImage ? (currentImage.copyright || "") : ""
    property string dateString: currentImage ? formatDate(currentImage.startdate) : "--.--.----"
    property string infoLinkUrl: currentImage ? (currentImage.copyrightlink ? (currentImage.copyrightlink.startsWith("http") ? currentImage.copyrightlink : "https://www.bing.com" + currentImage.copyrightlink) : "") : ""
    property string localFilePath: ""

    // Yapılandırma ayarları
    property string resolution: "UHD"      // "UHD" veya "1920x1080"
    property string market: "tr-TR"        // "tr-TR", "en-US", "auto" vb.
    property bool autoApply: true          // İndirilen görsel otomatik duvar kağıdı yapılsın mı?
    property bool shuffleMode: false       // Rastgele karıştırma modu
    property int shuffleIntervalSec: 3600  // Karıştırma aralığı (saniye)

    // Durum ve Depolama
    property var favorites: []             // Favoriye eklenen urlbase dizisi
    readonly property bool isFavorite: currentImage ? (favorites.indexOf(currentImage.urlbase) !== -1) : false
    property bool isDownloading: false     // İndirme işlemi sürüyor mu?
    property string statusText: "Hazır"
    property color statusColor: (typeof Color !== "undefined" && Color.accent) ? Color.accent : "#a6e3a1"

    // İndirme dizini (~/Pictures/BingWallpaper)
    readonly property string picturesDir: Quickshell.env("HOME") + "/Pictures/BingWallpaper"

    // --- YARDIMCI FONKSİYONLAR ---

    function formatDate(raw) {
        if (!raw || raw.length < 8) return "";
        var y = raw.substring(0, 4);
        var m = raw.substring(4, 6);
        var d = raw.substring(6, 8);
        return d + "." + m + "." + y;
    }

    function getLocalFilename(img, res) {
        if (!img || !img.urlbase) return "";
        var base = img.urlbase.replace(/^.*[\\\/]?th\?id=OHR\./, "").replace(/[\/\\?%*:|"<>]/g, "_");
        return picturesDir + "/" + img.startdate + "-" + base + "_" + res + ".jpg";
    }

    function getDownloadUrl(img, res) {
        if (!img || !img.urlbase) return "";
        return "https://www.bing.com" + img.urlbase + "_" + res + ".jpg&qlt=100";
    }

    function fetchBingArchive() {
        statusText = "Güncelleniyor...";
        statusColor = "#89b4fa";

        var url = "https://www.bing.com/HPImageArchive.aspx?format=js&idx=0&n=8&mbl=1";
        if (market !== "auto" && market !== "") {
            url += "&mkt=" + encodeURIComponent(market);
        }

        var xhr = new XMLHttpRequest();
        xhr.open("GET", url);
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                if (xhr.status === 200) {
                    try {
                        var data = JSON.parse(xhr.responseText);
                        if (data && data.images && data.images.length > 0) {
                            root.imageList = data.images;
                            root.statusText = "Senkronize";
                            root.statusColor = "#a6e3a1";
                            selectImage(0);
                        } else {
                            root.statusText = "Veri boş";
                            root.statusColor = "#fab387";
                        }
                    } catch (e) {
                        root.statusText = "Ayrıştırma hatası";
                        root.statusColor = "#f38ba8";
                    }
                } else {
                    root.statusText = "Ağ hatası (" + xhr.status + ")";
                    root.statusColor = "#f38ba8";
                }
            }
        };
        xhr.send();
    }

    function selectImage(idx) {
        if (!imageList || imageList.length === 0) return;
        if (idx < 0) idx = 0;
        if (idx >= imageList.length) idx = imageList.length - 1;

        currentIndex = idx;
        var img = imageList[currentIndex];
        var targetFile = getLocalFilename(img, resolution);
        localFilePath = targetFile;

        checkFileExistsAndDownload(targetFile, img);
    }

    function checkFileExistsAndDownload(filePath, img) {
        fileCheckProcess.command = ["sh", "-c", "test -s \"$1\" && echo 'EXISTS' || echo 'MISSING'", "sh", filePath];
        fileCheckProcess.targetPath = filePath;
        fileCheckProcess.targetImage = img;
        fileCheckProcess.running = false;
        fileCheckProcess.running = true;
    }

    function downloadImage(img, filePath, customRes) {
        if (isDownloading) return;
        isDownloading = true;
        statusText = "İndiriliyor...";
        statusColor = "#89b4fa";

        var resToUse = customRes ? customRes : resolution;
        var dUrl = getDownloadUrl(img, resToUse);

        downloaderProcess.command = [
            "sh", "-c",
            "mkdir -p \"$1\" && curl -fsSL -o \"$2\" \"$3\"",
            "sh", picturesDir, filePath, dUrl
        ];
        downloaderProcess.targetPath = filePath;
        downloaderProcess.targetImage = img;
        downloaderProcess.attemptedResolution = resToUse;
        downloaderProcess.running = false;
        downloaderProcess.running = true;
    }

    // Noctalia Shell Duvar Kağıdı Uygulayıcı (Noctalia IPC Öncelikli)
    function applyWallpaper(filePath) {
        if (!filePath || filePath === "") return;

        var script = 
            "FILE=\"$1\"; " +
            "if [ ! -f \"$FILE\" ]; then exit 1; fi; " +
            "if command -v noctalia >/dev/null 2>&1; then " +
            "    noctalia msg wallpaper-set \"$FILE\"; " +
            "elif command -v swww >/dev/null 2>&1; then " +
            "    (swww query || swww-daemon) >/dev/null 2>&1; " +
            "    swww img \"$FILE\" --transition-type wipe --transition-duration 1.5; " +
            "elif command -v hyprctl >/dev/null 2>&1 && pgrep -x hyprpaper >/dev/null 2>&1; then " +
            "    hyprctl hyprpaper preload \"$FILE\" && " +
            "    hyprctl hyprpaper wallpaper \",$FILE\" && " +
            "    hyprctl hyprpaper unload unused; " +
            "elif command -v swaybg >/dev/null 2>&1; then " +
            "    killall -q swaybg; swaybg -i \"$FILE\" -m fill >/dev/null 2>&1 & " +
            "elif command -v gsettings >/dev/null 2>&1 && (echo \"$XDG_CURRENT_DESKTOP\" | grep -qi \"gnome\"); then " +
            "    gsettings set org.gnome.desktop.background picture-uri \"file://$FILE\"; " +
            "    gsettings set org.gnome.desktop.background picture-uri-dark \"file://$FILE\"; " +
            "elif command -v feh >/dev/null 2>&1; then " +
            "    feh --bg-fill \"$FILE\"; " +
            "fi";

        Quickshell.execDetached(["sh", "-c", script, "sh", filePath]);
        statusText = "Uygulandı";
        statusColor = "#a6e3a1";
    }

    function toggleFavorite() {
        if (!currentImage) return;
        var key = currentImage.urlbase;
        var idx = favorites.indexOf(key);
        var list = favorites.slice();
        if (idx === -1) {
            list.push(key);
        } else {
            list.splice(idx, 1);
        }
        favorites = list;
        saveState();
    }

    function openImageInViewer() {
        if (localFilePath) Quickshell.execDetached(["xdg-open", localFilePath]);
    }

    function openInfoInBrowser() {
        if (infoLinkUrl) Quickshell.execDetached(["xdg-open", infoLinkUrl]);
    }

    function openWallpaperFolder() {
        Quickshell.execDetached(["xdg-open", picturesDir]);
    }

    function saveState() {
        var stateObj = { favorites: favorites, resolution: resolution, market: market, autoApply: autoApply };
        var json = JSON.stringify(stateObj);
        Quickshell.execDetached([
            "sh", "-c",
            "mkdir -p \"$1\" && printf '%s' \"$2\" > \"$1/bing_state.json\"",
            "sh", picturesDir, json
        ]);
    }

    function loadState() {
        stateLoaderProcess.running = false;
        stateLoaderProcess.running = true;
    }

    // --- SÜREÇLER (PROCESS) ---

    Process {
        id: fileCheckProcess
        property string targetPath: ""
        property var targetImage: null

        stdout: StdioCollector {
            onStreamFinished: {
                if (fileCheckProcess.targetPath !== root.localFilePath) return;
                var res = text.trim();
                if (res === "EXISTS") {
                    root.localFilePath = fileCheckProcess.targetPath;
                    if (root.autoApply && root.currentIndex === 0) {
                        root.applyWallpaper(fileCheckProcess.targetPath);
                    }
                } else {
                    root.downloadImage(fileCheckProcess.targetImage, fileCheckProcess.targetPath);
                }
            }
        }
    }

    Process {
        id: downloaderProcess
        property string targetPath: ""
        property var targetImage: null
        property string attemptedResolution: "UHD"

        onExited: function(code) {
            root.isDownloading = false;
            if (code === 0) {
                root.statusText = "İndirildi";
                root.statusColor = "#a6e3a1";
                root.localFilePath = downloaderProcess.targetPath;
                if (root.autoApply && root.currentIndex === 0) {
                    root.applyWallpaper(downloaderProcess.targetPath);
                }
            } else {
                if (downloaderProcess.attemptedResolution === "UHD" && downloaderProcess.targetImage) {
                    root.statusText = "1080p deneniyor...";
                    root.statusColor = "#fab387";
                    var fallbackPath = root.getLocalFilename(downloaderProcess.targetImage, "1920x1080");
                    root.downloadImage(downloaderProcess.targetImage, fallbackPath, "1920x1080");
                } else {
                    root.statusText = "İndirme Hatası";
                    root.statusColor = "#f38ba8";
                }
            }
        }
    }

    Process {
        id: stateLoaderProcess
        command: ["sh", "-c", "cat \"$1/bing_state.json\" 2>/dev/null || echo '{}'", "sh", root.picturesDir]

        stdout: StdioCollector {
            onStreamFinished: {
                if (text && text.trim().length > 0) {
                    try {
                        var obj = JSON.parse(text.trim());
                        if (obj.favorites) root.favorites = obj.favorites;
                        if (obj.resolution) root.resolution = obj.resolution;
                        if (obj.market) root.market = obj.market;
                        if (obj.autoApply !== undefined) root.autoApply = obj.autoApply;
                    } catch(e) {}
                }
                root.fetchBingArchive();
            }
        }
    }

    // --- ZAMANLAYICILAR ---

    Timer {
        interval: 1200
        running: true
        repeat: false
        onTriggered: root.loadState()
    }

    Timer {
        interval: 14400000
        running: true
        repeat: true
        onTriggered: root.fetchBingArchive()
    }

    Timer {
        interval: root.shuffleIntervalSec * 1000
        running: root.shuffleMode
        repeat: true
        onTriggered: {
            if (root.imageList && root.imageList.length > 0) {
                var rnd = Math.floor(Math.random() * root.imageList.length);
                root.selectImage(rnd);
            }
        }
    }

    // --- ARAYÜZ (NOCTALIA THEME DESIGN TOKENS) ---

    Rectangle {
        id: mainCard
        anchors.fill: parent
        radius: (typeof Style !== "undefined" && Style.radiusL) ? Style.radiusL : 14
        color: (typeof Color !== "undefined" && Color.background) ? Color.background : "#E6181825"
        border.color: (typeof Style !== "undefined" && Style.capsuleBorderColor) ? Style.capsuleBorderColor : "#313244"
        border.width: 1

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            // 1. BAŞLIK VE DURUM
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    width: 28
                    height: 28
                    radius: (typeof Style !== "undefined" && Style.radiusS) ? Style.radiusS : 6
                    color: (typeof Color !== "undefined" && Color.accent) ? Color.accent : "#008ad7"

                    Text {
                        anchors.centerIn: parent
                        text: "b"
                        color: "#FFFFFF"
                        font.bold: true
                        font.pixelSize: 18
                    }
                }

                ColumnLayout {
                    spacing: 0
                    Layout.fillWidth: true

                    Text {
                        text: "Bing Duvar Kağıdı"
                        color: (typeof Color !== "undefined" && Color.text) ? Color.text : "#cdd6f4"
                        font.bold: true
                        font.pixelSize: 14
                    }

                    RowLayout {
                        spacing: 5
                        Rectangle {
                            width: 7
                            height: 7
                            radius: 4
                            color: root.statusColor
                        }
                        Text {
                            text: root.statusText
                            color: (typeof Color !== "undefined" && Color.subtext) ? Color.subtext : "#a6adc8"
                            font.pixelSize: 11
                        }
                    }
                }

                // Yenile Butonu
                Rectangle {
                    width: 28
                    height: 28
                    radius: (typeof Style !== "undefined" && Style.radiusS) ? Style.radiusS : 6
                    color: refreshMouse.containsMouse ? 
                           ((typeof Color !== "undefined" && Color.mHover) ? Color.mHover : "#45475a") : 
                           ((typeof Style !== "undefined" && Style.capsuleColor) ? Style.capsuleColor : "#313244")

                    Text {
                        anchors.centerIn: parent
                        text: "🔄"
                        font.pixelSize: 12
                    }

                    MouseArea {
                        id: refreshMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.fetchBingArchive()
                    }
                }
            }

            // 2. GÖRSEL ÖNİZLEME (16:9)
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 186
                radius: (typeof Style !== "undefined" && Style.radiusM) ? Style.radiusM : 10
                clip: true
                color: "#11111b"
                border.color: (typeof Style !== "undefined" && Style.capsuleBorderColor) ? Style.capsuleBorderColor : "#45475a"
                border.width: 1

                Image {
                    id: previewImg
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                    source: root.localFilePath ? ("file://" + root.localFilePath) : ""

                    BusyIndicator {
                        anchors.centerIn: parent
                        running: root.isDownloading || previewImg.status === Image.Loading
                        visible: running
                    }
                }

                // Çözünürlük Rozeti
                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: 8
                    width: 60
                    height: 20
                    radius: 4
                    color: "#CC11111b"

                    Text {
                        anchors.centerIn: parent
                        text: root.resolution === "UHD" ? "4K UHD" : "1080p"
                        color: (typeof Color !== "undefined" && Color.accent) ? Color.accent : "#89dceb"
                        font.bold: true
                        font.pixelSize: 10
                    }
                }

                // Gün Rozeti
                Rectangle {
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 8
                    width: root.currentIndex === 0 ? 54 : 42
                    height: 20
                    radius: 4
                    color: root.currentIndex === 0 ? "#CC008ad7" : "#CC313244"

                    Text {
                        anchors.centerIn: parent
                        text: root.currentIndex === 0 ? "BUGÜN" : (root.currentIndex + ". Gün")
                        color: "#FFFFFF"
                        font.bold: true
                        font.pixelSize: 10
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onClicked: root.openImageInViewer()

                    Rectangle {
                        anchors.fill: parent
                        color: "#22FFFFFF"
                        visible: parent.containsMouse
                    }
                }
            }

            // 3. BAŞLIK VE METİNLER
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                Text {
                    text: root.imageTitle
                    color: (typeof Color !== "undefined" && Color.text) ? Color.text : "#cdd6f4"
                    font.bold: true
                    font.pixelSize: 13
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    maximumLineCount: 2
                    wrapMode: Text.WordWrap
                }

                Text {
                    text: root.copyrightText
                    color: (typeof Color !== "undefined" && Color.subtext) ? Color.subtext : "#a6adc8"
                    font.pixelSize: 11
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }

                RowLayout {
                    Layout.fillWidth: true

                    Text {
                        text: "📅 " + root.dateString
                        color: "#6c7086"
                        font.pixelSize: 10
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        text: "Bing'de İncele ↗"
                        color: (typeof Color !== "undefined" && Color.accent) ? Color.accent : "#008ad7"
                        font.pixelSize: 10
                        font.underline: true

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openInfoInBrowser()
                        }
                    }
                }
            }

            // 4. KONTROL ÇUBUĞU
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                radius: (typeof Style !== "undefined" && Style.radiusM) ? Style.radiusM : 8
                color: (typeof Color !== "undefined" && Color.surface) ? Color.surface : "#181825"
                border.color: (typeof Style !== "undefined" && Style.capsuleBorderColor) ? Style.capsuleBorderColor : "#313244"

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 6
                    anchors.rightMargin: 6
                    spacing: 4

                    // Favori
                    Rectangle {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        radius: 6
                        color: favMouse.containsMouse ? "#313244" : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: root.isFavorite ? "❤️" : "🤍"
                            font.pixelSize: 14
                        }

                        MouseArea {
                            id: favMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleFavorite()
                        }
                    }

                    // Önceki
                    Rectangle {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        radius: 6
                        color: prevMouse.containsMouse && prevMouse.enabled ? "#313244" : "transparent"
                        opacity: root.currentIndex < (root.imageList.length - 1) ? 1.0 : 0.4

                        Text {
                            anchors.centerIn: parent
                            text: "⏪"
                            font.pixelSize: 12
                        }

                        MouseArea {
                            id: prevMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: root.currentIndex < (root.imageList.length - 1)
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: root.selectImage(root.currentIndex + 1)
                        }
                    }

                    // UYGULA BUTONU
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        radius: 6
                        color: applyMouse.containsMouse ? 
                               ((typeof Color !== "undefined" && Color.mHover) ? Color.mHover : "#0099ee") : 
                               ((typeof Color !== "undefined" && Color.accent) ? Color.accent : "#008ad7")

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 5
                            Text { text: "🖼️"; font.pixelSize: 12 }
                            Text {
                                text: "Uygula"
                                color: "#FFFFFF"
                                font.bold: true
                                font.pixelSize: 12
                            }
                        }

                        MouseArea {
                            id: applyMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.applyWallpaper(root.localFilePath)
                        }
                    }

                    // Sonraki
                    Rectangle {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        radius: 6
                        color: nextMouse.containsMouse && nextMouse.enabled ? "#313244" : "transparent"
                        opacity: root.currentIndex > 0 ? 1.0 : 0.4

                        Text {
                            anchors.centerIn: parent
                            text: "⏩"
                            font.pixelSize: 12
                        }

                        MouseArea {
                            id: nextMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: root.currentIndex > 0
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: root.selectImage(root.currentIndex - 1)
                        }
                    }

                    // Bugün
                    Rectangle {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        radius: 6
                        color: todayMouse.containsMouse ? "#313244" : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: "⏭️"
                            font.pixelSize: 12
                        }

                        MouseArea {
                            id: todayMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.selectImage(0)
                        }
                    }

                    // Rastgele
                    Rectangle {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        radius: 6
                        color: rndMouse.containsMouse ? "#313244" : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: "🎲"
                            font.pixelSize: 12
                        }

                        MouseArea {
                            id: rndMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.imageList && root.imageList.length > 0) {
                                    var r = Math.floor(Math.random() * root.imageList.length);
                                    root.selectImage(r);
                                }
                            }
                        }
                    }

                    // Klasör
                    Rectangle {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        radius: 6
                        color: folderMouse.containsMouse ? "#313244" : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: "📂"
                            font.pixelSize: 12
                        }

                        MouseArea {
                            id: folderMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openWallpaperFolder()
                        }
                    }
                }
            }

            // 5. AYARLAR
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 52
                radius: (typeof Style !== "undefined" && Style.radiusM) ? Style.radiusM : 8
                color: (typeof Color !== "undefined" && Color.surface) ? Color.surface : "#181825"
                border.color: (typeof Style !== "undefined" && Style.capsuleBorderColor) ? Style.capsuleBorderColor : "#313244"

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 12

                    RowLayout {
                        spacing: 6
                        Text {
                            text: "Oto-Uygula:"
                            color: (typeof Color !== "undefined" && Color.subtext) ? Color.subtext : "#a6adc8"
                            font.pixelSize: 11
                        }
                        Rectangle {
                            width: 38
                            height: 20
                            radius: 10
                            color: root.autoApply ? 
                                   ((typeof Color !== "undefined" && Color.accent) ? Color.accent : "#a6e3a1") : "#45475a"

                            Rectangle {
                                width: 16
                                height: 16
                                radius: 8
                                color: "#1e1e2e"
                                anchors.verticalCenter: parent.verticalCenter
                                x: root.autoApply ? 19 : 3
                                Behavior on x { NumberAnimation { duration: 150 } }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.autoApply = !root.autoApply;
                                    root.saveState();
                                }
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Çözünürlük
                    Rectangle {
                        width: 58
                        height: 22
                        radius: 5
                        color: resMouse.containsMouse ? "#45475a" : "#313244"

                        Text {
                            anchors.centerIn: parent
                            text: root.resolution
                            color: (typeof Color !== "undefined" && Color.text) ? Color.text : "#cdd6f4"
                            font.bold: true
                            font.pixelSize: 10
                        }

                        MouseArea {
                            id: resMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.resolution = (root.resolution === "UHD") ? "1920x1080" : "UHD";
                                root.saveState();
                                root.selectImage(root.currentIndex);
                            }
                        }
                    }

                    // Pazar / Bölge
                    Rectangle {
                        width: 58
                        height: 22
                        radius: 5
                        color: mktMouse.containsMouse ? "#45475a" : "#313244"

                        Text {
                            anchors.centerIn: parent
                            text: root.market.toUpperCase()
                            color: (typeof Color !== "undefined" && Color.text) ? Color.text : "#cdd6f4"
                            font.bold: true
                            font.pixelSize: 10
                        }

                        MouseArea {
                            id: mktMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.market === "tr-TR") root.market = "en-US";
                                else if (root.market === "en-US") root.market = "auto";
                                else root.market = "tr-TR";
                                root.saveState();
                                root.fetchBingArchive();
                            }
                        }
                    }
                }
            }
        }
    }
}
