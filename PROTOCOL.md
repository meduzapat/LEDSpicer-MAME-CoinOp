# LEDSpicer™ MAME CoinOp protocol

What the plugin reports to LEDSpicer™. The plugin reports facts about the running game; what the lights do
with them is decided by LEDSpicer's MAME coin-op input.

## Terms

These words mean exactly this everywhere (code, data, messages, documentation), whatever a game calls them.

| Term | Meaning |
|---|---|
| coin   | One pulse on a coin slot |
| credit | One unit of the game's credit counter |
| price  | Credits a player's start takes; 0 is free play |
| start  | A player's play begins |

## Connection

The plugin listens on TCP `127.0.0.1`, port 16163 by default (plugin settings), and LEDSpicer connects to it.
Messages are lines ended by `\n` (`\r\n` accepted from the client), words separated by spaces.

A key or fact never changes meaning; new behaviour gets a new name. Readers ignore keys and facts they do not
know, so additions work with old and new readers alike.

The plugin serves one client at a time. LEDSpicer sends `hi` right after connecting and `bye`
before closing (`READY PLAYER ONE` and `GAME OVER` are accepted as aliases); the plugin writes only between the two, then listens again. MAME has no way to see a closed connection,
and writing to one terminates it (SIGPIPE): a client that closes without `bye` (crash, kill) takes MAME down.

After `hi`, after every machine reset and when a DIP switch changes the header, the plugin sends the header. When the plugin reads the game's credit counter in memory, the current count follows
once the counter has held a valid value for 1 second; a credit count shown as on-screen text that stays blank that long
is sent as `credits 0`. After that it sends facts as they happen. When MAME
exits the connection closes.

## Header

One line with important fixed information for this boot. Entries that do not apply or are not known are left out.

```
rom pacman begin=START1:1,START2:2 coin=COIN1:0,COIN2:0 price=1,2
```

| Entry | Source | Meaning |
|---|---|---|
| `rom <set>`                  | MAME     | Running set; first entry, always present |
| `begin=<input>:<player>,...` | data, MAME | Inputs that start each player; a player may have several. Without data: MAME's `STARTn` |
| `begin=coin`                 | data     | The price paid in coins starts the play; there is no start input |
| `coin=<input>:<player>,...`  | MAME, data | MAME's `COINn` slots, less those the data lists as crediting nothing; the player owning the slot (per-player counters, or an `extend` game's join), 0 when shared |
| `price=<credits>,...`        | data, live DIP | Price per player, in player order; 0 only under free play; a start the data gives no price takes 1 (an `extend` join) |
| `state=<state>,...`          | data     | Game states the set reports in `game`; without it no `game` fact comes |

Inputs are MAME's own names (`COIN1`, `START1`, `P1_BUTTON2`).
A header with neither `price` nor `begin=coin` means the set has no data (no entry, or no credits.dat): MAME's own start inputs and
coin slots, then `coin` and `press` facts only. LEDSpicer works on the presses (compatibility mode).

When the machine's DIP settings differ from the ones the data was made with (`requires=` in credits.dat), the plugin
warns on MAME's console and screen only and keeps reporting; nothing is sent.

## Facts

| Fact | Meaning |
|---|---|
| `credits <N>[,<N>...]` | Credit count changed; one count per player when counters are per player, in player order; 0 to 99 |
| `coin <slot>`          | The coin button of the slot was pressed, the 1-based position in `coin=`; only for a game without a credit counter (a rise in `credits` is the coin otherwise) |
| `press <player>`       | A start input of the player was pressed; only for a set without data |
| `game <state>`         | The game entered a state of `state=` (`idle`, `playing`); sent after every header once known, then on change; after a reset the first is `idle`; `playing` follows a `started` (a start press under free play). A game mode the data does not name (another player count) is reported as `playing`. A state the reader does not know is ignored: the last known one stays |
| `started <player>`     | The play of the start input's player began; a start that takes twice the first player's `price` (Pac-Man's START2 at `price=1,2`) starts both players |

`started` follows the game's profile in credits.dat:

| Profile | `started` |
|---|---|
| press       | A drop after a press of the player's start input made while a credit waited; a drop without one (a coin turned into life or time during play) is no start |
| press_timer | Any drop: a press or the game's start timer |
| coin        | Any drop, or a coin that never shows as a credit (`begin=coin`); start inputs are continues |
| extend      | A start input press after a coin, once per coin; there is no credit counter |
| pool        | Any drop; a coin during play turns into lives at once and repeats `started` |

Under free play (`price` 0) there is no `started`: a start press can't be told from a press in play. A repeated
`started` while playing changes nothing.

## Examples

Pac-Man, two coins, then a 2-player start (START2 takes both credits):

```
rom pacman begin=START1:1,START2:2 coin=COIN1:0,COIN2:0 price=1,2
credits 0
credits 1
credits 2
credits 0
started 2
```

Pac-Man, two coins, then a 1-player start (START1 takes one credit; the other waits for the next game,
player 2 cannot join this one):

```
credits 2
credits 1
started 1
```

Gun Fight, the coin starts the play:

```
rom gunfight begin=coin coin=COIN1:0
credits 0
started 1
```

## Reserved

`max=<credits>` header entry, the game's credit limit, once the data carries it.

