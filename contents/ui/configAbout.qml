pragma ComponentBehavior: Bound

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

    // `sterna_update.py check`: this package's release state at the top level, and
    // every Sterna part found on this machine in `components`.
    property bool cfg_updateCheck: true
    property var update: null
    property string updateError: ""
    property bool updateRunning: false
    readonly property string updateScriptPath: Command.localPath(
        Qt.resolvedUrl("../scripts/sterna_update.py"))
    readonly property var updateComponents: root.update && Array.isArray(root.update.components)
        ? root.update.components.filter(function(entry) { return entry && entry.id !== "plasma" }) : []
    readonly property var plasmaComponent: {
        var all = root.update && Array.isArray(root.update.components) ? root.update.components : []
        for (let i = 0; i < all.length; ++i) {
            if (all[i] && all[i].id === "plasma")
                return all[i]
        }
        return null
    }
    readonly property string updateStatus: {
        if (!root.cfg_updateCheck)
            return "The update check is off."
        if (root.updateError)
            return "Couldn't check: " + root.updateError
        if (!root.update)
            return "Checking…"
        if (root.update.newer && root.update.latest)
            return root.update.latest + " is available."
        if (root.update.error)
            return "Couldn't check: " + root.update.error
        return root.update.latest ? "Up to date." : "No release information yet."
    }

    function checkForUpdates() {
        if (!root.cfg_updateCheck || root.updateRunning)
            return
        root.updateRunning = true
        root.updateError = ""
        updateRunner.run("python3 " + Command.shellQuote(root.updateScriptPath) + " check")
    }

    function isGitHubUrl(url) {
        return String(url || "").indexOf("https://github.com/") === 0
    }

    function statusColor(entry) {
        if (entry.outdated)
            return Kirigami.Theme.neutralTextColor
        return entry.latest ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.negativeTextColor
    }

    // What to do for one part: its steps, the command to copy and, for the widget
    // itself, that the command restarts Plasma. Wrapping text gets a modest preferred
    // width: Kirigami.FormLayout sizes itself to its rows' implicit widths, and a long
    // path or command would push the page past the dialog.
    component UpdateSteps: ColumnLayout {
        id: steps
        required property var entry
        property bool restartsPlasma: false
        Layout.fillWidth: true
        Layout.preferredWidth: Kirigami.Units.gridUnit * 20
        spacing: Kirigami.Units.smallSpacing

        QQC2.Label {
            visible: text !== ""
            text: String(steps.entry.steps || "")
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 20
        }

        QQC2.Label {
            visible: steps.restartsPlasma && commandField.text !== ""
            text: "The command stops and restarts Plasma, so run it from a terminal."
            font.bold: true
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 20
        }

        RowLayout {
            visible: commandField.text !== ""
            Layout.fillWidth: true

            // Wrapped rather than a one-line field: the whole command stays readable.
            QQC2.TextArea {
                id: commandField
                objectName: "updateCommand"
                text: String(steps.entry.command || "")
                readOnly: true
                selectByMouse: true
                wrapMode: TextEdit.WrapAnywhere
                font.family: Kirigami.Theme.fixedWidthFont.family
                Layout.fillWidth: true
                Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            }

            QQC2.Button {
                text: "Copy"
                icon.name: "edit-copy"
                Layout.alignment: Qt.AlignTop
                onClicked: {
                    commandField.selectAll()
                    commandField.copy()
                    commandField.deselect()
                }
            }
        }
    }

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

    Process.CommandRunner {
        id: updateRunner
        // A GitHub ask per part, plus git fetches for checkouts.
        timeoutMs: 90000
        onFinished: function(command, exitCode, standardOutput, standardError) {
            root.updateRunning = false
            if (!root.cfg_updateCheck)
                return
            try {
                const answer = JSON.parse(standardOutput)
                if (!answer || typeof answer !== "object" || Array.isArray(answer))
                    throw new Error("the helper's answer isn't an object")
                root.update = answer
                root.updateError = ""
            } catch (err) {
                root.update = null
                root.updateError = standardError.trim() || (exitCode === 0 ? err.message : "exit " + exitCode)
            }
        }
    }

    Component.onCompleted: {
        companionsRunner.run("python3 " + Command.shellQuote(root.companionsScriptPath))
        versionRunner.run(Command.shellQuote(root.cfg_cliPath) + " --version")
        root.checkForUpdates()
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
            Kirigami.FormData.label: "Version"
            Kirigami.FormData.isSection: true
        }

        RowLayout {
            Layout.fillWidth: true

            QQC2.Label {
                text: "Sterna" + (root.update && root.update.current ? " " + root.update.current : "")
                font.bold: true
            }
            QQC2.Label {
                objectName: "updateStatus"
                text: root.updateStatus
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                Layout.preferredWidth: Kirigami.Units.gridUnit * 14
                color: root.updateError || (root.update && root.update.error && !root.update.newer)
                    ? Kirigami.Theme.negativeTextColor
                    : !root.cfg_updateCheck || !root.update ? Kirigami.Theme.disabledTextColor
                    : root.update.newer ? Kirigami.Theme.neutralTextColor
                    : Kirigami.Theme.positiveTextColor
            }
        }

        // The widget behind its release or the checkout it was built from.
        QQC2.Label {
            visible: root.cfg_updateCheck && root.plasmaComponent !== null && root.plasmaComponent.outdated === true
                && text !== root.updateStatus
            text: root.plasmaComponent ? String(root.plasmaComponent.status || "") : ""
            color: Kirigami.Theme.neutralTextColor
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 20
        }

        UpdateSteps {
            visible: root.cfg_updateCheck && root.plasmaComponent !== null && root.plasmaComponent.outdated === true
            entry: root.plasmaComponent || ({})
            restartsPlasma: true
        }

        QQC2.Button {
            visible: root.cfg_updateCheck && root.update !== null && root.update.newer === true
                && root.isGitHubUrl(root.update.url)
            text: "Release notes"
            icon.name: "documentinfo"
            onClicked: Qt.openUrlExternally(root.update.url)
        }

        QQC2.CheckBox {
            text: "Check for updates"
            checked: root.cfg_updateCheck
            onToggled: {
                root.cfg_updateCheck = checked
                if (checked) {
                    root.checkForUpdates()
                } else {
                    root.update = null
                    root.updateError = ""
                }
            }
        }

        Kirigami.Separator {
            Kirigami.FormData.label: "Updates"
            Kirigami.FormData.isSection: true
        }

        QQC2.Label {
            visible: text !== ""
            text: !root.cfg_updateCheck ? "The update check is off."
                : root.updateError ? "Couldn't check: " + root.updateError
                : !root.update ? "Checking…"
                : root.updateComponents.length === 0 ? "No other Sterna parts found on this machine."
                : ""
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 20
        }

        ColumnLayout {
            objectName: "updates"
            visible: root.cfg_updateCheck
            Layout.fillWidth: true
            spacing: Kirigami.Units.gridUnit

            Repeater {
                model: root.cfg_updateCheck ? root.updateComponents : []

                ColumnLayout {
                    id: part
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    RowLayout {
                        Layout.fillWidth: true

                        QQC2.Label {
                            text: String(part.modelData.name || part.modelData.id || "")
                                + (part.modelData.current ? " " + part.modelData.current : "")
                            font.bold: true
                        }
                        QQC2.Label {
                            objectName: "updatePartStatus"
                            text: String(part.modelData.status || "")
                            color: root.statusColor(part.modelData)
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 14
                        }
                    }

                    UpdateSteps {
                        entry: part.modelData
                    }

                    QQC2.Button {
                        visible: root.isGitHubUrl(part.modelData.url)
                        text: part.modelData.outdated ? "Release notes and update steps" : "Open GitHub"
                        onClicked: Qt.openUrlExternally(part.modelData.url)
                    }
                }
            }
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
