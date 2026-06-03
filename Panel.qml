// Panel.qml — watchlist dropdown.
//
// Opens when the user clicks the BarWidget. Shows:
//   • One row per coin in cfg.coins, with symbol, name, price, and Δ24h
//   • Optional 7-day sparkline (fetched on demand from /coins/markets)
//   • Click a row → open coingecko.com/en/coins/<id> in default browser
//   • A "Refresh" button
//   • A "Last updated …" line
//
// Add/remove of coins happens in Settings.qml, not here. (Inline edit on the
// panel is doable but adds clutter; settings is the right home.)

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Services.UI
import qs.Widgets

Item {
  id: root

  readonly property bool allowAttach: true
  property var pluginApi: null
  readonly property var geometryPlaceholder: panelContainer
  property real contentPreferredHeight: Math.min(480, 80 + coinList.count * 56) * Style.uiScaleRatio
  property real contentPreferredWidth: 380 * Style.uiScaleRatio

  property var cfg: pluginApi?.pluginSettings || ({})
  property var defaults: pluginApi?.manifest?.metadata?.defaultSettings || ({})
  readonly property var main: pluginApi?.mainInstance
  readonly property bool loaded: main?.loaded || false
  readonly property bool loading: main?.loading || false

  // Sparkline data:  { "<coinId>": [n,n,n,...] }
  property var sparklines: ({})

  anchors.fill: parent

  // ── visibility plumbing ──────────────────────────────────────────────────
  function publishVisibility() {
    if (main) main.panelVisible = visible
  }
  Component.onCompleted: {
    publishVisibility()
    rebuildModel()
    if (main) main.fetchPrices(true)
    fetchSparklines()
  }
  Component.onDestruction: { if (main) main.panelVisible = false }
  onVisibleChanged: publishVisibility()

  // ── derived: coin model for the list ─────────────────────────────────────
  ListModel {
    id: coinList
  }

  function rebuildModel() {
    coinList.clear()
    if (!main) return
    var coins = main.coins || []
    for (var i = 0; i < coins.length; i++) {
      var id = coins[i]
      var p = main.getPrice(id)
      coinList.append({
        "coinId": id,
        "symbol": p ? p.symbol : main.symbolFor(id),
        "price": p ? p.price : 0,
        "change24h": p && p.change24h !== null ? p.change24h : 999, // sentinel
        "hasData": !!p
      })
    }
  }

  Connections {
    target: main
    function onPricesUpdated() { rebuildModel() }
  }
  onMainChanged: rebuildModel()

  // ── sparkline fetch (single batched call, /coins/markets) ────────────────
  Process {
    id: sparklineProcess
    running: false
    stdout: StdioCollector {}

    onExited: exitCode => {
      if (exitCode !== 0) return
      try {
        var arr = JSON.parse(stdout.text)
        var map = {}
        for (var i = 0; i < arr.length; i++) {
          var e = arr[i]
          if (e && e.id && e.sparkline_in_7d && e.sparkline_in_7d.price) {
            map[e.id] = e.sparkline_in_7d.price
          }
        }
        sparklines = map
      } catch (e) {
        // silent — sparkline is optional decoration
      }
    }
  }

  function fetchSparklines() {
    if (!main || !main.coins || main.coins.length === 0) return
    var fiat = main.fiat === "sats" ? "btc" : main.fiat
    var ids = main.coins.join(",")
    var url = "https://api.coingecko.com/api/v3/coins/markets"
            + "?vs_currency=" + encodeURIComponent(fiat)
            + "&ids=" + encodeURIComponent(ids)
            + "&sparkline=true&price_change_percentage=24h"
    var cmd = ["curl", "-sf",
               "--connect-timeout", "5",
               "--max-time", "10",
               "-L",
               "-H", "accept: application/json"]
    if (cfg.apiKey && cfg.apiKey.length > 0) {
      cmd.push("-H"); cmd.push("x-cg-demo-api-key: " + cfg.apiKey)
    }
    cmd.push(url)
    sparklineProcess.command = cmd
    sparklineProcess.running = true
  }

  // ── panel chrome ─────────────────────────────────────────────────────────
  Rectangle {
    id: panelContainer
    anchors.fill: parent
    color: Color.mSurface
    radius: Style.iRadiusM
    border.color: Color.mOutline
    border.width: Style.borderS

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: Style.marginL
      spacing: Style.marginM

      // Header
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.marginS

        NText {
          Layout.fillWidth: true
          text: "Price Feeds"
          pointSize: Style.fontSizeL
          font.weight: Font.Bold
          color: Color.mOnSurface
        }
        NIconButton {
          icon: "refresh"
          tooltipText: "Refresh"
          baseSize: Style.baseWidgetSize * 0.7
          onClicked: { if (main) main.fetchPrices(true); fetchSparklines() }
        }
      }

      NDivider {
        Layout.fillWidth: true
      }

      // Coin rows
      ListView {
        id: rowList
        Layout.fillWidth: true
        Layout.fillHeight: true
        model: coinList
        spacing: Style.marginXS
        clip: true

        delegate: Rectangle {
          width: rowList.width
          height: 52 * Style.uiScaleRatio
          radius: Style.iRadiusS
          color: rowMouse.containsMouse ? Color.mHover : "transparent"

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.marginM
            anchors.rightMargin: Style.marginM
            spacing: Style.marginM

            // Symbol + name
            ColumnLayout {
              Layout.preferredWidth: 90 * Style.uiScaleRatio
              spacing: 0
              NText {
                text: model.symbol
                font.weight: Font.Bold
                pointSize: Style.fontSizeM
                color: Color.mOnSurface
              }
              NText {
                text: model.coinId
                pointSize: Style.fontSizeXS
                color: Color.mOnSurfaceVariant
                elide: Text.ElideRight
                Layout.fillWidth: true
              }
            }

            // Sparkline canvas (decorative; only renders if data present)
            Item {
              Layout.fillWidth: true
              Layout.preferredHeight: 28
              visible: sparklines && sparklines.hasOwnProperty(model.coinId)
                && sparklines[model.coinId].length > 1

              Canvas {
                id: sparkCanvas
                anchors.fill: parent
                onPaint: {
                  var ctx = getContext("2d")
                  ctx.reset()
                  if (!sparklines || !sparklines.hasOwnProperty(model.coinId)) return
                  var pts = sparklines[model.coinId]
                  if (!pts || pts.length < 2) return
                  var min = pts[0], max = pts[0]
                  for (var i = 0; i < pts.length; i++) {
                    if (pts[i] < min) min = pts[i]
                    if (pts[i] > max) max = pts[i]
                  }
                  var range = Math.max(1e-9, max - min)
                  ctx.beginPath()
                  for (var j = 0; j < pts.length; j++) {
                    var x = (j / (pts.length - 1)) * width
                    var y = height - ((pts[j] - min) / range) * height
                    if (j === 0) ctx.moveTo(x, y)
                    else ctx.lineTo(x, y)
                  }
                  ctx.strokeStyle = model.change24h >= 0
                    ? Color.mPrimary
                    : "#e57373"
                  ctx.lineWidth = 1.5
                  ctx.stroke()
                }
                Connections {
                  target: root
                  function onSparklinesChanged() { sparkCanvas.requestPaint() }
                }
              }
            }

            // Price + Δ24h
            ColumnLayout {
              Layout.preferredWidth: 110 * Style.uiScaleRatio
              spacing: 0
              NText {
                Layout.alignment: Qt.AlignRight
                text: model.hasData ? main.formatPrice(model.price) : "--"
                pointSize: Style.fontSizeM
                font.weight: Font.Medium
                color: Color.mOnSurface
                horizontalAlignment: Text.AlignRight
                Layout.fillWidth: true
              }
              NText {
                Layout.alignment: Qt.AlignRight
                text: model.hasData && model.change24h !== 999
                  ? main.formatChange(model.change24h)
                  : ""
                pointSize: Style.fontSizeXS
                font.weight: Font.Medium
                horizontalAlignment: Text.AlignRight
                Layout.fillWidth: true
                color: model.change24h === 999
                  ? Color.mOnSurfaceVariant
                  : (model.change24h >= 0 ? Color.mPrimary : "#e57373")
              }
            }
          }

          MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              Quickshell.execDetached([
                "xdg-open",
                "https://www.coingecko.com/en/coins/" + model.coinId
              ])
            }
          }
        }
      }

      NDivider {
        Layout.fillWidth: true
      }

      // Footer: last updated + edit-coins hint
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.marginS

        NText {
          Layout.fillWidth: true
          text: {
            if (loading) return "Refreshing…"
            if (!loaded) return "No data"
            var ago = Math.round((Date.now() - (main?.lastFetch || 0)) / 1000)
            return "Updated " + ago + "s ago"
          }
          pointSize: Style.fontSizeXS
          color: Color.mOnSurfaceVariant
        }
        NText {
          text: "Edit coins in Settings"
          pointSize: Style.fontSizeXS
          color: Color.mOnSurfaceVariant
        }
      }
    }
  }
}
