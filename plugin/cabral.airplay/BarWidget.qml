import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// AirPlay na barra: escolhe o receptor e o modo (espelhar, estender, só áudio)
// e pede o PIN na primeira conexão. Quem transmite é o script ~/.local/bin/airplay,
// numa unidade do systemd, então a transmissão sobrevive a recargas da barra.
// O widget só lê o estado em $XDG_RUNTIME_DIR/airplay/state.json.
Panel {
  id: root
  moduleName: "cabral.airplay"
  ipcTarget: "cabral.airplay"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string bin: Quickshell.env("HOME") + "/.local/bin/airplay"
  readonly property string stateDir: Quickshell.env("XDG_RUNTIME_DIR") + "/airplay"

  property var status: ({ state: "idle" })
  property var devices: []
  property string selectedId: ""
  property string mode: "mirror"
  property string pin: ""
  property bool searched: false

  readonly property string phase: String(status.state || "idle")
  readonly property bool live: phase === "streaming"
  readonly property bool pairing: phase === "pin"
  readonly property bool connecting: phase === "connecting"
  readonly property var selectedDevice: {
    for (var i = 0; i < devices.length; i++) if (devices[i].id === selectedId) return devices[i]
    return devices.length > 0 ? devices[0] : null
  }
  readonly property color fg: bar ? bar.foreground : Commons.Color.popups.text
  readonly property color muted: Qt.darker(fg, 1.45)
  readonly property var modes: [
    { key: "mirror", glyph: "󱒃" },
    { key: "extend", glyph: "󰍺" },
    { key: "audio", glyph: "󰜟" }
  ]

  onOpenedChanged: if (opened) discover()

  function clean(value, max) {
    return String(value === undefined || value === null ? "" : value).replace(/[\u0000-\u001f]/g, "").slice(0, max || 80)
  }

  function parseStatus(text) {
    try {
      var s = JSON.parse(text)
      if (s && typeof s === "object") {
        // Terminou de conferir um código: limpa as caixas pra digitar o próximo.
        if (root.status.checking && !s.checking) root.pin = ""
        root.status = s
        if (s.mode && (s.state === "streaming" || s.state === "connecting" || s.state === "pin")) root.mode = s.mode
        if (s.id && root.selectedId === "") root.selectedId = clean(s.id, 40)
        if (s.state !== "pin") root.pin = ""
      }
    } catch (e) { /* arquivo no meio da escrita: espera a próxima mudança */ }
  }

  function parseDevices(text) {
    var list = []
    try {
      var raw = JSON.parse(text)
      if (Array.isArray(raw)) {
        for (var i = 0; i < raw.length && list.length < 12; i++) {
          var d = raw[i]
          if (!d || !/^[0-9a-fA-F:.]+$/.test(String(d.address || ""))) continue
          list.push({ id: clean(d.id, 40), name: clean(d.name, 48), model: clean(d.model, 32),
                      maker: clean(d.maker, 32), address: String(d.address) })
        }
      }
    } catch (e) {}
    root.devices = list
    root.searched = true
    if (list.length > 0 && !list.some(function(d) { return d.id === root.selectedId })) root.selectedId = list[0].id
  }

  function discover() {
    if (discoverProc.running) return
    discoverProc.running = true
  }

  function start() {
    var d = selectedDevice
    if (!d) return
    root.status = { state: "connecting", name: d.name, mode: root.mode, id: d.id }
    Util.execArgv([bin, "start", d.address, d.id, d.name, root.mode])
  }

  // O processo leva alguns segundos pra encerrar; o painel volta na hora.
  function stop() {
    var s = {}
    for (var k in status) s[k] = status[k]
    s.state = "idle"
    s.error = ""
    status = s
    pin = ""
    Util.execArgv([bin, "stop"])
  }

  function pressDigit(digit) {
    if (pin.length < 4) pin = pin + digit
  }

  function sendPin() {
    if (pin.length !== 4 || status.checking) return
    Util.execArgv([bin, "pin", pin])
    pin = ""
  }

  function modeName(key) { return strings.t("mode." + key) }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: prepare
    running: true
    command: ["sh", "-c", "mkdir -p \"$1\" && [ -s \"$1/state.json\" ] || echo '{\"state\":\"idle\"}' > \"$1/state.json\"", "sh", root.stateDir]
    onExited: stateFile.path = root.stateDir + "/state.json"
  }

  FileView {
    id: stateFile
    watchChanges: true
    printErrors: false
    onLoaded: root.parseStatus(text())
    onFileChanged: reload()
  }

  Process {
    id: discoverProc
    command: [root.bin, "discover"]
    stdout: StdioCollector { id: discoverOut; waitForEnd: true }
    onExited: root.parseDevices(String(discoverOut.text || ""))
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰀟"
    dimmed: !root.live && !root.connecting && !root.pairing
    useActiveColor: false
    tooltipText: root.live
      ? strings.t("tooltip.streaming").arg(root.clean(root.status.name, 48)).arg(root.modeName(root.status.mode || "mirror"))
      : strings.t("tooltip.idle")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton && root.live) { root.stop(); return }
      root.toggle()
    }
  }

  component PlainText: Text {
    textFormat: Text.PlainText
    color: root.fg
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  component CardButton: Rectangle {
    id: cb
    property string label: ""
    property bool primary: false
    property bool enabledState: true
    signal activated()
    height: Style.space(36)
    radius: Style.space(8)
    color: primary ? (enabledState ? root.fg : Util.alpha(root.fg, 0.35))
      : (cbMouse.containsMouse ? Style.hoverFillFor(root.fg, Commons.Color.accent) : Style.normalFillFor(root.fg, Commons.Color.accent))
    PlainText {
      anchors.centerIn: parent
      text: cb.label
      font.bold: cb.primary
      color: cb.primary ? Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 1) : root.fg
    }
    MouseArea {
      id: cbMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: cb.enabledState ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: if (cb.enabledState) cb.activated()
    }
  }

  function moveMode(dy) {
    if (live || connecting || pairing) return
    var keys = modes.map(function(m) { return m.key })
    var i = Math.max(0, Math.min(keys.length - 1, keys.indexOf(mode) + dy))
    mode = keys[i]
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(320))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
    id: keyCatcher
    anchors.fill: parent
    implicitHeight: root.pairing ? pairColumn.implicitHeight : mainColumn.implicitHeight
    onCloseRequested: root.close()
    onTabRequested: function(direction) { root.switchPanel(direction) }
    onMoveRequested: function(dx, dy) { if (dy !== 0) root.moveMode(dy) }
    onActivateRequested: {
      if (root.pairing) root.sendPin()
      else if (root.live || root.connecting) root.stop()
      else root.start()
    }
    onTextKey: function(t) {
      if (!root.pairing) return
      if (t >= "0" && t <= "9") root.pressDigit(t)
      else if (t === "\b") root.pin = root.pin.slice(0, -1)
    }

    // ---- Normal: receptor, modo e Transmitir/Parar
    Column {
      id: mainColumn
      width: parent.width
      spacing: Style.space(12)
      visible: !root.pairing

      Item {
        width: parent.width
        height: titleText.implicitHeight
        PlainText {
          id: titleText
          text: strings.t("title")
          font.pixelSize: Style.font.title
          font.bold: true
        }
        PlainText {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: strings.t("status." + (["idle", "connecting", "pin", "streaming", "error"].indexOf(root.phase) >= 0 ? root.phase : "idle"))
          font.pixelSize: Style.font.bodySmall
          color: root.live ? root.fg : root.phase === "error" ? Commons.Color.urgent : root.muted
        }
      }

      Column {
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: root.devices
          delegate: Rectangle {
            required property var modelData
            readonly property bool chosen: root.selectedDevice && root.selectedDevice.id === modelData.id
            width: mainColumn.width
            height: Style.space(40)
            radius: Style.space(8)
            color: chosen ? Style.selectedFillFor(root.fg, Commons.Color.accent)
              : (devMouse.containsMouse ? Style.hoverFillFor(root.fg, Commons.Color.accent) : "transparent")
            PlainText {
              anchors.left: parent.left
              anchors.leftMargin: Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width * 0.55
              elide: Text.ElideRight
              text: modelData.name
            }
            PlainText {
              anchors.right: parent.right
              anchors.rightMargin: Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width * 0.38
              horizontalAlignment: Text.AlignRight
              elide: Text.ElideRight
              text: [modelData.maker, modelData.model].filter(function(v) { return v !== "" }).join(" · ")
              color: root.muted
              font.pixelSize: Style.font.bodySmall
            }
            MouseArea {
              id: devMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              enabled: !root.live && !root.connecting
              onClicked: root.selectedId = modelData.id
            }
          }
        }

        PlainText {
          visible: root.devices.length === 0
          width: parent.width
          wrapMode: Text.WordWrap
          text: discoverProc.running || !root.searched ? strings.t("searching") : strings.t("noDevices")
          color: root.muted
        }

        PlainText {
          visible: root.devices.length === 0 && root.searched && !discoverProc.running
          text: strings.t("search")
          font.underline: searchMouse.containsMouse
          MouseArea {
            id: searchMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.discover()
          }
        }
      }

      PlainText {
        text: strings.t("mode").toUpperCase()
        font.pixelSize: Style.font.caption
        font.letterSpacing: 0.6
        color: root.muted
      }

      Column {
        width: parent.width
        spacing: Style.space(6)

        Repeater {
          model: root.modes
          delegate: Rectangle {
            required property var modelData
            readonly property bool chosen: root.mode === modelData.key
            readonly property bool locked: root.live || root.connecting
            width: mainColumn.width
            height: Style.space(52)
            radius: Style.space(8)
            color: chosen ? Style.selectedFillFor(root.fg, Commons.Color.accent)
              : (modeMouse.containsMouse && !locked ? Style.hoverFillFor(root.fg, Commons.Color.accent) : "transparent")
            border.width: chosen ? 1 : 0
            border.color: Style.selectedBorderFor(root.fg, Commons.Color.accent)
            opacity: locked && !chosen ? 0.45 : 1

            Rectangle {
              id: iconBox
              anchors.left: parent.left
              anchors.leftMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(32)
              height: Style.space(32)
              radius: Style.space(8)
              color: Style.normalFillFor(root.fg, Commons.Color.accent)
              PlainText {
                anchors.centerIn: parent
                text: modelData.glyph
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.iconLarge
              }
            }

            Column {
              anchors.left: iconBox.right
              anchors.leftMargin: Style.space(10)
              anchors.right: radio.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)
              PlainText { text: root.modeName(modelData.key); font.bold: true; font.pixelSize: Style.font.subtitle }
              PlainText { text: strings.t("mode." + modelData.key + ".sub"); color: root.muted; font.pixelSize: Style.font.bodySmall; width: parent.width; elide: Text.ElideRight }
            }

            Rectangle {
              id: radio
              anchors.right: parent.right
              anchors.rightMargin: Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(16)
              height: width
              radius: width / 2
              color: "transparent"
              border.width: 2
              border.color: chosen ? root.fg : root.muted
              Rectangle {
                anchors.centerIn: parent
                width: Style.space(6)
                height: width
                radius: width / 2
                color: root.fg
                visible: chosen
              }
            }

            MouseArea {
              id: modeMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: locked ? Qt.ArrowCursor : Qt.PointingHandCursor
              onClicked: if (!locked) root.mode = modelData.key
            }
          }
        }
      }

      PlainText {
        visible: root.phase === "error" && String(root.status.error || "") !== ""
        width: parent.width
        wrapMode: Text.WordWrap
        maximumLineCount: 3
        elide: Text.ElideRight
        text: root.status.errorKey ? strings.t("error." + root.clean(root.status.errorKey, 32)) : root.clean(root.status.error, 200)
        color: Commons.Color.urgent
        font.pixelSize: Style.font.bodySmall
      }

      CardButton {
        width: parent.width
        primary: !root.live && !root.connecting
        enabledState: root.live || root.connecting || root.selectedDevice !== null
        label: root.live || root.connecting ? strings.t("stop") : strings.t("start")
        onActivated: root.live || root.connecting ? root.stop() : root.start()
      }
    }

    // ---- Pareamento: o receptor mostra um código de 4 números
    Column {
      id: pairColumn
      width: parent.width
      spacing: Style.space(12)
      visible: root.pairing

      PlainText {
        width: parent.width
        elide: Text.ElideRight
        text: strings.t("pair.title").arg(root.clean(root.status.name, 48))
        font.pixelSize: Style.font.title
        font.bold: true
      }

      PlainText {
        width: parent.width
        wrapMode: Text.WordWrap
        text: root.status.checking ? strings.t("pair.checking")
          : root.status.pinError === "wrong" ? strings.t("pair.wrong")
          : strings.t("pair.body")
        color: root.status.pinError === "wrong" && !root.status.checking ? Commons.Color.urgent : root.muted
      }

      Row {
        id: boxes
        spacing: Style.space(8)
        readonly property real box: (pairColumn.width - spacing * 3) / 4
        Repeater {
          model: 4
          delegate: Rectangle {
            required property int index
            width: boxes.box
            height: Style.space(50)
            radius: Style.space(8)
            color: Style.normalFillFor(root.fg, Commons.Color.accent)
            border.width: 2
            border.color: index === root.pin.length ? root.fg : "transparent"
            PlainText {
              anchors.centerIn: parent
              text: root.pin.charAt(index)
              font.pixelSize: Style.font.display
              font.bold: true
            }
          }
        }
      }

      Row {
        spacing: Style.space(8)
        CardButton {
          width: (pairColumn.width - Style.space(8)) / 2
          label: strings.t("cancel")
          onActivated: root.stop()
        }
        CardButton {
          width: (pairColumn.width - Style.space(8)) / 2
          primary: true
          enabledState: root.pin.length === 4 && !root.status.checking
          label: strings.t("pair")
          onActivated: root.sendPin()
        }
      }
    }

    }
  }
}
