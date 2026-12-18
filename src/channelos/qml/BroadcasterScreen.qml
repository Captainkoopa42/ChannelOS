import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: broadcasterRoot
    anchors.fill: parent
    z: 90

    readonly property color appBackground: Theme.c("#050c15")
    readonly property color panel: Theme.c("#081625")
    readonly property color panelRaised: Theme.c("#0d2035")
    readonly property color panelSoft: Theme.c("#10283f")
    readonly property color line: Theme.c("#1a3550")
    readonly property color textPrimary: Theme.c("#f4f7fb")
    readonly property color textSecondary: Theme.c("#9fb0c2")
    readonly property color accent: Theme.c("#1a91ff")
    readonly property color accentBright: Theme.c("#42adff")
    readonly property color liveGreen: Theme.c("#2bcf75")
    readonly property color warning: Theme.c("#ffb84a")
    readonly property color danger: Theme.c("#ff6666")

    property var hostWindow: null
    property var snapshot: channelOS
                           ? channelOS.broadcasterSnapshot
                           : ({ channels: [], sourceOptions: [] })
    property var channels: snapshot.channels || []
    property var sourceOptions: snapshot.sourceOptions || []
    property int selectedChannelIndex: 0
    property string editorMode: "list"
    property string pendingMutationKind: ""
    property int pendingMutationIndex: 0
    property int editingChannelNumber: 0
    // Beta 2: whether this channel has a change waiting for the next program.
    property int scheduleRefresh: 0
    readonly property var scheduleInfo: {
        var _ = scheduleRefresh
        if (editorMode !== "edit" || editingChannelNumber <= 0 || !channelOS
                || typeof channelOS.channelSchedule !== "function")
            return ({ quick: false, pending: false })
        return channelOS.channelSchedule(editingChannelNumber)
    }
    function restartEditingChannel() {
        var result = channelOS.restartChannel(editingChannelNumber)
        setResult(result)
        scheduleRefresh += 1
    }
    property int pendingDeleteChannelNumber: 0
    property string pendingDeleteDisplayNumber: "---"
    property string pendingDeleteName: ""
    property string feedbackMessage: ""
    property bool feedbackIsError: false
    property var previewData: ({ ok: false, items: [] })

    function selectedChannel() {
        if (!channels
                || selectedChannelIndex < 0
                || selectedChannelIndex >= channels.length) {
            return ({
                channelNumber: 0,
                displayNumber: "---",
                name: "No channels",
                description: "",
                mode: "",
                preserveEpisodeOrder: false,
                avoidRepeatDays: 0,
                numberWidth: 3,
                sources: [],
                sourceCount: 0,
                path: "",
                managed: false,
                nowTitle: "",
                nextTitle: ""
            })
        }
        return channels[selectedChannelIndex]
    }

    function handleControllerIntent(intent: string): void {
        if (classicAds.dialogOpen) { if (intent === "BACK") classicAds.cancelActive(); return }
        if (!hostWindow || hostWindow.screen !== "broadcaster")
            return
        if (intent === "BACK") {
            if (editorMode === "list")
                leaveBroadcaster()
            else
                cancelEditor()
            return
        }
        if (editorMode !== "list")
            return
        if (intent === "UP")
            selectedChannelIndex = Math.max(0, selectedChannelIndex - 1)
        else if (intent === "DOWN")
            selectedChannelIndex = Math.min(
                        Math.max(0, channels.length - 1),
                        selectedChannelIndex + 1)
        else if (intent === "SELECT")
            beginEdit()
    }

    function resetFeedback() {
        feedbackMessage = ""
        feedbackIsError = false
    }

    function setResult(result) {
        feedbackMessage = result && result.message
                          ? String(result.message)
                          : ""
        feedbackIsError = !(result && result.ok)
    }

    function clearDraftSources() {
        draftSources.clear()
    }

    function addDraftSource(path) {
        var value = String(path || "")
        if (!value.length)
            return

        for (var i = 0; i < draftSources.count; ++i) {
            if (draftSources.get(i).path === value)
                return
        }
        draftSources.append({ path: value })
    }

    property var adDraftData: ({})
    function loadAdDraft(number) {
        var result = channelOS && typeof channelOS.loadChannelStudio === "function" ? channelOS.loadChannelStudio(number) : ({})
        adDraftData = result && result.draft || ({})
        classicAds.load(adDraftData)
    }

    function beginCreate() {
        editorMode = "create"
        loadAdDraft(0)
        editingChannelNumber = 0
        resetFeedback()
        previewData = ({ ok: false, items: [] })

        channelNumberField.text = String(snapshot.suggestedChannel || 1)
        channelNameField.text = ""
        descriptionField.text = ""
        modeBox.currentIndex = 0
        preserveOrder.checked = false
        repeatDays.value = 0
        numberWidth.value = 3
        radioVisualField.radioEnabled = false
        radioVisualField.selectedPath = ""
        clearDraftSources()

        if (sourceOptions.length === 1)
            addDraftSource(sourceOptions[0])

        channelNameField.forceActiveFocus()
    }

    function beginEdit() {
        if (!channels.length)
            return

        var channel = selectedChannel()
        // Planner channels live in Studio's Planner tab.
        if (String(channel.mode) === "planner" || String(channel.mode) === "calendar") {
            openStudio(channel.channelNumber)
            return
        }
        editorMode = "edit"
        loadAdDraft(Number(channel.channelNumber))
        editingChannelNumber = Number(channel.channelNumber)
        resetFeedback()
        previewData = ({ ok: false, items: [] })

        channelNumberField.text = String(channel.channelNumber)
        channelNameField.text = String(channel.name || "")
        descriptionField.text = String(channel.description || "")
        modeBox.currentIndex = channel.mode === "shuffle" ? 1 : 0
        preserveOrder.checked = Boolean(channel.preserveEpisodeOrder)
        repeatDays.value = Number(channel.avoidRepeatDays || 0)
        numberWidth.value = Number(channel.numberWidth || 3)
        radioVisualField.radioEnabled = Boolean(channel.radioEnabled)
        radioVisualField.selectedPath = String(channel.radioVisualPath || "")
        clearDraftSources()

        var channelSources = channel.sources || []
        for (var i = 0; i < channelSources.length; ++i)
            addDraftSource(channelSources[i])

        channelNameField.forceActiveFocus()
    }

    function openStudio(channelNumber) {
        if (!broadcasterRoot.hostWindow)
            return
        broadcasterRoot.hostWindow.studioChannelNumber = Number(channelNumber || 0)
        broadcasterRoot.hostWindow.screen = "studio"
    }

    function cancelEditor() {
        editorMode = "list"
        editingChannelNumber = 0
        previewData = ({ ok: false, items: [] })
        resetFeedback()
        broadcasterFocus.forceActiveFocus()
    }

    function draftObject() {
        var sources = []
        for (var i = 0; i < draftSources.count; ++i)
            sources.push(draftSources.get(i).path)

        return Object.assign({
            channel: channelNumberField.text,
            name: channelNameField.text,
            description: descriptionField.text,
            mode: modeBox.currentText.toLowerCase(),
            preserveEpisodeOrder: preserveOrder.checked,
            avoidRepeatDays: repeatDays.value,
            numberWidth: numberWidth.value,
            radioEnabled: radioVisualField.radioEnabled,
            radioVisualPath: radioVisualField.radioEnabled ? radioVisualField.selectedPath : "",
            sources: sources
        }, classicAds.editorObject())
    }

    function previewDraft() {
        var result = channelOS.previewChannel(draftObject())
        previewData = result
        setResult(result)

        if (result && result.ok) {
            feedbackMessage = "Preview resolved "
                    + result.resolvedCount
                    + " indexed item"
                    + (result.resolvedCount === 1 ? "" : "s")
                    + ". Nothing has been saved yet."
            feedbackIsError = false
        }
    }

    function saveDraft() {
        var result
        if (channelOS && typeof channelOS.startChannelMutation === "function") {
            var kind = editorMode === "edit" ? "update" : "create"
            result = channelOS.startChannelMutation(kind, editingChannelNumber, draftObject())
            if (result && result.ok) pendingMutationKind = kind
            setResult(result)
            return
        }

        if (editorMode === "edit") {
            result = channelOS.updateChannel(
                        editingChannelNumber,
                        draftObject())
        } else {
            result = channelOS.createChannel(draftObject())
        }

        setResult(result)

        if (result && result.ok) {
            snapshot = channelOS.broadcasterSnapshot
            editorMode = "list"
            editingChannelNumber = 0
            previewData = ({ ok: false, items: [] })

            var target = Number(result.channelNumber || 0)
            for (var i = 0; i < channels.length; ++i) {
                if (Number(channels[i].channelNumber) === target) {
                    selectedChannelIndex = i
                    break
                }
            }
            broadcasterFocus.forceActiveFocus()
        }
    }

    function canDeleteSelectedChannel() {
        return channels.length > 1 && Boolean(selectedChannel().managed)
    }

    function deleteUnavailableReason() {
        if (channels.length <= 1)
            return "Create a replacement before deleting the final channel"
        if (!selectedChannel().managed)
            return "External channel files cannot be deleted from Broadcaster"
        return ""
    }

    function requestDeleteChannel() {
        if (!channels.length)
            return
        if (!canDeleteSelectedChannel()) {
            feedbackMessage = deleteUnavailableReason()
            feedbackIsError = true
            return
        }
        var channel = selectedChannel()
        pendingDeleteChannelNumber = Number(channel.channelNumber)
        pendingDeleteDisplayNumber = String(channel.displayNumber || "---")
        pendingDeleteName = String(channel.name || "Untitled Channel")
        deleteChannelDialog.open()
    }

    function deleteSelectedChannel() {
        var removedIndex = selectedChannelIndex
        if (channelOS && typeof channelOS.startChannelMutation === "function") {
            var queued = channelOS.startChannelMutation("delete", pendingDeleteChannelNumber, ({}))
            if (queued && queued.ok) {
                pendingMutationKind = "delete"
                pendingMutationIndex = removedIndex
            }
            setResult(queued)
            return
        }
        var result = channelOS.deleteChannel(pendingDeleteChannelNumber)
        setResult(result)

        if (result && result.ok) {
            snapshot = channelOS.broadcasterSnapshot
            editorMode = "list"
            editingChannelNumber = 0
            previewData = ({ ok: false, items: [] })
            selectedChannelIndex = Math.max(
                        0,
                        Math.min(removedIndex, channels.length - 1))
            broadcasterFocus.forceActiveFocus()
        }
        pendingDeleteChannelNumber = 0
        pendingDeleteDisplayNumber = "---"
        pendingDeleteName = ""
    }

    function leaveBroadcaster() {
        editorMode = "list"
        resetFeedback()
        previewData = ({ ok: false, items: [] })
        if (broadcasterRoot.hostWindow)
            broadcasterRoot.hostWindow.screen = "home"
    }

    onChannelsChanged: {
        if (!channels.length) {
            selectedChannelIndex = 0
        } else {
            selectedChannelIndex = Math.max(
                        0,
                        Math.min(
                            selectedChannelIndex,
                            channels.length - 1))
        }
    }

    Rectangle {
        id: broadcasterHomeCard
        visible: broadcasterRoot.hostWindow
                 && broadcasterRoot.hostWindow.screen === "home"
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: 28
        anchors.bottomMargin: 28
        width: (parent.width - 110) / 4
        height: parent.height * 0.29 - 56
        radius: 10
        color: homeCardMouse.containsMouse ? Theme.c("#12396a") : Theme.c("#0b1b2e")
        border.color: homeCardMouse.containsMouse
                      ? broadcasterRoot.accentBright
                      : Theme.c("#17324a")
        border.width: homeCardMouse.containsMouse ? 2 : 1

        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 24
            spacing: 10

            Text {
                text: "Broadcaster"
                color: broadcasterRoot.textPrimary
                font.pixelSize: 24
                font.weight: Font.DemiBold
            }

            Text {
                text: "Build and program your channels."
                color: broadcasterRoot.textSecondary
                font.pixelSize: 16
                wrapMode: Text.WordWrap
                width: parent.width
            }

            Text {
                text: "MOUSE / B / HOME > CHANNELS"
                color: broadcasterRoot.accentBright
                font.pixelSize: 12
                font.letterSpacing: 1
            }
        }

        MouseArea {
            id: homeCardMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor

            onClicked: {
                channelOS.refreshBroadcaster()
                broadcasterRoot.snapshot = channelOS.broadcasterSnapshot
                if (broadcasterRoot.hostWindow)
                    broadcasterRoot.hostWindow.screen = "broadcaster"
                broadcasterFocus.forceActiveFocus()
            }
        }
    }

    FocusScope {
        id: broadcasterFocus
        anchors.fill: parent
        visible: broadcasterRoot.hostWindow
                 && broadcasterRoot.hostWindow.screen === "broadcaster"
        focus: visible

        Keys.onPressed: function(event) {
            if (editorMode !== "list")
                return

            if (event.key === Qt.Key_Up) {
                selectedChannelIndex = Math.max(0, selectedChannelIndex - 1)
                event.accepted = true
            } else if (event.key === Qt.Key_Down) {
                selectedChannelIndex = Math.min(
                            Math.max(0, channels.length - 1),
                            selectedChannelIndex + 1)
                event.accepted = true
            } else if (event.key === Qt.Key_N) {
                openStudio(0)
                event.accepted = true
            } else if (event.key === Qt.Key_S) {
                openStudio(channels.length
                           ? selectedChannel().channelNumber
                           : 0)
                event.accepted = true
            } else if (event.key === Qt.Key_C) {
                beginCreate()
                event.accepted = true
            } else if (event.key === Qt.Key_Delete) {
                requestDeleteChannel()
                event.accepted = true
            } else if (event.key === Qt.Key_E
                       || event.key === Qt.Key_Return
                       || event.key === Qt.Key_Enter) {
                beginEdit()
                event.accepted = true
            }
        }

        Shortcut {
            sequence: "Esc"
            enabled: broadcasterFocus.visible
            onActivated: {
                if (broadcasterRoot.editorMode === "list")
                    broadcasterRoot.leaveBroadcaster()
                else
                    broadcasterRoot.cancelEditor()
            }
        }

        Shortcut {
            sequence: "Ctrl+S"
            enabled: broadcasterFocus.visible
                     && broadcasterRoot.editorMode !== "list"
            onActivated: broadcasterRoot.saveDraft()
        }

        ThemeBackdrop {
            anchors.fill: parent
        }

        Rectangle {
            id: header
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 104
            color: Theme.c("#071322")
            border.color: broadcasterRoot.line
            border.width: 1

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 34
                spacing: 10

                Text {
                    text: "Channel"
                    color: broadcasterRoot.textPrimary
                    font.pixelSize: 30
                    font.weight: Font.DemiBold
                }

                Text {
                    text: "OS"
                    color: broadcasterRoot.accentBright
                    font.pixelSize: 30
                    font.weight: Font.DemiBold
                }

                Text {
                    text: "  |  BROADCASTER"
                    color: broadcasterRoot.accentBright
                    font.pixelSize: 22
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Column {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 32
                spacing: 5

                Text {
                    anchors.right: parent.right
                    text: "YOU OWN IT. YOU PROGRAM IT. YOU BROADCAST IT."
                    color: broadcasterRoot.textPrimary
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1
                }

                Text {
                    anchors.right: parent.right
                    text: "Mouse + keyboard enabled   |   ESC Back"
                    color: broadcasterRoot.textSecondary
                    font.pixelSize: 13
                }
            }
        }

        Item {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: header.bottom
            anchors.bottom: footer.top

            Rectangle {
                id: channelListPanel
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: parent.width * 0.42
                color: Theme.c("#06111e")
                border.color: broadcasterRoot.line
                border.width: 1

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 24
                    spacing: 8

                    Text {
                        text: "YOUR CHANNELS"
                        color: broadcasterRoot.accentBright
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        font.letterSpacing: 2
                    }

                    Text {
                        text: snapshot.channelCount
                              + " active channel"
                              + (snapshot.channelCount === 1 ? "" : "s")
                        color: broadcasterRoot.textSecondary
                        font.pixelSize: 14
                    }
                }

                ListView {
                    id: channelList
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: listActions.top
                    anchors.topMargin: 82
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    anchors.bottomMargin: 16
                    spacing: 6
                    clip: true
                    model: broadcasterRoot.channels
                    currentIndex: broadcasterRoot.selectedChannelIndex
                    boundsBehavior: Flickable.StopAtBounds

                    delegate: Rectangle {
                        width: channelList.width
                        height: 86
                        radius: 7
                        color: index === broadcasterRoot.selectedChannelIndex
                               ? Theme.c("#12396a")
                               : channelMouse.containsMouse
                                 ? Theme.c("#0e2842")
                                 : Theme.c("#0a1a2b")
                        border.color: index === broadcasterRoot.selectedChannelIndex
                                      ? broadcasterRoot.accentBright
                                      : Theme.c("#17324a")
                        border.width: index === broadcasterRoot.selectedChannelIndex ? 2 : 1

                        Row {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            spacing: 14

                            Text {
                                width: 74
                                text: modelData.displayNumber
                                color: broadcasterRoot.textPrimary
                                font.pixelSize: 24
                                font.weight: Font.Bold
                            }

                            Column {
                                width: parent.width - 180
                                spacing: 4

                                Text {
                                    width: parent.width
                                    text: modelData.name
                                    color: broadcasterRoot.textPrimary
                                    font.pixelSize: 18
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }

                                Text {
                                    width: parent.width
                                    text: modelData.mode.toUpperCase()
                                          + "   |   NOW: "
                                          + (modelData.availabilityMessage || modelData.nowTitle || "Ready")
                                    color: broadcasterRoot.textSecondary
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }

                                Text {
                                    width: parent.width
                                    text: "NEXT: "
                                          + (modelData.nextTitle || "Calculated at runtime")
                                    color: broadcasterRoot.textSecondary
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 54
                                height: 25
                                radius: 12
                                color: Theme.c("#174e36")

                                Text {
                                    anchors.centerIn: parent
                                    text: "LIVE"
                                    color: broadcasterRoot.liveGreen
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                }
                            }
                        }

                        MouseArea {
                            id: channelMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton

                            onClicked: {
                                broadcasterRoot.selectedChannelIndex = index
                                broadcasterFocus.forceActiveFocus()
                            }

                            onDoubleClicked: {
                                broadcasterRoot.selectedChannelIndex = index
                                broadcasterRoot.beginEdit()
                            }
                        }
                    }
                }

                Row {
                    id: listActions
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 18
                    spacing: 12

                    ChannelButton {
                        text: "New in Studio"
                        width: (parent.width - 48) / 5
                        onClicked: broadcasterRoot.openStudio(0)
                    }

                    ChannelButton {
                        text: "Open Studio"
                        width: (parent.width - 48) / 5
                        enabled: broadcasterRoot.channels.length > 0
                        onClicked: broadcasterRoot.openStudio(
                                       broadcasterRoot.selectedChannel().channelNumber)
                    }

                    ChannelButton {
                        text: "Classic New"
                        width: (parent.width - 48) / 5
                        onClicked: broadcasterRoot.beginCreate()
                    }

                    ChannelButton {
                        text: broadcasterRoot.channels.length
                              && (broadcasterRoot.selectedChannel().mode === "calendar"
                                  || broadcasterRoot.selectedChannel().mode === "planner")
                              ? "Studio Channel"
                              : "Classic Edit"
                        width: (parent.width - 48) / 5
                        enabled: broadcasterRoot.channels.length > 0
                                 && broadcasterRoot.selectedChannel().mode !== "calendar"
                                 && broadcasterRoot.selectedChannel().mode !== "planner"
                        onClicked: broadcasterRoot.beginEdit()
                    }

                    ChannelButton {
                        text: "Delete Channel"
                        width: (parent.width - 48) / 5
                        enabled: broadcasterRoot.editorMode === "list"
                                 && broadcasterRoot.canDeleteSelectedChannel()
                        destructive: true
                        onClicked: broadcasterRoot.requestDeleteChannel()
                        ToolTip.visible: hovered && !enabled
                                         && broadcasterRoot.editorMode === "list"
                        ToolTip.text: broadcasterRoot.deleteUnavailableReason()
                    }
                }
            }

            Rectangle {
                id: rightPanel
                anchors.left: channelListPanel.right
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                color: Theme.c("#091827")
                border.color: broadcasterRoot.line
                border.width: 1

                Item {
                    anchors.fill: parent
                    visible: broadcasterRoot.editorMode === "list"

                    Column {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 34
                        spacing: 16

                        Text {
                            text: broadcasterRoot.channels.length
                                  ? "CHANNEL " + broadcasterRoot.selectedChannel().displayNumber
                                    + "  |  " + broadcasterRoot.selectedChannel().name
                                  : "CREATE YOUR FIRST CHANNEL"
                            color: broadcasterRoot.textPrimary
                            font.pixelSize: 28
                            font.weight: Font.DemiBold
                            width: parent.width
                            elide: Text.ElideRight
                        }

                        Text {
                            text: broadcasterRoot.channels.length
                                  ? (broadcasterRoot.selectedChannel().description || "No description yet.")
                                  : "Turn indexed media into persistent television."
                            color: broadcasterRoot.textSecondary
                            font.pixelSize: 16
                            width: parent.width
                            wrapMode: Text.WordWrap
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: broadcasterRoot.line
                        }

                        Rectangle {
                            visible: broadcasterRoot.feedbackMessage.length > 0
                            width: parent.width
                            height: listFeedbackText.implicitHeight + 28
                            radius: 7
                            color: broadcasterRoot.feedbackIsError
                                   ? Theme.c("#401c25") : Theme.c("#123628")
                            border.color: broadcasterRoot.feedbackIsError
                                          ? broadcasterRoot.danger
                                          : broadcasterRoot.liveGreen

                            Text {
                                id: listFeedbackText
                                anchors.fill: parent
                                anchors.margins: 14
                                text: broadcasterRoot.feedbackMessage
                                color: broadcasterRoot.textPrimary
                                font.pixelSize: 14
                                wrapMode: Text.WordWrap
                            }
                        }

                        GridLayout {
                            width: parent.width
                            columns: 2
                            columnSpacing: 18
                            rowSpacing: 14

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 112
                                radius: 8
                                color: broadcasterRoot.panelRaised
                                border.color: broadcasterRoot.line

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: 18
                                    spacing: 8

                                    Text {
                                        text: "NOW"
                                        color: broadcasterRoot.accentBright
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        font.letterSpacing: 2
                                    }

                                    Text {
                                        width: parent.width
                                        text: broadcasterRoot.selectedChannel().availabilityMessage
                                              || broadcasterRoot.selectedChannel().nowTitle
                                              || "Runtime calculates the current program"
                                        color: broadcasterRoot.textPrimary
                                        font.pixelSize: 19
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 112
                                radius: 8
                                color: broadcasterRoot.panelRaised
                                border.color: broadcasterRoot.line

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: 18
                                    spacing: 8

                                    Text {
                                        text: "NEXT"
                                        color: broadcasterRoot.accentBright
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        font.letterSpacing: 2
                                    }

                                    Text {
                                        width: parent.width
                                        text: broadcasterRoot.selectedChannel().nextTitle
                                              || "Calculated from the channel timeline"
                                        color: broadcasterRoot.textPrimary
                                        font.pixelSize: 19
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 112
                                radius: 8
                                color: broadcasterRoot.panelRaised
                                border.color: broadcasterRoot.line

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: 18
                                    spacing: 8

                                    Text {
                                        text: "PROGRAMMING"
                                        color: broadcasterRoot.accentBright
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        font.letterSpacing: 2
                                    }

                                    Text {
                                        text: broadcasterRoot.selectedChannel().mode
                                              ? broadcasterRoot.selectedChannel().mode.toUpperCase()
                                              : "NOT SET"
                                        color: broadcasterRoot.textPrimary
                                        font.pixelSize: 19
                                        font.weight: Font.DemiBold
                                    }

                                    Text {
                                        text: broadcasterRoot.selectedChannel().sourceCount
                                              + " source"
                                              + (broadcasterRoot.selectedChannel().sourceCount === 1 ? "" : "s")
                                        color: broadcasterRoot.textSecondary
                                        font.pixelSize: 13
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 112
                                radius: 8
                                color: broadcasterRoot.panelRaised
                                border.color: broadcasterRoot.line

                                Column {
                                    anchors.fill: parent
                                    anchors.margins: 18
                                    spacing: 8

                                    Text {
                                        text: "PORTABLE DEFINITION"
                                        color: broadcasterRoot.accentBright
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        font.letterSpacing: 2
                                    }

                                    Text {
                                        width: parent.width
                                        text: String(
                                                  broadcasterRoot.selectedChannel().path
                                                  || snapshot.managedDirectory
                                                  || "")
                                        color: broadcasterRoot.textPrimary
                                        font.pixelSize: 13
                                        wrapMode: Text.WrapAnywhere
                                        maximumLineCount: 3
                                    }
                                }
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: 130
                            radius: 8
                            color: Theme.c("#0b2136")
                            border.color: broadcasterRoot.accent

                            Column {
                                anchors.fill: parent
                                anchors.margins: 20
                                spacing: 8

                                Text {
                                    text: "SAFETY RULE"
                                    color: broadcasterRoot.warning
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    font.letterSpacing: 2
                                }

                                Text {
                                    width: parent.width
                                    text: "Creating never overwrites another channel. Editing writes atomically and preserves a .bak copy. Deleting requires confirmation and retains a dated recovery definition."
                                    color: broadcasterRoot.textPrimary
                                    font.pixelSize: 14
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }
                }

                ScrollView {
                    anchors.fill: parent
                    anchors.margins: 24
                    visible: broadcasterRoot.editorMode !== "list"
                    clip: true

                    Column {
                        width: rightPanel.width - 70
                        spacing: 16

                        Row {
                            width: parent.width
                            spacing: 14

                            Text {
                                text: broadcasterRoot.editorMode === "create"
                                      ? "CREATE CHANNEL"
                                      : "EDIT CHANNEL " + String(broadcasterRoot.editingChannelNumber)
                                color: broadcasterRoot.textPrimary
                                font.pixelSize: 27
                                font.weight: Font.DemiBold
                            }

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: safetyLabel.implicitWidth + 22
                                height: 28
                                radius: 14
                                color: Theme.c("#463719")

                                Text {
                                    id: safetyLabel
                                    anchors.centerIn: parent
                                    text: broadcasterRoot.editorMode === "create"
                                          ? "NO OVERWRITE"
                                          : "EXPLICIT EDIT + BACKUP"
                                    color: broadcasterRoot.warning
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            text: broadcasterRoot.editorMode === "create"
                                  ? "Define a new station. ChannelOS validates the real runtime before writing anything."
                                  : "Edit the selected station. Channel identity is locked during an in-place edit."
                            color: broadcasterRoot.textSecondary
                            font.pixelSize: 15
                            wrapMode: Text.WordWrap
                        }

                        GridLayout {
                            width: parent.width
                            columns: 2
                            columnSpacing: 18
                            rowSpacing: 14

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Label {
                                    text: "Channel Number"
                                    color: broadcasterRoot.textSecondary
                                }

                                ChannelTextField {
                                    id: channelNumberField
                                    Layout.fillWidth: true
                                    placeholderText: "025"
                                    readOnly: broadcasterRoot.editorMode === "edit"
                                    activeFocusOnTab: true
                                    color: broadcasterRoot.textPrimary
                                    placeholderTextColor: broadcasterRoot.textSecondary
                                    selectedTextColor: broadcasterRoot.textPrimary
                                    selectionColor: broadcasterRoot.accent
                                    validator: IntValidator { bottom: 1; top: 9999 }

                                    background: Rectangle {
                                        radius: 5
                                        color: broadcasterRoot.panelRaised
                                        border.color: channelNumberField.activeFocus
                                                      ? broadcasterRoot.accentBright
                                                      : broadcasterRoot.line
                                        border.width: channelNumberField.activeFocus ? 2 : 1
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Label {
                                    text: "Channel Name"
                                    color: broadcasterRoot.textSecondary
                                }

                                ChannelTextField {
                                    id: channelNameField
                                    Layout.fillWidth: true
                                    placeholderText: "Sci-Fi Classics"
                                    activeFocusOnTab: true
                                    color: broadcasterRoot.textPrimary
                                    placeholderTextColor: broadcasterRoot.textSecondary
                                    selectedTextColor: broadcasterRoot.textPrimary
                                    selectionColor: broadcasterRoot.accent

                                    background: Rectangle {
                                        radius: 5
                                        color: broadcasterRoot.panelRaised
                                        border.color: channelNameField.activeFocus
                                                      ? broadcasterRoot.accentBright
                                                      : broadcasterRoot.line
                                        border.width: channelNameField.activeFocus ? 2 : 1
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Label {
                                    text: "Programming Mode"
                                    color: broadcasterRoot.textSecondary
                                }

                                ChannelComboBox {
                                    id: modeBox
                                    Layout.fillWidth: true
                                    model: ["Sequential", "Shuffle"]
                                    activeFocusOnTab: true
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Label {
                                    text: "Display Width"
                                    color: broadcasterRoot.textSecondary
                                }

                                ChannelSpinBox {
                                    id: numberWidth
                                    Layout.fillWidth: true
                                    from: 1
                                    to: 4
                                    value: 3
                                    editable: true
                                    activeFocusOnTab: true
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Label {
                                    text: "Avoid Repeat (days)"
                                    color: broadcasterRoot.textSecondary
                                }

                                ChannelSpinBox {
                                    id: repeatDays
                                    Layout.fillWidth: true
                                    from: 0
                                    to: 365
                                    value: 0
                                    editable: true
                                    activeFocusOnTab: true
                                }
                            }

                            ChannelCheckBox {
                                id: preserveOrder
                                text: "Preserve episode/source order"
                                Layout.alignment: Qt.AlignBottom
                                activeFocusOnTab: true

                                contentItem: Text {
                                    text: preserveOrder.text
                                    color: broadcasterRoot.textPrimary
                                    font: preserveOrder.font
                                    verticalAlignment: Text.AlignVCenter
                                    leftPadding: preserveOrder.indicator.width
                                                 + preserveOrder.spacing
                                }
                            }
                        }

                        Column {
                            width: parent.width
                            spacing: 6

                            Label {
                                text: "Description"
                                color: broadcasterRoot.textSecondary
                            }

                            ChannelTextArea {
                                id: descriptionField
                                width: parent.width
                                height: 82
                                placeholderText: "What kind of station is this?"
                                placeholderTextColor: broadcasterRoot.textSecondary
                                wrapMode: TextEdit.Wrap
                                activeFocusOnTab: true
                                color: broadcasterRoot.textPrimary
                                selectedTextColor: broadcasterRoot.textPrimary
                                selectionColor: broadcasterRoot.accent

                                background: Rectangle {
                                    radius: 5
                                    color: broadcasterRoot.panelRaised
                                    border.color: descriptionField.activeFocus
                                                  ? broadcasterRoot.accentBright
                                                  : broadcasterRoot.line
                                    border.width: descriptionField.activeFocus ? 2 : 1
                                }
                            }
                        }

                        RadioVisualEditor {
                            id: radioVisualField
                            width: parent.width
                            channelApi: channelOS
                            labelColor: broadcasterRoot.textSecondary
                        }

                        Rectangle {
                            width: parent.width
                            height: Math.max(190, sourceColumn.implicitHeight + 34)
                            radius: 8
                            color: broadcasterRoot.panel
                            border.color: broadcasterRoot.line

                            Column {
                                id: sourceColumn
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 16
                                spacing: 10

                                Text {
                                    text: "SOURCES"
                                    color: broadcasterRoot.accentBright
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    font.letterSpacing: 2
                                }

                                Row {
                                    width: parent.width
                                    spacing: 10

                                    ChannelComboBox {
                                        id: sourcePicker
                                        width: parent.width - addSourceButton.width - 10
                                        model: broadcasterRoot.sourceOptions
                                        enabled: broadcasterRoot.sourceOptions.length > 0
                                        activeFocusOnTab: true
                                    }

                                    ChannelButton {
                                        id: addSourceButton
                                        text: "Add Source"
                                        enabled: broadcasterRoot.sourceOptions.length > 0
                                        onClicked: broadcasterRoot.addDraftSource(sourcePicker.currentText)
                                    }
                                }

                                Text {
                                    visible: broadcasterRoot.sourceOptions.length === 0
                                    width: parent.width
                                    text: "No indexed source roots are available. Add a media folder in Library first."
                                    color: broadcasterRoot.warning
                                    font.pixelSize: 13
                                    wrapMode: Text.WordWrap
                                }

                                ListView {
                                    width: parent.width
                                    height: Math.min(132, Math.max(50, contentHeight))
                                    model: draftSources
                                    clip: true
                                    spacing: 5

                                    delegate: Rectangle {
                                        width: ListView.view.width
                                        height: 42
                                        radius: 6
                                        color: Theme.c("#0d2035")
                                        border.color: broadcasterRoot.line

                                        Text {
                                            anchors.left: parent.left
                                            anchors.right: removeSource.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 8
                                            text: model.path
                                            color: broadcasterRoot.textPrimary
                                            font.pixelSize: 13
                                            elide: Text.ElideMiddle
                                        }

                                        ChannelButton {
                                            id: removeSource
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.rightMargin: 6
                                            width: 76
                                            height: 30
                                            text: "Remove"
                                            destructive: true
                                            onClicked: draftSources.remove(index)
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Label { text: "ADVERTISING"; color: broadcasterRoot.accentBright; font.pixelSize: 12 }
                            Label { text: classicAds.description(); color: broadcasterRoot.textSecondary; Layout.fillWidth: true; wrapMode: Text.Wrap }
                            RowLayout {
                                ChannelButton { text: "Ad Bin"; onClicked: classicAds.openBin() }
                                ChannelButton { objectName: "classicAdBreaksButton"; text: "Ad Breaks"; onClicked: classicAds.openBasic() }
                                ChannelButton { text: "Advanced Ad Settings…"; onClicked: classicAds.openAdvanced() }
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: previewColumn.implicitHeight + 34
                            radius: 8
                            color: Theme.c("#071827")
                            border.color: broadcasterRoot.line

                            Column {
                                id: previewColumn
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 16
                                spacing: 8

                                Row {
                                    width: parent.width

                                    Text {
                                        id: previewTitle
                                        text: "PROGRAM ORDER PREVIEW"
                                        color: broadcasterRoot.accentBright
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        font.letterSpacing: 2
                                    }

                                    Item {
                                        width: Math.max(0, parent.width - previewTitle.implicitWidth - previewButton.width)
                                        height: 1
                                    }

                                    ChannelButton {
                                        id: previewButton
                                        text: "Preview"
                                        onClicked: broadcasterRoot.previewDraft()
                                    }
                                }

                                Text {
                                    visible: !(broadcasterRoot.previewData && broadcasterRoot.previewData.ok)
                                    text: "Preview validates the real resolver/runtime without saving or changing the live lineup."
                                    color: broadcasterRoot.textSecondary
                                    font.pixelSize: 13
                                    width: parent.width
                                    wrapMode: Text.WordWrap
                                }

                                Repeater {
                                    model: broadcasterRoot.previewData && broadcasterRoot.previewData.ok
                                           ? (broadcasterRoot.previewData.items || []) : []

                                    delegate: Row {
                                        width: previewColumn.width
                                        spacing: 12

                                        Text {
                                            width: 30
                                            text: (index + 1) + "."
                                            color: broadcasterRoot.textSecondary
                                            font.pixelSize: 13
                                        }

                                        Text {
                                            width: parent.width - 150
                                            text: modelData.title
                                            color: broadcasterRoot.textPrimary
                                            font.pixelSize: 14
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            width: 90
                                            horizontalAlignment: Text.AlignRight
                                            text: Math.round(modelData.durationSeconds) + "s"
                                            color: broadcasterRoot.textSecondary
                                            font.pixelSize: 13
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            visible: broadcasterRoot.feedbackMessage.length > 0
                            width: parent.width
                            height: feedbackText.implicitHeight + 28
                            radius: 7
                            color: broadcasterRoot.feedbackIsError ? Theme.c("#401c25") : Theme.c("#123628")
                            border.color: broadcasterRoot.feedbackIsError
                                          ? broadcasterRoot.danger : broadcasterRoot.liveGreen

                            Text {
                                id: feedbackText
                                anchors.fill: parent
                                anchors.margins: 14
                                text: broadcasterRoot.feedbackMessage
                                color: broadcasterRoot.textPrimary
                                font.pixelSize: 14
                                wrapMode: Text.WordWrap
                            }
                        }

                        Rectangle {
                            objectName: "channelScheduleStatus"
                            visible: Boolean(broadcasterRoot.scheduleInfo.quick)
                            width: parent.width
                            height: scheduleRow.implicitHeight + 24
                            radius: 8
                            color: broadcasterRoot.panelSoft
                            border.color: broadcasterRoot.scheduleInfo.pending ? broadcasterRoot.accent : broadcasterRoot.line
                            border.width: 1

                            Row {
                                id: scheduleRow
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 16
                                anchors.rightMargin: 12
                                spacing: 12

                                Column {
                                    width: parent.width - restartButton.width - 12
                                    spacing: 4
                                    anchors.verticalCenter: parent.verticalCenter
                                    Text {
                                        text: broadcasterRoot.scheduleInfo.pending ? "Changes waiting" : "On schedule"
                                        color: broadcasterRoot.scheduleInfo.pending ? broadcasterRoot.accentBright : broadcasterRoot.textPrimary
                                        font.pixelSize: 15
                                        font.weight: Font.DemiBold
                                    }
                                    Text {
                                        width: parent.width
                                        wrapMode: Text.WordWrap
                                        color: broadcasterRoot.textSecondary
                                        font.pixelSize: 13
                                        text: broadcasterRoot.scheduleInfo.pending
                                              ? ("Changes take effect after "
                                                 + (broadcasterRoot.scheduleInfo.afterTitle || "the program airing now")
                                                 + " (" + broadcasterRoot.scheduleInfo.at + "). Nothing on air is interrupted.")
                                              : "When this channel's media changes, the change starts after the program airing at that moment, in episode order."
                                    }
                                }

                                ChannelButton {
                                    id: restartButton
                                    objectName: "restartChannelButton"
                                    text: "Restart From Beginning…"
                                    width: 210
                                    anchors.verticalCenter: parent.verticalCenter
                                    destructive: true
                                    onClicked: restartChannelDialog.open()
                                }
                            }
                        }

                        Row {
                            width: parent.width
                            spacing: 12

                            ChannelButton {
                                text: "Cancel"
                                width: 130
                                onClicked: broadcasterRoot.cancelEditor()
                            }

                            ChannelButton {
                                id: deleteChannelButton
                                text: "Delete Channel"
                                width: 150
                                visible: broadcasterRoot.editorMode === "edit"
                                enabled: broadcasterRoot.canDeleteSelectedChannel()
                                destructive: true
                                onClicked: broadcasterRoot.requestDeleteChannel()
                                ToolTip.visible: hovered && !enabled
                                ToolTip.text: broadcasterRoot.deleteUnavailableReason()
                            }

                            Item {
                                width: Math.max(
                                           0,
                                           parent.width - 130 - 160 - 160 - 36
                                           - (deleteChannelButton.visible ? 162 : 0))
                                height: 1
                            }

                            ChannelButton {
                                text: "Preview"
                                width: 160
                                onClicked: broadcasterRoot.previewDraft()
                            }

                            ChannelButton {
                                text: broadcasterRoot.editorMode === "create"
                                      ? "Save Channel" : "Save Changes"
                                width: 160
                                highlighted: true
                                onClicked: broadcasterRoot.saveDraft()
                            }
                        }

                        Item { width: 1; height: 24 }
                    }
                }
            }
        }

        Rectangle {
            id: footer
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 56
            color: Theme.c("#06111e")
            border.color: broadcasterRoot.line
            border.width: 1

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 26
                spacing: 30

                Text { text: "UP/DOWN  Select Channel"; color: broadcasterRoot.textSecondary; font.pixelSize: 13 }
                Text { text: "N  New Studio Channel"; color: broadcasterRoot.textSecondary; font.pixelSize: 13 }
                Text { text: "S  Open Studio"; color: broadcasterRoot.textSecondary; font.pixelSize: 13 }
                Text { text: "C  Classic New"; color: broadcasterRoot.textSecondary; font.pixelSize: 13 }
                Text { text: "E / ENTER  Edit"; color: broadcasterRoot.textSecondary; font.pixelSize: 13 }
                Text { text: "DEL  Delete"; color: broadcasterRoot.textSecondary; font.pixelSize: 13 }
                Text { text: "TAB  Fields"; color: broadcasterRoot.textSecondary; font.pixelSize: 13 }
                Text { text: "CTRL+S  Save"; color: broadcasterRoot.textSecondary; font.pixelSize: 13 }
                Text { text: "ESC  Back / Cancel"; color: broadcasterRoot.textSecondary; font.pixelSize: 13 }
            }

            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 24
                text: "Definitions: " + snapshot.managedDirectory
                color: broadcasterRoot.textSecondary
                font.pixelSize: 12
                elide: Text.ElideMiddle
                width: parent.width * 0.30
                horizontalAlignment: Text.AlignRight
            }
        }
    }

    Dialog {
        id: restartChannelDialog
        objectName: "restartChannelDialog"
        anchors.centerIn: parent
        implicitWidth: 540
        modal: true
        dim: true
        padding: 24
        closePolicy: Popup.CloseOnEscape
        title: "Restart this channel from the beginning?"
        palette.window: broadcasterRoot.panelRaised
        palette.windowText: broadcasterRoot.textPrimary
        background: Rectangle {
            radius: 8
            color: broadcasterRoot.panelRaised
            border.color: broadcasterRoot.line
            border.width: 1
        }
        footer: DialogButtonBox {
            spacing: 12
            padding: 16
            background: Rectangle {
                color: broadcasterRoot.panel
                border.color: broadcasterRoot.line
                border.width: 1
            }
            ChannelButton {
                text: "Cancel"
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
            }
            ChannelButton {
                text: "Restart Channel"
                destructive: true
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
            }
        }
        onAccepted: broadcasterRoot.restartEditingChannel()
        contentItem: Text {
            width: 460
            text: "The channel starts over from its first program right now. Its Guide history and any paused "
                  + "or rewound spot on it are cleared. Your media and channel settings don't change."
            color: broadcasterRoot.textSecondary
            font.pixelSize: 15
            wrapMode: Text.WordWrap
        }
    }

    Dialog {
        id: deleteChannelDialog
        anchors.centerIn: parent
        implicitWidth: 540
        modal: true
        dim: true
        padding: 24
        closePolicy: Popup.CloseOnEscape
        title: "Delete Channel "
               + broadcasterRoot.pendingDeleteDisplayNumber + "?"
        palette.window: broadcasterRoot.panelRaised
        palette.windowText: broadcasterRoot.textPrimary
        palette.button: broadcasterRoot.panelSoft
        palette.buttonText: broadcasterRoot.textPrimary
        background: Rectangle {
            radius: 8
            color: broadcasterRoot.panelRaised
            border.color: broadcasterRoot.line
            border.width: 1
        }
        onRejected: {
            broadcasterRoot.pendingDeleteChannelNumber = 0
            broadcasterRoot.pendingDeleteDisplayNumber = "---"
            broadcasterRoot.pendingDeleteName = ""
        }

        footer: DialogButtonBox {
            spacing: 12
            padding: 16
            background: Rectangle {
                color: broadcasterRoot.panel
                border.color: broadcasterRoot.line
                border.width: 1
            }
            ChannelButton {
                text: "Cancel"
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
            }
            ChannelButton {
                text: "Delete Channel"
                destructive: true
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
            }
        }

        onAccepted: broadcasterRoot.deleteSelectedChannel()

        contentItem: Text {
            width: 460
            text: "Remove Channel "
                  + broadcasterRoot.pendingDeleteDisplayNumber + " — "
                  + broadcasterRoot.pendingDeleteName
                  + " from the live lineup?\n\n"
                  + "Its saved channel and viewer clocks will be cleared. "
                  + "The definition is kept as a dated recovery backup, and "
                  + "your media files are never deleted."
            color: broadcasterRoot.textPrimary
            font.pixelSize: 15
            wrapMode: Text.Wrap
        }
    }

    Connections {
        target: channelOS
        function onBroadcasterChanged() {
            broadcasterRoot.snapshot = channelOS.broadcasterSnapshot
        }
    }

    Connections {
        target: channelOS
        ignoreUnknownSignals: true
        function onChannelMutationCompleted(result) {
            if (!broadcasterRoot.pendingMutationKind.length) return
            var kind = broadcasterRoot.pendingMutationKind
            broadcasterRoot.pendingMutationKind = ""
            broadcasterRoot.setResult(result)
            if (!result || !result.ok) return
            broadcasterRoot.snapshot = channelOS.broadcasterSnapshot
            broadcasterRoot.editorMode = "list"
            broadcasterRoot.editingChannelNumber = 0
            broadcasterRoot.previewData = ({ok: false, items: []})
            if (kind === "delete") {
                broadcasterRoot.selectedChannelIndex = Math.max(0, Math.min(broadcasterRoot.pendingMutationIndex, broadcasterRoot.channels.length - 1))
            } else {
                for (var index = 0; index < broadcasterRoot.channels.length; ++index) {
                    if (Number(broadcasterRoot.channels[index].channelNumber) === Number(result.channelNumber))
                        broadcasterRoot.selectedChannelIndex = index
                }
            }
            broadcasterFocus.forceActiveFocus()
        }
    }

    ListModel {
        id: draftSources
    }
    AdSettingsEditor {
        id: classicAds
        objectName: "classicAdSettings"
        hostItem: broadcasterRoot
        channelNumber: Number(channelNumberField.text || 1)
        channelName: channelNameField.text
        mediaLibrary: broadcasterRoot.adDraftData.media || []
        sourceOptions: broadcasterRoot.sourceOptions
        previewProvider: function(settings) { return channelOS.previewChannel(Object.assign(broadcasterRoot.draftObject(), settings)) }
        onSettingsApplied: { broadcasterRoot.previewData = ({ok:false, items:[]}); broadcasterRoot.feedbackMessage = "Ad settings updated in this draft."; broadcasterRoot.feedbackIsError = false }
    }

}
