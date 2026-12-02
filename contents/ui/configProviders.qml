import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.plasma.plasmoid
import "process" as Process
import "Command.js" as Command

KCM.SimpleKCM {
    id: page
    // Read, not declared as cfg_enableUsage: Plasma writes back every
    // cfg_ key a page declares, which would undo the popup's switch.
    readonly property bool usageEnabled: Plasmoid.configuration.enableUsage !== false
    property var cfg_disabledProviders: []
    property bool cfg_showCodexResetForecast: true
    property bool cfg_showComposite5h: false
    property bool cfg_showComposite7d: true
    property bool cfg_showClaudeComposite5h: true
    property bool cfg_showClaudeComposite7d: true
    property bool cfg_showRecentUsage: true
    property bool cfg_usageNotifications: true
    property bool cfg_ompModeNotifications: true

    // [{ id, name }] the helper detects, in display order; null while it runs.
    property var detected: null
    property string detectError: ""
    readonly property string fetchScriptPath: Command.localPath(
        Qt.resolvedUrl("../scripts/codexbar_fetch.py"))

    function providerEnabled(id) {
        return (cfg_disabledProviders || []).indexOf(id) < 0
    }
    function setProviderEnabled(id, on) {
        var current = (cfg_disabledProviders || []).slice()
        var index = current.indexOf(id)
        if (on && index >= 0) current.splice(index, 1)
        if (!on && index < 0) current.push(id)
        cfg_disabledProviders = current
    }

    // A cache read only checks local files: opening this page starts no fetch.
    Process.CommandRunner {
        id: detectRunner
        timeoutMs: 30000
        onFinished: function(command, exitCode, standardOutput, standardError) {
            try {
                var parsed = JSON.parse(standardOutput.trim())
                page.detected = (Array.isArray(parsed.detected) ? parsed.detected : [])
                    .filter(function(p) { return p && typeof p.id === "string" && p.id })
                page.detectError = ""
            } catch (err) {
                page.detected = []
                page.detectError = standardError.trim() || "Could not read the detected providers"
            }
        }
    }

    Component.onCompleted: {
        if (!page.usageEnabled) {
            page.detected = []
            return
        }
        detectRunner.run("python3 " + Command.shellQuote(page.fetchScriptPath)
            + " --cli-path " + Command.shellQuote(Command.cliPath(Plasmoid.configuration.cliPath))
            + " --exclude-providers '' --cache-only"
            + " --usage-source " + (Plasmoid.configuration.ompUsage === false ? "codexbar" : "omp"))
    }

    header: Kirigami.InlineMessage {
        visible: !usageEnabled
        text: "Usage tracking is off. Turn it on under Backend to use these options."
    }

    Kirigami.FormLayout {
        enabled: usageEnabled
        QQC2.CheckBox {
            Kirigami.FormData.label: "Notifications:"
            text: "Warn about usage limits"
            checked: cfg_usageNotifications
            onToggled: cfg_usageNotifications = checked
        }
        QQC2.Label {
            text: "Desktop alerts at 80% and 95%, or, once a quarter of the window has passed, when the current pace projects exhaustion before reset. Several alerts at once arrive as one; a failed one is retried after 10 minutes. Requires notify-send (libnotify)."
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
            opacity: 0.55
            font.pixelSize: Kirigami.Theme.smallFont.pixelSize
        }
        QQC2.CheckBox {
            text: "Notify when omp mode changes"
            checked: cfg_ompModeNotifications
            onToggled: cfg_ompModeNotifications = checked
        }
        QQC2.Label {
            text: "Shows the previous and new mode when omp status is available. The first reading stays silent. Requires notify-send (libnotify)."
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
            opacity: 0.55
            font.pixelSize: Kirigami.Theme.smallFont.pixelSize
        }

        RowLayout {
            Kirigami.FormData.label: "Claude combined bars:"
            QQC2.CheckBox {
                text: "5h"
                checked: cfg_showClaudeComposite5h
                onToggled: cfg_showClaudeComposite5h = checked
            }
            QQC2.CheckBox {
                text: "7d"
                checked: cfg_showClaudeComposite7d
                onToggled: cfg_showClaudeComposite7d = checked
            }
        }
        RowLayout {
            Kirigami.FormData.label: "Codex combined bars:"
            QQC2.CheckBox {
                text: "5h"
                checked: cfg_showComposite5h
                onToggled: cfg_showComposite5h = checked
            }
            QQC2.CheckBox {
                text: "7d"
                checked: cfg_showComposite7d
                onToggled: cfg_showComposite7d = checked
            }
        }
        QQC2.Label {
            text: "With two or more accounts, a combined bar above the per-account sections pools their allowances: Claude weighs Max 5x (and 5x Team seats) as 5× Pro and Max 20x as 20×, Codex weighs Pro as 20× Plus."
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
            opacity: 0.55
            font.pixelSize: Kirigami.Theme.smallFont.pixelSize
        }
        QQC2.CheckBox {
            Kirigami.FormData.label: "Recent usage:"
            text: "Highlight the last 24h on 7d bars, the last 1h on 5h bars"
            checked: cfg_showRecentUsage
            onToggled: cfg_showRecentUsage = checked
        }
        QQC2.CheckBox {
            Kirigami.FormData.label: "Codex forecast:"
            text: "Show reset forecast"
            checked: cfg_showCodexResetForecast
            onToggled: cfg_showCodexResetForecast = checked
        }

        QQC2.Label {
            objectName: "providersNote"
            Kirigami.FormData.label: "Providers:"
            visible: text.length > 0
            text: page.detected === null ? "Looking for signed-in providers…"
                : page.detectError ? page.detectError
                : page.detected.length === 0
                    ? "No provider detected yet. Sign in to one, and it appears here switched on."
                : ""
            color: page.detectError ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
            opacity: page.detectError ? 1.0 : 0.7
        }
        Repeater {
            model: page.detected || []
            delegate: QQC2.CheckBox {
                required property var modelData
                required property int index
                objectName: "provider:" + modelData.id
                Kirigami.FormData.label: index === 0 ? "Providers:" : ""
                text: modelData.name || modelData.id
                checked: page.providerEnabled(modelData.id)
                onToggled: page.setProviderEnabled(modelData.id, checked)
            }
        }

        QQC2.Label {
            text: "Only providers you are signed in to (or have configured) are listed; a newly detected one starts switched on. Switched-off providers are skipped during the polling refresh and hidden from the popup, tray, and tooltip."
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
            opacity: 0.55
            font.pixelSize: Kirigami.Theme.smallFont.pixelSize
        }
    }
}
