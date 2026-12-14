import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "hyprland-ai-searchbar"
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

    anchors { top: true }
    margins { top: 40 }

    // ── Genişlik: ekranın %75'i (üst sınır 1200 px) ──
    implicitWidth: Math.min(1200, (screen ? screen.width : 680) * 0.40)
    implicitHeight: expanded ? 440 : 40

    property string apiBase: "http://127.0.0.1:8765"
    property string model: "gemma3:4b"
    property bool busy: false
    property bool expanded: false
    property string answerText: ""
    property string errorText: ""
    property string lastQuery: ""

    Behavior on implicitHeight {
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }

    function submit() {
        let q = input.text.trim()
        if (q.length === 0 || busy)
            return
            busy = true
            expanded = true
            answerText = ""
            errorText = ""
            lastQuery = q

            let xhr = new XMLHttpRequest()
            xhr.open("POST", apiBase + "/api/quick")
            xhr.setRequestHeader("Content-Type", "application/json")
            xhr.onreadystatechange = function() {
                if (xhr.readyState === XMLHttpRequest.DONE) {
                    busy = false
                    let r = {}
                    try { r = JSON.parse(xhr.responseText || "{}") } catch (e) {}
                    if (xhr.status === 200) {
                        answerText = r.answer || "(boş yanıt)"
                    } else {
                        errorText = r.error || ("HTTP " + xhr.status)
                    }
                }
            }
            xhr.onerror = function() {
                busy = false
                errorText = "Backend'e ulaşılamadı (" + apiBase + ")"
            }
            xhr.send(JSON.stringify({ query: q, model: model }))
    }

    function clearResult() {
        expanded = false
        answerText = ""
        errorText = ""
        lastQuery = ""
        input.text = ""
    }

    Rectangle {
        id: container
        anchors.fill: parent
        radius: root.expanded ? 24 : 34
        color: "#AA0000"
        border.color: input.activeFocus ? "#fff" : "#fff"
        border.width: 2

        Behavior on radius { NumberAnimation { duration: 200 } }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: root.expanded ? 70 : 40
                Layout.fillHeight: !root.expanded

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 22
                    anchors.rightMargin: 16
                    spacing: 12

                    Canvas {
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        Layout.alignment: Qt.AlignVCenter
                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            ctx.strokeStyle = "#9db8d4"
                            ctx.lineWidth = 2.2
                            ctx.lineCap = "round"
                            ctx.beginPath()
                            ctx.arc(10, 10, 7, 0, Math.PI * 2)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(15, 15)
                            ctx.lineTo(21, 21)
                            ctx.stroke()
                        }
                    }

                    TextField {
                        id: input
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.alignment: Qt.AlignVCenter
                        verticalAlignment: TextInput.AlignVCenter
                        topPadding: 0
                        bottomPadding: 0
                        placeholderText: "Bir şey sor veya ara…"
                        color: "#f0f4fa"
                        placeholderTextColor: "#FFF"
                        font.pixelSize: 16
                        selectByMouse: true
                        background: Item {}
                        Keys.onReturnPressed: root.submit()
                        Keys.onEscapePressed: {
                            if (root.expanded) root.clearResult()
                                else input.text = ""
                        }
                    }

                    Item {
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        Layout.alignment: Qt.AlignVCenter

                        BusyIndicator {
                            anchors.centerIn: parent
                            running: root.busy
                            visible: root.busy
                            width: 22
                            height: 22
                        }

                        Canvas {
                            anchors.centerIn: parent
                            width: 20
                            height: 20
                            visible: !root.busy
                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.clearRect(0, 0, width, height)
                                ctx.fillStyle = "#8fa6c4"
                                ctx.beginPath()
                                ctx.moveTo(10, 2)
                                ctx.lineTo(11.5, 8.5)
                                ctx.lineTo(18, 10)
                                ctx.lineTo(11.5, 11.5)
                                ctx.lineTo(10, 18)
                                ctx.lineTo(8.5, 11.5)
                                ctx.lineTo(2, 10)
                                ctx.lineTo(8.5, 8.5)
                                ctx.closePath()
                                ctx.fill()
                            }
                        }
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: root.expanded
                Layout.preferredHeight: root.expanded ? 370 : 0
                visible: root.expanded
                clip: true

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 8
                    anchors.topMargin: 0
                    radius: 18
                    color: "#1a000000"
                    border.color: "#30ffffff"
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true

                            Label {
                                text: "SORU"
                                color: "#8fa6c4"
                                font.pixelSize: 10
                                font.bold: true
                                font.letterSpacing: 1.5
                                visible: root.lastQuery.length > 0
                            }
                            Item { Layout.fillWidth: true }
                            Button {
                                text: "Kapat"
                                flat: true
                                visible: !root.busy
                                onClicked: root.clearResult()
                            }
                        }

                        Label {
                            Layout.fillWidth: true
                            text: root.lastQuery
                            color: "#dbe6f2"
                            font.pixelSize: 12
                            font.italic: true
                            wrapMode: Text.Wrap
                            visible: root.lastQuery.length > 0
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: "#22ffffff"
                            visible: root.lastQuery.length > 0
                        }

                        ScrollView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true

                            contentWidth: availableWidth
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                            ScrollBar.vertical.policy: ScrollBar.AsNeeded

                            Text {
                                width: parent.width
                                text: {
                                    if (root.errorText.length > 0)
                                        return "⚠  " + root.errorText
                                        if (root.busy)
                                            return "Düşünüyor…"
                                            if (root.answerText.length > 0)
                                                return root.answerText
                                                return ""
                                }

                                color: root.errorText.length > 0
                                ? "#f0a0a0"
                                : (root.busy ? "#8fa6c4" : "#e8eef5")

                                font.pixelSize: 14
                                font.italic: root.busy
                                wrapMode: Text.Wrap
                                textFormat: Text.PlainText
                                lineHeight: 1.35
                            }
                        }
                    }
                }
            }
        }
    }

    Component.onCompleted: {
        input.forceActiveFocus()
    }
}
