import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    id: page

    property alias cfg_backgroundColor: bgColorField.text
    property alias cfg_accentColor: accentColorField.text
    property alias cfg_musicAccentColor: musicAccentColorField.text
    property alias cfg_micAccentColor: micAccentColorField.text
    property alias cfg_rimGlowEnabled: rimGlowCheck.checked
    property alias cfg_customBackgroundOpacity: opacitySlider.value

    property alias cfg_reducedMotion: reducedMotionCheck.checked
    property alias cfg_systemAccent: systemAccentCheck.checked
    property alias cfg_artworkAccentEnabled: artworkAccentEnabledCheck.checked
    property alias cfg_compactLayout: compactLayoutCheck.checked

    component ColorHexRow: RowLayout {
        property alias text: field.text
        property alias placeholderText: field.placeholderText
        property bool inputEnabled: true
        spacing: Kirigami.Units.smallSpacing
        Rectangle {
            width: 22
            height: 22
            radius: 5
            color: /^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$/.test(field.text) ? field.text : (field.placeholderText || "#0b0c10")
            border.width: 1
            border.color: Kirigami.Theme.disabledTextColor
            opacity: inputEnabled ? 1.0 : 0.45
        }
        QQC2.TextField {
            id: field
            Layout.fillWidth: true
            enabled: inputEnabled
            validator: RegularExpressionValidator { regularExpression: /^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$/ }
        }
    }

    Kirigami.Separator { Kirigami.FormData.isSection: true; Kirigami.FormData.label: "Style & Behavior" }

    QQC2.CheckBox { id: reducedMotionCheck; Kirigami.FormData.label: "Motion:"; text: "Reduce motion" }
    QQC2.CheckBox { id: systemAccentCheck; Kirigami.FormData.label: "Theme:"; text: "Use the Plasma accent color" }
    QQC2.CheckBox { id: artworkAccentEnabledCheck; Kirigami.FormData.label: "Media:"; text: "Use album artwork colors in Media" }
    QQC2.CheckBox { id: compactLayoutCheck; Kirigami.FormData.label: "Density:"; text: "Use compact panel spacing" }
    QQC2.CheckBox {
        id: rimGlowCheck
        Kirigami.FormData.label: "Capsule edge:"
        text: "Show a subtle activity outline"
    }

    RowLayout {
        Kirigami.FormData.label: "Background Opacity:"
        spacing: Kirigami.Units.smallSpacing
        QQC2.Slider {
            id: opacitySlider
            Layout.fillWidth: true
            from: 0.2; to: 1.0; stepSize: 0.05
            Accessible.name: "Background opacity"
        }
        QQC2.Label {
            text: Math.round(opacitySlider.value * 100) + "%"
            Layout.minimumWidth: 40
            horizontalAlignment: Text.AlignRight
        }
    }

    Kirigami.Separator { Kirigami.FormData.isSection: true; Kirigami.FormData.label: "Color Palette (Hex Codes)" }

    ColorHexRow {
        id: bgColorField
        Kirigami.FormData.label: "Background Color:"
        placeholderText: "#0b0c10"
    }

    ColorHexRow {
        id: accentColorField
        Kirigami.FormData.label: "Accent Color (Idle):"
        placeholderText: "#c084fc"
        inputEnabled: !systemAccentCheck.checked
    }

    ColorHexRow {
        id: musicAccentColorField
        Kirigami.FormData.label: "Music Accent Color:"
        placeholderText: "#edafc6"
    }

    ColorHexRow {
        id: micAccentColorField
        Kirigami.FormData.label: "Microphone Accent Color:"
        placeholderText: "#ff9f43"
    }
}
