import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import "process" as Process
import "Command.js" as Command

KCM.SimpleKCM {
    id: root

    // sterna_companions.py's rows: name, benefit, install link and status,
    // read once each time this page opens.
    property var companions: []
    property string companionsError: ""
    readonly property string companionsScriptPath: Command.localPath(
        Qt.resolvedUrl("../scripts/sterna_companions.py"))

    // The codexbar CLI's version, from `codexbar --version` ("CodexBar 0.85.0").
    property string cfg_cliPath: "/usr/bin/codexbar"
    property string cliVersion: ""

    Process.CommandRunner {
        id: versionRunner
        onFinished: function(command, exitCode, standardOutput, standardError) {
            var match = exitCode === 0 ? /\d+(?:\.\d+)+/.exec(standardOutput) : null
            root.cliVersion = match ? match[0] : ""
        }
    }

    Process.CommandRunner {
        id: companionsRunner
        onFinished: function(command, exitCode, standardOutput, standardError) {
            try {
                var rows = JSON.parse(standardOutput).companions
                if (!Array.isArray(rows))
                    throw new Error("no companions list")
                root.companions = rows
                root.companionsError = ""
            } catch (err) {
                root.companions = []
                root.companionsError = standardError.trim() || (exitCode === 0 ? err.message : "exit " + exitCode)
            }
        }
    }

    Component.onCompleted: {
        companionsRunner.run("python3 " + Command.shellQuote(root.companionsScriptPath))
        versionRunner.run(Command.shellQuote(root.cfg_cliPath) + " --version")
    }

    Kirigami.FormLayout {
        Image {
            Kirigami.FormData.isSection: true
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Kirigami.Units.gridUnit * 9
            Layout.preferredHeight: Kirigami.Units.gridUnit * 9
            Layout.bottomMargin: Kirigami.Units.largeSpacing
            source: Qt.resolvedUrl("../icons/sterna.png")
            // Fixed: bound to the item's size, Qt reports a binding loop.
            sourceSize.width: Kirigami.Units.gridUnit * 9 * Screen.devicePixelRatio
            fillMode: Image.PreserveAspectFit
        }

        QQC2.Label {
            Kirigami.FormData.label: "Sterna:"
            text: "KDE Plasma applet and Tern plugin for AI provider usage and coding-agent sessions."
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        QQC2.Button {
            text: "Open Sterna on GitHub"
            onClicked: Qt.openUrlExternally("https://github.com/materemias/sterna")
        }

        QQC2.Label {
            text: "Upstream macOS app and CLI used to fetch provider usage data."
                + (root.cliVersion ? " Installed CLI: " + root.cliVersion + "." : "")
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        QQC2.Button {
            text: "Open CodexBar on GitHub"
            onClicked: Qt.openUrlExternally("https://github.com/steipete/CodexBar")
        }

        Kirigami.Separator {
            Kirigami.FormData.label: "Works well with"
            Kirigami.FormData.isSection: true
        }

        QQC2.Label {
            visible: root.companionsError !== ""
            text: "Could not check: " + root.companionsError
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        ColumnLayout {
            objectName: "companions"
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing

            Repeater {
                model: root.companions

                ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    RowLayout {
                        QQC2.Label {
                            text: modelData.name
                            font.bold: true
                        }
                        QQC2.Label {
                            objectName: "companionStatus"
                            text: modelData.status
                            color: modelData.installed ? Kirigami.Theme.positiveTextColor
                                                       : Kirigami.Theme.disabledTextColor
                        }
                    }

                    QQC2.Label {
                        text: modelData.benefit
                        wrapMode: Text.WordWrap
                        Layout.fillWidth: true
                    }

                    QQC2.Button {
                        text: modelData.installed ? "Open GitHub" : "Install steps"
                        enabled: String(modelData.url).indexOf("https://") === 0
                        onClicked: Qt.openUrlExternally(modelData.url)
                    }
                }
            }
        }
    }
}
