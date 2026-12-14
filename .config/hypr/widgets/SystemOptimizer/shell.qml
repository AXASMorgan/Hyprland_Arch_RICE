import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: root

    anchors {
        right: true
        bottom: true
    }

    width: 250
    height: 340

    color: "transparent"
    focusable: false

    WlrLayershell.layer: WlrLayer.Bottom

    property int optimizePercent: 0
    property string reclaimable: "Taranıyor..."
    property string totalCache: ""
    property string statusMessage: "Sistem taranıyor..."
    property bool busy: false
    property bool showProcesses: false

    property var checks: []
    property var processes: []
    property var scanErrors: []

    property string scanOutput: ""
    property string scanError: ""
    property string optimizeOutput: ""
    property string optimizeError: ""
    property string stopOutput: ""
    property string stopError: ""

    property int lastStoppedPid: -1
    property int stopRetryCount: 0

    readonly property string scriptPath: "./optimizer.py"

    Behavior on optimizePercent {
        NumberAnimation { duration: 900; easing.type: Easing.OutCubic }
    }

    Timer {
        id: refreshTimer
        interval: 1200
        repeat: false
        onTriggered: root.startScan()
    }

    function updateScan(data) {
        if (!data || data.percent === undefined) {
            statusMessage = (data && data.message)
            ? data.message
            : "Tarama sonucu okunamadı."
            return
        }

        optimizePercent = data.percent
        checks = data.checks || []
        processes = data.processes || []
        scanErrors = data.scan_errors || []

        if (checks.length > 0) {
            reclaimable = checks[0].value
            totalCache = checks[0].detail
        }

        if (lastStoppedPid > 0) {
            var stillAlive = false
            for (var i = 0; i < processes.length; i++) {
                if (processes[i].pid === lastStoppedPid) {
                    stillAlive = true
                    break
                }
            }

            if (stillAlive) {
                if (stopRetryCount < 3) {
                    stopRetryCount++
                    statusMessage = "Uygulama hâlâ kapanıyor... ("
                    + stopRetryCount + "/3)"
                    refreshTimer.interval = 1200 + stopRetryCount * 800
                    refreshTimer.restart()
                    return
                } else {
                    statusMessage = "Uygulama kapanmadı. Tekrar deneyin."
                    lastStoppedPid = -1
                    stopRetryCount = 0
                    return
                }
            } else {
                lastStoppedPid = -1
                stopRetryCount = 0
            }
        }

        statusMessage = scanErrors.length > 0
        ? "Bazı kontroller tamamlanamadı: "
        + String(scanErrors[0]).split("\n").pop()
        : "Sistem güncel olarak tarandı."
    }

    function processOutput(raw, operation) {
        const output = raw.trim()

        if (output.length === 0) {
            let errorText = ""
            if (operation === "scan")
                errorText = scanError.trim()
                else if (operation === "optimize")
                    errorText = optimizeError.trim()
                    else
                        errorText = stopError.trim()

                        statusMessage = errorText.length > 0
                        ? "İşlem hatası: " + errorText.split("\n").pop()
                        : "Python boş çıktı döndürdü."

                        console.error("SystemOptimizer boş stdout:", operation, "stderr:", errorText)
                        return
        }

        try {
            const data = JSON.parse(output)

            if (operation === "optimize") {
                if (data.success && data.scan) {
                    updateScan(data.scan)
                    statusMessage = data.message || "Optimizasyon tamamlandı."
                } else {
                    statusMessage = data.message || "Optimizasyon başarısız."
                }
            } else if (operation === "stop") {
                if (data.success) {
                    statusMessage = data.message

                    if (lastStoppedPid > 0) {
                        var newList = []
                        for (var i = 0; i < processes.length; i++) {
                            if (processes[i].pid !== lastStoppedPid) {
                                newList.push(processes[i])
                            }
                        }
                        processes = newList
                    }

                    stopRetryCount = 0
                    refreshTimer.interval = 1200
                    refreshTimer.restart()
                } else {
                    statusMessage = data.message || "Uygulama kapatılamadı."
                    lastStoppedPid = -1
                    stopRetryCount = 0
                }
            } else {
                updateScan(data)
            }
        } catch (error) {
            statusMessage = "JSON ayrıştırma hatası."
            console.error("SystemOptimizer ham çıktı:", output)
            console.error("SystemOptimizer JSON hatası:", error)
        }
    }

    function startScan() {
        if (scanProcess.running || optimizeProcess.running || stopProcessProc.running)
            return
            scanOutput = ""
            scanError = ""
            busy = true
            statusMessage = (lastStoppedPid > 0 && stopRetryCount > 0)
            ? "Uygulama hâlâ kapanıyor..."
            : "Sistem taranıyor..."
            scanProcess.running = true
    }

    function startOptimization() {
        if (busy || scanProcess.running || optimizeProcess.running || stopProcessProc.running)
            return
            lastStoppedPid = -1
            stopRetryCount = 0
            optimizeOutput = ""
            optimizeError = ""
            busy = true
            statusMessage = "Yetim paketler ve önbellek temizleniyor..."
            optimizeProcess.running = true
    }

    function stopApplication(pid, startTicks) {
        if (busy || scanProcess.running || optimizeProcess.running || stopProcessProc.running)
            return
            stopOutput = ""
            stopError = ""
            lastStoppedPid = pid
            stopRetryCount = 0
            stopProcessProc.command = [
                "/usr/bin/python",
                root.scriptPath,
                "stop",
                String(pid),
                String(startTicks)
            ]
            busy = true
            statusMessage = "Uygulama kapatılıyor..."
            stopProcessProc.running = true
    }

    Process {
        id: scanProcess
        command: ["/usr/bin/python", root.scriptPath, "scan"]
        workingDirectory: "/home/axas/.config/hypr/widgets/SystemOptimizer"
        environment: ({
            "HOME": "/home/axas",
            "USER": "axas",
            "PATH": "/usr/local/sbin:/usr/local/bin:/usr/bin:/bin",
            "LANG": "tr_TR.UTF-8"
        })
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: data => { root.scanOutput += data + "\n" }
        }
        stderr: SplitParser {
            splitMarker: "\n"
            onRead: data => { root.scanError += data + "\n" }
        }
        onExited: (code, status) => {
            root.busy = false
            if (code !== 0) {
                const detail = root.scanError.trim()
                root.statusMessage = detail.length > 0
                ? "Tarama hatası: " + detail.split("\n").pop()
                : "Tarama başarısız: " + code
                return
            }
            root.processOutput(root.scanOutput, "scan")
        }
    }

    Process {
        id: optimizeProcess
        workingDirectory: "/home/axas/.config/hypr/widgets/SystemOptimizer"
        environment: ({
            "HOME": "/home/axas",
            "USER": "axas",
            "PATH": "/usr/local/sbin:/usr/local/bin:/usr/bin:/bin",
            "LANG": "tr_TR.UTF-8"
        })
        command: ["/usr/bin/python", root.scriptPath, "optimize"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: data => { root.optimizeOutput += data + "\n" }
        }
        stderr: SplitParser {
            splitMarker: "\n"
            onRead: data => { root.optimizeError += data + "\n" }
        }
        onExited: (code, status) => {
            root.busy = false
            if (code !== 0) {
                const detail = root.optimizeError.trim()
                root.statusMessage = detail.length > 0
                ? "Optimizasyon hatası: " + detail.split("\n").pop()
                : "Optimizasyon başarısız: " + code
                return
            }
            root.processOutput(root.optimizeOutput, "optimize")
        }
    }

    Process {
        id: stopProcessProc
        workingDirectory: "/home/axas/.config/hypr/widgets/SystemOptimizer"
        environment: ({
            "HOME": "/home/axas",
            "USER": "axas",
            "PATH": "/usr/local/sbin:/usr/local/bin:/usr/bin:/bin",
            "LANG": "tr_TR.UTF-8"
        })
        command: []
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: data => { root.stopOutput += data + "\n" }
        }
        stderr: SplitParser {
            splitMarker: "\n"
            onRead: data => { root.stopError += data + "\n" }
        }
        onExited: (code, status) => {
            root.busy = false
            if (code !== 0) {
                const detail = root.stopError.trim()
                root.statusMessage = detail.length > 0
                ? "Kapatma hatası: " + detail.split("\n").pop()
                : "Uygulama kapatılamadı: " + code
                root.lastStoppedPid = -1
                root.stopRetryCount = 0
                return
            }
            root.processOutput(root.stopOutput, "stop")
        }
    }

    Component.onCompleted: {
        entranceAnim.start()
        startScan()
    }

    // ==================== ANA GÖRSEL ====================
    Item {
        id: wholeWidget
        anchors.fill: parent
        scale: 0.85
        opacity: 0
        transformOrigin: Item.Center

        ParallelAnimation {
            id: entranceAnim
            NumberAnimation { target: wholeWidget; property: "scale"; to: 1.0; duration: 450; easing.type: Easing.OutBack }
            NumberAnimation { target: wholeWidget; property: "opacity"; to: 1.0; duration: 300 }
        }

        // ==================== ÜST: DAİRE GRUBU (250×250) ====================
        Item {
            id: circleGroup
            width: 250
            height: 250
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter

            // Dış halka ışıması
            Rectangle {
                anchors.centerIn: parent
                width: 248; height: 248; radius: 124
                color: "transparent"
                border.width: 4
                border.color: "#FFF"
            }

            // Ana daire arka plan
            Rectangle {
                anchors.centerIn: parent
                width: 240; height: 240; radius: 120
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#FFF" }
                    GradientStop { position: 0.25; color: "#A00" }
                    GradientStop { position: 0.50; color: "#000" }
                    GradientStop { position: 0.75; color: "#A00" }
                    GradientStop { position: 1.0; color: "#FFF" }
                }
                border.width: 2
                border.color: "#FFF"
            }

            // İlerleme halkası (canvas)
            Canvas {
                id: progressRing
                anchors.centerIn: parent
                width: 230; height: 230

                onPaint: {
                    const ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)

                    const cx = width / 2
                    const cy = height / 2
                    const radius = 102

                    // Arka iz
                    ctx.beginPath()
                    ctx.arc(cx, cy, radius, 0, Math.PI * 2)
                    ctx.strokeStyle = "#000"
                    ctx.lineWidth = 12
                    ctx.lineCap = "round"
                    ctx.stroke()

                    // Dolu kısım
                    if (root.optimizePercent > 0) {
                        const startAngle = -Math.PI / 2
                        const endAngle = startAngle + Math.PI * 2 * root.optimizePercent / 100

                        const grad = ctx.createLinearGradient(0, 0, width, height)
                        grad.addColorStop(0.0, "#FFF")
                        grad.addColorStop(0.5, "#A00")
                        grad.addColorStop(1.0, "#000")

                        ctx.beginPath()
                        ctx.arc(cx, cy, radius, startAngle, endAngle)
                        ctx.strokeStyle = grad
                        ctx.lineWidth = 12
                        ctx.lineCap = "round"
                        ctx.stroke()

                        // Uç nokta parlaması
                        const ex = cx + radius * Math.cos(endAngle)
                        const ey = cy + radius * Math.sin(endAngle)

                        ctx.beginPath()
                        ctx.arc(ex, ey, 8, 0, Math.PI * 2)
                        ctx.fillStyle = "#AA0000AA"
                        ctx.fill()

                        ctx.beginPath()
                        ctx.arc(ex, ey, 5, 0, Math.PI * 2)
                        ctx.fillStyle = "#FFF"
                        ctx.fill()

                        ctx.beginPath()
                        ctx.arc(ex, ey, 3, 0, Math.PI * 2)
                        ctx.fillStyle = "#A00"
                        ctx.fill()
                    }
                }

                Connections {
                    target: root
                    function onOptimizePercentChanged() { progressRing.requestPaint() }
                }
            }

            // Dış yörünge çizgileri (dekoratif)
            Repeater {
                model: 60
                delegate: Item {
                    visible: index % 3 === 0
                    width: 250; height: 250

                    Rectangle {
                        width: index % 15 === 0 ? 3 : 2
                        height: index % 15 === 0 ? 3 : 2
                        radius: width / 2
                        color: index % 15 === 0 ? "#A00" : "#000"
                        x: 125 + 114 * Math.cos(index * Math.PI * 2 / 60 - Math.PI / 2) - width / 2
                        y: 125 + 114 * Math.sin(index * Math.PI * 2 / 60 - Math.PI / 2) - height / 2
                    }
                }
            }

            // ==================== MERKEZ: GENEL BAKIŞ ====================
            Column {
                visible: !root.showProcesses
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -6
                spacing: 2

                // Kontrol rozetleri (kompakt)
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 18
                    width: checkRow.implicitWidth

                    Row {
                        id: checkRow
                        anchors.centerIn: parent
                        spacing: 4

                        Repeater {
                            model: root.checks.slice(0, 3)
                            delegate: Rectangle {
                                required property var modelData
                                height: 16
                                width: innerRow.implicitWidth + 14
                                radius: 8
                                color: "#000"
                                border.width: 1
                                border.color: "#FFF"

                                Row {
                                    id: innerRow
                                    anchors.centerIn: parent
                                    spacing: 3

                                    Rectangle {
                                        width: 5; height: 5; radius: 2.5
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: modelData.status === "warning" ? "#F00" : "#0F0"
                                    }

                                    Text {
                                        text: modelData.value
                                        color: "#FFF"
                                        font.pixelSize: 8
                                        font.bold: true
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor

                                    Rectangle {
                                        z: 100
                                        visible: parent.containsMouse
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.top
                                        anchors.bottomMargin: 4
                                        width: tooltipTxt.implicitWidth + 12
                                        height: 18
                                        radius: 5
                                        color: "#000"
                                        border.width: 1
                                        border.color: "#FFF"

                                        Text {
                                            id: tooltipTxt
                                            anchors.centerIn: parent
                                            text: modelData.label
                                            color: "#FFF"
                                            font.pixelSize: 8
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Item { width: 1; height: 4 }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "%" + root.optimizePercent
                    color: "#FFF"
                    font.pixelSize: 48
                    font.bold: true
                    font.family: "Inter"
                    font.letterSpacing: -1.5
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "OPTİMİZE EDİLEBİLİR"
                    color: "#FFF"
                    font.pixelSize: 8
                    font.letterSpacing: 2
                    font.bold: true
                }

                Item { width: 1; height: 4 }

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 36; height: 1
                    color: "#A00"
                }

                Item { width: 1; height: 4 }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.reclaimable
                    color: "#FFF"
                    font.pixelSize: 18
                    font.bold: true
                }
            }

            // ==================== MERKEZ: SÜREÇLER ====================
            Column {
                visible: root.showProcesses
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -30
                width: 170
                spacing: 2

                Text {
                    width: parent.width
                    text: "RAM KULLANAN UYGULAMALAR"
                    color: "#FFF"
                    font.pixelSize: 8
                    font.letterSpacing: 1.2
                    font.bold: true
                    horizontalAlignment: Text.AlignHCenter
                }

                Item { width: 1; height: 2 }

                Repeater {
                    model: root.processes.slice(0, 3)
                    delegate: Row {
                        required property var modelData
                        width: 170
                        height: 24
                        spacing: 5

                        Rectangle {
                            width: 18; height: 18; radius: 9
                            color: "#A00"
                            border.width: 2
                            border.color: "#FFF"
                            anchors.verticalCenter: parent.verticalCenter

                            Text {
                                anchors.centerIn: parent
                                text: (modelData.name && modelData.name.length > 0)
                                ? modelData.name.charAt(0).toUpperCase()
                                : "?"
                                color: "#FFF"
                                font.pixelSize: 9
                                font.bold: true
                            }
                        }

                        Column {
                            width: parent.width - 76
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1

                            Text {
                                width: parent.width
                                text: modelData.name
                                color: "#FFF"
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }

                            Text {
                                text: modelData.memory
                                color: "#A00"
                                font.pixelSize: 8
                            }
                        }

                        Rectangle {
                            width: 48; height: 20; radius: 5
                            color: root.busy ? "#000" : "#A00"
                            border.width: 2
                            border.color: "#FFF"
                            anchors.verticalCenter: parent.verticalCenter

                            Text {
                                anchors.centerIn: parent
                                text: "Kapat"
                                color: "#FFF"
                                font.pixelSize: 8
                                font.bold: true
                            }

                            MouseArea {
                                anchors.fill: parent
                                enabled: !root.busy
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.stopApplication(modelData.pid, modelData.start_ticks)
                            }
                        }
                    }
                }

                Text {
                    visible: root.processes.length === 0
                    width: parent.width
                    text: "Kapatılabilir uygulama yok."
                    color: "#FFF"
                    font.pixelSize: 9
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }

        // ==================== ALT BANT: AKSİYON BUTONLARI ====================
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 262
            spacing: 8

            // Yenile
            Rectangle {
                width: 34; height: 34; radius: 17
                color: refreshMA.containsMouse ? "#000" : "#A00"
                border.width: 2
                border.color: "#FFF"

                Text {
                    anchors.centerIn: parent
                    text: "↻"
                    color: "#FFF"
                    font.pixelSize: 16
                }

                MouseArea {
                    id: refreshMA
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: !root.busy
                    onClicked: {
                        root.lastStoppedPid = -1
                        root.stopRetryCount = 0
                        root.startScan()
                    }
                }
            }

            // Optimize Et (ana)
            Rectangle {
                width: 128; height: 34; radius: 17
                color: root.busy ? "#A00" : "#FFF"

                Behavior on color {
                    ColorAnimation { duration: 150 }
                }

                Text {
                    anchors.centerIn: parent
                    text: root.busy ? "İşlem devam ediyor..." : "Şimdi Optimize Et"
                    color: root.busy ? "#FFF" : "#A00"
                    font.pixelSize: 10
                    font.bold: true
                }

                MouseArea {
                    id: optMA
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: !root.busy
                    onClicked: root.startOptimization()
                }
            }

            // Süreçleri göster / geri
            Rectangle {
                width: 34; height: 34; radius: 17
                color: processMA.containsMouse ? "#000" : "#A00"
                border.width: 2
                border.color: "#FFF"

                Text {
                    anchors.centerIn: parent
                    text: root.showProcesses ? "✕" : "≡"
                    color: "#FFF"
                    font.pixelSize: 14
                    font.bold: true
                }

                MouseArea {
                    id: processMA
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.showProcesses = !root.showProcesses
                }
            }
        }

        // Durum mesajı
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 312
            width: 200
            text: root.statusMessage
            color: "#FFF"
            font.pixelSize: 8
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }
}
