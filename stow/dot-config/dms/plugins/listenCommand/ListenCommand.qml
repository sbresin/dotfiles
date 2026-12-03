// Shared bar pill mirroring ashell's CustomModule: runs a long-lived command
// that prints waybar-style JSON lines ({"text": ..., "alt": ...}), picks the
// icon by regex on `alt`, colours it on an alert regex, runs a command on click.
// Not a plugin itself (no plugin.json); sibling plugins wrap it.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    required property string listenCmd
    property string clickCmd: ""
    property string icon: ""
    // [[regex, glyph], ...]; first match on `alt` wins
    property var icons: []
    property string alert: ""
    property string reserveText: ""

    property string text: ""
    property string alt: ""

    readonly property string shownIcon: {
        for (const [re, glyph] of icons)
            if (new RegExp(re).test(alt))
                return glyph;
        return icon;
    }
    readonly property bool alerting: alert !== "" && new RegExp(alert).test(alt)
    readonly property color fg: alerting ? Theme.error : Theme.surfaceText
    readonly property bool hasContent: shownIcon !== "" || text !== ""

    Component.onCompleted: setVisibilityOverride(hasContent)
    onHasContentChanged: setVisibilityOverride(hasContent)

    pillClickAction: clickCmd === "" ? null : () => Quickshell.execDetached(["sh", "-c", clickCmd])

    Process {
        id: proc
        command: ["sh", "-c", root.listenCmd]
        running: true
        stdout: SplitParser {
            onRead: line => {
                try {
                    const msg = JSON.parse(line);
                    root.text = msg.text ?? "";
                    root.alt = msg.alt ?? "";
                } catch (e) {
                    root.text = line.trim();
                    root.alt = "";
                }
            }
        }
        onExited: restart.start()
    }

    Timer {
        id: restart
        interval: 5000
        onTriggered: proc.running = true
    }

    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingXS

            StyledText {
                visible: root.shownIcon !== ""
                text: root.shownIcon
                font.pixelSize: root.iconSize
                color: root.fg
                anchors.verticalCenter: parent.verticalCenter
            }

            NumericText {
                visible: root.text !== "" || root.reserveText !== ""
                text: root.text
                reserveText: root.reserveText
                width: reserveText ? reservedWidth : implicitWidth
                font.pixelSize: root.textSize
                color: root.fg
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    verticalBarPill: Component {
        Column {
            spacing: Theme.spacingXS

            StyledText {
                visible: root.shownIcon !== ""
                text: root.shownIcon
                font.pixelSize: root.iconSize
                color: root.fg
                anchors.horizontalCenter: parent.horizontalCenter
            }

            StyledText {
                visible: root.text !== ""
                text: root.text
                font.pixelSize: root.textSize
                color: root.fg
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }
    }
}
