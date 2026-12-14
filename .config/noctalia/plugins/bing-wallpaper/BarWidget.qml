// =============================================================================
// Noctalia Bar Widget - Bing Wallpaper
// Dosya: BingWallpaper/BarWidget.qml
// Açıklama: Noctalia'nın durum çubuğunda (Bar) yer alan, günün duvar kağıdı
// durumunu gösteren ve tıklandığında paneli açan kapsül bileşen.
// =============================================================================

import QtQuick
import Quickshell
import qs.Commons
import qs.Widgets

Item {
    id: root

    // Noctalia Bar Widget Standart Context Özellikleri
    property var pluginApi: null
    property var screen: null
    property string widgetId: ""

    implicitWidth: visualCapsule.width
    implicitHeight: visualCapsule.height

    Rectangle {
        id: visualCapsule
        anchors.centerIn: parent
        width: 36
        height: 30
        radius: (typeof Style !== "undefined" && Style.radiusM) ? Style.radiusM : 6
        color: mouseArea.containsMouse ? 
               ((typeof Color !== "undefined" && Color.mHover) ? Color.mHover : "#45475a") : 
               ((typeof Style !== "undefined" && Style.capsuleColor) ? Style.capsuleColor : "#24273a")
        border.color: (typeof Style !== "undefined" && Style.capsuleBorderColor) ? Style.capsuleBorderColor : "#363a4f"
        border.width: 1

        Row {
            anchors.centerIn: parent
            spacing: 3

            // Bing Logosu / İkonu
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "🖼️"
                font.pixelSize: 13
            }

            // Durum Göstergesi (Aktiflik / Senkronizasyon Noktası)
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 6
                height: 6
                radius: 3
                color: (typeof Color !== "undefined" && Color.accent) ? Color.accent : "#008ad7"
            }
        }

        MouseArea {
            id: mouseArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor

            onClicked: function(mouse) {
                if (mouse.button === Qt.LeftButton) {
                    // Sol tık: Noctalia Panelini Aç / Kapat
                    Quickshell.execDetached([
                        "noctalia", "msg", "panel-toggle", "bingwallpaper"
                    ]);
                } else if (mouse.button === Qt.RightButton) {
                    // Sağ tık: Hızlıca bugünün en son görselini duvar kağıdı yap
                    Quickshell.execDetached([
                        "sh", "-c",
                        "FILE=$(ls -t ~/Pictures/BingWallpaper/*_UHD.jpg ~/Pictures/BingWallpaper/*.jpg 2>/dev/null | head -n 1); [ -n \"$FILE\" ] && (noctalia msg wallpaper-set \"$FILE\" || swww img \"$FILE\")"
                    ]);
                }
            }
        }
    }
}
