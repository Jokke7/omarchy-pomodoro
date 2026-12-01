import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Bar button and popup for the focus timer. The bar builds one instance per
// monitor, so the timer itself lives in a state file every instance watches;
// it also carries a running timer across shell restarts.
Panel {
  id: root
  moduleName: "jokke82.pomodoro"
  ipcTarget: "jokke82.pomodoro"
  // This panel owns the IPC handler itself, to add the timer methods.
  manageIpc: false

  property var timer: Model.idle("focus", 0)
  property real now: Date.now()
  property int cursorIndex: 0

  readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/jokke82.pomodoro.json"
  readonly property bool paused: !timer.running && Model.inProgress(timer)
  readonly property bool labelShown: Model.inProgress(timer) && !button.vertical
  readonly property string timeText: Model.formatTime(Model.remainingMs(timer, settings, now))
  readonly property real openPanelIndicatorWidth: labelShown ? button.glyphPaintedWidth : 0

  readonly property string sound: Model.sound(settings)
  readonly property bool focusing: timer.running && timer.phase === "focus"
  // The mpv command line while sound should be playing: while focusing, from
  // one instance only. Empty otherwise.
  readonly property string playerKey: primary && focusing
    ? JSON.stringify(Model.soundCommand(settings)).replace(/^\[\]$/, "") : ""

  // Only one instance may end a phase or play sound, or every monitor would.
  readonly property bool primary: {
    var peers = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : []
    return peers.length === 0 || peers[0] === root
  }

  function save(next) {
    timer = next
    stateFile.setText(JSON.stringify(next) + "\n")
    tick()
  }

  function toggleTimer() { save(Model.toggle(timer, settings, Date.now())) }
  function skip() { save(Model.next(timer, settings, Date.now())) }
  function reset() { save(Model.idle("focus", 0)) }
  function toggleLongNext() { save(Model.toggleLongNext(timer)) }

  // Sound and durations are settings, so they land in shell.json and reach
  // every instance from there.
  function updateSettings(patch) {
    settings = Object.assign({}, settings, patch)
    if (bar && bar.shell) bar.shell.updateEntryInline(moduleName, settings)
  }

  function setSound(value) { updateSettings({ sound: value }) }

  function stepDuration(phase, direction) {
    var patch = {}
    patch[phase + "Minutes"] = Model.stepMinutes(phase, settings, direction)
    updateSettings(patch)
  }

  // Buttons by cursor index, row by row: start, skip, reset and long break
  // next; the three sounds; then minus and plus for each duration.
  readonly property var rowSizes: [4, 3, 6]

  function runAction(index) {
    if (index === 0) toggleTimer()
    else if (index === 1) skip()
    else if (index === 2) reset()
    else if (index === 3) toggleLongNext()
    else if (index < 7) setSound(Model.SOUNDS[index - 4])
    else stepDuration(Model.PHASES[Math.floor((index - 7) / 2)], (index - 7) % 2 ? 1 : -1)
  }

  // Up and down keep the cursor at about the same place across the row;
  // left and right wrap within it.
  function moveCursor(dx, dy) {
    var row = 0, start = 0
    while (cursorIndex >= start + rowSizes[row]) start += rowSizes[row++]
    var col = cursorIndex - start
    var target = Math.max(0, Math.min(rowSizes.length - 1, row + dy))
    if (target !== row) {
      col = Math.floor(col * rowSizes[target] / rowSizes[row])
      start += target > row ? rowSizes[row] : -rowSizes[target]
      row = target
    }
    cursorIndex = start + (col + dx + rowSizes[row]) % rowSizes[row]
  }

  // For a one-press start, as on the Stream Deck key: starting turns the
  // noise on, and a second press pauses.
  function toggleWithNoise() {
    if (!timer.running) setSound("noise")
    toggleTimer()
  }

  // Do-not-disturb follows focus: on while focusing, off in breaks, on pause
  // and when the session is over.
  function syncDnd() {
    if (primary) Util.execArgv(["omarchy-shell", "notifications", "setDnd", focusing ? "on" : "off"])
  }

  function startPlayer() {
    if (playerKey === "") return
    player.command = JSON.parse(playerKey)
    player.running = true
  }

  // Advance the clock, end the phase when it is over, and wake up again when
  // the displayed second changes.
  function tick() {
    now = Date.now()
    var expired = Model.expire(timer, settings, now)
    if (expired && primary) {
      save(expired.state)
      if (expired.finished) notify(expired.finished, expired.state.phase)
      return
    }
    if (timer.running && !expired) {
      ticker.interval = (timer.endsAt - now) % 1000 + 10
      ticker.restart()
    }
  }

  function notify(finished, upcoming) {
    var detail = strings.t("notify.next." + upcoming)
    if (upcoming !== "focus") detail = detail.arg(Commons.I18n.formatNumber(Model.durationMs(upcoming, settings) / 60000))
    Util.execArgv(["omarchy-notification-send", "-g", Model.phaseIcon(upcoming), strings.t("notify." + finished), detail])
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: if (opened) { cursorIndex = 0; tick() }
  onPrimaryChanged: tick()
  onFocusingChanged: syncDnd()
  // A player still running is stopped first; its exit starts the new one.
  onPlayerKeyChanged: {
    if (player.running) player.running = false
    else startPlayer()
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Timer { id: ticker; onTriggered: root.tick() }

  // Restarts after an exit too, so a dropped radio stream comes back.
  Process { id: player; onExited: playerRestart.restart() }
  Timer { id: playerRestart; interval: 2000; onTriggered: root.startPlayer() }

  FileView {
    id: stateFile
    path: root.statePath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.timer = Model.parse(text())
      root.tick()
    }
  }

  ShellIpc {
    target: root.ipcTarget

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function toggleTimer(): void { root.toggleTimer() }
    function toggleWithNoise(): void { root.toggleWithNoise() }
    function skip(): void { root.skip() }
    function reset(): void { root.reset() }
    function toggleLongNext(): void { root.toggleLongNext() }
  }

  TextMetrics {
    id: labelMetrics
    font.family: button.fontFamily
    font.pixelSize: button.fontSize
    text: "00:00"
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: Model.phaseIcon(root.timer.phase)
    labelText: root.labelShown ? root.timeText : ""
    slotSize: Style.bar.iconSlot + (root.labelShown ? labelMetrics.advanceWidth + Style.space(4) : 0)
    dimmed: root.paused
    onPressed: function(b) {
      if (b === Qt.RightButton) root.toggleTimer()
      else root.toggle()
    }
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
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onMoveRequested: function(dx, dy) { root.moveCursor(dx, dy) }
      onActivateRequested: root.runAction(root.cursorIndex)
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(14)

        // ---------- Hero: phase icon · phase/status · time left ----------
        Item {
          width: parent.width
          implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, heroTime.implicitHeight)

          PlainText {
            id: heroIcon
            text: Model.phaseIcon(root.timer.phase)
            font.pixelSize: Style.font.display
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
          }

          Column {
            id: heroLabels
            anchors.left: heroIcon.right
            anchors.leftMargin: Style.space(14)
            anchors.right: heroTime.left
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            PlainText {
              text: strings.t("phase." + root.timer.phase)
              font.pixelSize: Style.font.title
              font.bold: true
              elide: Text.ElideRight
              width: parent.width
            }

            PlainText {
              text: strings.t(root.timer.running ? "status.running" : (root.paused ? "status.paused" : "status.ready")).toUpperCase()
              color: Qt.darker(root.bar.foreground, 1.4)
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
              elide: Text.ElideRight
              width: parent.width
            }
          }

          PlainText {
            id: heroTime
            text: root.timeText
            opacity: root.paused ? 0.45 : 1
            font.pixelSize: Style.font.displayLarge
            font.bold: true
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        // ---------- Progress through the phase ----------
        Rectangle {
          id: track
          width: parent.width
          height: Style.space(8)
          radius: height / 2
          color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.12)

          Rectangle {
            height: parent.height
            radius: parent.radius
            color: root.bar.foreground
            visible: Model.inProgress(root.timer)
            width: Math.max(parent.height, parent.width * Model.progress(root.timer, root.settings, root.now))

            Behavior on width { NumberAnimation { duration: Style.duration(250); easing.type: Easing.OutCubic } }
          }
        }

        PlainText {
          text: strings.t("session")
            .arg(Commons.I18n.formatNumber(Model.sessionNumber(root.timer, root.settings)))
            .arg(Commons.I18n.formatNumber(Model.sessionsPerCycle(root.settings)))
          opacity: 0.6
          font.pixelSize: Style.font.bodySmall
        }

        PanelSeparator { foreground: root.bar.foreground }

        Row {
          width: parent.width
          spacing: Style.space(6)

          ActionButton {
            index: 0
            iconText: root.timer.running ? Model.ICON_PAUSE : Model.ICON_PLAY
            text: strings.t(root.timer.running ? "action.pause" : "action.start")
            active: root.timer.running
          }
          ActionButton { index: 1; iconText: Model.ICON_SKIP; text: strings.t("action.skip") }
          ActionButton { index: 2; iconText: Model.ICON_RESET; text: strings.t("action.reset") }
          ActionButton {
            index: 3
            iconText: Model.ICON_LONG
            text: strings.t("action.longNext")
            tooltipText: strings.t("action.longNextTip")
            active: root.timer.longNext
          }
        }

        PanelSectionHeader {
          text: strings.t("sound.title")
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
        }

        Row {
          width: parent.width
          spacing: Style.space(6)

          ActionButton { index: 4; iconText: Model.ICON_OFF; text: strings.t("sound.off"); active: root.sound === "off" }
          ActionButton { index: 5; iconText: Model.ICON_RADIO; text: strings.t("sound.radio"); active: root.sound === "radio" }
          ActionButton { index: 6; iconText: Model.ICON_NOISE; text: strings.t("sound.noise"); active: root.sound === "noise" }
        }

        PanelSectionHeader {
          text: strings.t("duration.title")
          foreground: root.bar.foreground
          fontFamily: root.bar.fontFamily
        }

        Row {
          width: parent.width
          spacing: Style.space(6)

          DurationStepper { phase: "focus"; index: 7 }
          DurationStepper { phase: "shortBreak"; index: 9 }
          DurationStepper { phase: "longBreak"; index: 11 }
        }
      }
    }
  }

  component PlainText: Text {
    textFormat: Text.PlainText
    color: root.bar.foreground
    font.family: root.bar.fontFamily
  }

  // A duration with its minus and plus buttons, which take cursor indexes
  // index and index + 1.
  component DurationStepper: Column {
    id: stepper
    required property string phase
    required property int index

    width: (parent.width - parent.spacing * 2) / 3
    spacing: Style.space(4)

    PlainText {
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      text: strings.t("phase." + stepper.phase)
      opacity: 0.6
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }

    Item {
      width: parent.width
      implicitHeight: minus.implicitHeight

      ActionButton {
        id: minus
        index: stepper.index
        width: implicitHeight
        anchors.left: parent.left
        iconText: Model.ICON_MINUS
      }

      PlainText {
        anchors.centerIn: parent
        text: Commons.I18n.formatNumber(Model.durationMs(stepper.phase, root.settings) / 60000)
        font.pixelSize: Style.font.body
        font.bold: true
      }

      ActionButton {
        index: stepper.index + 1
        width: implicitHeight
        anchors.right: parent.right
        iconText: Model.ICON_PLUS
      }
    }
  }

  component ActionButton: Button {
    required property int index

    // Rows share their width evenly.
    width: (parent.width - parent.spacing * (parent.children.length - 1)) / parent.children.length
    iconSize: Style.font.title
    fontSize: Style.font.bodySmall
    foreground: root.bar.foreground
    fontFamily: root.bar.fontFamily
    verticalPadding: Style.spacing.controlPaddingY + Style.space(2)
    bordered: true
    hasCursor: root.cursorIndex === index
    onClicked: root.runAction(index)
    onHovered: function(h) { if (h) root.cursorIndex = index }
  }
}
