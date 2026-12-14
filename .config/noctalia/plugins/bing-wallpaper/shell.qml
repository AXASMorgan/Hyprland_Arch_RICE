// =============================================================================
// BingWallpaper Quickshell Widget (Noctalia Masaüstü Uyumlu)
// Dosya: BingWallpaper/shell.qml
// Açıklama: Bing Günün Duvar Kağıdı arşivini çeken, önizleyen ve
// Noctalia Shell (Wayland) masaüstüne doğrudan uygulayan widget.
// =============================================================================

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import qs.Commons
import qs.Widgets

PanelWindow {
    id: rootWindow

    // --- PENCERE VE KATMAN KONFİGÜRASYONU ---
    anchors {
        top: true
        right: true
    }
    margins {
        top: 36
        right: 36
    }

    // Katlanabilir boyutlandırma desteği
    property bool isCollapsed: false
    implicitWidth: 360
    implicitHeight: isCollapsed ? 60 : 520
    color: "transparent"

    // Masaüstü katmanı: Noctalia masaüstü pencerelerinin arkasında
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "noctalia:bingwallpaper"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore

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

    // Görsel öğesi referansı (Dışarıdan erişim için alias)
    property alias previewImage: previewImage

    // --- YARDIMCI VE ÇEKİRDEK FONKSİYONLAR ---

    // Tarihi YYYYMMDD formatından GG.AA.YYYY formatına çevirir
    function formatDate(raw) {
        if (!raw || raw.length < 8) return "";
        var y = raw.substring(0, 4);
        var m = raw.substring(4, 6);
        var d = raw.substring(6, 8);
        return d + "." + m + "." + y;
    }

    // Bing urlbase'inden güvenli yerel dosya yolu üretir
    function getLocalFilename(img, res) {
        if (!img || !img.urlbase) return "";
        var base = img.urlbase.replace(/^.*[\\\/]?th\?id=OHR\./, "").replace(/[\/\\?%*:|"<>]/g, "_");
        return picturesDir + "/" + img.startdate + "-" + base + "_" + res + ".jpg";
    }

    // Bing Yüksek Kaliteli İndirme URL'si üretir
    function getDownloadUrl(img, res) {
        if (!img || !img.urlbase) return "";
        return "https://www.bing.com" + img.urlbase + "_" + res + ".jpg&qlt=100";
    }

    // Bing API'sinden 8 günlük güncel arşivi çeker
    function fetchBingArchive() {
        statusText = "Güncelleniyor...";
        statusColor = "#89b4fa"; // Mavi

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
                            rootWindow.imageList = data.images;
                            rootWindow.statusText = "Senkronize";
                            rootWindow.statusColor = "#a6e3a1";
                            // İlk görseli seç ve kontrol et
                            selectImage(0);
                        } else {
                            rootWindow.statusText = "Veri boş";
                            rootWindow.statusColor = "#fab387";
                        }
                    } catch (e) {
                        rootWindow.statusText = "Ayrıştırma hatası";
                        rootWindow.statusColor = "#f38ba8";
                    }
                } else {
                    rootWindow.statusText = "Ağ hatası (" + xhr.status + ")";
                    rootWindow.statusColor = "#f38ba8";
                }
            }
        };
        xhr.send();
    }

    // Belirli bir indeksteki görseli seçer ve gerekirse indirir
    function selectImage(idx) {
        if (!imageList || imageList.length === 0) return;
        if (idx < 0) idx = 0;
        if (idx >= imageList.length) idx = imageList.length - 1;

        currentIndex = idx;
        var img = imageList[currentIndex];
        var targetFile = getLocalFilename(img, resolution);
        localFilePath = targetFile;

        // Dosya var mı kontrol et, yoksa indir
        checkFileExistsAndDownload(targetFile, img);
    }

    // Dosyanın varlığını test eder; yoksa curl ile indirir
    function checkFileExistsAndDownload(filePath, img) {
        fileCheckProcess.command = ["sh", "-c", "test -s \"$1\" && echo 'EXISTS' || echo 'MISSING'", "sh", filePath];
        fileCheckProcess.targetPath = filePath;
        fileCheckProcess.targetImage = img;
        fileCheckProcess.running = false;
        fileCheckProcess.running = true;
    }

    // Görseli curl ile asenkron indirir (UHD başarısız olursa 1080p fallback desteğiyle)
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

    // Favori durumunu değiştirir
    function toggleFavorite() {
        if (!currentImage) return;
        var key = currentImage.urlbase;
        var idx = favorites.indexOf(key);
        var list = favorites.slice(); // Klonla
        if (idx === -1) {
            list.push(key);
        } else {
            list.splice(idx, 1);
        }
        favorites = list;
        saveState();
    }

    // Harici sistem araçlarını tetikler
    function openImageInViewer() {
        if (localFilePath) Quickshell.execDetached(["xdg-open", localFilePath]);
    }

    function openInfoInBrowser() {
        if (infoLinkUrl) Quickshell.execDetached(["xdg-open", infoLinkUrl]);
    }

    function openWallpaperFolder() {
        Quickshell.execDetached(["xdg-open", picturesDir]);
    }

    // Durumu diske güvenli şekilde kaydeder / yükler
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

    // --- ARKA PLAN SÜREÇLERİ (PROCESS) ---

    // Dosya varlık kontrol süreci
    Process {
        id: fileCheckProcess
        property string targetPath: ""
        property var targetImage: null

        stdout: StdioCollector {
            onStreamFinished: {
                // Yarış durumunu engelle: Sadece şu anki seçili görselin kontrolü bitmişse devam et
                if (fileCheckProcess.targetPath !== rootWindow.localFilePath) return;

                var res = text.trim();
                if (res === "EXISTS") {
                    rootWindow.localFilePath = fileCheckProcess.targetPath;
                    if (rootWindow.autoApply && rootWindow.currentIndex === 0) {
                        rootWindow.applyWallpaper(fileCheckProcess.targetPath);
                    }
                } else {
                    // Dosya yerelde yok, indir
                    rootWindow.downloadImage(fileCheckProcess.targetImage, fileCheckProcess.targetPath);
                }
            }
        }
    }

    // Dosya indirici curl süreci (Fallback korumalı)
    Process {
        id: downloaderProcess
        property string targetPath: ""
        property var targetImage: null
        property string attemptedResolution: "UHD"

        onExited: function(code) {
            rootWindow.isDownloading = false;
            if (code === 0) {
                rootWindow.statusText = "İndirildi";
                rootWindow.statusColor = "#a6e3a1";
                rootWindow.localFilePath = downloaderProcess.targetPath;

                // Sadece bugün seçiliyse otomatik duvar kağıdı yap
                if (rootWindow.autoApply && rootWindow.currentIndex === 0) {
                    rootWindow.applyWallpaper(downloaderProcess.targetPath);
                }
            } else {
                // Eğer UHD indirilemediyse (404), 1080p fallback dene
                if (downloaderProcess.attemptedResolution === "UHD" && downloaderProcess.targetImage) {
                    rootWindow.statusText = "1080p deneniyor...";
                    rootWindow.statusColor = "#fab387";
                    var fallbackPath = rootWindow.getLocalFilename(downloaderProcess.targetImage, "1920x1080");
                    rootWindow.downloadImage(downloaderProcess.targetImage, fallbackPath, "1920x1080");
                } else {
                    rootWindow.statusText = "İndirme Hatası";
                    rootWindow.statusColor = "#f38ba8";
                }
            }
        }
    }

    // Durum yükleme süreci
    Process {
        id: stateLoaderProcess
        command: ["sh", "-c", "cat \"$1/bing_state.json\" 2>/dev/null || echo '{}'", "sh", rootWindow.picturesDir]

        stdout: StdioCollector {
            onStreamFinished: {
                if (text && text.trim().length > 0) {
                    try {
                        var obj = JSON.parse(text.trim());
                        if (obj.favorites) rootWindow.favorites = obj.favorites;
                        if (obj.resolution) rootWindow.resolution = obj.resolution;
                        if (obj.market) rootWindow.market = obj.market;
                        if (obj.autoApply !== undefined) rootWindow.autoApply = obj.autoApply;
                    } catch(e) {}
                }
                // Durum yüklendikten sonra ilk API çağrısını başlat
                rootWindow.fetchBingArchive();
            }
        }
    }

    // --- ZAMANLAYICILAR (TIMER) ---

    // Başlangıç zamanlayıcısı (Masaüstü ve ağ hazır olunca yükler)
    Timer {
        id: startupTimer
        interval: 1200
        running: true
        repeat: false
        onTriggered: rootWindow.loadState()
    }

    // Periyodik kontrol: 4 saatte bir Bing'i yokla
    Timer {
        interval: 14400000
        running: true
        repeat: true
        onTriggered: rootWindow.fetchBingArchive()
    }

    // Shuffle zamanlayıcısı (Rastgele mod aktifse)
    Timer {
        id: shuffleTimer
        interval: rootWindow.shuffleIntervalSec * 1000
        running: rootWindow.shuffleMode
        repeat: true
        onTriggered: {
            if (rootWindow.imageList && rootWindow.imageList.length > 0) {
                var rnd = Math.floor(Math.random() * rootWindow.imageList.length);
                rootWindow.selectImage(rnd);
            }
        }
    }

    // --- GÖRSEL ARAYÜZ (UI BİLEŞENLERİ - NOCTALIA THEMED) ---

    Rectangle {
        id: mainCard
        anchors.fill: parent
        radius: (typeof Style !== "undefined" && Style.radiusL) ? Style.radiusL : 16
        color: (typeof Color !== "undefined" && Color.background) ? Color.background : "#E6181825"
        border.color: (typeof Style !== "undefined" && Style.capsuleBorderColor) ? Style.capsuleBorderColor : "#313244"
        border.width: 1

        // Kart içi dikey hiyerarşi
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            // 1. ÜST BAŞLIK VE DURUM ALANI
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                // Bing Logosu / İkonu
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
                            color: rootWindow.statusColor
                        }
                        Text {
                            text: rootWindow.statusText
                            color: (typeof Color !== "undefined" && Color.subtext) ? Color.subtext : "#a6adc8"
                            font.pixelSize: 11
                        }
                    }
                }

                // Katla / Aç Butonu
                Rectangle {
                    width: 28
                    height: 28
                    radius: (typeof Style !== "undefined" && Style.radiusS) ? Style.radiusS : 6
                    color: collapseMouse.containsMouse ? 
                           ((typeof Color !== "undefined" && Color.mHover) ? Color.mHover : "#45475a") : 
                           ((typeof Style !== "undefined" && Style.capsuleColor) ? Style.capsuleColor : "#313244")

                    Text {
                        anchors.centerIn: parent
                        text: rootWindow.isCollapsed ? "🔽" : "🔼"
                        font.pixelSize: 11
                    }

                    MouseArea {
                        id: collapseMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: rootWindow.isCollapsed = !rootWindow.isCollapsed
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
                        onClicked: rootWindow.fetchBingArchive()
                    }
                }
            }

            // KATLANABİLİR BÖLÜM (Görsel, Bilgiler, Butonlar ve Ayarlar)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10
                visible: !rootWindow.isCollapsed

                // 2. GÖRSEL ÖNİZLEME (16:9 Oranında)
                Rectangle {
                    id: imageContainer
                    Layout.fillWidth: true
                    Layout.preferredHeight: 186
                    radius: (typeof Style !== "undefined" && Style.radiusM) ? Style.radiusM : 10
                    clip: true
                    color: "#11111b"
                    border.color: (typeof Style !== "undefined" && Style.capsuleBorderColor) ? Style.capsuleBorderColor : "#45475a"
                    border.width: 1

                    Image {
                        id: previewImage
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        source: rootWindow.localFilePath ? ("file://" + rootWindow.localFilePath) : ""

                        // Yükleniyor animasyonu
                        BusyIndicator {
                            anchors.centerIn: parent
                            running: rootWindow.isDownloading || previewImage.status === Image.Loading
                            visible: running
                        }
                    }

                    // Çözünürlük Rozeti (Sol Üst)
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
                            text: rootWindow.resolution === "UHD" ? "4K UHD" : "1080p"
                            color: (typeof Color !== "undefined" && Color.accent) ? Color.accent : "#89dceb"
                            font.bold: true
                            font.pixelSize: 10
                        }
                    }

                    // Gün Sırası Rozeti (Sağ Üst)
                    Rectangle {
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: 8
                        width: rootWindow.currentIndex === 0 ? 54 : 42
                        height: 20
                        radius: 4
                        color: rootWindow.currentIndex === 0 ? "#CC008ad7" : "#CC313244"

                        Text {
                            anchors.centerIn: parent
                            text: rootWindow.currentIndex === 0 ? "BUGÜN" : (rootWindow.currentIndex + ". Gün")
                            color: "#FFFFFF"
                            font.bold: true
                            font.pixelSize: 10
                        }
                    }

                    // Tıklanınca Varsayılan Görüntüleyicide Aç
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        hoverEnabled: true
                        onClicked: rootWindow.openImageInViewer()

                        Rectangle {
                            anchors.fill: parent
                            color: "#22FFFFFF"
                            visible: parent.containsMouse
                        }
                    }
                }

                // 3. BAŞLIK, TELİF VE TARİH METİNLERİ
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3

                    // Başlık
                    Text {
                        text: rootWindow.imageTitle
                        color: (typeof Color !== "undefined" && Color.text) ? Color.text : "#cdd6f4"
                        font.bold: true
                        font.pixelSize: 13
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        maximumLineCount: 2
                        wrapMode: Text.WordWrap
                    }

                    // Telif ve Çekim Bilgisi
                    Text {
                        text: rootWindow.copyrightText
                        color: (typeof Color !== "undefined" && Color.subtext) ? Color.subtext : "#a6adc8"
                        font.pixelSize: 11
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }

                    // Tarih ve Detay Linki
                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: "📅 " + rootWindow.dateString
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
                                onClicked: rootWindow.openInfoInBrowser()
                            }
                        }
                    }
                }

                // 4. KONTROL VE EYLEM ÇUBUĞU (ACTION BAR)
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

                        // Favori Butonu
                        Rectangle {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            radius: 6
                            color: favMouse.containsMouse ? "#313244" : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: rootWindow.isFavorite ? "❤️" : "🤍"
                                font.pixelSize: 14
                            }

                            MouseArea {
                                id: favMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: rootWindow.toggleFavorite()
                            }
                        }

                        // Önceki Gün (Geriye git)
                        Rectangle {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            radius: 6
                            color: prevMouse.containsMouse && prevMouse.enabled ? "#313244" : "transparent"
                            opacity: rootWindow.currentIndex < (rootWindow.imageList.length - 1) ? 1.0 : 0.4

                            Text {
                                anchors.centerIn: parent
                                text: "⏪"
                                font.pixelSize: 12
                            }

                            MouseArea {
                                id: prevMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: rootWindow.currentIndex < (rootWindow.imageList.length - 1)
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: rootWindow.selectImage(rootWindow.currentIndex + 1)
                            }
                        }

                        // DUVAR KAĞIDI YAP (Ana Buton)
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
                                Text {
                                    text: "🖼️"
                                    font.pixelSize: 12
                                }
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
                                onClicked: rootWindow.applyWallpaper(rootWindow.localFilePath)
                            }
                        }

                        // Sonraki Gün (İleriye git)
                        Rectangle {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            radius: 6
                            color: nextMouse.containsMouse && nextMouse.enabled ? "#313244" : "transparent"
                            opacity: rootWindow.currentIndex > 0 ? 1.0 : 0.4

                            Text {
                                anchors.centerIn: parent
                                text: "⏩"
                                font.pixelSize: 12
                            }

                            MouseArea {
                                id: nextMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: rootWindow.currentIndex > 0
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: rootWindow.selectImage(rootWindow.currentIndex - 1)
                            }
                        }

                        // Bugün (Güncele dön)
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
                                onClicked: rootWindow.selectImage(0)
                            }
                        }

                        // Rastgele (Shuffle)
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
                                    if (rootWindow.imageList && rootWindow.imageList.length > 0) {
                                        var r = Math.floor(Math.random() * rootWindow.imageList.length);
                                        rootWindow.selectImage(r);
                                    }
                                }
                            }
                        }

                        // Klasörü Aç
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
                                onClicked: rootWindow.openWallpaperFolder()
                            }
                        }
                    }
                }

                // 5. HIZLI AYARLAR BÖLÜMÜ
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

                        // Otomatik Uygulama Toggle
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
                                color: rootWindow.autoApply ? 
                                       ((typeof Color !== "undefined" && Color.accent) ? Color.accent : "#a6e3a1") : "#45475a"

                                Rectangle {
                                    width: 16
                                    height: 16
                                    radius: 8
                                    color: "#1e1e2e"
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: rootWindow.autoApply ? 19 : 3
                                    Behavior on x { NumberAnimation { duration: 150 } }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        rootWindow.autoApply = !rootWindow.autoApply;
                                        rootWindow.saveState();
                                    }
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Çözünürlük Seçici (UHD / 1080p)
                        Rectangle {
                            width: 58
                            height: 22
                            radius: 5
                            color: resMouse.containsMouse ? "#45475a" : "#313244"

                            Text {
                                anchors.centerIn: parent
                                text: rootWindow.resolution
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
                                    rootWindow.resolution = (rootWindow.resolution === "UHD") ? "1920x1080" : "UHD";
                                    rootWindow.saveState();
                                    rootWindow.selectImage(rootWindow.currentIndex);
                                }
                            }
                        }

                        // Pazar / Bölge Butonu
                        Rectangle {
                            width: 58
                            height: 22
                            radius: 5
                            color: mktMouse.containsMouse ? "#45475a" : "#313244"

                            Text {
                                anchors.centerIn: parent
                                text: rootWindow.market.toUpperCase()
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
                                    if (rootWindow.market === "tr-TR") rootWindow.market = "en-US";
                                    else if (rootWindow.market === "en-US") rootWindow.market = "auto";
                                    else rootWindow.market = "tr-TR";
                                    rootWindow.saveState();
                                    rootWindow.fetchBingArchive();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
