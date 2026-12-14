import QtQuick
import Quickshell
import Quickshell.Wayland
import QtQuick.Shapes

PanelWindow {
    id: clockWindow

    anchors {
        top: true
        right: true
    }

    margins {
        top: 36
        right: 55
    }

    implicitWidth: 128
    implicitHeight: 128
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Bottom

    property var currentDate: new Date()

    // Yarıçap hesapları için
    readonly property real radius: Math.min(width, height) / 2

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: clockWindow.currentDate = new Date()
    }

    Rectangle {
        id: face
        anchors.fill: parent
        radius: width / 2
        color: "#A00"
        border.color: "#FFF"
        border.width: 4

        // --- SAAT ÇENTİKLERİ (12 adet büyük) ---
        Repeater {
            model: 12
            delegate: Rectangle {
                width: 3
                height: 9
                color: "#FFF"
                radius: 1
                antialiasing: true

                // Çentiği merkeze göre döndürüp yerleştir
                x: face.width / 2 - width / 2
                y: 7
                transformOrigin: Item.Bottom
                // Transform origin'i dairenin merkezine taşımak için
                transform: Rotation {
                    origin.x: width / 2
                    origin.y: face.height / 2 - 7
                    angle: index * 30
                }
            }
        }

        // --- DAKİKA ÇENTİKLERİ (60 adet küçük, 5'in katları hariç) ---
        Repeater {
            model: 60
            delegate: Rectangle {
                visible: index % 5 !== 0
                width: 1
                height: 4
                color: "#FFF"
                opacity: 0.7
                radius: 1
                antialiasing: true

                x: face.width / 2 - width / 2
                y: 7
                transformOrigin: Item.Bottom
                transform: Rotation {
                    origin.x: width / 2
                    origin.y: face.height / 2 - 7
                    angle: index * 6
                }
            }
        }

        // --- SAAT RAKAMLARI (1-12) ---
        Repeater {
            model: 12
            delegate: Text {
                text: (index === 0) ? "12" : index.toString()
                color: "#FFF"
                font.pixelSize: 10
                font.bold: true
                antialiasing: true

                // Rakamı daire üzerinde konumlandır
                readonly property real angle: (index * 30 - 90) * Math.PI / 180
                readonly property real r: face.width / 2 - 24

                x: face.width / 2 + r * Math.cos(angle) - width / 2
                y: face.height / 2 + r * Math.sin(angle) - height / 2
            }
        }
        // --- AKREP (Saat Kolu) - Sivri uçlu ---
        Item {
            id: hourHand
            width: 4
            height: 36
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.verticalCenter
            transformOrigin: Item.Bottom
            rotation: ((clockWindow.currentDate.getHours() % 12 + clockWindow.currentDate.getMinutes() / 60) / 12) * 360

            Shape {
                anchors.fill: parent
                antialiasing: true
                layer.enabled: true
                layer.samples: 4

                ShapePath {
                    strokeColor: "transparent"
                    fillColor: "#FFF"
                    startX: hourHand.width / 2
                    startY: 0

                    PathLine { x: hourHand.width;        y: hourHand.height * 0.25 }
                    PathLine { x: hourHand.width * 0.65; y: hourHand.height }
                    PathLine { x: hourHand.width * 0.35; y: hourHand.height }
                    PathLine { x: 0;                     y: hourHand.height * 0.25 }
                }
            }
        }

        // --- YELKOVAN (Dakika Kolu) - Sivri uçlu, daha ince ve uzun ---
        Item {
            id: minuteHand
            width: 4
            height: 51
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.verticalCenter
            transformOrigin: Item.Bottom
            rotation: (clockWindow.currentDate.getMinutes() / 60) * 360

            Shape {
                anchors.fill: parent
                antialiasing: true
                layer.enabled: true
                layer.samples: 4

                ShapePath {
                    strokeColor: "transparent"
                    fillColor: "#FFF"
                    startX: minuteHand.width / 2
                    startY: 0

                    PathLine { x: minuteHand.width;        y: minuteHand.height * 0.22 }
                    PathLine { x: minuteHand.width * 0.62; y: minuteHand.height }
                    PathLine { x: minuteHand.width * 0.38; y: minuteHand.height }
                    PathLine { x: 0;                       y: minuteHand.height * 0.22 }
                }
            }
        }
        // --- SANİYE KOLU ---
        Rectangle {
            width: 2; height: 53
            color: "#FFF"
            radius: 1
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.verticalCenter
            transformOrigin: Item.Bottom
            rotation: (clockWindow.currentDate.getSeconds() / 60) * 360
        }

        // --- ORTA GÖBEK ---
        Rectangle {
            width: 5; height: 5; radius: 3
            color: "#F00"
            anchors.centerIn: parent
        }
    }
}
