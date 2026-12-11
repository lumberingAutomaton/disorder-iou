# Disorder - IOU

A WoW: Forever addon (Classic-era client): a cash-flow analyzer that tags value going out. Today: what your
characters owe each other for gold and items mailed between them, and deposits lost on auctions that don't sell. Next:
mail and trade with anyone, both sides. Lua, no build step: the game loads this folder as
`Interface/AddOns/Disorder_IOU`. One of the Disorder family; its sibling `../disorder-itemmanager` has the fuller docs on how we work (`docs/WORKING.md`), which
apply here too.

## Read first

- `README.md`: what it does, for players. Keep it current when features change.
- `docs/NOTES.md`: the design, what the game does, decisions in force.
- `docs/TODO.md`: what's next and still open.

## Checks

Run from this folder after every change: `sh dev/check_globals.sh`, `lua dev/ledger_check.lua` (pass the game's
`SavedVariables/Disorder_IOU.lua` to also print each character's balances from it).
