# LEDSpicer™ MAME CoinOp

A MAME Lua plugin that reports the real coin-op state of the running game (credits issued and consumed) to [LEDSpicer™](https://github.com/meduzapat/LEDSpicer), so your cabinet's coin and start lights follow the game instead of guessing from button presses.

> **Status:** design phase. Nothing usable yet.

## Why

LEDSpicer's `Credits` and `Actions` inputs infer coin and start activity from physical input, so they can't tell what the game actually did with it. MAME's own outputs expose coin-op state for only a handful of drivers.

This plugin reads that state straight from the game's memory, using per-ROM data produced by the [LEDSpicer-Tools](https://github.com/meduzapat/LEDSpicer-Tools) detection tool.

## How it works

1. When a game starts, the plugin loads that ROM's data.
2. It connects to LEDSpicer and sends a rule set describing the game's coin-op behaviour (coin slots, start buttons, game type), followed by the current state.
3. While the game runs, it reports state changes as they happen.

On the LEDSpicer side, the **MAME coin-op input** turns these into lights.

## Requirements

- MAME with Lua plugin support (minimum version TBD)
- LEDSpicer™ with the MAME coin-op input (TBD)

## Installation

TBD.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
