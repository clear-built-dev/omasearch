import QtQuick
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "clearbuilt.omasearch"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰍉"
    tooltipText: strings.t("bar.tooltip")
    onPressed: function(mouseButton) {
      if (!root.bar) return
      if (mouseButton === Qt.LeftButton) {
        if (!root.bar.shell || typeof root.bar.shell.toggle !== "function" || !root.bar.shell.toggle("clearbuilt.omasearch", "{}"))
          root.bar.run("omarchy-shell shell toggle clearbuilt.omasearch")
      }
    }
  }
}
