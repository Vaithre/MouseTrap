// Edits the Mouse Trap shortcuts through KDE and shows when a combination is already in use

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kquickcontrols
import org.kde.kirigami as Kirigami
import org.kde.ki18n
import org.kde.plasma.workspace.dbus as DBus

QQC2.Control {
    id: editor
    implicitWidth: 420
    implicitHeight: content.implicitHeight
    width: parent ? Math.max(implicitWidth, parent.width) : implicitWidth
    height: Math.max(72, implicitHeight)
    padding: 0
    palette {
        window: systemPalette.window
        windowText: systemPalette.windowText
        base: systemPalette.base
        text: systemPalette.text
        button: systemPalette.button
        buttonText: systemPalette.buttonText
        highlight: systemPalette.highlight
        highlightedText: systemPalette.highlightedText
    }
    background: Rectangle {
        color: systemPalette.window
    }

    SystemPalette { id: systemPalette }

    readonly property string toggleActionName: "mouse-trap-toggle"
    readonly property string holdActionName: "mouse-trap-hold"
    // Both rows usually report the same problem, so each message is shown once
    readonly property string message: {
        const messages = [];
        for (const text of [toggleRow.message, holdRow.message]) {
            if (text !== "" && messages.indexOf(text) === -1) messages.push(text);
        }
        return messages.join("\n");
    }

    function call(member, args, success, failure) {
        DBus.SessionBus.asyncCall({
            service: "org.kde.kglobalaccel",
            path: "/kglobalaccel",
            iface: "org.kde.KGlobalAccel",
            member: member,
            arguments: args,
        }, success, failure);
    }

    function unpack(value) {
        try {
            return unwrap(JSON.parse(JSON.stringify(value)));
        } catch (error) {
            return null;
        }
    }

    function unwrap(value) {
        if (Array.isArray(value)) return value.map(unwrap);
        if (value !== null && typeof value === "object" && value.value !== undefined) {
            return unwrap(value.value);
        }
        return value;
    }

    // Inline components cannot see the ids of this file, so rows translate through here
    function tr(text) {
        return _tr.i18n(text);
    }

    function showConflict() {
        conflictToast.showing = true;
        conflictTimeout.restart();
    }

    KI18nContext {
        id: _tr
        translationDomain: "mouse-trap-config"
    }

    Timer {
        id: conflictTimeout
        interval: 4000
        onTriggered: conflictToast.showing = false
    }

    component ShortcutRow: RowLayout {
        id: row
        required property var owner
        required property string actionName
        required property string label
        readonly property list<string> actionId: ["kwin", actionName, "KWin", ""]
        readonly property int keyCode: recorder.keySequence
        property list<int> requestedKeys: []
        property var currentKeys: []
        readonly property int currentKey: currentKeys.length ? currentKeys[0] : 0
        property bool available: false
        property bool busy: false
        property bool reading: false
        property int pendingKey: -1
        property string message: ""

        Layout.fillWidth: true
        spacing: 12

        function showCurrent() {
            recorder.keySequence = row.currentKey;
        }

        function readShortcut(done) {
            if (reading) return;
            reading = true;
            owner.call("allActionsForComponent", [row.actionId], function(reply) {
                const actions = owner.unpack(reply.value);
                if (!Array.isArray(actions) || !actions.some(action => action[1] === actionName)) {
                    reading = false;
                    available = false;
                    message = owner.tr("Enable Mouse Trap to change its shortcut.");
                    if (done) done(false);
                    return;
                }
                owner.call("shortcutKeys", [row.actionId], function(reply) {
                    reading = false;
                    const sequences = owner.unpack(reply.value);
                    const keys = [];
                    if (!Array.isArray(sequences)) {
                        readFailed(done);
                        return;
                    }
                    for (let i = 0; i < sequences.length; ++i) {
                        const sequence = sequences[i];
                        if (!Array.isArray(sequence) || !Array.isArray(sequence[0])) {
                            readFailed(done);
                            return;
                        }
                        const steps = sequence[0].filter(key => key !== 0);
                        if (steps.length > 1) {
                            available = false;
                            message = owner.tr("Edit multi-step shortcuts in KDE Keyboard Shortcuts.");
                            if (done) done(false);
                            return;
                        }
                        if (steps.length === 1) keys.push(steps[0]);
                    }
                    if (!available || JSON.stringify(keys) !== JSON.stringify(currentKeys)) {
                        currentKeys = keys;
                        showCurrent();
                    }
                    if (!available) message = "";
                    available = true;
                    if (done) done(true);
                }, function() { readFailed(done); });
            }, function() { readFailed(done); });
        }

        function readFailed(done) {
            reading = false;
            available = false;
            message = owner.tr("Could not read the shortcut from KDE.");
            if (done) done(false);
        }

        function finishChange(messageText) {
            message = messageText;
            busy = false;
            showCurrent();
        }

        function applyShortcut(code) {
            if (reading && !busy) {
                pendingKey = code;
                return;
            }
            if (!available || busy) {
                showCurrent();
                return;
            }
            busy = true;
            message = "";
            readShortcut(function(ok) {
                if (!ok) {
                    busy = false;
                    return;
                }
                function assign() {
                    const keys = code === 0 ? [] : [code].concat(currentKeys.slice(1).filter(key => key !== code));
                    requestedKeys = keys;
                    owner.call("setForeignShortcut", [row.actionId, row.requestedKeys], function() {
                        readShortcut(function(ok) {
                            if (ok && JSON.stringify(currentKeys.slice().sort()) !== JSON.stringify(keys.slice().sort())) {
                                message = owner.tr("KDE could not apply this shortcut.");
                            }
                            busy = false;
                        });
                    }, function() { finishChange(owner.tr("KDE could not apply this shortcut.")); });
                }
                if (code === 0 || currentKeys.indexOf(code) !== -1) {
                    assign();
                    return;
                }
                owner.call("isGlobalShortcutAvailable", [new DBus.int32(code), ""], function(reply) {
                    if (owner.unpack(reply.value) === true) assign();
                    else {
                        finishChange("");
                        owner.showConflict();
                    }
                }, function() { finishChange(owner.tr("Could not check shortcut availability.")); });
            });
        }

        onReadingChanged: {
            if (!reading && pendingKey >= 0) {
                const code = pendingKey;
                pendingKey = -1;
                Qt.callLater(function() { row.applyShortcut(code); });
            }
        }

        Component.onCompleted: readShortcut()

        Timer {
            interval: 750
            running: row.owner.visible && !row.busy
            repeat: true
            onTriggered: row.readShortcut()
        }

        QQC2.Label {
            text: row.label
            font.bold: true
            Layout.fillWidth: true
        }

        KeySequenceItem {
            id: recorder
            objectName: row.actionName + "-recorder"
            enabled: row.available && !row.busy
            multiKeyShortcutsAllowed: false
            checkForConflictsAgainst: 0
            onKeySequenceModified: row.applyShortcut(row.keyCode)

            Component.onCompleted: {
                for (const button of recorder.children) {
                    if (!(button instanceof QQC2.Button) || !button.checkable) continue;
                    for (const toolTip of button.data) {
                        if (toolTip instanceof QQC2.ToolTip) toolTip.visible = false;
                    }
                }
            }
        }
    }

    contentItem: Item {
        id: content
        implicitHeight: shortcutCard.implicitHeight + 8 + conflictToast.implicitHeight + 12

        QQC2.Pane {
            id: shortcutCard
            objectName: "shortcutCard"
            anchors.left: parent.left
            anchors.right: parent.right
            y: (content.height - height) / 2
            padding: 12
            background: Rectangle {
                color: Kirigami.Theme.alternateBackgroundColor
            }

            contentItem: ColumnLayout {
                spacing: 10

                ShortcutRow {
                    id: toggleRow
                    owner: editor
                    actionName: editor.toggleActionName
                    label: _tr.i18n("Lock cursor to screen")
                }

                ShortcutRow {
                    id: holdRow
                    owner: editor
                    actionName: editor.holdActionName
                    label: _tr.i18n("Hold to pause")
                }

                QQC2.Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    visible: editor.message !== ""
                    text: editor.message
                }
            }
        }

        Item {
            id: conflictToast
            objectName: "conflictToast"
            anchors.left: parent.left
            anchors.right: parent.right
            y: shortcutCard.height + 8
            implicitHeight: conflictMessage.implicitHeight
            property bool showing: false
            opacity: 0

            Kirigami.InlineMessage {
                id: conflictMessage
                anchors.left: parent.left
                anchors.right: parent.right
                visible: true
                type: Kirigami.MessageType.Error
                text: _tr.i18n("This shortcut is already in use")
                Accessible.ignored: !conflictToast.showing
            }
        }

        states: State {
            name: "conflict"
            when: conflictToast.showing
            PropertyChanges { target: shortcutCard; y: 0 }
            PropertyChanges { target: conflictToast; opacity: 1 }
        }

        transitions: [
            Transition {
                to: "conflict"
                SequentialAnimation {
                    NumberAnimation {
                        target: shortcutCard
                        property: "y"
                        duration: 200
                        easing.type: Easing.InOutQuad
                    }
                    NumberAnimation {
                        target: conflictToast
                        property: "opacity"
                        duration: 180
                        easing.type: Easing.InOutQuad
                    }
                }
            },
            Transition {
                from: "conflict"
                SequentialAnimation {
                    NumberAnimation {
                        target: conflictToast
                        property: "opacity"
                        duration: 180
                        easing.type: Easing.InOutQuad
                    }
                    NumberAnimation {
                        target: shortcutCard
                        property: "y"
                        duration: 200
                        easing.type: Easing.InOutQuad
                    }
                }
            }
        ]
    }
}
