// ============================================================================
// Bing Günlük Duvar Kağıdı Widget'ı (Quickshell)
//
// İşlevler:
//  • Bing'in günlük duvar kağıdını çeker, önbelleğe alır, uygular.
//  • Geçmiş günlere ve arşive erişim (offset tabanlı gezinme).
//  • Yerel önbellekten rastgele slayt gösterisi.
//  • Açılışta son indirilen resmi otomatik uygular.
//
// Bağımlılıklar: curl, bash, noctalia, wl-copy (opsiyonel), timeout (coreutils)
// ============================================================================

import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Qt.labs.folderlistmodel

ShellRoot {
    id: root

    // ==== Durum ====
    property int    currentDayOffset:   0
    property string currentImagePath:   ""
    property string currentDescription: ""
    property string statusText:         ""
    property bool   busy:               false
    property bool   slideshowActive:    false

    property string pendingDownloadPath: ""
    property string pendingDescription:  ""
    property string pendingFullUrl:      ""
    property string pendingFallbackUrl:  ""

    property string _pendingDescriptionPath: ""

    readonly property string cacheDir:
    Quickshell.env("HOME") + "/Resimler/BingWallpaper"

    readonly property string bingApiBase:
    "https://www.bing.com/HPImageArchive.aspx?format=js&idx="
    + root.currentDayOffset + "&n=1&mkt=tr-TR"

    // ==== Yardımcılar =======================================================

    function uapiUrlForDate(dateStr) {
        return "https://uapis.cn/api/v1/image/bing-daily/history?date="
        + dateStr + "&resolution=4k";
    }

    function targetDateString() {
        const d = new Date();
        d.setDate(d.getDate() - root.currentDayOffset);
        const y = d.getFullYear();
        const m = String(d.getMonth() + 1).padStart(2, '0');
        const day = String(d.getDate()).padStart(2, '0');
        return y + "-" + m + "-" + day;
    }

    function urlToPath(u) {
        const s = u.toString();
        const p = s.indexOf("file://") === 0 ? s.substring(7) : s;
        try { return decodeURIComponent(p); }
        catch (e) { return p; }
    }

    // ==== Açılışta son resmi göster + wallpaper yap ========================
    function applyLastWallpaper() {
        if (root.currentImagePath !== "") return;
        if (wallpaperFiles.count === 0)   return;
        if (root.busy)                     return;

        const lastUrl = wallpaperFiles.get(0, "fileUrl").toString();
        const lastPath = urlToPath(lastUrl);
        root.currentImagePath = lastUrl;
        root.loadDescriptionForImage(lastPath);
        root.statusText = "son resim: " + lastUrl.split("/").pop();
        root.applyWallpaper(lastPath);
        console.log("[bing] açılışta son resim uygulandı:", lastUrl);
    }

    // ==== Depo listesi ====================================================
    FolderListModel {
        id: wallpaperFiles
        folder: "file://" + root.cacheDir
        nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.webp"]
        showDirs: false
        sortField: FolderListModel.Name
        sortReversed: true

        onStatusChanged: {
            if (status === FolderListModel.Ready) {
                console.log("[bing] depo hazır:", count, "dosya");
                root.applyLastWallpaper();
            }
        }

        onCountChanged: root.applyLastWallpaper()
    }

    // ==== Açıklama oku ====================================================
    function loadDescriptionForImage(path) {
        root.currentDescription = "";

        if (readDescription.running) {
            root._pendingDescriptionPath = path;
            readDescription.running = false;
            return;
        }

        readDescription.command = ["cat", path + ".txt"];
        readDescription.running = true;
    }

    // ==== İndirme betiği ==================================================
    function startImageDownload() {
        const downloadScript = [
            'set -u',
            'mkdir -p -- "$1" || exit 10',
            'target="$2"',
            'tmp="${target}.part"',
            'is_jpeg() { [ -f "$1" ] && [ "$(od -An -tx1 -N3 "$1" 2>/dev/null | tr -d " ")" = "ffd8ff" ]; }',
            'if is_jpeg "$target"; then printf \'%s\' "$5" > "${target}.txt"; echo cached; exit 0; fi',
            'rm -f -- "$target" "$tmp"',
            'curl -fLsS --retry 2 --connect-timeout 20 --max-time 180 -A "Mozilla/5.0" -o "$tmp" "$3"',
            'if ! is_jpeg "$tmp"; then rm -f -- "$tmp"; ' +
            'curl -fLsS --retry 2 --connect-timeout 20 --max-time 180 -A "Mozilla/5.0" -o "$tmp" "$4" || exit 20; fi',
            'is_jpeg "$tmp" || { rm -f -- "$tmp"; echo "İndirilen dosya geçerli JPEG değil" >&2; exit 21; }',
            'mv -f -- "$tmp" "$target" || exit 22',
            'printf \'%s\' "$5" > "${target}.txt"',
            'echo downloaded'
        ].join("\n");

        downloadImage.command = [
            "bash", "-c", downloadScript, "bing-download",
            root.cacheDir,
            root.pendingDownloadPath,
            root.pendingFullUrl,
            root.pendingFallbackUrl,
            root.pendingDescription
        ];
        downloadImage.running = true;
    }

    // ==== Duvar kağıdı uygulama ===========================================
    // DÜZELTME: Eski asılı Process'i öldür, sonra yenisini başlat.
    // `bash -c` (login shell DEĞİL) + `timeout 10` kullan.
    function applyWallpaper(path) {
        // Önce retry'ı durdur.
        if (wallpaperRetryTimer.running) wallpaperRetryTimer.stop();

        // Asılı process'i öldür (onExited tetiklenirse yeniden retry
        // zamanlanabilir; aşağıda tekrar durduruyoruz).
        if (setWallpaper.running) {
            console.log("[bing] eski wallpaper-set öldürülüyor:", setWallpaper._path);
            setWallpaper.running = false;
        }

        // Kill'in yeniden zamanladığı retry'ı tekrar durdur.
        if (wallpaperRetryTimer.running) wallpaperRetryTimer.stop();
        if (wpTimeout.running)          wpTimeout.stop();

        setWallpaper._path     = path;
        setWallpaper._attempts = 0;
        setWallpaper.command   = [
            "bash", "-c",
            'timeout 10 noctalia msg wallpaper-set "$1"',
            "bing-wp", path
        ];
        setWallpaper.running = true;
        wpTimeout.restart();
    }

    // DÜZELTME: busy'yi burada serbest bırak — duvar kağıdı uygulaması
    // arka planda devam etsin, UI kilitli kalmasın.
    function commitDownload(path) {
        console.log("[bing] commit:", path);
        root.currentImagePath   = "file://" + path;
        root.currentDescription = root.pendingDescription;
        root.statusText         = "";
        root.busy               = false;   // ← KRİTİK DÜZELTME
        root.applyWallpaper(path);

        wallpaperFiles.folder = "";
        wallpaperFiles.folder = "file://" + root.cacheDir;
    }

    // ==== Arşivden çek ====================================================
    function fetchFromArchive(offset) {
        root.statusText = "arşivden alınıyor (açıklama Çince olabilir)…";
        archiveFetch.command = [
            "curl", "-sSfL", "--connect-timeout", "20", "--max-time", "90",
            "-A", "Mozilla/5.0",
            root.uapiUrlForDate(root.targetDateString())
        ];
        archiveFetch.running = true;
    }

    Component.onCompleted: console.log("[bing] cacheDir =", cacheDir)

    // ==== Açılışta klasör oluştur =========================================
    Process {
        id: ensureDir
        command: ["mkdir", "-p", root.cacheDir]
        running: true
        onExited: (code, status) => {
            console.log("[bing] mkdir exit:", code);
            if (code !== 0) {
                root.statusText = "önbellek klasörü oluşturulamadı";
                return;
            }
            wallpaperFiles.folder = "";
            wallpaperFiles.folder = "file://" + root.cacheDir;
            Qt.callLater(root.applyLastWallpaper);
        }
    }

    // ==== Saatlik kontrol =================================================
    Timer {
        id: bingCheckTimer
        interval: 60 * 60 * 1000
        running: true
        repeat: true
        onTriggered: {
            if (root.busy) return;
            root.currentDayOffset = 0;
            root.busy = true;
            root.statusText = "Bing görseli kontrol ediliyor…";
            fetchBingMeta.running = true;
        }
    }

    // ==== Slayt gösterisi =================================================
    Timer {
        id: slideshowTimer
        interval: 3600000
        running: root.slideshowActive
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (wallpaperFiles.count === 0) return;
            if (root.busy) return;

            const idx     = Math.floor(Math.random() * wallpaperFiles.count);
            const fileUrl = wallpaperFiles.get(idx, "fileUrl").toString();
            const path    = urlToPath(fileUrl);

            root.currentImagePath = fileUrl;
            root.loadDescriptionForImage(path);
            root.applyWallpaper(path);
        }
    }

    // ==== Bing resmi API ==================================================
    Process {
        id: fetchBingMeta
        running: false
        command: [
            "curl", "-sSfL", "--connect-timeout", "15", "--max-time", "45",
            "-A", "Mozilla/5.0",
            root.bingApiBase
        ]

        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: if (this.text.trim() !== "")
            console.log("[bing][api stderr]", this.text)
        }

        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const raw = this.text.trim();
                console.log("[bing] API yanıtı:", raw.length, "bayt");

                if (raw.length === 0) {
                    root.statusText = "Bing API boş yanıt verdi";
                    root.busy = false;
                    return;
                }

                try {
                    const data = JSON.parse(raw);
                    const img  = data.images && data.images[0];

                    if (!img || !img.urlbase) {
                        console.log("[bing] 8 gün penceresi dışı, arşive geçiliyor. offset =",
                                    root.currentDayOffset);
                        root.fetchFromArchive(root.currentDayOffset);
                        return;
                    }

                    const fullUrl     = "https://www.bing.com" + img.urlbase + "_UHD.jpg";
                    const fallbackUrl = "https://www.bing.com" + img.urlbase + "_1920x1080.jpg";
                    const startDate   = img.startdate || "unknown";
                    const idPart      = img.urlbase
                    .replace(/^\/th\?id=/, "")
                    .replace(/^OHR\./, "");
                    const safeFileName = (startDate + "-" + idPart + "_UHD.jpg")
                    .replace(/[^A-Za-z0-9._-]/g, "_");
                    const localPath = root.cacheDir + "/" + safeFileName;

                    root.pendingFullUrl     = fullUrl;
                    root.pendingFallbackUrl = fallbackUrl;
                    root.pendingDownloadPath = localPath;
                    root.pendingDescription = img.copyright || img.title || "";

                    console.log("[bing] hedef:", localPath);
                    console.log("[bing] URL:", fullUrl);
                    root.statusText = "indiriliyor…";
                    root.startImageDownload();
                } catch (e) {
                    console.log("[bing] JSON hatası:", e, raw.substring(0, 200));
                    root.statusText = "JSON hatası";
                    root.busy = false;
                }
            }
        }

        onExited: (code, status) => {
            console.log("[bing] API exit:", code, status);
            if (code !== 0) {
                root.statusText = "Bing API isteği başarısız";
                root.busy = false;
            }
        }
    }

    // ==== Arşiv ===========================================================
    Process {
        id: archiveFetch
        running: false

        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: if (this.text.trim() !== "")
            console.log("[bing][archive stderr]", this.text)
        }

        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const raw = this.text.trim();
                console.log("[bing] arşiv yanıtı:", raw.length, "bayt");

                if (raw.length === 0) {
                    root.statusText = "arşiv boş yanıt verdi";
                    root.busy = false;
                    return;
                }

                try {
                    const data = JSON.parse(raw);
                    const item = Array.isArray(data.items) ? data.items[0] : data;

                    if (!item || !item.image_url_4k) {
                        root.statusText = "Bu tarih için arşivde görsel yok";
                        root.busy = false;
                        return;
                    }

                    const fullUrl = item.image_url_4k;
                    const dateStr = (item.date || root.targetDateString()).replace(/-/g, "");
                    const idPart  = (fullUrl.match(/id=([^&]+)/)?.[1] || "bing")
                    .replace(/^OHR\./, "");
                    const safeName = (dateStr + "-" + idPart + "_UHD.jpg")
                    .replace(/[^A-Za-z0-9._-]/g, "_");
                    const localPath = root.cacheDir + "/" + safeName;

                    root.pendingFullUrl      = fullUrl;
                    root.pendingFallbackUrl  = fullUrl;
                    root.pendingDownloadPath = localPath;
                    root.pendingDescription  = item.copyright || item.title || "";

                    console.log("[bing] arşivden seçilen:", item.date, "→", localPath);
                    root.statusText = "indiriliyor…";
                    root.startImageDownload();
                } catch (e) {
                    console.log("[bing] arşiv parse hatası:", e, raw.substring(0, 200));
                    root.statusText = "arşiv hatası";
                    root.busy = false;
                }
            }
        }

        onExited: (code, status) => {
            if (code !== 0) {
                console.log("[bing] arşiv isteği başarısız:", code);
                root.statusText = "arşiv isteği başarısız";
                root.busy = false;
            }
        }
    }

    // ==== İndirme =========================================================
    Process {
        id: downloadImage
        running: false

        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: if (this.text.trim() !== "")
            console.log("[bing][download]", this.text.trim());
        }

        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: if (this.text.trim() !== "")
            console.log("[bing][curl stderr]", this.text);
        }

        onExited: (code, status) => {
            const path = root.pendingDownloadPath;
            console.log("[bing] download exit:", code, "path:", path);

            if (code === 0 && path !== "") {
                root.commitDownload(path);
            } else {
                root.statusText = "indirme hatası";
                root.busy = false;
            }
            root.pendingDownloadPath = "";
        }
    }

    // ==== Açıklama oku ====================================================
    Process {
        id: readDescription
        running: false

        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const t = this.text.trim();
                if (t !== "") root.currentDescription = t;
            }
        }

        onExited: (code, status) => {
            if (code !== 0) root.currentDescription = "";

            if (root._pendingDescriptionPath !== "") {
                const next = root._pendingDescriptionPath;
                root._pendingDescriptionPath = "";
                Qt.callLater(() => root.loadDescriptionForImage(next));
            }
        }
    }

    // ==== Duvar kağıdı uygulayıcı =========================================
    Process {
        id: setWallpaper
        running: false

        property string _path: ""
        property int    _attempts: 0

        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: if (this.text.trim() !== "")
            console.log("[bing][wallpaper stdout]", this.text.trim())
        }
        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: if (this.text.trim() !== "")
            console.log("[bing][wallpaper stderr]", this.text.trim())
        }

        onExited: (code, status) => {
            // DÜZELTME: timeout'u burada durdur.
            if (wpTimeout.running) wpTimeout.stop();

            console.log("[bing] wallpaper-set exit:", code,
                        "attempt:", _attempts, "path:", _path);

            if (code === 0) {
                _attempts = 0;
                root.busy = false;
                root.statusText = "";
                return;
            }

            if (_attempts < 15) {
                _attempts++;
                const delay = Math.min(200 * Math.pow(2, _attempts - 1), 3000);
                console.log("[bing] wallpaper-set retry", _attempts, "in", delay, "ms");
                wallpaperRetryTimer.interval = delay;
                wallpaperRetryTimer.start();
                return;
            }

            console.log("[bing] wallpaper-set", _attempts, "denemede başarısız");
            _attempts = 0;
            root.busy = false;
            root.statusText = "wallpaper uygulanamadı (noctalia?)";
        }
    }

    // ==== Duvar kağıdı uygulama timeout'u =================================
    // `timeout 10` çalışmazsa bile QML tarafında process'i öldür.
    Timer {
        id: wpTimeout
        interval: 12000
        repeat: false
        onTriggered: {
            if (setWallpaper.running) {
                console.log("[bing] wpTimeout (12s) — asılı wallpaper-set öldürülüyor");
                setWallpaper.running = false;
            }
        }
    }

    // ==== Duvar kağıdı retry ==============================================
    Timer {
        id: wallpaperRetryTimer
        repeat: false
        onTriggered: {
            // Aynı düzeltilmiş komut — login shell yok, timeout var.
            setWallpaper.command = [
                "bash", "-c",
                'timeout 10 noctalia msg wallpaper-set "$1"',
                "bing-wp", setWallpaper._path
            ];
            setWallpaper.running = true;
            wpTimeout.restart();
        }
    }

    // ==== BUSY WATCHDOG ===================================================
    // Son çare: busy 5 dakikadan uzun süre kilitliyse her şeyi sıfırla.
    Timer {
        id: busyWatchdog
        interval: 300000          // 5 dakika
        running: root.busy
        repeat: false
        onTriggered: {
            console.log("[bing] WATCHDOG: busy 5dk kilitli, zorla sıfırlanıyor");
            if (setWallpaper.running)         setWallpaper.running         = false;
            if (downloadImage.running)        downloadImage.running        = false;
            if (fetchBingMeta.running)        fetchBingMeta.running        = false;
            if (archiveFetch.running)         archiveFetch.running         = false;
            if (wpTimeout.running)            wpTimeout.stop();
            if (wallpaperRetryTimer.running)  wallpaperRetryTimer.stop();
            root.busy       = false;
            root.statusText = "işlem zaman aşımı";
        }
    }

    // ==== Panoya kopyala ==================================================
    Process {
        id: copyProcess
        running: false
        onExited: (code, status) => {
            if (code !== 0) root.statusText = "kopyalanamadı (wl-clipboard?)";
            else            root.statusText = "panoya kopyalandı";
        }
    }

    // ==== Widget ==========================================================
    PanelWindow {
        id: panel
        anchors.left: true
        anchors.top:  true
        margins.left: 10
        margins.top:  200                    // ← panel.screen bağımlılığı silindi

        implicitWidth:  300
        implicitHeight: 265
        color: "transparent"

        WlrLayershell.layer:          WlrLayer.Bottom        // ← Bottom → Top
        WlrLayershell.namespace:      "quickshell-bing-slideshow"
        WlrLayershell.keyboardFocus:  WlrKeyboardFocus.OnDemand   // ← eklendi
        WlrLayershell.exclusiveZone:  -1                  // ← eklendi

        Rectangle {
            anchors.fill: parent
            radius: 12
            color:        Qt.rgba(0.7, 0, 0, 1)
            border.color: Qt.rgba(1, 1, 1, 1)
            border.width: 3

            ColumnLayout {
                anchors.fill:    parent
                anchors.margins: 12
                spacing: 8

                // --- Resim alanı ---
                Rectangle {
                    Layout.fillWidth:  true
                    Layout.fillHeight: true
                    radius: 8
                    color: Qt.rgba(0.5, 0, 0, 1)
                    clip: true

                    Image {
                        anchors.fill:    parent
                        anchors.margins: 4
                        source:          root.currentImagePath
                        fillMode:        Image.PreserveAspectFit
                        asynchronous:    true
                        cache:           true
                        smooth:          true
                    }

                    BusyIndicator {
                        anchors.centerIn: parent
                        running: root.busy
                        visible: running
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: root.currentImagePath === "" && !root.busy
                        text: "▶▶| ile Bing arka planı indir"
                        color: "#888"
                        font.pixelSize: 11
                        horizontalAlignment: Text.AlignHCenter
                    }

                    Text {
                        anchors.right:  parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 6
                        text: root.statusText
                        color: "#666"
                        font.pixelSize: 9
                    }
                }

                // --- Açıklama satırı ---
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    visible: root.currentDescription !== ""

                    Text {
                        Layout.fillWidth: true
                        text: root.currentDescription
                        color: "#c9d1d9"
                        font.pixelSize: 10
                        wrapMode: Text.WordWrap
                        elide:    Text.ElideRight
                        maximumLineCount: 3
                        Layout.preferredHeight: 42
                    }

                    Rectangle {
                        implicitWidth:  22
                        implicitHeight: 22
                        radius: 4
                        color: copyHover.hovered
                        ? Qt.rgba(1, 1, 1, 0.14)
                        : Qt.rgba(1, 1, 1, 0.06)

                        Text {
                            anchors.centerIn: parent
                            text: "⧉"
                            color: "#e6edf3"
                            font.pixelSize: 11
                        }

                        HoverHandler { id: copyHover }
                        TapHandler {
                            onTapped: {
                                copyProcess.command = ["wl-copy", root.currentDescription];
                                copyProcess.running = true;
                            }
                        }
                    }
                }

                // --- Gezinme ve slayt kontrolü ---
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    NavButton {
                        label: "◀◀"
                        isEnabled: !root.busy
                        onClicked: {
                            root.currentDayOffset += 1;
                            root.busy = true;
                            root.statusText = "önceki gün getiriliyor…";
                            fetchBingMeta.running = true;
                        }
                    }

                    NavButton {
                        label: "▶▶"
                        isEnabled: !root.busy && root.currentDayOffset > 0
                        onClicked: {
                            root.currentDayOffset -= 1;
                            root.busy = true;
                            root.statusText = "sonraki gün getiriliyor…";
                            fetchBingMeta.running = true;
                        }
                    }

                    NavButton {
                        label: "▶▶|"
                        isEnabled: !root.busy
                        onClicked: {
                            root.currentDayOffset = 0;
                            root.busy = true;
                            root.statusText = "bugünkü Bing görseli alınıyor…";
                            fetchBingMeta.running = true;
                        }
                    }

                    Item { Layout.fillWidth: true }

                    RowLayout {
                        spacing: 6

                        Text {
                            text: "Slayt"
                            color: "#c9d1d9"
                            font.pixelSize: 11
                        }

                        Rectangle {
                            implicitWidth:  18
                            implicitHeight: 18
                            radius: 4
                            color: root.slideshowActive
                            ? Qt.rgba(0.49, 0.9, 0.53, 0.85)
                            : (cbHover.hovered
                            ? Qt.rgba(1, 1, 1, 0.14)
                            : Qt.rgba(1, 1, 1, 0.06))
                            border.color: Qt.rgba(1, 1, 1, 0.2)
                            border.width: 1

                            Text {
                                anchors.centerIn: parent
                                text: "✓"
                                color: "#0d1117"
                                font.pixelSize: 12
                                font.bold: true
                                visible: root.slideshowActive
                            }

                            HoverHandler { id: cbHover }
                            TapHandler {
                                onTapped: root.slideshowActive = !root.slideshowActive
                            }
                        }
                    }
                }
            }
        }
    }

    // ==== Yeniden kullanılabilir gezinme butonu ===========================
    component NavButton: Rectangle {
        id: btn
        property string label:     ""
        property bool   isEnabled: true
        signal clicked()

        implicitWidth:  42
        implicitHeight: 26
        radius: 6
        color: (mouse.containsMouse && btn.isEnabled)
        ? Qt.rgba(1, 1, 1, 0.14)
        : Qt.rgba(1, 1, 1, 0.06)
        border.color: Qt.rgba(1, 1, 1, 0.08)
        opacity: btn.isEnabled ? 1.0 : 0.35

        Behavior on color { ColorAnimation { duration: 100 } }

        Text {
            anchors.centerIn: parent
            text: btn.label
            color: "#e6edf3"
            font.pixelSize: 11
            font.family: "monospace"
            font.weight: Font.Medium
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: btn.isEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: if (btn.isEnabled) btn.clicked()
        }
    }
}
