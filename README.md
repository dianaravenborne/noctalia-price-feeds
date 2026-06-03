# noctalia-price-feeds

A scrolling stock-ticker style crypto price feed for the [Noctalia](https://github.com/noctalia-dev/noctalia-shell) top bar, with a click-to-open watchlist panel. Backed by CoinGecko's public API.

```
BTC $106,420 ▲2.3%    ETH $3,840 ▼0.8%    ZEC $32.10 ▲5.1%    ...
```

## Features

- **Continuous horizontal scroll** in the top bar — Bloomberg/CNBC style.
  Configurable speed (px/s) and max width.
- **Per-coin Δ24h** with green/red colorization (toggleable).
- **Click → dropdown panel** with full prices, 7-day sparklines, and direct
  click-through to each coin's CoinGecko page.
- **Watchlist editor in Settings** — add any CoinGecko coin id, reorder,
  remove. Default list: `bitcoin, ethereum, zcash`.
- **Pause-on-hide.** Refresh stops when the bar is not visible (fullscreen
  app, hidden workspace, etc.), so we don't burn through CoinGecko's free
  rate limit while you're not looking.
- **Optional API key.** Paste a CoinGecko Demo or Pro key in Settings if
  you've got one; otherwise the free tier works fine for a handful of
  coins on a 60s refresh.
- **Fiat support:** USD, EUR, GBP, JPY, BTC, sats.

## Installation

### Plain Noctalia (any distro)

Drop the plugin directory into Noctalia's plugin path:

```sh
git clone https://github.com/dianaravenborne/noctalia-price-feeds.git \
  ~/.config/noctalia-shell/plugins/price-feeds
```

Then in Noctalia's UI: open **Settings → Plugins**, enable **Price Feeds**,
add the bar widget to your bar layout.

### NixOS / Home Manager (flake)

This repo exposes a flake output `packages.<system>.default` that places the
plugin under `$out/share/noctalia-plugins/price-feeds/`. Wire it into your
home-manager noctalia config:

```nix
# flake.nix
{
  inputs.noctalia-price-feeds.url = "github:dianaravenborne/noctalia-price-feeds";
  # ...
}
```

```nix
# home.nix or wherever you configure noctalia
{ pkgs, inputs, ... }: {
  xdg.configFile."noctalia-shell/plugins/price-feeds".source =
    "${inputs.noctalia-price-feeds.packages.${pkgs.system}.default}/share/noctalia-plugins/price-feeds";
}
```

After a `home-manager switch`, enable the plugin in Noctalia's UI as above.

## Settings

| Setting               | Default                       | Notes                                                                 |
|-----------------------|-------------------------------|-----------------------------------------------------------------------|
| Watchlist             | `bitcoin, ethereum, zcash`    | CoinGecko coin ids — the slug in the coin's coingecko.com URL.        |
| Display currency      | USD                           | USD, EUR, GBP, JPY, BTC, sats                                         |
| Refresh interval      | 60 s                          | Pauses when bar is hidden.                                            |
| Ticker speed          | 40 px/s                       | Higher = faster scroll.                                               |
| Ticker max width      | 420 px                        | Capsule width in the bar.                                             |
| Show 24h change %     | on                            | Toggle the Δ24h suffix on ticker entries.                             |
| Colorize gains/losses | on                            | Greens/reds the change %.                                             |
| API key               | (empty = free tier)           | Paste a CoinGecko Demo / Pro key for higher rate limits.              |

## Finding coin ids

Open any coin's page on coingecko.com — the URL slug is the id:

- `https://www.coingecko.com/en/coins/bitcoin` → `bitcoin`
- `https://www.coingecko.com/en/coins/zcash` → `zcash`
- `https://www.coingecko.com/en/coins/render-token` → `render-token`

Or use the search box on CoinGecko's homepage; the result URL gives you the id.

## Display symbols

A small built-in map handles the obvious tickers (BTC, ETH, ZEC, SOL, …).
For coins outside that list, the plugin uppercases the id as a fallback
(`my-cool-coin` → `MY COOL COIN`). PRs adding to the `symbolOverrides` map
in `Main.qml` welcome.

## Rate limits

CoinGecko's free tier allows ~30 requests/minute. This plugin makes:

- 1 request per refresh cycle (default: every 60 s, one batched call for all coins)
- 1 sparkline request whenever the panel is opened (batched across all coins)

So under default settings you're well under the limit even with a fat
watchlist. If you bump the refresh down to 30 s and add a watchlist of 30+
coins, consider getting a free CoinGecko Demo API key.

## Behavior notes

- Prices update in place — the ticker doesn't "jump" when a refresh lands;
  it keeps scrolling and the next loop shows fresh numbers.
- Sparkline data is fetched on panel open and cached until the panel closes.
- The `bar-not-visible → pause refresh` semantic works via Noctalia's
  visibility propagation; the timer reactivates and fires an immediate fetch
  when the bar comes back.
- IPC handler: `qs ipc call plugin:price-feeds refresh` forces a refresh
  from a script; `qs ipc call plugin:price-feeds togglePanel` opens/closes
  the watchlist.

## License

MIT — see `LICENSE`.

## Not affiliated with CoinGecko, Noctalia, or any cryptocurrency project.

Built for personal use; published in the hope it's useful to someone else.
Bug reports and PRs welcome.
