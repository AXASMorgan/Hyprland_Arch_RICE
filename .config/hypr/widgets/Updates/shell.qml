// ~/.config/hypr/widgets/Updates/shell.qml
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    PanelWindow {
        id: widgetWindow

        anchors { top: true; left: true }
        margins { top: 10; left: 10 }
        width: 80
        height: 80
        color: "transparent"

        screen: Quickshell.screens[0]

        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.namespace: "quickshell:updates"
        exclusionMode: ExclusionMode.Ignore

        property int updateCount: 0
        property bool isChecking: false
        property bool isUpdating: false

        readonly property color ubuntuOrange: "#E95420"
        readonly property color ubuntuAubergine: "#2C001E"
        readonly property color ubuntuWarmGrey: "#AEA79F"
        readonly property color archBlue: "#1793D1"
        readonly property color red: "#A00"
        readonly property color white: "#FFF"

        readonly property string spinnerGifPath:
        Quickshell.env("HOME") + "/.config/hypr/widgets/Updates/spinner.gif"
        readonly property string throbberDir: "/usr/share/plymouth/themes/spinner"
        readonly property int spinnerMaxFrames: 30

        readonly property string userPath:
        Quickshell.env("HOME") + "/.local/bin:/usr/local/bin:/usr/bin:/bin"

        function checkUpdates() {
            if (isChecking || isUpdating) return;
            isChecking = true;
            checkProc.running = true;
        }

        function updateSystem() {
            if (isUpdating || isChecking) return;
            isUpdating = true;

            // Doğrudan kitty çalıştır; argümanlar ayrı ayrı verilir.
            // sh -c / exec sarmalayıcısı YOK.
            updateProcess.command = [
                "kitty", "--app-id", "updates",
                "-e", "yay", "-Syyu", "--noconfirm"
            ];
            updateProcess.running = true;
        }

        // Güncelleme sayacı
        Process {
            id: checkProc
            environment: ({ PATH: widgetWindow.userPath })
            command: [
                "bash", "-c",
                "yay -Syy >/dev/null 2>&1; yay -Qu --print-format '%n' 2>/dev/null | wc -l"
            ]
            running: false

            stdout: StdioCollector {
                onStreamFinished: {
                    const n = parseInt(text.trim(), 10);
                    widgetWindow.updateCount = isNaN(n) ? 0 : n;
                    widgetWindow.isChecking = false;
                }
            }

            onExited: (code, status) => {
                widgetWindow.isChecking = false;
            }

            onRunningChanged: {
                if (!running) widgetWindow.isChecking = false;
            }
        }

        // Güncelleme süreci — kitty penceresi kapanınca onExited tetiklenir
        Process {
            id: updateProcess
            environment: ({ PATH: widgetWindow.userPath })
            running: false

            onExited: (exitCode, exitStatus) => {
                widgetWindow.isUpdating = false;
                widgetWindow.checkUpdates();
            }

            onRunningChanged: {
                if (!running) widgetWindow.isUpdating = false;
            }
        }

        Timer {
            interval: 30 * 60 * 1000
            running: true
            repeat: true
            triggeredOnStart: true
            onTriggered: widgetWindow.checkUpdates()
        }

        Rectangle {
            id: circle
            anchors.fill: parent
            radius: width / 2
            color: widgetWindow.red
            border.width: 3
            border.color: widgetWindow.updateCount > 0
            ? widgetWindow.archBlue
            : widgetWindow.white
            Behavior on border.color { ColorAnimation { duration: 200 } }

            Item {
                id: logoContainer
                anchors.centerIn: parent
                width: 50
                height: 50
                opacity: (widgetWindow.isChecking || widgetWindow.isUpdating) ? 0.25 : 1.0
                Behavior on opacity { NumberAnimation { duration: 200 } }

                Image {
                    id: logo
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    source: widgetWindow.updateCount > 0
                    ? "file://" + Quickshell.env("HOME")
                    + "/.config/hypr/widgets/Updates/archlinux-logo1.svg"
                    : "file://" + Quickshell.env("HOME")
                    + "/.config/hypr/widgets/Updates/archlinux-logo.svg"
                    onStatusChanged: {
                        if (status === Image.Error) {
                            source = "file:///usr/share/pixmaps/archlinux-logo.svg"
                        }
                    }
                }
            }

            Item {
                id: spinnerArea
                anchors.centerIn: parent
                width: 42
                height: 42
                visible: widgetWindow.isChecking || widgetWindow.isUpdating

                AnimatedImage {
                    id: spinnerGifAnim
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    source: "file://" + widgetWindow.spinnerGifPath
                    playing: spinnerArea.visible
                    visible: status === Image.Ready
                }

                Item {
                    id: spinnerFrames
                    anchors.fill: parent
                    visible: spinnerGifAnim.status !== Image.Ready

                    property int frame: 1

                    Image {
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        source: "file://" + widgetWindow.throbberDir
                        + "/throbber-"
                        + String(spinnerFrames.frame).padStart(4, "0")
                        + ".png"
                    }

                    Timer {
                        interval: 80
                        running: spinnerFrames.visible
                        repeat: true
                        onTriggered: spinnerFrames.frame =
                        spinnerFrames.frame % widgetWindow.spinnerMaxFrames + 1
                    }
                }
            }

            Rectangle {
                visible: widgetWindow.updateCount > 0
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.rightMargin: 0
                anchors.topMargin: 0
                width: 28
                height: 28
                radius: width / 2
                color: widgetWindow.archBlue
                border.width: 2
                border.color: widgetWindow.red

                Text {
                    anchors.centerIn: parent
                    text: widgetWindow.updateCount
                    color: "white"
                    font.pixelSize: widgetWindow.updateCount > 99 ? 11 : 14
                    font.bold: true
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                enabled: !widgetWindow.isUpdating

                onClicked: (mouse) => {
                    if (mouse.button === Qt.RightButton) {
                        widgetWindow.checkUpdates();
                    } else if (mouse.button === Qt.LeftButton) {
                        widgetWindow.updateSystem();
                    }
                }
            }
        }
    }
}
