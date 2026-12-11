# Disorder - IOU: TODO

As of v0.4.0, 2026-12-10. Build something under "Waiting on the user" only on a clear yes to it.

## To do

1. Record every exchange as one kind of transaction: trades and mail with anyone, both sides, items priced at the time.
   Debts between your own characters become one view of it. Do this before building more on the own-characters setup.
   Shown in the window.
2. The transactions window, spreadsheet-style: sort, edit and prune.
3. Remove `Probe.lua` once trades are built; it still logs to the save.

## To see in game

- A cancel counted by itself. The only one so far, a Mageweave, was corrected by hand.
- A stack that expires or partly sells: one mail or several, and what share of the deposit? `Auctions.lua` assumes
  the unsold part's share. Every finished stack so far sold whole.
- Receiving something in a trade.
- The window: both tabs, lines open, scrolling, dragging, Escape.

## Waiting on the user

- When an item should leave the Auctions tab (proposed 2026-12-08, no answer). The number is for deciding whether to
  relist or vendor:
  - it stays while you still have the item: bags, bank, up for auction, or in the mailbox after expiring;
  - a sale resets the count, so it's "lost since it last sold";
  - 30 days after the auction ended, for what IOU can't see;
  - old records are hidden, not deleted, so an overall total stays possible;
  - the vendor price beside the deposits lost, "lost 4s 40c, vendor 22s", with no advice.

## Open questions

- A fresh save doesn't know a character until it logs in, and mail to an unknown one is lost. Seed the list from the
  WTF character folders? Or record all mail and decide later which names are yours, which fits item 1?
- A To: with only a first name, when two characters share it: today it isn't recorded. Does the game accept it?

## Settled, don't reopen

- Deposits from before IOU saw the post aren't estimated: no guesses mixed with exact numbers.
