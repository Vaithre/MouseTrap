// Listens for press and release events

import org.kde.plasma.workspace.dbus as DBus

DBus.SignalWatcher {
    id: watcher
    service: "org.kde.kglobalaccel"
    path: "/component/kwin"
    iface: "org.kde.kglobalaccel.Component"

    required property string actionName

    signal pressed()
    signal released()

    // D-Bus arguments arrive wrapped as {value: ...}
    function matches(action) {
        const name = action !== null && typeof action === "object" ? action.value : action;
        return name === watcher.actionName;
    }

    function dbusglobalShortcutPressed(component, action, timestamp) {
        if (watcher.matches(action)) watcher.pressed();
    }

    function dbusglobalShortcutReleased(component, action, timestamp) {
        if (watcher.matches(action)) watcher.released();
    }

    // Key repeats are ignored, the handler only avoids a warning per repeat
    function dbusglobalShortcutRepeated(component, action, timestamp) {
    }
}
