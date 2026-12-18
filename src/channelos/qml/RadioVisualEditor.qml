import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: editor
    objectName: "radioVisualEditor"
    property var channelApi
    property color labelColor: Theme.c("#9fb0c2")
    property alias selectedPath: visualField.text
    property alias radioEnabled: radioEnabledCheck.checked

    Layout.minimumWidth: 0
    spacing: 5

    ChannelCheckBox {
        id: radioEnabledCheck
        objectName: "radioStationToggle"
        text: "Radio Station"
        activeFocusOnTab: true
    }
    Label {
        visible: editor.radioEnabled
        text: "Mix MP3s with music videos. Only MP3s use this silent visual. A folder cycles PNG, JPG or BMP images every 10 seconds."
        color: editor.labelColor
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 160
    }
    ChannelTextField {
        id: visualField
        objectName: "radioVisualPathField"
        visible: editor.radioEnabled
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 180
        readOnly: true
        placeholderText: "No radio visual selected"
    }
    Flow {
        visible: editor.radioEnabled
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 6
        ChannelButton {
            objectName: "radioVideoOrImageButton"
            text: "Video or Image"
            onClicked: {
                var chosen = editor.channelApi.chooseRadioVisual()
                if (chosen && chosen.ok)
                    editor.selectedPath = String(chosen.path)
            }
        }
        ChannelButton {
            objectName: "radioSlideshowButton"
            text: "Slideshow Folder"
            onClicked: {
                var chosen = editor.channelApi.chooseRadioSlides()
                if (chosen && chosen.ok)
                    editor.selectedPath = String(chosen.path)
            }
        }
        ChannelButton {
            objectName: "radioClearButton"
            text: "Clear"
            enabled: editor.selectedPath.length > 0
            onClicked: editor.selectedPath = ""
        }
    }
}
