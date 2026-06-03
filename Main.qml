// Main.qml — singleton-ish state for the price-feeds plugin.
//
// Holds the cached prices, the fetch process, the auto-refresh timer, and a
// few exposed helpers (formatPrice, formatChange, getPrice) that BarWidget,
// Panel, and Settings all read from.
//
// CoinGecko's /simple/price returns:
//   { "<coin_id>": { "<fiat>": <price>, "<fiat>_24h_change": <pct> }, ... }
//
// We request `include_24hr_change=true` to get the delta. Sparkline for the
// panel is fetched on demand from /coins/markets, not here.

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

Item {
  id: root

  // ── public state ──────────────────────────────────────────────────────────
  property var cfg: pluginApi?.pluginSettings || ({})
  property var defaults: pluginApi?.manifest?.metadata?.defaultSettings || ({})

  // Whether anything (BarWidget or Panel) is currently visible. The bar
  // widget toggles `barVisible`; the panel toggles `panelVisible`. The
  // auto-refresh timer only runs when at least one consumer is visible.
  property bool barVisible: false
  property bool panelVisible: false
  readonly property bool consumersVisible: barVisible || panelVisible

  // cachedPrices is keyed by CoinGecko coin id:
  //   { "bitcoin": { "price": 106420.13, "change24h": 2.34, "symbol": "BTC" } }
  property var cachedPrices: ({})
  property real lastFetch: 0
  property real lastFetchAttempt: 0
  property int retryDelaySeconds: 10
  property bool loaded: false
  property bool loading: false

  property var pluginApi: null

  // ── derived config ────────────────────────────────────────────────────────
  readonly property var coins: cfg.coins && cfg.coins.length > 0
    ? cfg.coins
    : (defaults.coins || ["bitcoin"])
  readonly property string fiat: (cfg.fiat || defaults.fiat || "usd").toLowerCase()
  readonly property int refreshIntervalSeconds:
    parseInt(cfg.refreshIntervalSeconds ?? defaults.refreshIntervalSeconds ?? 60)

  // ── signals ───────────────────────────────────────────────────────────────
  signal pricesUpdated

  // ── helpers ───────────────────────────────────────────────────────────────

  // Map common coin ids to ticker symbols. We don't ship the whole CoinGecko
  // coin list; for anything not in this table we fall back to the coin id
  // uppercased ("solana" → "SOLANA"), which is ugly but works. Users can
  // PR additions; this list covers the obvious ones.
  readonly property var symbolOverrides: ({
    "bitcoin": "BTC",
    "ethereum": "ETH",
    "zcash": "ZEC",
    "solana": "SOL",
    "cardano": "ADA",
    "polkadot": "DOT",
    "ripple": "XRP",
    "dogecoin": "DOGE",
    "shiba-inu": "SHIB",
    "litecoin": "LTC",
    "chainlink": "LINK",
    "uniswap": "UNI",
    "avalanche-2": "AVAX",
    "polygon-ecosystem-token": "POL",
    "cosmos": "ATOM",
    "monero": "XMR",
    "tron": "TRX",
    "stellar": "XLM",
    "the-open-network": "TON",
    "near": "NEAR",
    "aptos": "APT",
    "sui": "SUI",
    "render-token": "RNDR",
    "filecoin": "FIL",
    "hedera-hashgraph": "HBAR",
    "internet-computer": "ICP",
    "arbitrum": "ARB",
    "optimism": "OP",
    "pepe": "PEPE",
    "bonk": "BONK",
    "wif": "WIF",
    "tether": "USDT",
    "usd-coin": "USDC",
    "binancecoin": "BNB"
  })

  function symbolFor(coinId) {
    if (symbolOverrides.hasOwnProperty(coinId))
      return symbolOverrides[coinId]
    // Last-ditch fallback: chop common suffixes, uppercase.
    var s = coinId.replace(/-token$/, "")
                  .replace(/-ecosystem-token$/, "")
                  .replace(/-2$/, "")
                  .replace(/-/g, " ")
                  .toUpperCase()
    return s
  }

  // Compact currency formatting. Crypto prices span 7 orders of magnitude
  // (PEPE is ~$0.00001, BTC is ~$100k) so the format has to adapt.
  function formatPrice(value) {
    if (value === null || value === undefined || isNaN(value))
      return "--"
    var v = Number(value)
    var symbol = fiatSymbol()
    if (v >= 1000) {
      return symbol + v.toLocaleString("en-US", { maximumFractionDigits: 0 })
    }
    if (v >= 1) {
      return symbol + v.toLocaleString("en-US", { maximumFractionDigits: 2 })
    }
    if (v >= 0.01) {
      return symbol + v.toFixed(4)
    }
    if (v >= 0.0001) {
      return symbol + v.toFixed(6)
    }
    if (v > 0) {
      // Sub-millisatoshi shitcoins: use scientific-ish 8 dp.
      return symbol + v.toFixed(8)
    }
    return symbol + "0"
  }

  function fiatSymbol() {
    switch (fiat) {
      case "usd": return "$"
      case "eur": return "€"
      case "gbp": return "£"
      case "jpy": return "¥"
      case "btc": return "₿"
      case "sats": return ""
      default: return ""
    }
  }

  function formatChange(pct) {
    if (pct === null || pct === undefined || isNaN(pct))
      return ""
    var arrow = pct >= 0 ? "▲" : "▼"
    var abs = Math.abs(pct)
    var precision = abs >= 10 ? 1 : 2
    return arrow + abs.toFixed(precision) + "%"
  }

  function getPrice(coinId) {
    if (!cachedPrices || !cachedPrices.hasOwnProperty(coinId))
      return null
    return cachedPrices[coinId]
  }

  // ── fetch ─────────────────────────────────────────────────────────────────

  // Build the curl URL from the current coin list + fiat.
  function buildUrl() {
    var ids = coins.join(",")
    var vs = (fiat === "sats") ? "btc" : fiat
    var url = "https://api.coingecko.com/api/v3/simple/price"
            + "?ids=" + encodeURIComponent(ids)
            + "&vs_currencies=" + encodeURIComponent(vs)
            + "&include_24hr_change=true"
    return url
  }

  function buildHeaders() {
    if (cfg.apiKey && cfg.apiKey.length > 0) {
      // CoinGecko Demo / Pro plans accept the key via this header.
      return ["-H", "x-cg-demo-api-key: " + cfg.apiKey]
    }
    return []
  }

  function fetchPrices(forceRetry) {
    var now = Date.now()
    var refreshMs = refreshIntervalSeconds * 1000
    var retryMs = retryDelaySeconds * 1000

    if (loading)
      return
    if (loaded && (now - lastFetch) < refreshMs)
      return
    if (!forceRetry && !loaded && lastFetchAttempt > 0
        && (now - lastFetchAttempt) < retryMs)
      return
    if (!coins || coins.length === 0)
      return

    loading = true
    lastFetchAttempt = now

    var headers = buildHeaders()
    var cmd = ["curl", "-sf",
               "--connect-timeout", "5",
               "--max-time", "10",
               "-L",
               "-H", "accept: application/json"]
    for (var i = 0; i < headers.length; i++)
      cmd.push(headers[i])
    cmd.push(buildUrl())

    apiProcess.command = cmd
    apiProcess.running = true
    Logger.i("PriceFeeds", "Fetching prices for", coins.length, "coins in", fiat.toUpperCase())
  }

  Component.onCompleted: fetchPrices()

  // Re-fetch whenever the coin list or fiat changes (drop the cache so the
  // user sees fresh data immediately rather than after the next 60s tick).
  onCoinsChanged: {
    loaded = false
    cachedPrices = ({})
    fetchPrices(true)
  }
  onFiatChanged: {
    loaded = false
    cachedPrices = ({})
    fetchPrices(true)
  }

  Process {
    id: apiProcess
    running: false
    stdout: StdioCollector {}

    onExited: exitCode => {
      loading = false
      if (exitCode !== 0) {
        Logger.e("PriceFeeds", "curl exit", exitCode)
        return
      }
      try {
        var response = JSON.parse(stdout.text)
        var newCache = {}
        var vsKey = (fiat === "sats") ? "btc" : fiat
        for (var coinId in response) {
          var entry = response[coinId]
          if (!entry || entry[vsKey] === undefined)
            continue
          var price = entry[vsKey]
          if (fiat === "sats") {
            // BTC price → satoshis (8 decimals).
            price = price * 1e8
          }
          var change = entry[vsKey + "_24h_change"]
          newCache[coinId] = {
            "price": price,
            "change24h": (change === undefined || change === null) ? null : change,
            "symbol": symbolFor(coinId)
          }
        }
        cachedPrices = newCache
        loaded = true
        lastFetch = Date.now()
        Logger.i("PriceFeeds", "Loaded", Object.keys(cachedPrices).length, "prices")
        pricesUpdated()
      } catch (e) {
        Logger.e("PriceFeeds", "Parse failed:", e)
      }
    }
  }

  // Auto-refresh ticker. Only runs while a consumer is visible — this is the
  // "pause refresh when bar isn't visible" semantic from the requirements.
  Timer {
    id: refreshTimer
    interval: refreshIntervalSeconds * 1000
    repeat: true
    running: refreshIntervalSeconds > 0 && consumersVisible
    onTriggered: fetchPrices()
  }

  // When consumers become visible after a long absence, fetch immediately
  // rather than waiting up to `refreshIntervalSeconds` for the timer.
  onConsumersVisibleChanged: {
    if (consumersVisible) {
      var now = Date.now()
      if (!loaded || (now - lastFetch) >= (refreshIntervalSeconds * 1000)) {
        fetchPrices(true)
      }
    }
  }

  // ── IPC ───────────────────────────────────────────────────────────────────
  IpcHandler {
    target: "plugin:price-feeds"

    function togglePanel() {
      pluginApi.withCurrentScreen(screen => {
        pluginApi.togglePanel(screen)
      })
    }

    function refresh() {
      root.fetchPrices(true)
    }
  }
}
