# LEDSpicer™ MAME CoinOp

A MAME Lua plugin that reports the real coin-op state of the running game (credits issued and consumed) to [LEDSpicer™](https://github.com/meduzapat/LEDSpicer), so your cabinet's coin and start lights follow the game instead of guessing from button presses.

> **Status:** design phase. Nothing usable yet.

## Why

LEDSpicer's `Credits` and `Actions` inputs infer coin and start activity from physical input, so they can't tell what the game actually did with it. MAME's own outputs expose coin-op state for only a handful of drivers.

This plugin reads that state straight from the game's memory, using per-ROM data produced by the [LEDSpicer-Tools](https://github.com/meduzapat/LEDSpicer-Tools) detection tool.

## How it works

1. When a game starts, the plugin loads that ROM's data.
2. When LEDSpicer connects, it sends a header describing the game (coin slots, start inputs, price), followed by the current credit count.
3. While the game runs, it reports coins, credits and starts as they happen.

The messages are specified in [PROTOCOL.md](PROTOCOL.md).

On the LEDSpicer side, the **MAME coin-op input** turns these into lights.

## Requirements

- MAME with Lua plugin support (minimum version TBD)
- LEDSpicer™ with the MAME coin-op input (TBD)

## Installation

TBD.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
