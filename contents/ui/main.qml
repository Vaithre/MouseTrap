import QtQuick
import org.kde.kwin

Item {
    id: root
    visible: false

    readonly property string pluginId: "mouse-trap"
    readonly property string holdActionName: "mouse-trap-hold"
    readonly property string labelSuffix: ""
    readonly property int confinementBarrier: 1000000
    property int savedEdgeBarrier: 0
    property bool savedCornerBarrier: false
    property bool active: false
    property bool paused: false
    property bool updating: false

    function shortcutLabel(labels) {
        const languages = Qt.locale().uiLanguages;
        for (let i = 0; i < languages.length; ++i) {
            const language = languages[i].split(/[-_]/)[0].toLowerCase();
            // TODO: Is this the best way to handle translations in QML? I doubt it
            if (labels[language] !== undefined) return labels[language] + labelSuffix;
        }
        return labels.en + labelSuffix;
    }

    function applyBarrier() {
        updating = true;
        Options.cornerBarrier = false;
        Options.edgeBarrier = confinementBarrier;
        updating = false;
        return Options.edgeBarrier === confinementBarrier;
    }

    function restoreBarrier() {
        updating = true;
        Options.edgeBarrier = savedEdgeBarrier;
        Options.cornerBarrier = savedCornerBarrier;
        updating = false;
    }

    function release() {
        if (!active) {
            return;
        }

        // Clear the active state first so restoration signals do not trigger release again
        active = false;
        // Settings were already restored when pausing
        if (paused) {
            paused = false;
            return;
        }
        // Restore the previous settings only where our values are still in effect
        if (Options.edgeBarrier === confinementBarrier) {
            Options.edgeBarrier = savedEdgeBarrier;
        }
        if (Options.cornerBarrier === false || Options.cornerBarrier === 0) {
            Options.cornerBarrier = savedCornerBarrier;
        }
    }

    function toggle() {
        if (active) {
            release();
            return;
        }

        // Save the current settings, then apply the barrier
        savedEdgeBarrier = Options.edgeBarrier;
        savedCornerBarrier = Options.cornerBarrier;

        // Roll back if KWin did not accept the barrier setting
        if (!applyBarrier()) {
            restoreBarrier();
            return;
        }

        active = true;
    }

    // Lift the barrier while the hold shortcut is pressed
    function pause() {
        if (!active || paused) {
            return;
        }

        restoreBarrier();
        paused = true;
    }

    function resume() {
        if (!active || !paused) {
            return;
        }

        paused = false;
        if (!applyBarrier()) {
            restoreBarrier();
            active = false;
        }
    }

    function handleOptionChange() {
        if (updating || !active) {
            return;
        }

        // While paused the current values are not ours, so drop the trap without restoring anything
        if (paused) {
            paused = false;
            active = false;
            return;
        }
        release();
    }

    // Restore settings when KWin unloads or disables the script (very, very important)
    Component.onDestruction: release()

    // Release remaining settings if KWin or another script changes either option
    // This fallback may seem unnecessary, but so many things can go wrong when changing settings on the fly!
    Connections {
        target: Options
        function onEdgeBarrierChanged() {
            root.handleOptionChange();
        }
        function onCornerBarrierChanged() {
            root.handleOptionChange();
        }
    }

    ShortcutManager {
        name: "mouse-trap-toggle"
        text: root.shortcutLabel({
            "en": "Toggle Mouse Trap",
            "es": "Activar/desactivar Mouse Trap",
            "pt": "Ativar/desativar Mouse Trap",
        })
        settingsFile: "mouse-traprc"
        onActivated: root.toggle()
    }

    // Registers the hold action
    ShortcutManager {
        name: root.holdActionName
        text: root.shortcutLabel({
            "en": "Hold to pause Mouse Trap",
            "es": "Mantener para pausar Mouse Trap",
            "pt": "Manter para pausar Mouse Trap",
        })
        settingsFile: "mouse-traprc"
        backupKey: "holdShortcutKeys"
        defaultSequence: ""
    }

    Loader {
        id: holdWatcher
        Component.onCompleted: setSource("ComponentWatcher.qml", {"actionName": root.holdActionName})
    }

    Connections {
        target: holdWatcher.item
        function onPressed() {
            root.pause();
        }
        function onReleased() {
            root.resume();
        }
    }

    Loader {
        Component.onCompleted: setSource("PackageWatcher.qml", {"pluginId": root.pluginId})
    }
}
