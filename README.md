# Disorder - IOU

A World of Warcraft: Forever addon that tracks the value your characters send out: what they owe each other, and what
failed auctions have cost you in deposits.

## Installing

Put this folder in the game's `Interface/AddOns` as `Disorder_IOU`. It's listed under **Disorder** in the addon list.

[Auctionator](https://www.curseforge.com/wow/addons/auctionator) is optional, but without it items are only valued at
what a vendor pays.

**Log in once on each of your characters** with IOU on. It only recognises characters it has seen, and mail to one it
hasn't seen isn't recorded.

## Using it

`/iou` opens and closes the window, which shows the character you're on. Drag it anywhere; Escape closes it.

### Balances

What you and each of your other characters owe each other, such as "Alt owes you 2g 73s 71c". Click a line for the
mails behind it. Green is owed to you or sent by you; red is owed by you or received.

- **Mailing gold or items creates a debt.** Nothing between your characters is a gift. Pay it back by mailing
  something the other way.
- **Items are valued when you send them**, at Auctionator's price. If that price is missing or over a week old, the
  vendor price stands in until Auctionator has a fresh one. After that the value is final, whatever the item sells for.
- **Returned mail comes off the debt.** If part of it was kept, only what came back does.

### Auctions

Deposits lost on auctions that expired or were cancelled, by item, biggest loss first. Click a line for each posting.

- A sale gives the deposit back, so sold auctions aren't listed.
- An expired auction counts once you open the mailbox on the character that posted it.
- Only auctions posted with IOU on are counted.

## Not yet

Trades, and mail with characters that aren't yours, aren't tracked yet.

For development, IOU currently also logs trades, mail, auctions and money changes to its own save file. Nothing
leaves your computer.

## Working on it

`docs/NOTES.md` has the design and what the game does, `docs/TODO.md` what's next. There's no build step. After a
change:

```sh
sh dev/check_globals.sh
lua dev/ledger_check.lua
```
