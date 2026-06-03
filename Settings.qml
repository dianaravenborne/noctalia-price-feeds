// Settings.qml — add/remove coins, pick fiat, tune ticker.
//
// The settings page is the only place the watchlist is edited. The user can:
//   • Type a CoinGecko coin id ("bitcoin", "ethereum", "zcash") and add it.
//     Validation is loose: we accept any non-empty lowercase string; the
//     next price fetch is the real validator. (We could /search-validate on
//     add, but that's an extra request and the failure mode is just "row
//     shows --" which is fine.)
//   • Remove any coin via an X button next to it.
//   • Pick the fiat (USD / EUR / GBP / JPY / BTC / sats).
//   • Set refresh interval (30/60/120/300 seconds).
//   • Ticker speed (px/s), ticker max width, show Δ24h toggle.
//   • Optional CoinGecko Demo API key (paid users; otherwise blank).

import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Widgets

ColumnLayout {
  id: root

  property var pluginApi: null
  property var cfg: pluginApi?.pluginSettings || ({})
  property var defaults: pluginApi?.manifest?.metadata?.defaultSettings || ({})

  // Mutable working copies of every setting. Persisted on saveSettings().
  property var workingCoins: cfg.coins ? cfg.coins.slice() : (defaults.coins || []).slice()
  property string workingFiat: cfg.fiat || defaults.fiat || "usd"
  property string workingRefresh: String(cfg.refreshIntervalSeconds ?? defaults.refreshIntervalSeconds ?? 60)
  property string workingSpeed: String(cfg.tickerSpeedPxPerSec ?? defaults.tickerSpeedPxPerSec ?? 40)
  property string workingMaxWidth: String(cfg.tickerMaxWidthPx ?? defaults.tickerMaxWidthPx ?? 420)
  property bool workingShowChange: cfg.showChange ?? defaults.showChange ?? true
  property bool workingColorize: cfg.colorizeChange ?? defaults.colorizeChange ?? true
  property string workingApiKey: cfg.apiKey || defaults.apiKey || ""

  // ── option models ───────────────────────────────────────────────────────
  property var fiatModel: [
    { "key": "usd",  "name": "US Dollar (USD)" },
    { "key": "eur",  "name": "Euro (EUR)" },
    { "key": "gbp",  "name": "British Pound (GBP)" },
    { "key": "jpy",  "name": "Japanese Yen (JPY)" },
    { "key": "btc",  "name": "Bitcoin (BTC)" },
    { "key": "sats", "name": "Bitcoin satoshis (sats)" }
  ]

  property var refreshModel: [
    { "key": "30",  "name": "30 seconds" },
    { "key": "60",  "name": "1 minute" },
    { "key": "120", "name": "2 minutes" },
    { "key": "300", "name": "5 minutes" },
    { "key": "900", "name": "15 minutes" }
  ]

  spacing: Style.marginL

  // ── helpers ─────────────────────────────────────────────────────────────
  function addCoin(id) {
    var clean = (id || "").trim().toLowerCase()
    if (clean.length === 0) return
    if (workingCoins.indexOf(clean) !== -1) return
    workingCoins = workingCoins.concat([clean])
  }
  function removeCoin(id) {
    var out = []
    for (var i = 0; i < workingCoins.length; i++) {
      if (workingCoins[i] !== id) out.push(workingCoins[i])
    }
    workingCoins = out
  }
  function moveCoin(id, delta) {
    var idx = workingCoins.indexOf(id)
    if (idx < 0) return
    var nidx = idx + delta
    if (nidx < 0 || nidx >= workingCoins.length) return
    var arr = workingCoins.slice()
    var tmp = arr[idx]
    arr[idx] = arr[nidx]
    arr[nidx] = tmp
    workingCoins = arr
  }

  function saveSettings() {
    if (!pluginApi) return
    pluginApi.pluginSettings.coins = workingCoins
    pluginApi.pluginSettings.fiat = workingFiat
    pluginApi.pluginSettings.refreshIntervalSeconds = parseInt(workingRefresh) || 60
    pluginApi.pluginSettings.tickerSpeedPxPerSec = parseInt(workingSpeed) || 40
    pluginApi.pluginSettings.tickerMaxWidthPx = parseInt(workingMaxWidth) || 420
    pluginApi.pluginSettings.showChange = workingShowChange
    pluginApi.pluginSettings.colorizeChange = workingColorize
    pluginApi.pluginSettings.apiKey = workingApiKey
    pluginApi.saveSettings()
  }

  // ── Watchlist editor ────────────────────────────────────────────────────
  ColumnLayout {
    Layout.fillWidth: true
    spacing: Style.marginS

    NLabel {
      Layout.bottomMargin: Style.marginS
      Layout.fillWidth: true
      label: "Watchlist"
      description: "CoinGecko coin ids (look up at coingecko.com — the slug in the URL)."
    }

    // Existing coins, in display order, each with a remove button.
    Repeater {
      model: workingCoins.length

      delegate: RowLayout {
        Layout.fillWidth: true
        spacing: Style.marginS
        readonly property string coinId: workingCoins[index]

        NIconButton {
          icon: "chevron-up"
          tooltipText: "Move up"
          baseSize: Style.baseWidgetSize * 0.5
          enabled: index > 0
          onClicked: moveCoin(coinId, -1)
        }
        NIconButton {
          icon: "chevron-down"
          tooltipText: "Move down"
          baseSize: Style.baseWidgetSize * 0.5
          enabled: index < workingCoins.length - 1
          onClicked: moveCoin(coinId, +1)
        }
        NText {
          Layout.fillWidth: true
          text: coinId
          color: Color.mOnSurface
          font.weight: Font.Medium
        }
        NIconButton {
          icon: "x"
          tooltipText: "Remove"
          baseSize: Style.baseWidgetSize * 0.5
          onClicked: removeCoin(coinId)
        }
      }
    }

    // "Add coin" row.
    RowLayout {
      Layout.fillWidth: true
      Layout.topMargin: Style.marginS
      spacing: Style.marginS

      NTextInput {
        id: addInput
        Layout.fillWidth: true
        placeholderText: "Add coin id (e.g. solana, dogecoin)"
        onAccepted: { addCoin(text); text = "" }
      }
      NIconButton {
        icon: "plus"
        tooltipText: "Add"
        baseSize: Style.baseWidgetSize * 0.6
        onClicked: { addCoin(addInput.text); addInput.text = "" }
      }
    }
  }

  NDivider {
    Layout.fillWidth: true
    Layout.topMargin: Style.marginM
    Layout.bottomMargin: Style.marginM
  }

  // ── Currency + refresh ──────────────────────────────────────────────────
  ColumnLayout {
    Layout.fillWidth: true
    spacing: Style.marginS

    NLabel {
      Layout.bottomMargin: Style.marginS
      Layout.fillWidth: true
      label: "Currency & refresh"
    }

    NComboBox {
      Layout.fillWidth: true
      currentKey: workingFiat
      label: "Display currency"
      description: "All prices shown in this currency."
      minimumWidth: 240
      model: fiatModel
      onSelected: key => { workingFiat = key }
    }

    NComboBox {
      Layout.fillWidth: true
      currentKey: workingRefresh
      label: "Refresh interval"
      description: "Refresh pauses automatically when the bar isn't visible."
      minimumWidth: 240
      model: refreshModel
      onSelected: key => { workingRefresh = key }
    }
  }

  NDivider {
    Layout.fillWidth: true
    Layout.topMargin: Style.marginM
    Layout.bottomMargin: Style.marginM
  }

  // ── Ticker appearance ───────────────────────────────────────────────────
  ColumnLayout {
    Layout.fillWidth: true
    spacing: Style.marginS

    NLabel {
      Layout.bottomMargin: Style.marginS
      Layout.fillWidth: true
      label: "Ticker"
    }

    RowLayout {
      Layout.fillWidth: true
      spacing: Style.marginM

      NLabel { label: "Speed (px/s)"; Layout.preferredWidth: 140 }
      NTextInput {
        Layout.fillWidth: true
        text: workingSpeed
        onTextChanged: workingSpeed = text
      }
    }

    RowLayout {
      Layout.fillWidth: true
      spacing: Style.marginM

      NLabel { label: "Max width (px)"; Layout.preferredWidth: 140 }
      NTextInput {
        Layout.fillWidth: true
        text: workingMaxWidth
        onTextChanged: workingMaxWidth = text
      }
    }

    RowLayout {
      Layout.fillWidth: true
      NCheckbox {
        text: "Show 24h change %"
        checked: workingShowChange
        onCheckedChanged: workingShowChange = checked
      }
    }

    RowLayout {
      Layout.fillWidth: true
      NCheckbox {
        text: "Colorize gains/losses"
        checked: workingColorize
        onCheckedChanged: workingColorize = checked
      }
    }
  }

  NDivider {
    Layout.fillWidth: true
    Layout.topMargin: Style.marginM
    Layout.bottomMargin: Style.marginM
  }

  // ── API key (optional) ──────────────────────────────────────────────────
  ColumnLayout {
    Layout.fillWidth: true
    spacing: Style.marginS

    NLabel {
      Layout.bottomMargin: Style.marginS
      Layout.fillWidth: true
      label: "CoinGecko API key (optional)"
      description: "Blank = free tier. Paste a Demo or Pro key for higher rate limits."
    }

    NTextInput {
      Layout.fillWidth: true
      placeholderText: "x-cg-demo-api-key value"
      text: workingApiKey
      onTextChanged: workingApiKey = text
    }
  }

  Item {
    Layout.fillHeight: true
  }
}
