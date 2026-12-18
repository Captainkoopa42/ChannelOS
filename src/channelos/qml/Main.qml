import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: root
    width: 1600
    height: 900
    minimumWidth: 1100
    minimumHeight: 650
    visible: false
    color: Theme.c("#050c15")
    title: "ChannelOS"

    property bool playerDetached: false
    property alias playerWindow: detachedPlayer

    function toggleFullscreen() {
        // Qt tracks the screen of the moved top-level window. Use that
        // window's native fullscreen transition, preserving its normal frame.
        var target = playerDetached ? detachedPlayer : root
        if (target.visibility === Window.FullScreen)
            target.showNormal()
        else
            target.showFullScreen()
    }

    function togglePlayer() {
        if (playerDetached) {
            if (detachedPlayer.visibility === Window.FullScreen)
                detachedPlayer.showNormal()
            externalVideo.window = null
            playerDetached = false
            if (root.onDemand.active && (root.screen === "home" || root.screen === "guide"))
                root.screen = "ondemand"
            liveVideoContainer.window = channelOSVideoWindow
            liveVideoContainer.ensurePolished()
            detachedPlayer.hide()
            if (root.visibility === Window.Minimized) root.showNormal()
            root.requestActivate()
            return
        }
        // Only one WindowContainer may own the decoder's native child.
        // Release it explicitly before assigning it to the other host.
        detachedPlayer.showNormal()
        liveVideoContainer.window = null
        playerDetached = true
        externalVideo.window = channelOSVideoWindow
        externalVideo.ensurePolished()
        detachedPlayer.raise()
        detachedPlayer.requestActivate()
    }

    onClosing: {
        if (playerDetached) {
            // No next frame is guaranteed during shutdown. Hide the native
            // child before the top-level windows stop rendering.
            playerDetached = false
            channelOSVideoWindow.hide()
            detachedPlayer.hide()
        }
    }
    Shortcut {
        sequence: "Ctrl+D"
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: !root.keyCaptureActive && !root.startupState.active
        onActivated: root.togglePlayer()
    }
    Shortcut {
        sequence: "F11"
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: !root.keyCaptureActive
        onActivated: root.toggleFullscreen()
    }

    Window {
        id: detachedPlayer
        objectName: "detachedPlayer"
        transientParent: null
        flags: Qt.Window
        visible: false
        width: 960
        height: 540
        minimumWidth: 320
        minimumHeight: 180
        title: "ChannelOS Player    •    F11  Fullscreen    •    Ctrl+D  Return"
        color: root.appBackground
        onClosing: function(close) {
            if (root.playerDetached) {
                close.accepted = false
                root.togglePlayer()
            }
        }
        Text {
            anchors.centerIn: parent
            text: root.playback.eventType === "offair" ? "Off air" : "Choose a channel or video in ChannelOS"
            font.pixelSize: 18
            color: root.textSecondary
        }
        WindowContainer {
            id: externalVideo
            objectName: "externalVideo"
            anchors.fill: parent
            visible: root.playerDetached && (root.onDemand.active
                      || (root.playback.eventType !== "offair" &&
                          (root.playback.active || root.screen === "live" || root.screen === "ondemand")))
        }
    }

    readonly property color appBackground: Theme.c("#050c15")
    readonly property color panel: Theme.c("#081625")
    readonly property color panelRaised: Theme.c("#0d2035")
    readonly property color panelSoft: Theme.c("#10283f")
    readonly property color line: Theme.c("#1a3550")
    readonly property color textPrimary: Theme.c("#f4f7fb")
    readonly property color textSecondary: Theme.c("#9fb0c2")
    readonly property color accent: Theme.c("#1a91ff")
    readonly property color accentBright: Theme.c("#42adff")
    readonly property color liveRed: Theme.c("#ff4a4a")

    property string screen: "home"
    property int homeSelection: 0
    property int homeFocusArea: 0
    property int homeCardSelection: 0
    property int settingsSelection: 0
    property int studioChannelNumber: 0
    property int plannerChannelNumber: 0
    property int selectedRow: 0
    property int selectedProgram: 0
    property int guideSelectionChannel: 0
    property string guideSelectionScheduleId: ""
    // A time (ms) the Guide selection follows while browsing away from now;
    // 0 means "follow what is airing now".
    property real guideFocusMs: 0
    property bool publishingGuideRows: false
    property real guideScrollY: 0
    property int guidePublication: 0
    readonly property var startupState: channelOS && typeof channelOS.startupState !== "undefined"
                                       ? channelOS.startupState : ({active: false})
    // Profiles: the PIN pad to leave a locked profile (CouchKeyFilter routes
    // remote input here while it is open).
    property bool pinPadVisible: false
    property string pinPadTitle: "Enter PIN"
    property string pinPadReason: ""
    signal pinSubmitted(string pin)
    onPinPadVisibleChanged: if (pinPadVisible) pinPad.reset()
    function handlePinIntent(intent, digit) { return pinPad.handleIntent(intent, Number(digit)) }
    function pinRejected(message) { pinPad.rejected(message) }
    // Dedicated Controller Mode: the couch keyboard for whichever text box
    // was selected (CouchKeyFilter opens it and routes controller input here).
    readonly property bool keyboardVisible: onScreenKeyboard.visible
    function openKeyboard(target, label) { onScreenKeyboard.openFor(target, String(label || "")) }
    function closeKeyboard() { if (onScreenKeyboard.visible) onScreenKeyboard.close() }
    function handleKeyboardIntent(intent) { return onScreenKeyboard.handleIntent(String(intent)) }
    OnScreenKeyboard { id: onScreenKeyboard }
    PinPad {
        id: pinPad
        anchors.fill: parent
        z: 390
        visible: root.pinPadVisible
        title: root.pinPadTitle
        reason: root.pinPadReason
        onSubmitted: function(pin) { root.pinSubmitted(pin) }
        onCancelled: root.pinPadVisible = false
    }
    // Boot continues here until the first channel is ready, then fades away.
    BootScreen {
        id: mainBoot
        objectName: "mainBootScreen"
        anchors.fill: parent
        z: 400
        readonly property bool wanted: Boolean(root.startupState.active) && root.startupState.firstReady === false
        visible: opacity > 0
        opacity: wanted ? 1 : 0
        // On quick starts the first channel is ready mid-hop. Give the TV
        // time to land during the fade while the rest of the lineup loads.
        Behavior on opacity {
            NumberAnimation {
                readonly property bool dancing: mainBoot.effectiveStyle === "tv" && !mainBoot.reducedMotion
                duration: dancing ? mainBoot.hopDuration : 420
                easing.type: dancing ? Easing.InQuad : Easing.Linear
            }
        }
        loadingStyle: String(root.settingsSnapshot.loadingStyle || "tv")
        showStatic: String(root.settingsSnapshot.bootVideo || "static") !== "off"
        reducedMotion: Boolean(root.settingsSnapshot.reducedMotion)
        progress: Number(root.startupState.progress || 0)
        message: String(root.startupState.message || "Tuning in…")
    }
    Rectangle {
        z: 350
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - 12
        width: Math.min(parent.width - 48, startupLabel.implicitWidth + 36)
        height: 38
        radius: 8
        color: Theme.c("#0d2035")
        border.color: Theme.c("#1a91ff")
        visible: Boolean(root.startupState.active)
        Text { id: startupLabel; anchors.centerIn: parent; color: Theme.c("#f4f7fb");
               text: String(root.startupState.message || "Loading your channels…"); font.pixelSize: 15 }
    }
    property int selectedLibrary: 0
    property string statusMessage: ""
    property bool liveHudVisible: false
    property bool infoVisible: false
    property var libraryInfoItem: ({})
    property string channelEntry: ""
    property int volumePercent: 100
    property bool muted: false
    property bool audioHudVisible: false
    property bool controllerConnected: false
    property string controllerName: ""
    property string controllerFamily: ""
    // Keyboard mapper: while true, key presses reach QML untranslated.
    property bool keyCaptureActive: false
    readonly property var settingsSnapshot:
        channelOS && channelOS.settings
        ? channelOS.settings
        : ({
               volumePercent: 100,
               muted: false,
               skipBackSeconds: 10,
               skipForwardSeconds: 30,
               performanceProfile: "standard",
               generateVideoThumbnails: true,
               artworkCacheLimitMb: 0,
               backgroundArtworkDuringPlayback: true,
               reducedMotion: false
           })
    readonly property int configuredSkipBackSeconds:
        Math.max(1, Number(settingsSnapshot.skipBackSeconds || 10))
    readonly property int configuredSkipForwardSeconds:
        Math.max(1, Number(settingsSnapshot.skipForwardSeconds || 30))

    signal homeMenuActivated(int index)

    // The saved theme drives every screen sharing this engine (Theme.qml).
    Binding {
        target: Theme
        property: "spec"
        value: channelOS && channelOS.themeSpec ? channelOS.themeSpec : ({})
    }
    Binding {
        target: Theme
        property: "name"
        value: channelOS && channelOS.themeSpec && channelOS.themeSpec.name
               ? String(channelOS.themeSpec.name)
               : channelOS && channelOS.settings && channelOS.settings.theme
               ? String(channelOS.settings.theme) : "channelos"
    }
    // Guide LIVE: first press returns the Guide to now, a second press
    // watches the selected channel live (CouchKeyFilter.activateGuideLive).
    signal guideLiveActivated()
    signal homeCardActivated(int index)

    // One authoritative lower-third mode. This prevents the bounded HUD from
    // momentarily rendering Live and then On Demand (or vice versa) while the
    // controller publishes a screen/playback transition.
    readonly property string bottomHudMode: {
        if (screen === "ondemand" && onDemand && onDemand.active)
            return "ondemand"
        if (screen === "live" && playback && playback.active)
            return "live"
        return "hidden"
    }

    // Context properties are cleared during engine teardown. Guarding
    // these bindings keeps shutdown quiet without changing runtime behavior.
    property var playback: channelOS ? channelOS.playback : ({ active: false })
    readonly property string playbackError:
        playback && playback.error ? String(playback.error) : ""
    property var homeTelevision: channelOS
                                ? channelOS.homeTelevision
                                : ({
                                      mode: "static",
                                      isUnassigned: true,
                                      channelNumber: 1,
                                      displayNumber: "001",
                                      channelName: "ChannelOS",
                                      title: "NO PROGRAMMING",
                                      continueLabel: "Set Up Channel 001"
                                  })
    property var onDemand: channelOS ? channelOS.onDemand : ({ active: false })
    property var librarySnapshot: channelOS ? channelOS.librarySnapshot : ({ items: [] })
    property var libraryItems: librarySnapshot.items || []
    property var snapshot: channelOS ? channelOS.snapshot : ({ rows: [] })
    property var rows: snapshot.rows || []
    property real horizonStartMs: snapshot.horizonStartMs || 0
    property real horizonEndMs: snapshot.horizonEndMs || 1
    property real generatedAtMs: snapshot.generatedAtMs || 0
    property real horizonSpanMs: Math.max(1, horizonEndMs - horizonStartMs)
    property bool guideLiveWindow: snapshot.isLiveWindow === undefined ? true : Boolean(snapshot.isLiveWindow)
    readonly property bool guideAtNow: guideLiveWindow && guideFocusMs <= 0
                                       && selectedProgram === currentProgramIndex(selectedRow)

    function requestVisibleGuideRows() {
        if (!channelOS || typeof channelOS.requestGuideRows !== "function") return
        if (screen !== "guide") { channelOS.requestGuideRows(-1, -1); return }
        var first = Math.max(0, Math.floor(guideList.contentY / 76) - 2)
        var last = Math.ceil((guideList.contentY + guideList.height) / 76) + 2
        channelOS.requestGuideRows(first, Math.max(first, last))
    }
    onScreenChanged: requestVisibleGuideRows()
    onSelectedRowChanged: { requestVisibleGuideRows(); rememberGuideSelection() }
    onSelectedProgramChanged: rememberGuideSelection()

    function rememberGuideSelection() {
        if (publishingGuideRows || !rows || !rows[selectedRow]) return
        guideSelectionChannel = Number(rows[selectedRow].channelNumber || 0)
        var programs = programsForRow(selectedRow)
        var selected = programs[selectedProgram]
        guideSelectionScheduleId = selected && !selected.isPending ? String(selected.scheduleId || "") : ""
    }

    function programsForRow(rowIndex) {
        if (!rows || rowIndex < 0 || rowIndex >= rows.length)
            return []
        return rows[rowIndex].programs || []
    }

    function programIndexAt(rowIndex, ms) {
        var programs = programsForRow(rowIndex)
        var best = programs.length > 0 ? 0 : -1
        var distance = -1
        for (var i = 0; i < programs.length; ++i) {
            var start = Number(programs[i].startMs || 0)
            var end = Number(programs[i].endMs || 0)
            if (start <= ms && ms < end)
                return i
            var gap = Math.min(Math.abs(start - ms), Math.abs(end - ms))
            if (distance < 0 || gap < distance) {
                best = i
                distance = gap
            }
        }
        return best
    }

    function currentProgramIndex(rowIndex) {
        if (guideFocusMs > 0)
            return programIndexAt(rowIndex, guideFocusMs)
        var programs = programsForRow(rowIndex)
        for (var i = 0; i < programs.length; ++i) {
            if (programs[i].isCurrent)
                return i
        }
        return programs.length > 0 ? 0 : -1
    }

    function selectRow(rowIndex) {
        if (!rows || rows.length === 0)
            return
        selectedRow = Math.max(0, Math.min(rows.length - 1, rowIndex))
        selectedProgram = currentProgramIndex(selectedRow)
        guideList.positionViewAtIndex(selectedRow, ListView.Contain)
    }

    function selectedRowData() {
        if (!rows || rows.length === 0 || selectedRow < 0 || selectedRow >= rows.length)
            return ({ channelNumber: 1, displayNumber: "001", channelName: "ChannelOS", isUnassigned: true, programs: [] })
        return rows[selectedRow]
    }

    function selectedProgramData() {
        var programs = programsForRow(selectedRow)
        if (selectedProgram < 0 || selectedProgram >= programs.length)
            return ({ title: "No Programming", startMs: 0, endMs: 0, isCurrent: false, isUnassigned: false })
        return programs[selectedProgram]
    }

    function selectedLibraryData() {
        if (!libraryItems
                || selectedLibrary < 0
                || selectedLibrary >= libraryItems.length) {
            return ({
                title: "No media indexed",
                fileName: "",
                path: "",
                sourceRoot: "",
                sourceName: "",
                durationSeconds: 0,
                sizeBytes: 0,
                containerFormat: ""
            })
        }

        return libraryItems[selectedLibrary]
    }

    function libraryItemForAsset(assetId) {
        var target = String(assetId || "")
        if (!target.length || !libraryItems)
            return ({})
        for (var i = 0; i < libraryItems.length; ++i) {
            if (String(libraryItems[i].assetId || "") === target)
                return libraryItems[i]
        }
        return ({})
    }

    function infoItem() {
        if (screen === "live")
            return playback || ({})
        if (screen === "ondemand") {
            var media = libraryItemForAsset(onDemand.assetId)
            return media.assetId ? media : (onDemand || ({}))
        }
        if (screen === "guide")
            return selectedProgramData()
        if (screen === "library")
            return libraryInfoItem || ({})
        return homeTelevision || ({})
    }

    function infoEyebrow() {
        if (screen === "live")
            return "LIVE TELEVISION"
        if (screen === "ondemand")
            return "ON DEMAND"
        if (screen === "guide")
            return "GUIDE PROGRAM"
        if (screen === "library")
            return "OWNED LIBRARY"
        return "HOME TELEVISION"
    }

    function infoTitle() {
        var item = infoItem()
        return String(item.title || item.fileName || "No Programming")
    }

    function infoSubtitle() {
        if (screen === "live")
            return "CH " + (playback.displayNumber || "---")
                   + "  " + (playback.channelName || "")
        if (screen === "ondemand")
            return String(infoItem().sourceName || "Your owned media")
        if (screen === "guide") {
            var row = selectedRowData()
            return "CH " + (row.displayNumber || "---")
                   + "  " + (row.channelName || "")
        }
        if (screen === "library")
            return String(infoItem().sourceName || "Your owned media")
        return "CH " + (homeTelevision.displayNumber || "001")
               + "  " + (homeTelevision.channelName || "ChannelOS")
    }

    function televisionClockText(tv) {
        if (tv.isLive) return "Live · Broadcast Clock"
        var ahead = Number(tv.aheadSeconds || 0)
        return (ahead >= 0.5 ? Math.round(ahead) + "s ahead of live"
                            : Math.round(Number(tv.lagSeconds || 0)) + "s behind live")
                + " · Viewer Clock"
    }

    function televisionClockBadge(tv) {
        var ahead = Number(tv.aheadSeconds || 0)
        var offset = ahead >= 0.5 ? Math.round(ahead) + "s AHEAD"
                                : Math.round(Number(tv.lagSeconds || 0)) + "s BEHIND"
        if (tv.paused) return "PAUSED" + (tv.isLive ? "" : " · " + offset)
        return tv.isLive ? "LIVE" : offset + (ahead >= 0.5 ? " OF LIVE" : " LIVE")
    }

    function infoRows() {
        var item = infoItem()
        var result = []
        if (screen === "live" || screen === "home") {
            var tv = screen === "live" ? playback : homeTelevision
            var state = tv.paused
                      ? "Paused · " + televisionClockText(tv)
                      : televisionClockText(tv)
            result.push({ label: "STATUS", value: state })
            result.push({
                label: "AIRTIME",
                value: tv.programStartMs
                       ? formatClock(tv.programStartMs) + " – "
                         + formatClock(tv.programEndMs)
                       : "No scheduled airtime"
            })
            if (Number(tv.programEndMs || 0) > Number(tv.programStartMs || 0)) {
                result.push({
                    label: "PROGRAM LENGTH",
                    value: formatDurationSeconds(
                               (Number(tv.programEndMs)
                                - Number(tv.programStartMs)) / 1000)
                })
            }
            if (String(tv.nextTitle || "").length) {
                result.push({
                    label: "NEXT",
                    value: String(tv.nextTitle)
                           + (tv.nextStartMs
                              ? " · " + formatClock(tv.nextStartMs)
                              : "")
                })
            }
            result.push({
                label: "WHY THIS IS HERE",
                value: screen === "live"
                       ? "This item is the current scheduled program on this channel."
                       : "Home is showing the channel ChannelOS will continue or tune."
            })
            return result
        }

        if (screen === "guide") {
            var when = item.isCurrent ? "On now"
                     : (item.isPast ? "Earlier" : "Upcoming")
            result.push({ label: "STATUS", value: when })
            result.push({
                label: "AIRTIME",
                value: formatClock(item.startMs) + " – " + formatClock(item.endMs)
            })
            result.push({
                label: "PROGRAM LENGTH",
                value: formatDurationSeconds(item.durationSeconds)
            })
            result.push({
                label: "WHY THIS IS HERE",
                value: "This exact occurrence comes from the channel's authoritative generated schedule."
            })
            return result
        }

        if (screen === "ondemand") {
            result.push({
                label: "PLAYBACK",
                value: (onDemand.paused ? "Paused · " : "Playing · ")
                       + formatDurationSeconds(onDemand.positionSeconds)
                       + " of " + formatDurationSeconds(onDemand.durationSeconds)
            })
        } else if (Boolean(item.continueWatching)) {
            result.push({
                label: "CONTINUE WATCHING",
                value: formatDurationSeconds(item.watchPositionSeconds)
                       + " of " + formatDurationSeconds(item.durationSeconds)
            })
        }

        result.push({
            label: "LENGTH",
            value: formatDurationSeconds(item.durationSeconds
                                         || onDemand.durationSeconds)
        })
        if (String(item.containerFormat || "").length)
            result.push({ label: "FORMAT", value: String(item.containerFormat) })
        if (Number(item.sizeBytes || 0) > 0)
            result.push({ label: "FILE SIZE", value: formatBytes(item.sizeBytes) })
        if (String(item.fileName || "").length)
            result.push({ label: "FILE", value: String(item.fileName) })
        if (String(item.path || "").length)
            result.push({ label: "LOCATION", value: String(item.path) })
        result.push({
            label: "OWNERSHIP",
            value: "Indexed in place. ChannelOS does not move or take ownership of this file."
        })
        return result
    }

    function paintStatic(canvas) {
        var ctx = canvas.getContext("2d")
        ctx.fillStyle = Theme.c("#111820")
        ctx.fillRect(0, 0, canvas.width, canvas.height)
        for (var i = 0; i < 1800; ++i) {
            var g = 45 + Math.floor(Math.random() * 160)
            ctx.fillStyle = "rgb(" + g + "," + g + "," + g + ")"
            var size = 1 + Math.floor(Math.random() * 3)
            ctx.fillRect(
                Math.random() * canvas.width,
                Math.random() * canvas.height,
                size,
                size
            )
        }
    }

    function formatDurationSeconds(seconds) {
        var total = Math.max(0, Math.floor(Number(seconds) || 0))

        if (total <= 0)
            return "Unknown duration"

        var hours = Math.floor(total / 3600)
        var minutes = Math.floor((total % 3600) / 60)
        var secs = total % 60

        if (hours > 0) {
            return hours + ":"
                   + (minutes < 10 ? "0" : "") + minutes + ":"
                   + (secs < 10 ? "0" : "") + secs
        }

        return minutes + ":" + (secs < 10 ? "0" : "") + secs
    }

    function formatBytes(bytes) {
        var value = Number(bytes) || 0

        if (value >= 1073741824)
            return (value / 1073741824).toFixed(2) + " GB"

        if (value >= 1048576)
            return (value / 1048576).toFixed(1) + " MB"

        if (value >= 1024)
            return (value / 1024).toFixed(1) + " KB"

        return value + " B"
    }

    function formatClock(ms) {
        if (!ms)
            return "--:--"
        var d = new Date(ms)
        var hours = d.getHours()
        var minutes = d.getMinutes()
        var suffix = hours >= 12 ? "PM" : "AM"
        hours = hours % 12
        if (hours === 0)
            hours = 12
        return hours + ":" + (minutes < 10 ? "0" : "") + minutes + " " + suffix
    }

    function guideDayLabel(ms) {
        if (!ms)
            return ""
        var day = new Date(ms)
        day.setHours(0, 0, 0, 0)
        var today = new Date(generatedAtMs || Date.now())
        today.setHours(0, 0, 0, 0)
        var delta = Math.round((day.getTime() - today.getTime()) / 86400000)
        var name = delta === 0 ? "TODAY"
                 : delta === 1 ? "TOMORROW"
                 : delta === -1 ? "YESTERDAY"
                 : day.toLocaleDateString(Qt.locale(), "dddd").toUpperCase()
        return name + "  " + formatDate(ms)
    }

    function formatDate(ms) {
        if (!ms)
            return ""
        var d = new Date(ms)
        return d.toLocaleDateString(Qt.locale(), "ddd, MMM d")
    }

    function showStatus(message, durationMs) {
        statusMessage = message
        statusTimer.interval = durationMs || 2600
        statusTimer.restart()
    }

    // Beta 2: tell the user once if a channel restarted during the upgrade.
    property bool migrationNoticeChecked: false
    onStartupStateChanged: {
        if (migrationNoticeChecked || Boolean(startupState.active) || !channelOS
                || typeof channelOS.takeMigrationNotice !== "function")
            return
        migrationNoticeChecked = true
        var notice = channelOS.takeMigrationNotice()
        if (notice.length > 0)
            showStatus(notice, 9000)
    }

    function syncDisplayedSettings() {
        volumePercent = Math.max(
                    0,
                    Math.min(100, Number(settingsSnapshot.volumePercent || 0)))
        muted = Boolean(settingsSnapshot.muted)
    }

    Component.onCompleted: {
        syncDisplayedSettings()
        if (rows.length > 0)
            selectRow(0)
    }

    onSettingsSnapshotChanged: syncDisplayedSettings()

    onRowsChanged: {
        if (rows.length === 0) return
        var scrollY = guideScrollY
        var publication = ++guidePublication
        var rowIndex = Math.min(selectedRow, rows.length - 1)
        for (var index = 0; index < rows.length; ++index) {
            if (Number(rows[index].channelNumber) === guideSelectionChannel) {
                rowIndex = index
                break
            }
        }
        var programs = programsForRow(rowIndex)
        var programIndex = currentProgramIndex(rowIndex)
        for (var item = 0; item < programs.length; ++item) {
            if (String(programs[item].scheduleId) === guideSelectionScheduleId) {
                programIndex = item
                break
            }
        }
        publishingGuideRows = true
        selectedRow = rowIndex
        selectedProgram = programIndex
        // Replacing one projected row must not snap a wheel/flick viewport back
        // to the keyboard selection. Restore it after ListView adopts the model.
        Qt.callLater(function() {
            if (publication !== root.guidePublication) return
            guideList.contentY = Math.max(0, Math.min(scrollY, guideList.contentHeight - guideList.height))
            root.guideScrollY = guideList.contentY
            root.publishingGuideRows = false
            root.rememberGuideSelection()
            root.requestVisibleGuideRows()
        })
    }

    onLibraryItemsChanged: {
        if (libraryItems.length === 0) {
            selectedLibrary = 0
        } else {
            selectedLibrary = Math.max(
                0,
                Math.min(
                    selectedLibrary,
                    libraryItems.length - 1
                )
            )
        }
    }

    Timer {
        interval: 15000
        repeat: true
        running: true
        onTriggered: {
            if (channelOS)
                channelOS.refresh()
        }
    }

    Timer {
        id: statusTimer
        interval: 2600
        repeat: false
        onTriggered: root.statusMessage = ""
    }

    Component {
        id: infoPanelComponent

        Rectangle {
            color: Theme.c("#f4071422")
            border.color: root.line
            border.width: 1

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 5
                color: root.accentBright
            }

            Flickable {
                anchors.fill: parent
                anchors.leftMargin: 5
                contentWidth: width
                contentHeight: infoColumn.implicitHeight + 76
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: infoColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 34
                    spacing: 14

                    Text {
                        text: root.infoEyebrow()
                        color: root.accentBright
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        font.letterSpacing: 2.4
                    }

                    Text {
                        text: root.infoTitle()
                        color: root.textPrimary
                        width: parent.width
                        wrapMode: Text.Wrap
                        font.pixelSize: 30
                        font.weight: Font.DemiBold
                    }

                    Text {
                        text: root.infoSubtitle()
                        color: root.textSecondary
                        width: parent.width
                        wrapMode: Text.Wrap
                        font.pixelSize: 17
                    }

                    Rectangle {
                        width: parent.width
                        height: 1
                        color: root.line
                    }

                    Repeater {
                        model: root.infoRows()

                        delegate: Column {
                            required property var modelData
                            width: infoColumn.width
                            spacing: 5

                            Text {
                                text: modelData.label
                                color: root.accentBright
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                font.letterSpacing: 1.4
                            }

                            Text {
                                text: modelData.value
                                color: root.textPrimary
                                width: parent.width
                                wrapMode: Text.WrapAnywhere
                                font.pixelSize: 16
                                lineHeight: 1.18
                            }
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: 1
                        color: root.line
                    }

                    Text {
                        text: "I / ESC  Close Info"
                        color: root.textSecondary
                        font.pixelSize: 13
                    }
                }
            }
        }
    }

    // QML-only screens can use a normal dimmed drawer above their content.
    Item {
        id: infoSceneOverlay
        anchors.fill: parent
        z: 120
        visible: root.infoVisible && root.screen === "library"

        Rectangle {
            anchors.fill: parent
            color: Theme.c("#8a02070d")

            MouseArea {
                anchors.fill: parent
                onClicked: root.infoVisible = false
            }
        }

        Loader {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: Math.min(620, Math.max(470, parent.width * 0.40))
            sourceComponent: infoPanelComponent
        }
    }

    // The native libVLC child can sit above ordinary QML items on Windows.
    // Home and Guide can also contain that native preview, so all screens that
    // may present video use this bounded top-level drawer. This follows the
    // proven HUD composition rule without recreating a full-screen transparent
    // sibling.
    Window {
        id: infoOverlay
        transientParent: root
        flags: Qt.Tool
               | Qt.FramelessWindowHint
               | Qt.WindowDoesNotAcceptFocus
               | Qt.WindowTransparentForInput
        color: "transparent"
        x: root.x + root.width - width
        y: root.y
        width: Math.min(620, Math.max(470, root.width * 0.40))
        height: root.height
        visible: root.visible
                 && root.visibility !== Window.Minimized
                 && root.infoVisible
                 && (root.screen === "home"
                     || root.screen === "guide"
                     || root.screen === "live"
                     || root.screen === "ondemand")

        Loader {
            anchors.fill: parent
            sourceComponent: infoPanelComponent
        }
    }

    ThemeBackdrop {
        anchors.fill: parent
    }

    // Native libVLC presentation surface.
    //
    // This exists as part of the QML hierarchy from application startup.
    // Qt owns its native parenting, geometry and visibility; ChannelOS
    // playback only receives the contained QWindow handle.
    WindowContainer {
        id: liveVideoContainer
        objectName: "embeddedVideo"

        // Keep the Guide geometry on the path already validated on Windows.
        // Home uses the same root-coordinate idea, but its native surface is
        // made visible from remembered/default television state before libVLC
        // starts. Decoder activity must not be the thing that makes its target
        // HWND visible; otherwise Windows can create D3D11 output against a
        // hidden child and leave the Home picture blank on boot.
        readonly property bool fullPresentation:
            root.screen === "live" || root.screen === "ondemand"
        readonly property bool showHomePreview:
            root.screen === "home"
            && (root.homeTelevision.mode !== "static" || root.onDemand.active)
        readonly property bool showGuidePreview:
            root.screen === "guide" && Boolean(root.playback.active)

        x: fullPresentation
           ? 0
           : (showHomePreview
              ? homeLeft.width + 24
              : guideScreen.x + guideHeader.x
                + guidePreviewPanel.x + guideVideoSlot.x)

        y: fullPresentation
           ? 0
           : (showHomePreview
              ? 24
              : guideScreen.y + guideHeader.y
                + guidePreviewPanel.y + guideVideoSlot.y)

        width: fullPresentation
               ? root.width
               : (showHomePreview
                  ? homePreview.width - 12
                  : guideVideoSlot.width)

        height: fullPresentation
                ? root.height
                : (showHomePreview
                   ? homeVideoSlot.height
                   : guideVideoSlot.height)

        // Keep the native child alive while an error is shown. Destroying or
        // hiding the target in response to a presentation warning prevents
        // libVLC from recovering on its existing surface.
        // The native Windows child sits above every QML layer, even at
        // z: 400. Show it after the last boot frame. The startup gate still
        // waits for the child to be exposed before attaching the decoder.
        visible: !mainBoot.visible && !root.playerDetached && (fullPresentation || showHomePreview || showGuidePreview
                 || (root.screen === "home" && root.onDemand.active))
                 && (root.onDemand.active || root.playback.eventType !== "offair")
        window: channelOSVideoWindow
        z: 50
    }

    Rectangle {
        z: 51
        visible: root.playerDetached && (liveVideoContainer.fullPresentation
                 || root.screen === "home" || root.screen === "guide")
        x: root.screen === "home" ? homeLeft.width + 24 : liveVideoContainer.x
        y: root.screen === "home" ? 24 : liveVideoContainer.y
        width: root.screen === "home" ? homePreview.width - 12 : liveVideoContainer.width
        height: root.screen === "home" ? homeVideoSlot.height : liveVideoContainer.height
        color: root.panel
        Column {
            anchors.centerIn: parent
            spacing: 12
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Video in separate window"
                font.pixelSize: parent.parent.width > 500 ? 26 : 15
                font.weight: Font.DemiBold
                color: root.textPrimary
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8
                ChannelButton {
                    text: "Return Video"
                    highlighted: true
                    onClicked: {
                        if (root.onDemand.active) root.screen = "ondemand"
                        root.togglePlayer()
                    }
                }
                ChannelButton {
                    visible: liveVideoContainer.fullPresentation
                    text: "Home"
                    onClicked: root.screen = "home"
                }
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        z: 49
        visible: root.screen === "live" && root.playback.eventType === "offair"
        color: Theme.c("#071321")
        Column {
            anchors.centerIn: parent
            spacing: 14
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.playback.channelName || "ChannelOS"; color: Theme.c("#91b9e1"); font.pixelSize: 22 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.playback.unavailable ? "Program unavailable" : "Off air"; color: Theme.c("#f0f6ff"); font.pixelSize: 48; font.weight: Font.DemiBold }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.playback.unavailable
                      ? ((root.playback.title && root.playback.title !== "Unavailable program" ? root.playback.title + " can't be found right now. " : "This program's file can't be found right now. ")
                         + "The channel stays on schedule.")
                      : "No scheduled program at this broadcast time"
                color: Theme.c("#a3b6ca"); font.pixelSize: 16
            }
        }
    }

    Window {
        id: playbackErrorOverlay
        transientParent: root
        flags: Qt.Tool
               | Qt.FramelessWindowHint
               | Qt.WindowDoesNotAcceptFocus
               | Qt.WindowTransparentForInput
        color: "transparent"
        x: root.x + Math.round((root.width - width) / 2)
        y: root.y + Math.round((root.height - height) / 2)
        width: Math.min(760, root.width - 80)
        height: 210
        visible: root.visible
                 && root.visibility !== Window.Minimized
                 && root.playbackError.length > 0
                 && (root.screen === "home"
                     || root.screen === "guide"
                     || root.screen === "live"
                     || root.screen === "ondemand")

        Rectangle {
            anchors.fill: parent
            radius: 12
            color: Theme.v("#f20a1725")
            border.color: root.liveRed
            border.width: 2

            Column {
                anchors.fill: parent
                anchors.margins: 24
                spacing: 12

                Text {
                    text: "PLAYBACK UNAVAILABLE"
                    color: root.liveRed
                    font.pixelSize: 22
                    font.weight: Font.Bold
                    font.letterSpacing: 2
                }

                Text {
                    width: parent.width
                    text: root.playbackError
                    color: Theme.v("#f4f7fb")
                    font.pixelSize: 16
                    wrapMode: Text.Wrap
                }

                Text {
                    width: parent.width
                    text: "Return Home, restore the file if it moved, and re-scan that Library folder."
                    color: Theme.v("#9fb0c2")
                    font.pixelSize: 14
                    wrapMode: Text.Wrap
                }
            }
        }
    }

    // Windows-safe television HUD architecture.
    //
    // The libVLC target is a native child window. A second full-screen
    // transparent native sibling can obscure it across maximize/restore
    // transitions, so ChannelOS keeps HUD surfaces bounded to the pixels they
    // actually draw. The translucent lower-third is a bounded transient
    // top-level Window so Windows/DWM owns its alpha composition.

    // Top-center numeric channel entry.
    WindowContainer {
        id: channelEntryContainer
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: 44
        width: Math.max(150, 72 + root.channelEntry.length * 22)
        height: 64
        visible: (root.screen === "live" || root.screen === "ondemand")
                 && root.channelEntry.length > 0
        z: 60

        window: Window {
            color: "transparent"
            flags: Qt.FramelessWindowHint
                   | Qt.WindowDoesNotAcceptFocus
                   | Qt.WindowTransparentForInput

            Rectangle {
                anchors.fill: parent
                radius: 10
                color: Theme.v("#dc081625")
                border.color: Theme.v("#42adff")
                border.width: 1

                Text {
                    anchors.centerIn: parent
                    text: "CH " + root.channelEntry
                    color: Theme.v("#f4f7fb")
                    font.pixelSize: 28
                    font.weight: Font.Bold
                    font.letterSpacing: 2
                }
            }
        }
    }

    // Top-left volume / mute popup.
    WindowContainer {
        id: audioHudContainer
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.leftMargin: 34
        anchors.topMargin: 28
        width: root.muted ? 128 : 118
        height: 44
        visible: root.audioHudVisible
                 && (root.screen === "live" || root.screen === "ondemand")
        z: 60

        window: Window {
            color: "transparent"
            flags: Qt.FramelessWindowHint
                   | Qt.WindowDoesNotAcceptFocus
                   | Qt.WindowTransparentForInput

            Rectangle {
                anchors.fill: parent
                radius: 8
                color: Theme.v("#dc081625")

                Text {
                    anchors.centerIn: parent
                    text: root.muted ? "MUTED" : "VOL " + root.volumePercent
                    color: root.muted ? root.liveRed : Theme.v("#f4f7fb")
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                }
            }
        }
    }

    // Transparent bounded bottom HUD.
    //
    // IMPORTANT: this is intentionally a top-level transient Window, NOT a
    // WindowContainer child. The old full-screen native HUD could obscure VLC
    // after maximize, while the bounded child HUD could not alpha-compose over
    // the VLC child reliably. This keeps the old translucent HUD look while
    // limiting the overlay to only the lower-third pixels.
    Window {
        id: bottomHudOverlay
        transientParent: root
        flags: Qt.Tool
               | Qt.FramelessWindowHint
               | Qt.WindowDoesNotAcceptFocus
               | Qt.WindowTransparentForInput
        color: "transparent"

        x: root.x
        y: root.y + root.height - height
        width: root.width
        height: root.bottomHudMode === "live" ? 255 : 220

        visible: root.visible
                 && root.visibility !== Window.Minimized
                 && root.bottomHudMode !== "hidden"
                 && (root.bottomHudMode !== "live"
                     || root.liveHudVisible)

        readonly property string hudMode: root.bottomHudMode

        readonly property real liveProgressFraction: {
            var start = Number(root.playback.programStartMs || 0)
            var end = Number(root.playback.programEndMs || 0)
            var viewer = Number(root.playback.viewerTimeMs || 0)
            if (end <= start)
                return 0
            return Math.max(0, Math.min(1, (viewer - start) / (end - start)))
        }

        readonly property real onDemandProgressFraction: {
            var duration = Number(root.onDemand.durationSeconds || 0)
            var position = Number(root.onDemand.positionSeconds || 0)
            if (duration <= 0)
                return 0
            return Math.max(0, Math.min(1, position / duration))
        }

        // Classic Live-TV lower third.
        Item {
            anchors.fill: parent
            visible: bottomHudOverlay.hudMode === "live"

            Rectangle {
                anchors.fill: parent

                // Same old ChannelOS lower-third color. Because this Rectangle
                // now lives in a top-level alpha-composited Window, its alpha
                // blends with the video instead of resolving against a native
                // child backing surface.
                color: Theme.v("#e6081625")

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 2
                    color: Theme.v("#1a91ff")
                    opacity: 0.75
                }

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 34
                    spacing: 10

                    Row {
                        spacing: 16

                        Text {
                            text: "CH "
                                  + (root.playback.displayNumber || "---")
                                  + "   "
                                  + (root.playback.channelName || "")
                            color: Theme.v("#42adff")
                            font.pixelSize: 22
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            height: 30
                            width: liveStateText.implicitWidth + 24
                            radius: 15
                            color: root.playback.paused
                                   ? Theme.v("#9a6a20")
                                   : (root.playback.isLive
                                      ? Theme.v("#a83232")
                                      : Theme.v("#164d80"))

                            Text {
                                id: liveStateText
                                objectName: "liveClockStatus"
                                anchors.centerIn: parent
                                text: root.televisionClockBadge(root.playback)
                                color: Theme.v("#f4f7fb")
                                font.pixelSize: 14
                                font.weight: Font.Bold
                            }
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: 10

                        Rectangle {
                            visible: Boolean(root.playback.isAdvertisement)
                            width: 42
                            height: 30
                            radius: 5
                            color: Theme.v("#9a6a20")
                            Text {
                                anchors.centerIn: parent
                                text: "AD"
                                color: Theme.v("#f4f7fb")
                                font.pixelSize: 15
                                font.weight: Font.Bold
                            }
                        }

                        Text {
                            text: root.playback.isAdvertisement
                                  ? ("Ad break"
                                     + (root.playback.parentProgramTitle
                                         ? " • " + root.playback.parentProgramTitle : ""))
                                  : (root.playback.title || "No Programming")
                            color: Theme.v("#f4f7fb")
                            font.pixelSize: 30
                            font.weight: Font.DemiBold
                            width: parent.width - (root.playback.isAdvertisement ? 52 : 0)
                            elide: Text.ElideRight
                        }
                    }

                    Text {
                        visible: Boolean(root.playback.isAdvertisement)
                        text: "Playing: " + (root.playback.title || "Commercial")
                              + " • " + Math.ceil(root.playback.breakRemainingSeconds || 0) + "s remaining"
                        color: Theme.v("#9fb0c2")
                        font.pixelSize: 14
                        elide: Text.ElideRight
                    }

                    Row {
                        width: parent.width
                        spacing: 18

                        Text {
                            text: root.formatClock(root.playback.programStartMs)
                                  + " - "
                                  + root.formatClock(root.playback.programEndMs)
                            color: Theme.v("#9fb0c2")
                            font.pixelSize: 17
                        }

                        Text {
                            text: root.playback.isLive
                                  ? "Broadcast Clock"
                                  : "Viewer Clock"
                            color: root.playback.isLive
                                   ? root.liveRed
                                   : Theme.v("#42adff")
                            font.pixelSize: 17
                            font.weight: Font.DemiBold
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: 5
                        radius: 3
                        color: Theme.v("#31465b")

                        Rectangle {
                            width: parent.width * bottomHudOverlay.liveProgressFraction
                            height: parent.height
                            radius: 3
                            color: Theme.v("#42adff")
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: 20

                        Text {
                            text: "NEXT"
                            color: Theme.v("#9fb0c2")
                            font.pixelSize: 14
                            font.weight: Font.Bold
                        }

                        Text {
                            text: root.playback.nextTitle || "No next program"
                            color: Theme.v("#f4f7fb")
                            font.pixelSize: 16
                            width: parent.width * 0.57
                            elide: Text.ElideRight
                        }

                        Text {
                            text: root.playback.nextStartMs
                                  ? root.formatClock(root.playback.nextStartMs)
                                  : ""
                            color: Theme.v("#9fb0c2")
                            font.pixelSize: 15
                        }
                    }
                }

                Row {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: 32
                    anchors.bottomMargin: 16
                    spacing: 25

                    Text { text: root.controllerConnected ? "A / X  Pause / Play" : "SPACE  Pause / Play"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: (root.controllerConnected ? "LT  -" : "LEFT  -") + root.configuredSkipBackSeconds + "s"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: (root.controllerConnected ? "RT  +" : "RIGHT  +") + root.configuredSkipForwardSeconds + "s"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: root.controllerConnected ? "LB/RB  Channel" : "UP/DOWN  Channel"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: root.controllerConnected ? "MENU  Home" : "0-9  Tune"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: root.controllerConnected ? "R3  Previous" : "P  Previous"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: root.controllerConnected ? "R-STICK  Volume" : "+/-  Volume"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { visible: !root.controllerConnected; text: "M  Mute"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: root.controllerConnected ? "L3  Live" : "L  Live"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: root.controllerConnected ? "Y  Info  ·  VIEW  Guide" : "I  Info  ·  G  Guide"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                }
            }
        }

        // Classic On Demand lower third.
        Item {
            anchors.fill: parent
            visible: bottomHudOverlay.hudMode === "ondemand"

            Rectangle {
                anchors.fill: parent
                color: Theme.v("#e6081625")

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 2
                    color: Theme.v("#1a91ff")
                }

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 34
                    spacing: 10

                    Row {
                        spacing: 18

                        Text {
                            text: "CHANNEL OS  |  ON DEMAND"
                            color: Theme.v("#42adff")
                            font.pixelSize: 20
                            font.weight: Font.DemiBold
                            font.letterSpacing: 1
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            height: 28
                            width: odStateText.implicitWidth + 24
                            radius: 14
                            color: root.onDemand.paused
                                   ? Theme.v("#9a6a20")
                                   : Theme.v("#164d80")

                            Text {
                                id: odStateText
                                anchors.centerIn: parent
                                text: root.onDemand.paused ? "PAUSED" : "PLAYING"
                                color: Theme.v("#f4f7fb")
                                font.pixelSize: 13
                                font.weight: Font.Bold
                            }
                        }
                    }

                    Text {
                        text: root.onDemand.title || "Owned Media"
                        color: Theme.v("#f4f7fb")
                        font.pixelSize: 29
                        font.weight: Font.DemiBold
                        width: parent.width
                        elide: Text.ElideRight
                    }

                    Text {
                        text: root.formatDurationSeconds(root.onDemand.positionSeconds)
                              + " / "
                              + root.formatDurationSeconds(root.onDemand.durationSeconds)
                        color: Theme.v("#9fb0c2")
                        font.pixelSize: 16
                    }

                    Rectangle {
                        width: parent.width
                        height: 5
                        radius: 3
                        color: Theme.v("#31465b")

                        Rectangle {
                            width: parent.width
                                   * bottomHudOverlay.onDemandProgressFraction
                            height: parent.height
                            radius: 3
                            color: Theme.v("#42adff")
                        }
                    }
                }

                Row {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: 32
                    anchors.bottomMargin: 18
                    spacing: 28

                    Text { text: root.controllerConnected ? "A / X  Pause / Play" : "SPACE  Pause / Play"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: (root.controllerConnected ? "LT  -" : "LEFT  -") + root.configuredSkipBackSeconds + "s"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: (root.controllerConnected ? "RT  +" : "RIGHT  +") + root.configuredSkipForwardSeconds + "s"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: root.controllerConnected ? "R-STICK  Volume" : "+/-  Volume"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { visible: !root.controllerConnected; text: "M  Mute"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: root.controllerConnected ? "LB/RB  Tune Channel" : "0-9  Tune Channel"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: root.controllerConnected ? "R3  Previous Channel" : "P  Previous Channel"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                    Text { text: root.controllerConnected ? "Y  Info  ·  B  Library" : "I  Info  ·  ESC  Library"; color: Theme.v("#9fb0c2"); font.pixelSize: 13 }
                }
            }
        }
    }

    // Bounded clock overlay. Keeping this native surface small avoids
    // recreating the full-screen transparent sibling that conflicted with the
    // embedded libVLC presentation surface on Windows.
    WindowContainer {
        id: liveClockContainer
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 26
        anchors.rightMargin: 34
        width: 154
        height: 46
        visible: root.screen === "ondemand"
                 || (root.screen === "live" && root.liveHudVisible)
        z: 60

        window: Window {
            id: liveClockWindow
            color: "transparent"
            flags: Qt.FramelessWindowHint
                   | Qt.WindowDoesNotAcceptFocus
                   | Qt.WindowTransparentForInput

            property real nowMs: Date.now()

            Timer {
                interval: 1000
                repeat: true
                running: true
                onTriggered: liveClockWindow.nowMs = Date.now()
            }

            Rectangle {
                anchors.fill: parent
                radius: 7
                color: Theme.c("#b8081625")
                border.color: Theme.c("#1a3550")
                border.width: 1

                Text {
                    anchors.centerIn: parent
                    text: root.formatClock(liveClockWindow.nowMs)
                    color: root.textPrimary
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                }
            }
        }
    }


    // Startup / Home: classic split television landing page.
    Item {
        anchors.fill: parent
        visible: root.screen === "home"

        Rectangle {
            id: homeLeft
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: homeCards.top
            width: parent.width * 0.34
            color: Theme.c("#071322")
            border.color: root.line
            border.width: 1

            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.c("#0a1c32") }
                    GradientStop { position: 1.0; color: Theme.c("#06101d") }
                }
                opacity: 0.72
            }

            Flickable {
                id: homeWelcomeScroller
                objectName: "homeWelcomeScroller"
                anchors.fill: parent
                clip: true
                contentWidth: width
                contentHeight: Math.max(
                    height,
                    homeWelcomeContent.y
                    + homeWelcomeContent.implicitHeight
                    + 54
                )
                flickableDirection: Flickable.VerticalFlick
                boundsBehavior: Flickable.StopAtBounds

                function revealMenuItem(item) {
                    if (!item || height <= 0)
                        return
                    var point = item.mapToItem(contentItem, 0, 0)
                    var targetTop = Math.max(0, point.y - 12)
                    var targetBottom = point.y + item.height + 12
                    var maximum = Math.max(0, contentHeight - height)
                    if (targetTop < contentY)
                        contentY = Math.min(maximum, targetTop)
                    else if (targetBottom > contentY + height)
                        contentY = Math.min(
                            maximum,
                            targetBottom - height
                        )
                }

                ScrollBar.vertical: ScrollBar {
                    policy: ScrollBar.AsNeeded
                }

                Column {
                    id: homeWelcomeContent
                    x: 54
                    y: 54
                    width: Math.max(1, homeWelcomeScroller.width - 108)
                    spacing: 12

                    Row {
                        spacing: 2
                        Text { text: "Channel"; color: root.textPrimary; font.pixelSize: 38; font.weight: Font.DemiBold }
                        Text { text: "OS"; color: root.accentBright; font.pixelSize: 38; font.weight: Font.DemiBold }
                    }

                    Item { width: 1; height: 18 }
                    Text { text: root.formatClock(root.generatedAtMs); color: root.textPrimary; font.pixelSize: 31 }
                    Text { text: root.formatDate(root.generatedAtMs); color: root.textSecondary; font.pixelSize: 18 }
                    Rectangle { width: parent.width; height: 1; color: root.line }
                    Text { text: "Welcome back."; color: root.textPrimary; font.pixelSize: 28; font.weight: Font.DemiBold }
                    Text {
                        text: "Your home for live television and\nyour own media library."
                        color: root.textSecondary
                        font.pixelSize: 18
                        lineHeight: 1.25
                    }
                    Item { width: 1; height: 12 }

                    Repeater {
                        id: homeMenuRepeater
                        model: [
                            root.homeTelevision.continueLabel || "Continue Watching",
                            "Open Guide",
                            "Library / On Demand",
                            "Channels",
                            "Settings"
                        ]
                        delegate: Rectangle {
                            id: homeMenuItem
                            readonly property bool selected:
                                root.homeFocusArea === 0
                                && index === root.homeSelection
                            width: parent.width
                            height: 54
                            radius: 6
                            color: selected ? Theme.c("#12396a") : "transparent"
                            border.color: selected ? root.accentBright : "transparent"
                            border.width: selected ? 2 : 0

                            onSelectedChanged: {
                                if (selected) {
                                    Qt.callLater(function() {
                                        homeWelcomeScroller.revealMenuItem(
                                            homeMenuItem
                                        )
                                    })
                                }
                            }
                            Component.onCompleted: {
                                if (selected) {
                                    Qt.callLater(function() {
                                        homeWelcomeScroller.revealMenuItem(
                                            homeMenuItem
                                        )
                                    })
                                }
                            }

                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 22
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData
                                color: selected ? root.textPrimary : root.textSecondary
                                font.pixelSize: 20
                                font.weight: selected ? Font.DemiBold : Font.Normal
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: 18
                                anchors.verticalCenter: parent.verticalCenter
                                text: "›"
                                color: selected ? root.accentBright : root.textSecondary
                                font.pixelSize: 28
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.homeMenuActivated(index)
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            id: homePreview
            readonly property bool unassigned:
                root.homeTelevision.mode === "static"

            // Geometry-only reservation for the existing native libVLC child.
            // The video does not overlap the program metadata below it.
            Item {
                id: homeVideoSlot
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 6
                height: Math.max(1, parent.height - 178)
            }

            anchors.left: homeLeft.right
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: homeCards.top
            anchors.margins: 18
            radius: 9
            clip: true
            color: Theme.v("#10151b")
            border.color: Theme.v("#173653")
            border.width: 1

            Canvas {
                id: staticCanvas
                anchors.fill: parent
                visible: homePreview.unassigned
                onPaint: root.paintStatic(staticCanvas)
            }
            Timer {
                interval: 95
                repeat: true
                running: root.screen === "home" && homePreview.unassigned
                onTriggered: staticCanvas.requestPaint()
            }

            Rectangle {
                anchors.fill: parent
                visible: !homePreview.unassigned
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.v("#153b60") }
                    GradientStop { position: 0.55; color: Theme.v("#0b2034") }
                    GradientStop { position: 1.0; color: Theme.v("#06101a") }
                }
            }

            Rectangle {
                anchors.fill: parent
                color: Theme.v("#020913")
                opacity: 0.17
            }

            Column {
                anchors.centerIn: parent
                spacing: 12
                visible: homePreview.unassigned
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "CH 001"; color: Theme.v("#f4f7fb"); font.pixelSize: 56; font.letterSpacing: 5 }
                Rectangle { width: 230; height: 2; color: Theme.v("#1a91ff"); anchors.horizontalCenter: parent.horizontalCenter }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "UNASSIGNED"; color: Theme.v("#42adff"); font.pixelSize: 28; font.letterSpacing: 8 }
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: "NO PROGRAMMING"; color: Theme.v("#c5ccd4"); font.pixelSize: 16; font.letterSpacing: 4 }
            }

            Column {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 34
                anchors.rightMargin: 34
                anchors.bottomMargin: 34
                spacing: 8
                visible: !homePreview.unassigned

                Text {
                    text: root.homeTelevision.stateLabel || "TELEVISION"
                    color: Theme.v("#42adff")
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    font.letterSpacing: 3
                }
                Text {
                    text: "CH " + (root.homeTelevision.displayNumber || "---")
                          + "  " + (root.homeTelevision.channelName || "")
                    color: Theme.v("#f4f7fb")
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                }
                Text {
                    text: root.homeTelevision.title || "No Programming"
                    color: Theme.v("#f4f7fb")
                    font.pixelSize: 34
                    font.weight: Font.DemiBold
                    width: parent.width
                    elide: Text.ElideRight
                }
                Text {
                    text: root.homeTelevision.programStartMs
                          ? root.formatClock(root.homeTelevision.programStartMs)
                            + " - "
                            + root.formatClock(root.homeTelevision.programEndMs)
                          : "No scheduled programming"
                    color: Theme.v("#9fb0c2")
                    font.pixelSize: 17
                }
                Text {
                    objectName: "homeClockStatus"
                    visible: root.homeTelevision.mode === "current"
                    text: root.televisionClockText(root.homeTelevision)
                    color: root.homeTelevision.isLive
                           ? root.liveRed
                           : Theme.v("#42adff")
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }
            }

            Row {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.margins: 18
                spacing: 12
                Rectangle {
                    width: 10
                    height: 10
                    radius: 5
                    color: homePreview.unassigned ? Theme.v("#1a91ff") : root.liveRed
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: "CH " + (root.homeTelevision.displayNumber || "001")
                    color: Theme.v("#f4f7fb")
                    font.pixelSize: 19
                }
            }
        }

        Rectangle {
            id: homeCards
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: parent.height * 0.29
            color: Theme.c("#07111e")
            border.color: root.line
            border.width: 1

            Row {
                anchors.fill: parent
                anchors.margins: 28
                spacing: 18

                Repeater {
                    model: [
                        { title: "Guide", subtitle: "See what's on now and next." },
                        { title: "Library", subtitle: "Browse your owned media." },
                        { title: "Last Channel", subtitle: "Return to your recent channel." },
                        { title: "Channels", subtitle: "Browse and manage the active lineup." }
                    ]
                    delegate: Rectangle {
                        readonly property bool selected:
                            root.homeFocusArea === 1
                            && index === root.homeCardSelection
                        width: (homeCards.width - 56 - 54) / 4
                        height: parent.height
                        radius: 10
                        color: selected ? Theme.c("#102b50") : Theme.c("#0b1b2e")
                        border.color: selected ? root.accentBright : Theme.c("#17324a")
                        border.width: selected ? 2 : 1

                        Column {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 24
                            spacing: 10
                            Text { text: modelData.title; color: root.textPrimary; font.pixelSize: 24; font.weight: Font.DemiBold }
                            Text { text: modelData.subtitle; color: root.textSecondary; font.pixelSize: 16; wrapMode: Text.WordWrap; width: parent.width }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.homeCardActivated(index)
                        }
                    }
                }
            }
        }
    }

    // Library / On Demand: real user-owned indexed media.
    Item {
        id: libraryScreen

        anchors.fill: parent
        visible: root.screen === "library"

        readonly property var selectedItem:
            root.selectedLibraryData()

        Rectangle {
            id: libraryHeader

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top

            height: 112

            color: Theme.c("#071322")
            border.color: root.line
            border.width: 1

            Row {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.leftMargin: 34
                anchors.topMargin: 28
                spacing: 10

                Text {
                    text: "Channel"
                    color: root.textPrimary
                    font.pixelSize: 28
                    font.weight: Font.DemiBold
                }

                Text {
                    text: "OS"
                    color: root.accentBright
                    font.pixelSize: 28
                    font.weight: Font.DemiBold
                }

                Text {
                    text: "  |  LIBRARY / ON DEMAND"
                    color: root.accentBright
                    font.pixelSize: 21
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 34
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 17

                text: (root.librarySnapshot.count || 0)
                      + " owned media item"
                      + (
                          (root.librarySnapshot.count || 0) === 1
                          ? ""
                          : "s"
                      )
                      + "   |   "
                      + (root.librarySnapshot.sourceCount || 0)
                      + " source"
                      + (
                          (root.librarySnapshot.sourceCount || 0) === 1
                          ? ""
                          : "s"
                      )

                color: root.textSecondary
                font.pixelSize: 15
            }
        }

        Rectangle {
            id: libraryListPanel

            anchors.left: parent.left
            anchors.top: libraryHeader.bottom
            anchors.bottom: libraryFooter.top

            width: parent.width * 0.62

            color: Theme.c("#06111e")
            border.color: root.line
            border.width: 1

            ListView {
                id: libraryList

                anchors.fill: parent
                anchors.margins: 18

                spacing: 6
                clip: true

                model: root.libraryItems
                currentIndex: root.selectedLibrary

                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    width: libraryList.width
                    height: 76
                    radius: 7

                    color: index === root.selectedLibrary
                           ? Theme.c("#12396a")
                           : Theme.c("#0a1a2b")

                    border.color: index === root.selectedLibrary
                                  ? root.accentBright
                                  : Theme.c("#17324a")

                    border.width:
                        index === root.selectedLibrary ? 2 : 1

                    Column {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter

                        anchors.leftMargin: 18
                        anchors.rightMargin: 18

                        spacing: 4

                        Text {
                            text: modelData.title

                            color: root.textPrimary
                            font.pixelSize: 18

                            font.weight:
                                index === root.selectedLibrary
                                ? Font.DemiBold
                                : Font.Normal

                            width: parent.width
                            elide: Text.ElideRight
                        }

                        Row {
                            spacing: 16

                            Text {
                                text: root.formatDurationSeconds(
                                    modelData.durationSeconds
                                )

                                color: root.textSecondary
                                font.pixelSize: 13
                            }

                            Text {
                                text: modelData.containerFormat
                                color: root.accentBright
                                font.pixelSize: 13
                            }

                            Text {
                                text: modelData.sourceName
                                color: root.textSecondary
                                font.pixelSize: 13
                            }
                        }
                    }
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: 12

                visible: root.libraryItems.length === 0

                Text {
                    anchors.horizontalCenter:
                        parent.horizontalCenter

                    text: "YOUR LIBRARY IS EMPTY"

                    color: root.textPrimary
                    font.pixelSize: 25
                    font.weight: Font.DemiBold
                }

                Text {
                    anchors.horizontalCenter:
                        parent.horizontalCenter

                    text: "Press A to add a media folder."

                    color: root.textSecondary
                    font.pixelSize: 16
                }
            }
        }

        Rectangle {
            id: libraryDetails

            anchors.left: libraryListPanel.right
            anchors.right: parent.right
            anchors.top: libraryHeader.bottom
            anchors.bottom: libraryFooter.top

            color: Theme.c("#091827")

            border.color: root.line
            border.width: 1

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top

                anchors.margins: 24

                height: parent.height * 0.34
                radius: 10

                gradient: Gradient {
                    GradientStop {
                        position: 0.0
                        color: Theme.c("#12304a")
                    }

                    GradientStop {
                        position: 1.0
                        color: Theme.c("#08131f")
                    }
                }

                border.color: root.accent
                border.width: 1

                Column {
                    anchors.centerIn: parent
                    spacing: 8

                    Text {
                        anchors.horizontalCenter:
                            parent.horizontalCenter

                        text: "OWNED MEDIA"

                        color: root.accentBright
                        font.pixelSize: 17
                        font.letterSpacing: 3
                    }

                    Text {
                        anchors.horizontalCenter:
                            parent.horizontalCenter

                        text:
                            libraryScreen.selectedItem.containerFormat
                            || "MEDIA"

                        color: root.textPrimary
                        font.pixelSize: 34
                        font.weight: Font.DemiBold
                    }
                }
            }

            Column {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top

                anchors.topMargin: parent.height * 0.39
                anchors.leftMargin: 28
                anchors.rightMargin: 28

                spacing: 12

                Text {
                    text: libraryScreen.selectedItem.title

                    color: root.textPrimary
                    font.pixelSize: 25
                    font.weight: Font.DemiBold

                    width: parent.width
                    elide: Text.ElideRight
                }

                Text {
                    text:
                        root.formatDurationSeconds(
                            libraryScreen.selectedItem.durationSeconds
                        )
                        + "   |   "
                        + root.formatBytes(
                            libraryScreen.selectedItem.sizeBytes
                        )
                        + "   |   "
                        + libraryScreen.selectedItem.containerFormat

                    color: root.textSecondary
                    font.pixelSize: 15
                    width: parent.width
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: root.line
                }

                Text {
                    text: "SOURCE"
                    color: root.accentBright
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    font.letterSpacing: 2
                }

                Text {
                    text: libraryScreen.selectedItem.sourceRoot

                    color: root.textSecondary
                    font.pixelSize: 14

                    width: parent.width
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 2
                }

                Text {
                    text: "FILE"
                    color: root.accentBright
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    font.letterSpacing: 2
                }

                Text {
                    text: libraryScreen.selectedItem.fileName

                    color: root.textSecondary
                    font.pixelSize: 14

                    width: parent.width
                    elide: Text.ElideMiddle
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom

                anchors.margins: 28

                height: 58
                radius: 7

                color: root.libraryItems.length > 0
                       ? Theme.c("#12396a")
                       : Theme.c("#0a1826")

                border.color:
                    root.libraryItems.length > 0
                    ? root.accentBright
                    : root.line

                border.width: 1

                Text {
                    anchors.centerIn: parent

                    text: root.libraryItems.length > 0
                          ? "ENTER   PLAY ON DEMAND"
                          : "A   ADD MEDIA FOLDER"

                    color: root.textPrimary
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1
                }
            }
        }

        Rectangle {
            id: libraryFooter

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            height: 56

            color: Theme.c("#06111e")
            border.color: root.line
            border.width: 1

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 26
                spacing: 34

                Text {
                    text: "UP/DOWN  Browse"
                    color: root.textSecondary
                    font.pixelSize: 14
                }

                Text {
                    text: "ENTER  Play On Demand"
                    color: root.textSecondary
                    font.pixelSize: 14
                }

                Text {
                    text: "A  Add Media Folder"
                    color: root.textSecondary
                    font.pixelSize: 14
                }

                Text {
                    text: "ESC  Home"
                    color: root.textSecondary
                    font.pixelSize: 14
                }
            }
        }
    }

    // Full Guide: authoritative ChannelOS schedule projected into an Xfinity-style grid.
    Item {
        id: guideScreen
        anchors.fill: parent
        visible: root.screen === "guide"

        readonly property var rowData: root.selectedRowData()
        readonly property var programData: root.selectedProgramData()
        readonly property real channelColumnWidth: 255

        Rectangle {
            id: guideHeader
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: parent.height * 0.35
            color: Theme.c("#071322")
            border.color: root.line
            border.width: 1

            Column {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.margins: 36
                width: parent.width * 0.53
                spacing: 10

                Row {
                    spacing: 12
                    Text { text: "Channel"; color: root.textPrimary; font.pixelSize: 28; font.weight: Font.DemiBold }
                    Text { text: "OS"; color: root.accentBright; font.pixelSize: 28; font.weight: Font.DemiBold }
                    Text { text: "  |  GUIDE"; color: root.accentBright; font.pixelSize: 22; anchors.verticalCenter: parent.verticalCenter }
                }
                Item { width: 1; height: 8 }
                Text { text: guideScreen.rowData.displayNumber + "  " + guideScreen.rowData.channelName; color: root.accentBright; font.pixelSize: 20; font.letterSpacing: 2 }
                Text { text: guideScreen.programData.title; color: root.textPrimary; font.pixelSize: 36; font.weight: Font.DemiBold; elide: Text.ElideRight; width: parent.width }
                Text {
                    text: guideScreen.programData.startMs ? root.formatClock(guideScreen.programData.startMs) + "  –  " + root.formatClock(guideScreen.programData.endMs) : "No scheduled programming"
                    color: root.textSecondary
                    font.pixelSize: 20
                }
                Row {
                spacing: 18
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: guideScreen.programData.isCurrent ? "NOW PLAYING • LIVE" : (guideScreen.programData.isPast ? "EARLIER" : "UPCOMING")
                    color: guideScreen.programData.isCurrent ? root.liveRed : root.textSecondary
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                }
                Rectangle {
                    id: guideLiveButton
                    objectName: "guideLiveButton"
                    readonly property string label: root.guideAtNow ? "●  WATCH LIVE" : "●  LIVE"
                    width: liveLabel.implicitWidth + 36
                    height: 34
                    radius: 17
                    color: liveArea.pressed ? Theme.c("#7a1d1d") : root.guideAtNow ? root.liveRed : (liveArea.containsMouse ? Theme.c("#3a1518") : Theme.c("#2a1014"))
                    border.color: root.liveRed
                    border.width: 2
                    Text {
                        id: liveLabel
                        anchors.centerIn: parent
                        text: guideLiveButton.label
                        color: root.guideAtNow ? Theme.c("#ffffff") : root.liveRed
                        font.pixelSize: 15
                        font.weight: Font.Bold
                        font.letterSpacing: 1
                    }
                    MouseArea {
                        id: liveArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.guideLiveActivated()
                    }
                }
                }
            }

            Rectangle {
                id: guidePreviewPanel
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: 26
                width: parent.width * 0.38
                radius: 8
                color: Theme.v("#0b1b2b")
                border.color: Theme.v("#1a91ff")
                border.width: guideScreen.programData.isCurrent ? 1 : 0

                // Keep the bottom status strip in QML while the single native
                // video surface occupies the picture area above it.
                Item {
                    id: guideVideoSlot
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 6
                    height: Math.max(1, parent.height - 52)
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 1
                    visible: !guideScreen.rowData.isUnassigned
                             && !root.playback.active
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Theme.v("#12304a") }
                        GradientStop { position: 0.55; color: Theme.v("#0a1a29") }
                        GradientStop { position: 1.0; color: Theme.v("#07111c") }
                    }
                    radius: 7
                }

                Canvas {
                    id: guideStaticCanvas
                    anchors.fill: parent
                    anchors.margins: 1
                    visible: Boolean(guideScreen.rowData.isUnassigned)
                             && !root.playback.active
                    onPaint: root.paintStatic(guideStaticCanvas)
                }

                Timer {
                    interval: 95
                    repeat: true
                    running: root.screen === "guide"
                             && Boolean(guideScreen.rowData.isUnassigned)
                             && !root.playback.active
                    onTriggered: guideStaticCanvas.requestPaint()
                }

                Text {
                    anchors.centerIn: parent
                    visible: !guideScreen.rowData.isUnassigned
                             && !root.playback.active
                    text: guideScreen.rowData.displayNumber + "\n" + guideScreen.rowData.channelName
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.v("#f4f7fb")
                    font.pixelSize: 28
                    lineHeight: 1.25
                }

                Column {
                    anchors.centerIn: parent
                    visible: Boolean(guideScreen.rowData.isUnassigned)
                             && !root.playback.active
                    spacing: 7
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "CH 001"
                        color: Theme.v("#f4f7fb")
                        font.pixelSize: 30
                        font.weight: Font.DemiBold
                        font.letterSpacing: 3
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "UNASSIGNED"
                        color: Theme.v("#42adff")
                        font.pixelSize: 18
                        font.weight: Font.Bold
                        font.letterSpacing: 5
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "STATIC / NO PROGRAMMING"
                        color: Theme.v("#9fb0c2")
                        font.pixelSize: 12
                        font.letterSpacing: 2
                    }
                }
                Row {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    anchors.margins: 18
                    spacing: 8
                    Rectangle {
                        width: 9
                        height: 9
                        radius: 5
                        color: root.liveRed
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.playback.active
                                 || (guideScreen.programData.isCurrent
                                     && !guideScreen.rowData.isUnassigned)
                    }
                    Text {
                        text: root.playback.active
                              ? "WATCHING CH "
                                + (root.playback.displayNumber || "---")
                              : (guideScreen.rowData.isUnassigned
                                 ? "NO PROGRAMMING"
                                 : (guideScreen.programData.isCurrent
                                    ? "LIVE"
                                    : "PROGRAM PREVIEW"))
                        color: Theme.v("#f4f7fb")
                        font.pixelSize: 15
                    }
                }
            }

            Text {
                // Keep the Guide clock outside the live television viewport.
                anchors.right: guidePreviewPanel.left
                anchors.top: parent.top
                anchors.rightMargin: 18
                anchors.topMargin: 16
                text: root.formatClock(root.generatedAtMs)
                color: root.textPrimary
                font.pixelSize: 18
            }
        }

        Rectangle {
            id: guideTimelineHeader
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: guideHeader.bottom
            height: 52
            color: Theme.c("#081625")
            border.color: root.line
            border.width: 1

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 28
                anchors.verticalCenter: parent.verticalCenter
                objectName: "guideDayLabel"
                text: root.guideDayLabel(root.horizonStartMs || root.generatedAtMs)
                color: root.guideLiveWindow ? root.textPrimary : Theme.c("#ffb84a")
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }

            Item {
                anchors.left: parent.left
                anchors.leftMargin: guideScreen.channelColumnWidth
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom

                Repeater {
                    model: 7
                    delegate: Text {
                        x: index * (parent.width / 6) - (index === 6 ? width : 0)
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.formatClock(root.horizonStartMs + index * 30 * 60 * 1000)
                        color: index === 0 && root.guideLiveWindow ? root.accentBright : root.textPrimary
                        font.pixelSize: 17
                    }
                }
            }
        }

        ListView {
            id: guideList
            objectName: "channelGuideList"
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: guideTimelineHeader.bottom
            anchors.bottom: guideFooter.top
            model: root.rows
            clip: true
            interactive: true
            currentIndex: root.selectedRow
            boundsBehavior: Flickable.StopAtBounds
            onContentYChanged: {
                if (!root.publishingGuideRows) root.guideScrollY = contentY
                Qt.callLater(root.requestVisibleGuideRows)
            }
            onHeightChanged: Qt.callLater(root.requestVisibleGuideRows)

            delegate: Item {
                id: channelRow
                width: guideList.width
                height: 76
                property var rowData: modelData
                // The delegate's `index` is a context value, not a property of
                // this Item: nested delegates must read it through rowIndex
                // (channelRow.index is always undefined in Qt 6).
                readonly property int rowIndex: index

                Rectangle {
                    id: channelCell
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: guideScreen.channelColumnWidth
                    color: index === root.selectedRow ? Theme.c("#0d2b4b") : Theme.c("#071321")
                    border.color: index === root.selectedRow ? root.accent : root.line
                    border.width: 1

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 26
                        anchors.verticalCenter: parent.verticalCenter
                        text: channelRow.rowData.displayNumber
                        color: root.textPrimary
                        font.pixelSize: 25
                        font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 92
                        anchors.right: watchingBadge.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: channelRow.rowData.channelName
                        color: index === root.selectedRow ? root.accentBright : root.textSecondary
                        font.pixelSize: 18
                        elide: Text.ElideRight
                    }

                    Text {
                        id: watchingBadge
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.homeTelevision.mode === "current"
                                 && Number(root.homeTelevision.channelNumber)
                                    === Number(channelRow.rowData.channelNumber)
                        text: "WATCHING"
                        color: root.liveRed
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.letterSpacing: 1
                    }
                }

                Item {
                    id: programArea
                    anchors.left: channelCell.right
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    clip: true

                    Rectangle { anchors.fill: parent; color: Theme.c("#081522"); border.color: root.line; border.width: 1 }

                    // Exact scheduled occurrences remain in rowData.programs.
                    // displaySegments is presentation-only aggregation for
                    // short-form channels at multi-hour Guide scale.
                    Repeater {
                        model: channelRow.rowData.displaySegments || []

                        delegate: Rectangle {
                            objectName: "guideProgramSegment"
                            property bool rowSelected:
                                channelRow.rowIndex === root.selectedRow

                            property bool containsSelection:
                                root.selectedProgram >= modelData.firstProgramIndex
                                && root.selectedProgram <= modelData.lastProgramIndex

                            property bool selectedSegment:
                                rowSelected && containsSelection

                            property real rawX:
                                ((modelData.startMs - root.horizonStartMs)
                                 / root.horizonSpanMs) * programArea.width

                            property real rawWidth:
                                ((modelData.endMs - modelData.startMs)
                                 / root.horizonSpanMs) * programArea.width

                            x: Math.max(0, rawX) + 1
                            y: 3

                            // Programs that began before the window are cut at
                            // its left edge rather than shifted right.
                            width: Math.max(
                                1,
                                Math.min(
                                    programArea.width - x,
                                    rawX + rawWidth - x - 1
                                )
                            )

                            height: programArea.height - 6
                            radius: modelData.isCluster ? 6 : 4

                            color: selectedSegment
                                   ? Theme.c("#146ad1")
                                   : (
                                       (modelData.isUnassigned || modelData.isOffAir)
                                       ? Theme.c("#17202a")
                                       : (
                                           modelData.isCurrent
                                           ? Theme.c("#123558")
                                           : (
                                               modelData.isCluster
                                               ? Theme.c("#102a43")
                                               : Theme.c("#0d2134")
                                           )
                                       )
                                   )

                            border.color: selectedSegment
                                          ? root.accentBright
                                          : (
                                              modelData.isCluster
                                              ? Theme.c("#24577d")
                                              : Theme.c("#193a55")
                                          )

                            border.width: selectedSegment ? 2 : 1
                            property var broadcastSegment: modelData
                            Repeater {
                                model: parent.broadcastSegment.breakMarkers || []
                                delegate: Rectangle {
                                    required property var modelData
                                    x: Math.max(0, ((modelData.startMs - root.horizonStartMs)
                                        / root.horizonSpanMs) * programArea.width - parent.x)
                                    width: Math.max(2, Math.min(parent.width - x,
                                        (modelData.endMs - modelData.startMs) / root.horizonSpanMs * programArea.width))
                                    height: 5
                                    anchors.bottom: parent.bottom
                                    color: Theme.c("#d99b36")
                                    radius: 2
                                }
                            }

                            Column {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 12
                                anchors.rightMargin: 8
                                spacing: 3

                                visible: parent.width >= 42

                                Text {
                                    text: modelData.title
                                    color: root.textPrimary
                                    font.pixelSize: modelData.isCluster ? 14 : 17
                                    font.weight: Font.DemiBold
                                    width: parent.width
                                    elide: Text.ElideRight
                                }

                                Text {
                                    text: modelData.isCluster
                                          ? modelData.programCount + " clips"
                                          : root.formatClock(modelData.startMs)
                                            + " - "
                                            + root.formatClock(modelData.endMs)

                                    color: Theme.c("#b8c7d6")
                                    font.pixelSize: 12
                                    width: parent.width
                                    elide: Text.ElideRight
                                    visible: parent.width >= 72
                                }
                            }

                            Rectangle {
                                visible: modelData.isCluster
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.leftMargin: 5
                                anchors.rightMargin: 5
                                anchors.bottomMargin: 5
                                height: 2
                                radius: 1
                                color: root.accent
                                opacity: 0.65
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            // Current Broadcast Clock line.
            x: guideScreen.channelColumnWidth + ((root.generatedAtMs - root.horizonStartMs) / root.horizonSpanMs) * (parent.width - guideScreen.channelColumnWidth)
            y: guideTimelineHeader.y + guideTimelineHeader.height - 6
            width: 2
            height: guideFooter.y - y
            color: root.accentBright
            visible: root.generatedAtMs >= root.horizonStartMs && root.generatedAtMs <= root.horizonEndMs
            z: 20
        }

        Rectangle {
            id: guideFooter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 54
            color: Theme.c("#06111e")
            border.color: root.line
            border.width: 1

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 26
                spacing: 28
                Text { text: "L  Live (twice: watch)"; color: root.textSecondary; font.pixelSize: 15 }
                Text { text: "← →  Time"; color: root.textSecondary; font.pixelSize: 15 }
                Text { text: "PG UP / PG DN  3 Hours"; color: root.textSecondary; font.pixelSize: 15 }
                Text { text: ", .  Day"; color: root.textSecondary; font.pixelSize: 15 }
                Text { text: "↑ ↓  Channels"; color: root.textSecondary; font.pixelSize: 15 }
                Text { text: "ENTER  Select"; color: root.textSecondary; font.pixelSize: 15 }
                Text { text: "I  Info"; color: root.textSecondary; font.pixelSize: 15 }
                Text { text: "ESC  Back"; color: root.textSecondary; font.pixelSize: 15 }
            }
        }
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 72
        width: Math.min(parent.width * 0.7, statusText.implicitWidth + 56)
        height: 48
        radius: 8
        color: Theme.c("#d9142b46")
        border.color: root.accent
        visible: root.statusMessage.length > 0
        z: 100

        Text {
            id: statusText
            anchors.centerIn: parent
            text: root.statusMessage
            color: root.textPrimary
            font.pixelSize: 16
        }
    }
}
