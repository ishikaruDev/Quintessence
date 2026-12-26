<p align="center">
  <img src="logo.png" alt="Quintessence" width="160">
</p>

<h1 align="center">Quintessence</h1>

**The macro addon for World of Warcraft 3.3.5a (Wrath of the Lich King).** Create macros that rewrite themselves depending on game state, and get past the game's limitations on macro slots and macro length.

- **The Compiler**: a template is a macro with several versions, each for its own situation: an arena, a duel, a raid, or something more specific, such as the duel opponent's class or a particular aura. Quintessence keeps the right version on an invisible button while you play, and your action bar runs it with `/click`.
- **The macro bank**: a replacement for Blizzard's macro window that can store as many macros as you like, account-wide, and loadouts that set up your macro slots, action bars, gear set and keys for each spec.

```text
#WATCH INSTANCE

#DEFAULT
/use 13

#IF INSTANCE=ARENA
/use 13
/use 14
```

<p align="center"><img src="screenshots/compiler.png" alt="The Compiler"><br>
<em>The Compiler: a template, its versions and the compiled macro. Templates with an error turn red in the list</em></p>

<p align="center"><img src="screenshots/macros.png" alt="The Macros page"><br>
<em>Macros: your macro slots and the bank</em></p>

<p align="center"><img src="screenshots/loadouts.png" alt="The Loadouts page"><br>
<em>Loadouts: macros, action bars, gear and keys for each spec</em></p>

<p align="center"><img src="screenshots/keys.png" alt="The Keys page"><br>
<em>Keys: what every key does, the game's own included</em></p>

<p align="center"><img src="screenshots/flyout.png" alt="The flyout"><br>
<em>The flyout, at the screen's edge: flags, pins and mutes</em></p>

<p align="center"><img src="screenshots/guide.png" alt="The Guide page"><br>
<em>The built-in guide</em></p>

## Features

- **Conditions** on your target, focus, party, arena opponents and duel opponent: class, spec, name, reaction, auras (with time left and stacks), casts (a spell or its school), combat state, your own cooldowns, your pet, the instance and zone.
- **Alerts**: the same conditions can show a text alert or a cast bar on your screen instead of changing a button, in combat too: *the enemy mage is casting Polymorph*.
- **Modes**: one tab per situation (arenas, raids, duels, or one you switch on yourself with a flag), and lines you can mute in a mode.
- **Sequences** with `#STEP`: the next step on every press, in combat too. Unlike `/castsequence`, a failed cast never holds it up: a spell on cooldown or out of range is skipped and the next press moves on. One press is one step, so pace your presses to the global cooldown. Several `/cast` lines in a single step act as a priority list: the first spell that's ready is cast.
- **Your group by class or role**: `[@PRIEST]`, `[@MAINTANK]`, `/target ROGUE`. They become the player's name, so raid group moves don't break them. You can pin who a placeholder means.
- **Arena and duels**: the enemy team and your duel opponent go straight into your macro text. In a duel against a warlock, `SUCCUBUS` becomes their succubus's name.
- **An editor** with syntax colouring, error marks, **Preview as** (try any game state in the editor) and a built-in guide with examples you can try.
- **A macro bank** (`/qmb`): a replacement for Blizzard's macro window that keeps far more macros than the game's slots, account-wide.
- **Loadouts** that fill your macro slots, action bars, gear set and keys, and follow your talents. Export one, a category or a single macro as text to share it or take it to another account.
- **Key bindings** without macro slots: bind a key straight to a template or a bank macro (right-click its row), or point at a row and press a key in **Bind mode**. A drawn keyboard shows what every key does, the game's own keys included, and **key profiles** save and restore those. You can import your BindPad bindings.
- **An API for other addons**: a WeakAura or a raid addon can switch flags and pin players (the guide's *Commands and other addons* page).

Buttons can't change in combat, a limitation imposed by the game: a template picks its version before the fight, and anything that changes during it is applied when combat ends.

## Install

1. Download `Quintessence-<version>.zip` from the [Releases](../../releases) page. (Not the green *Code* button or "Source code": those unzip to a folder with the wrong name.)
2. Unzip it into `World of Warcraft/Interface/AddOns`, so you have `Interface/AddOns/Quintessence/Quintessence.toc`.
3. Start the game and type `/qmc`.

## Getting started

- `/qmc` opens the window; its tabs are the Compiler, Alerts, Macros, Keys, Loadouts, Guide and Settings. `/qmc guide` opens the guide: start with *Getting started*.
- `/qmb` opens the Macros page, `/qmb keys` the Keys page.
- `/qmc help` lists every command.

## License

MIT: see [LICENSE](LICENSE). The bundled Ace3 libraries (LibStub, CallbackHandler-1.0, AceGUI-3.0) keep their own license, in `Quintessence/Libs/LICENSE.txt`.
