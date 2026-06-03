// BarWidget.qml — scrolling stock-ticker for crypto prices.
//
// Renders a fixed-width capsule that horizontally scrolls a stream of
// "SYMBOL  PRICE  ▲CHANGE%" entries one after another. The ticker text is
// duplicated end-to-end so it appears continuous as it scrolls past the
// left edge.
//
// Click → opens the watchlist Panel.

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Services.UI
import qs.Widgets

Item {
  id: root

  // ── injected by Noctalia ─────────────────────────────────────────────────
  property var pluginApi: null
  property ShellScreen screen
  property string section: ""
  property int sectionWidgetIndex: -1
  property int sectionWidgetsCount: 0
  property string widgetId: ""

  // ── config / shared state ────────────────────────────────────────────────
  property var cfg: pluginApi?.pluginSettings || ({})
  property var defaults: pluginApi?.manifest?.metadata?.defaultSettings || ({})
  readonly property var main: pluginApi?.mainInstance
  readonly property bool loaded: main?.loaded || false
  readonly property bool loading: main?.loading || false

  readonly property string barPosition: Settings.getBarPositionForScreen(screen?.name)
  readonly property bool isVertical: barPosition === "left" || barPosition === "right"
  readonly property int capsuleHeight: Style.getCapsuleHeightForScreen(screen?.name)

  readonly property int tickerMaxWidthPx:
    parseInt(cfg.tickerMaxWidthPx ?? defaults.tickerMaxWidthPx ?? 420)
  readonly property real tickerSpeedPxPerSec:
    parseInt(cfg.tickerSpeedPxPerSec ?? defaults.tickerSpeedPxPerSec ?? 40)
  readonly property bool showChange:
    (cfg.showChange ?? defaults.showChange) !== false
  readonly property bool colorizeChange:
    (cfg.colorizeChange ?? defaults.colorizeChange) !== false

  // ── sizing ───────────────────────────────────────────────────────────────
  // In the vertical case we shrink to a single capsule + icon (the ticker
  // doesn't really fit a vertical bar; we render the icon and let the panel
  // be the consumer).
  readonly property real contentWidth: isVertical ? capsuleHeight : tickerMaxWidthPx
  readonly property real contentHeight: capsuleHeight

  implicitWidth: contentWidth
  implicitHeight: contentHeight

  // ── visibility plumbing ──────────────────────────────────────────────────
  // Tell Main whether we're visible. Main pauses its refresh timer when no
  // consumer is visible — saves API quota when the bar is hidden by niri or
  // a fullscreen app.
  function publishVisibility() {
    if (main)
      main.barVisible = visible
  }
  Component.onCompleted: publishVisibility()
  Component.onDestruction: { if (main) main.barVisible = false }
  onVisibleChanged: publishVisibility()

  // ── build the ticker text ────────────────────────────────────────────────
  // One unit = "BTC $106,420 ▲2.3%   " (trailing gap), concatenated for
  // every coin in cfg.coins, then duplicated end-to-end so the scrolling
  // animation appears seamless.
  readonly property string segmentText: {
    if (!main || !loaded) return loading ? "loading…" : "…"
    var coins = main.coins || []
    var parts = []
    for (var i = 0; i < coins.length; i++) {
      var c = coins[i]
      var p = main.getPrice(c)
      if (!p) continue
      var line = p.symbol + " " + main.formatPrice(p.price)
      if (showChange && p.change24h !== null) {
        line += "  " + main.formatChange(p.change24h)
      }
      parts.push(line)
    }
    if (parts.length === 0) return "…"
    return parts.join("    ") + "      "
  }

  // ── horizontal ticker capsule ────────────────────────────────────────────
  Rectangle {
    id: capsule
    anchors.fill: parent
    color: mouse.containsMouse ? Color.mHover : Style.capsuleColor
    radius: Style.radiusM
    border.color: Style.capsuleBorderColor
    border.width: Style.capsuleBorderWidth
    clip: true
    visible: !isVertical

    // We paint two copies of segmentText side-by-side and slide the
    // containing Row leftward. When the first copy has slid fully off,
    // we reset offset to 0 — the second copy is now exactly where the
    // first started, so the reset is invisible to the eye.
    Item {
      id: scrollArea
      anchors.fill: parent
      anchors.leftMargin: Style.marginS
      anchors.rightMargin: Style.marginS

      property real scrollOffset: 0
      readonly property real segmentWidth: textA.implicitWidth

      Row {
        spacing: 0
        x: -scrollArea.scrollOffset
        y: (scrollArea.height - textA.implicitHeight) / 2

        Text {
          id: textA
          color: Color.mOnSurface
          font.pixelSize: Style.fontSizeM
          font.weight: Font.Medium
          text: root.segmentText
        }
        Text {
          color: Color.mOnSurface
          font.pixelSize: Style.fontSizeM
          font.weight: Font.Medium
          text: root.segmentText
        }
      }
    }

    // Step the scroll offset at ~60 Hz. Using a Timer over QML's
    // NumberAnimation gives us cleaner wrap behavior when the
    // segmentWidth changes mid-animation (which happens on every
    // price refresh, since text widths shift).
    Timer {
      id: scrollTimer
      interval: 16     // ~60 Hz
      repeat: true
      running: root.visible && scrollArea.segmentWidth > 0
      onTriggered: {
        var step = root.tickerSpeedPxPerSec * (interval / 1000.0)
        var next = scrollArea.scrollOffset + step
        if (scrollArea.segmentWidth > 0 && next >= scrollArea.segmentWidth) {
          next -= scrollArea.segmentWidth
        }
        scrollArea.scrollOffset = next
      }
    }

    // Click target.
    MouseArea {
      id: mouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor

      onClicked: {
        if (pluginApi) pluginApi.openPanel(screen, this)
      }
      onEntered: {
        var tip = root.tooltipText
        if (tip && tip.length > 0)
          TooltipService.show(root, tip, BarService.getTooltipDirection())
      }
      onExited: TooltipService.hide()
    }
  }

  // ── vertical bar fallback: icon-only ─────────────────────────────────────
  Rectangle {
    anchors.fill: parent
    color: vMouse.containsMouse ? Color.mHover : Style.capsuleColor
    radius: Style.radiusM
    border.color: Style.capsuleBorderColor
    border.width: Style.capsuleBorderWidth
    visible: isVertical

    ColumnLayout {
      anchors.centerIn: parent
      spacing: 0

      NIcon {
        Layout.alignment: Qt.AlignHCenter
        icon: "trending-up"
        color: vMouse.containsMouse ? Color.mOnHover : Color.mOnSurface
      }
    }

    MouseArea {
      id: vMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: { if (pluginApi) pluginApi.openPanel(screen, this) }
      onEntered: {
        var tip = root.tooltipText
        if (tip && tip.length > 0)
          TooltipService.show(root, tip, BarService.getTooltipDirection())
      }
      onExited: TooltipService.hide()
    }
  }

  // ── tooltip ──────────────────────────────────────────────────────────────
  readonly property string tooltipText: {
    if (loading && !loaded) return "Loading prices…"
    if (!loaded) return "Could not load prices (check network)"
    if (!main) return ""
    return "Click to open watchlist"
  }
}
