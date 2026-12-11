# Disorder - IOU: notes

Named Disorder - Alt Ledger until 2026-12-06 (`/altledger`, save `Disorder_AltLedgerDB`); the user renamed it when its
scope grew to all outgoing value. The old entries
were brought over once, and that code is gone. Lesson: a character is only known once it has logged in with this
save, so a fresh save misses mail to characters not yet seen.

## Scope (user, 2026-12-06)

- IOU is a cash-flow analyzer that tags outgoing value. Wanted most: value exchanged by mail and trade with any
  character, yours or not, recorded both sides; and deposits lost on auctions that expire or are cancelled, per
  item, across repeated postings: invisible losses. The deposit comes back on a sale. Vendor, repair, training and
  the rest: maybe later.
- Eventually a spreadsheet-style window of all transactions, where they can be edited and pruned.

## How it works

- `Core.lua`: the save (`Disorder_IOUDB`: `chars`, `entries`, `returnsSeen`), the character's full name, and
  events. A character is yours once it logs in with the addon on; `FindCharacter` matches a name to one, ignoring
  case, or by first name alone when only one character has it.
- `Ledger.lua`: `SendMail` is hooked to capture gold and items, priced on the spot; the capture becomes an entry on
  `MAIL_SEND_SUCCESS` and is dropped on `MAIL_FAILED`. Pending prices settle on login and on `/iou`. Returned
  mail is matched on `MAIL_INBOX_UPDATE` by sender, gold and item counts: the newest entry with exactly those, else
  the newest containing them, which gets `partReturned`, `moneyBack` and `back` per item line. `returnsSeen` remembers each returned mail
  by sender and expiry time; its contents may only shrink as items are taken, so a partly emptied mail isn't taken
  for a new one (the first version did that, seen 2026-12-05, harmlessly).
- `Auctions.lua`: `db.auctions`, one record per post with its deposit. The post hooks capture it and
  AUCTION_HOUSE_AUCTION_CREATED records it with its ID. `ended` is "expired", "cancelled" or "sold"; `lost` is the
  deposit, or the unsold part's share for a stack (assumed, not seen in game). A cancel needs the `CancelAuction` hook
  and then the auction gone from the owned list. Expired mail has no ID: it's matched by character, item name and time
  (within an hour of the auction's end), and stays matched through `mailExpired` while it sits in the inbox.
  Sale mail is matched by item name and the deposit it pays back, so a sale is known without opening the auction list.
- `Window.lua`: `/iou` (Command.lua) opens and closes it; chat output is gone (user, 2026-12-07: chat won't do long
  term). Two tabs, for the character you're on: Balances, each line opening to its transfers and their items; Auctions,
  deposits lost per item, opening to the lost postings. Balances amounts are
  green or red (user, 2026-12-07): green owed to you and sent, red owed by you and received. Returned mail isn't listed, nor the returned part of one. Each
  tab is a list of rows built by a plain function, then drawn. The look is Item Manager's window. Its place is kept in
  `db.windowPos`.

## The design (user, 2026-12-04)

- Purpose: see value flow between your own characters. Between them it's zero-sum: nothing is a gift.
- Only mail from one of your characters to another is tracked. Where a character's own gold came from is out of
  scope.
- Gold sent: the recipient owes the sender that much. Items sent: valued at Auctionator's price at send time, and
  that value is final. Auctions are not tracked: selling a received item doesn't change the debt, so mixed stacks
  don't matter.
- Paying back is just mail the other way. Each pair of characters has one net balance.
- The sender writes the entry when the send succeeds; the saved data is account-wide, so nothing happens on opening.
- Returned mail, sent back or expired, reverses its entry. If the recipient kept part of it, only what came back is
  taken off (user, 2026-12-07).
- No Auctionator price, or a stale one: booked at vendor price, marked pending. It settles at the first fresh
  Auctionator price seen after the send date. Never seen: stays at vendor price, still pending.
- COD between your own characters isn't possible, so it's ignored.
- Stale means older than 7 days (user, 2026-12-05). The first view is a slash command printing to chat, for the
  character you're on (user, 2026-12-05).
- The repo is public: no real character names, GUIDs or save data in code, tests, docs or commits. Bring saved data
  over by editing the save, never in code: everyone who installs the addon would run it (Migrate.lua did this, removed
  2026-12-10).

## The game

- Mail functions on Forever are the Classic globals (Blizzard_MailFrame on the `forever` branch of
  Gethe/wow-ui-source): `SendMail(name, subject, body)`, `GetSendMailItem(i)` → name, itemID, texture, count,
  quality; `GetSendMailMoney`; up to `ATTACHMENTS_MAX_SEND` = 12 items. `MAIL_SEND_SUCCESS` fires after the form is
  reset, so the attachments must be read before the send: the probe hooks `SendMail`. `MAIL_FAILED` also fires for
  failed inbox actions.
- `GetInboxHeaderInfo(i)` → packageIcon, stationeryIcon, sender, subject, money, COD, daysLeft, itemCount, wasRead,
  wasReturned, textCreated, canReply, isGM.

## Probe findings (2026-12-05)

- Characters have surnames on Forever: "First Surname". First names aren't
  unique on one account. `UnitName("player")` returns the surname as its second value, where the realm would be;
  `GetUnitName("player", true)` gives "First Surname", joined by a plain space; `GetRealmName()` is empty. The mail
  sender and the To: field use the same "First Surname" spelling. GUIDs look like Player-1234-00ABCDEF. Key
  characters by that full name (it's what mail shows); the probe's own `alts` table, keyed by first name, merged
  two characters with one first name.
- The SendMail hook sees every attachment, with link, count and item ID; several stacks of one item come as
  separate slots. Sends from two characters both work. None carried gold yet.
- Item links carry the sender's level and a second number that differs by character (45:1486 vs 30:1485).
- The ledger worked in game (2026-12-05/06): item sends, a 9g gold send, and a returned mail reversed. Returned mail
  shows the original recipient as sender, with about 31 days left, not 30.
- Inbox: mail from an alt shows its sender as "First Surname" and its items one by one; as they're taken the mail
  is seen again with fewer. No returned mail seen yet.
- The global `GetItemInfo` is gone; `C_Item.GetItemInfo` works (vendor price is its 11th return). Some items
  (Waylaid Crates) vendor for 0 yet have an Auctionator price.
- Auctionator's price and age calls work by link and by item ID, with the same answers; ages seen were 0 and 1 days.
- `MAIL_FAILED` fired several times with no send: from inbox actions, as expected.

## Trade and auctions, from Blizzard's code (forever branch), not yet seen in game

- Trade: `GetPlayerTradeMoney`, `GetTradePlayerItemInfo(i)`/`Link`, `GetTradeTargetItemInfo(i)`/`Link`, partner
  `GetUnitName("NPC")`, up to `MAX_TRADE_ITEMS` = 7 (slot 7 is the will-not-be-traded enchant slot). Events
  TRADE_SHOW, TRADE_ACCEPT_UPDATE, TRADE_CLOSED.
- Auction mail: `GetInboxInvoiceInfo(i)` → invoiceType, itemName, playerName, bid, buyout, deposit, consignment
  (the house's cut), moneyDelay, etaHour, etaMin, count.
- The auction house is the modern one: `C_AuctionHouse.PostItem(location, duration, quantity, bid, buyout)`,
  `PostCommodity(location, duration, quantity, unitPrice)`, `CalculateItemDeposit`, `CalculateCommodityDeposit`,
  `CancelAuction(auctionID)`, `GetOwnedAuctionInfo(i)` → auctionID, itemKey, itemLink, status, quantity,
  timeLeftSeconds. Events AUCTION_HOUSE_AUCTION_CREATED, AUCTION_CANCELED, AUCTION_HOUSE_AUCTIONS_EXPIRED (each with
  an auctionID), OWNED_AUCTIONS_UPDATED.

## Probe findings (2026-12-06/07)

- Deposit: the calculated deposit equals the money drop on posting (three single items). AUCTION_HOUSE_AUCTION_CREATED
  brings the auction ID within a second. Duration 2 gave 8 hours left.
- Expired: mail from "Alliance Auction House", subject "Auction expired: <item>", the item attached, no invoice and no
  deposit, so the deposit has to be recorded on posting. 30 days minus daysLeft gives how long ago it expired.
- Sold: the invoice ("seller") has the deposit and the house's cut.
- AUCTION_CANCELED is not a cancel: it fires on purchases (often with ID 0) and fired for an own auction that then
  showed as sold (owned status 1). Count a cancel only from the `CancelAuction` hook.
  It also fires in the hundreds for other people's auctions while browsing, and a real cancel brought 111, not the ID.
  After a real cancel (2026-12-07) the owned list updated without the auction a second later, and the item came back
  in mail "Auction canceled: <item>" at once.
- A stack's deposit (54 Silk, 16s 20c) equals the money drop too. A sale's mail pays bid + deposit - cut.
- Bought: "Auction won: <item>", invoice "buyer" with the price paid.
- Trade: both sides read at TRADE_ACCEPT_UPDATE; the last one before closing needn't say both accepted. Completion is
  the UI_INFO_MESSAGE "Trade complete." (251), after TRADE_CLOSED. Slot 7 isn't traded: leave it out of the value.
  Receiving in a trade hasn't been seen yet.
- MAIL_CLOSED never appeared in the log, so the probe reads `MailFrame:IsShown()`. Before that, combat errors filled the
  log and pushed auction posts out; those now go to `probe.auctions`.

## Auctionator (version 358, as installed)

- `Auctionator.API.v1.GetAuctionPriceByItemLink(callerID, link)` / `...ByItemID`: the per-item minimum buyout in
  copper, or nil. callerID is any non-empty string (the addon's name).
- `GetAuctionAgeByItemLink` / `...ByItemID`: whole days since the item was last seen on the auction house; nil if
  never seen or more than 21 days ago. So "fresh" can only be judged by the day.
