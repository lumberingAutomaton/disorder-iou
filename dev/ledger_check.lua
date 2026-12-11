-- Runs the ledger against mocked game APIs: balances, a send with a pending price, the price settling, and a returned
-- mail reversing its entry once, even as it's emptied. Usage: lua dev/ledger_check.lua [SavedVariables file]
-- (from the addon folder). With a save, it also prints each character's tabs from it.
local savePath = arg[1]
local out = print
local now = 1796600000
local fails = 0
local function check(cond, msg)
	if not cond then
		fails = fails + 1
		out("FAIL: " .. msg)
	end
end

-- Mocks
local handlers = {}
_G.time = function() return now end
-- A widget: remembers its text, scripts and whether it's shown; every other method does nothing.
local frames = {}
local Widget = {}
Widget.__index = function(_, k) return Widget[k] or (k:match("^[A-Z]") and function() end) or nil end
local function widget() return setmetatable({ shown = true, scripts = {} }, Widget) end
function Widget:SetText(t) self.value = t end
function Widget:SetScript(name, f)
	self.scripts[name] = f
	if name == "OnEvent" then handlers.OnEvent = f end
end
function Widget:IsShown() return self.shown end
function Widget:SetShown(on)
	local was = self.shown
	self.shown = on and true or false
	if self.shown and not was and self.scripts.OnShow then self.scripts.OnShow(self) end
end
function Widget:Show() self:SetShown(true) end
function Widget:Hide() self:SetShown(false) end
function Widget:CreateTexture() return widget() end
function Widget:CreateFontString() return widget() end
_G.CreateFrame = function()
	local f = widget()
	frames[#frames + 1] = f
	return f
end
_G.UIParent, _G.UISpecialFrames, _G.date = widget(), {}, os.date
local hooks = {}
_G.hooksecurefunc = function(a, b, c)
	if c then hooks[b] = c else hooks[a] = b end
end
local owned = {}
_G.C_AuctionHouse = {
	CalculateItemDeposit = function(loc) return loc.deposit end,
	CalculateCommodityDeposit = function(_, _, quantity) return quantity * 10 end,
	GetNumOwnedAuctions = function() return #owned end,
	GetOwnedAuctionInfo = function(i) return owned[i] end,
}
local player = { "Ash", "Rowan" }
_G.UnitName = function() return player[1], player[2] end
_G.UnitClass = function() return "Paladin", "PALADIN" end
_G.UnitLevel = function() return 45 end
_G.UnitGUID = function() return "Player-0-" .. player[1] .. player[2] end
local vendor = { [4306] = 150, [9999] = 40 }
_G.C_Item = { GetItemLink = function(loc) return "|Hitem:1|h[" .. loc.name .. "]|h" end,
	GetItemID = function() return 1 end, GetItemInfo = function(id)
	return "x", nil, nil, nil, nil, nil, nil, nil, nil, nil, vendor[type(id) == "number" and id or 0]
end }
local ah = { [4306] = { 195, 0 } }
_G.Auctionator = { API = { v1 = {
	GetAuctionPriceByItemLink = function() return nil end, GetAuctionAgeByItemLink = function() return nil end,
	GetAuctionPriceByItemID = function(_, id) return ah[id] and ah[id][1] end,
	GetAuctionAgeByItemID = function(_, id) return ah[id] and ah[id][2] end,
} } }
_G.SlashCmdList = {}
local sendMoney, sendItems = 0, {}
_G.GetSendMailMoney = function() return sendMoney end
_G.HasSendMailItem = function(i) return sendItems[i] ~= nil end
_G.GetSendMailItem = function(i) local s = sendItems[i] return "item", s.id, nil, s.count end
_G.GetSendMailItemLink = function() return nil end
local inbox = {}
_G.GetInboxNumItems = function() return #inbox end
_G.GetInboxHeaderInfo = function(i)
	local m = inbox[i]
	return nil, nil, m.sender, m.subject or "s", m.money, 0, m.daysLeft, m.itemCount or #m.items, false, m.returned,
		true, not m.subject
end
_G.GetInboxInvoiceInfo = function(i)
	local m = inbox[i]
	if m.sold then return "seller", m.sold, "Buyer", 1, 1, m.deposit, 0 end
end
_G.GetInboxItem = function(i, a) local it = inbox[i].items[a] if it then return it.name or "item", it.id, nil, it.count end end

if savePath then
	dofile(savePath)
	Disorder_IOUDB = Disorder_IOUDB or Disorder_AltLedgerDB
end
local ns = {}
for _, f in ipairs({ "Core.lua", "Ledger.lua", "Auctions.lua", "Window.lua", "Command.lua" }) do
	local chunk = loadfile(f)
	if chunk then
		chunk("Disorder_IOU", ns)
	end
end
local function event(name, ...) handlers.OnEvent(nil, name, ...) end
-- Both tabs as text, every line open.
local function report()
	local lines = { ns.PlayerName() }
	local function all() return true end
	for _, rows in ipairs({ ns.BalanceRows(ns.PlayerName(), all), ns.AuctionRows(ns.PlayerName(), all) }) do
		for _, r in ipairs(rows) do
			lines[#lines + 1] = ("  "):rep(r.level) .. r.text .. (r.amount and ": " .. r.amount or "")
		end
	end
	return table.concat(lines, "\n")
end

event("ADDON_LOADED", "Disorder_IOU")
if savePath then
	for name in pairs(Disorder_IOUDB.chars) do
		player = { name }
		out(report())
	end
end
player = { "Birch", "Hollow" }
event("PLAYER_LOGIN")
player = { "Ash", "Rowan" }
event("PLAYER_LOGIN")
local db = Disorder_IOUDB

local function returnedCount()
	local n = 0
	for _, x in ipairs(db.entries) do if x.returned then n = n + 1 end end
	return n
end
local returnedBefore = returnedCount()

-- A send with gold, a priced item and an unpriced one, to Birch typed in lower case.
local before = #db.entries
sendMoney, sendItems = 50000, { { id = 4306, count = 10 }, { id = 9999, count = 3 } }
hooks.SendMail("birch hollow", "s", "b")
event("MAIL_SEND_SUCCESS")
check(#db.entries == before + 1, "send recorded")
local e = db.entries[#db.entries]
check(e.to == "Birch Hollow" and e.from == "Ash Rowan", "names")
check(e.items[1].unit == 195 and not e.items[1].pending, "auction price")
check(e.items[2].unit == 40 and e.items[2].pending, "vendor price, pending")
local value, pending = ns.EntryValue(e)
check(value == 50000 + 1950 + 120 and pending == 120, "entry value")

-- A failed send and a send to someone else record nothing.
hooks.SendMail("Birch Hollow") event("MAIL_FAILED")
hooks.SendMail("Someone Else") event("MAIL_SEND_SUCCESS")
check(#db.entries == before + 1, "failed and foreign sends not recorded")

-- Stale price stays pending; a fresh price after the send day settles it; an old one doesn't.
ah[9999] = { 300, 9 } ns.ResolvePending()
check(e.items[2].pending, "stale price leaves it pending")
now = now + 86400 * 2
ah[9999] = { 300, 3 } ns.ResolvePending()
check(e.items[2].pending, "price from before the send day ignored")
ah[9999] = { 300, 1 } ns.ResolvePending()
check(e.items[2].unit == 300 and not e.items[2].pending, "pending settled")

-- Returned: seen twice in the inbox, reversed once.
inbox = { { sender = "Birch Hollow", money = 50000, daysLeft = 29.5, returned = true,
	items = { { id = 4306, count = 10 }, { id = 9999, count = 3 } } } }
event("MAIL_INBOX_UPDATE") event("MAIL_INBOX_UPDATE")
check(e.returned, "returned mail reverses the entry")
check(returnedCount() == returnedBefore + 1, "reversed exactly once")

-- The same mail, emptied a piece at a time, then a second identical mail returned later: reversed once each.
inbox[1].items = { { id = 9999, count = 3 } } event("MAIL_INBOX_UPDATE")
inbox[1].items = {} inbox[1].money = 0 event("MAIL_INBOX_UPDATE")
check(returnedCount() == returnedBefore + 1, "emptying a returned mail reverses nothing more")
sendMoney, sendItems = 0, { { id = 4306, count = 10 } }
hooks.SendMail("Birch Hollow") event("MAIL_SEND_SUCCESS")
hooks.SendMail("Birch Hollow") event("MAIL_SEND_SUCCESS")
now = now + 3600
inbox = { { sender = "Birch Hollow", money = 0, daysLeft = 30, returned = true, items = { { id = 4306, count = 10 } } } }
event("MAIL_INBOX_UPDATE")
check(db.entries[#db.entries].returned and not db.entries[#db.entries - 1].returned, "newest identical entry reversed")

-- Partly returned: only what came back comes off, once, and not before the mail's items have loaded.
sendMoney, sendItems = 500, { { id = 4306, count = 20 }, { id = 4306, count = 13 }, { id = 9999, count = 20 },
	{ id = 9999, count = 2 } }
hooks.SendMail("Birch Hollow") event("MAIL_SEND_SUCCESS")
local part = db.entries[#db.entries]
local full = ns.EntryValue(part)
now = now + 3600
local whole = { { id = 9999, count = 20 }, { id = 9999, count = 2 } }
inbox = { { sender = "Birch Hollow", money = 0, daysLeft = 31, returned = true, items = { whole[1] }, itemCount = 2 } }
event("MAIL_INBOX_UPDATE")
check(ns.EntryValue(part) == full, "a half-loaded mail takes nothing back")
inbox[1].items = whole event("MAIL_INBOX_UPDATE") event("MAIL_INBOX_UPDATE")
check(not part.returned and ns.EntryValue(part) == full - 22 * part.items[3].unit, "only what came back is taken off")
check(report():find("33 item: " .. ns.Money(33 * 195), 1, true) and not report():find("22 item", 1, true),
	"the transfer lists what was kept, stacks together")
inbox[1].items, inbox[1].itemCount = { whole[2] }, 1 event("MAIL_INBOX_UPDATE")
inbox[1].items, inbox[1].itemCount = {}, 0 event("MAIL_INBOX_UPDATE")
check(ns.EntryValue(part) == full - 22 * part.items[3].unit, "emptying it takes off nothing more")

-- Deposits. Everything below is on a character of its own.
player = { "Test", "Seller" }
inbox = {}
local nextID = 100
local function post(name, deposit, quantity)
	nextID = nextID + 1
	if quantity then
		hooks.PostCommodity({ name = name }, 2, quantity, 5)
	else
		hooks.PostItem({ name = name, deposit = deposit }, 2, 1, nil, 500)
	end
	event("AUCTION_HOUSE_AUCTION_CREATED", nextID)
	return db.auctions[#db.auctions]
end
local function expiredMail(auction, count)
	return { sender = "Alliance Auction House", subject = "Auction expired: " .. auction.name, money = 0,
		daysLeft = 30 - (now - auction.posted - 8 * 3600) / 86400,
		items = { { name = auction.name, id = 1, count = count or 1 } } }
end
local function lost(name)
	for _, item in ipairs(ns.LostDeposits("Test Seller")) do
		if item.name == name then return item.lost, #item.auctions end
	end
	return 0, 0
end

hooks.PostItem({ name = "Crest", deposit = 5 }, 2, 1)
event("AUCTION_HOUSE_POST_ERROR") event("AUCTION_HOUSE_AUCTION_CREATED", 1)
check(#db.auctions == 0 or db.auctions[#db.auctions].char ~= "Test Seller", "a failed post isn't recorded")

-- Two identical posts seconds apart, and a later one that is still up.
local a1 = post("Crest", 1349)
now = now + 5
local a2 = post("Crest", 1349)
now = now + 7 * 3600
local a3 = post("Crest", 1349)
check(lost("Crest") == 0, "nothing lost while up")
now = now + 2 * 3600
inbox = { expiredMail(a1), expiredMail(a2) }
event("MAIL_INBOX_UPDATE") event("MAIL_INBOX_UPDATE")
local total, n = lost("Crest")
check(total == 2698 and n == 2 and not a3.ended, "two expired, each counted once")
now = now + 600
event("MAIL_INBOX_UPDATE")
table.remove(inbox, 1) event("MAIL_INBOX_UPDATE")
check(lost("Crest") == 2698, "the same mail seen later, or after taking the other, counts nothing more")
check(report():find("Crest, 2 auctions: 26s 98c\n", 1, true), "auctions line")
check(report():find("1 posted, expired: 13s 49c", 1, true), "the postings behind it")

-- Sold, then an identical one expires.
local s = post("Sash", 440)
owned = { { auctionID = s.auctionID, status = 1, quantity = 1, timeLeftSeconds = 3400 } }
event("OWNED_AUCTIONS_UPDATED")
now = now + 9 * 3600
inbox = { expiredMail(s) } event("MAIL_INBOX_UPDATE")
check(s.ended == "sold" and lost("Sash") == 0, "a sale loses nothing")

-- Sale mail: marks the open one, stays with it while it's in the inbox, and goes to the one the list showed as sold.
local m1 = post("Belt", 273)
now = now + 60
local m2 = post("Belt", 273)
local function saleMail(name, deposit, arrived)
	return { sold = name, deposit = deposit, sender = "Alliance Auction House", subject = "Auction successful: " .. name,
		money = 500, daysLeft = 30 - (now - arrived) / 86400, items = {} }
end
now = now + 2 * 3600
inbox = { saleMail("Belt", 273, now - 600) }
event("MAIL_INBOX_UPDATE") inbox[1].money = 0 event("MAIL_INBOX_UPDATE")
check(m1.ended == "sold" and not m2.ended, "one sale mail marks one auction")
inbox = {}
local m3 = post("Cap", 50)
local m4 = post("Cap", 50)
owned = { { auctionID = m4.auctionID, status = 1, quantity = 1 } } event("OWNED_AUCTIONS_UPDATED")
now = now + 3600
inbox = { saleMail("Cap", 50, now) } event("MAIL_INBOX_UPDATE")
check(m4.mailSold and not m3.ended, "a sale already known takes its own mail")
inbox = {}

-- A cancel, and a stack with part sold before it expires or is cancelled.
local c = post("Ring", 700)
local up = { auctionID = c.auctionID, status = 0, quantity = 1, timeLeftSeconds = 28000 }
owned = { up }
hooks.CancelAuction(c.auctionID) event("OWNED_AUCTIONS_UPDATED")
check(lost("Ring") == 0, "not cancelled while still listed")
owned = {} event("OWNED_AUCTIONS_UPDATED") event("OWNED_AUCTIONS_UPDATED")
check(lost("Ring") == 700, "cancelled, once")
local f = post("Failed", 300)
up.auctionID, owned = f.auctionID, { up }
hooks.CancelAuction(f.auctionID)
now = now + 60 event("OWNED_AUCTIONS_UPDATED")
owned = {} event("OWNED_AUCTIONS_UPDATED")
check(lost("Failed") == 0, "a cancel that didn't go through loses nothing")
check(report():find("Ring, 1 auction: 7s\n", 1, true), "one auction")
local silk = post("Silk", nil, 20)
now = now + 9 * 3600
inbox = { expiredMail(silk, 5) } event("MAIL_INBOX_UPDATE")
check(silk.deposit == 200 and lost("Silk") == 50, "only the unsold part of a stack")
local wool = post("Wool", nil, 20)
owned = { { auctionID = wool.auctionID, status = 0, quantity = 10, timeLeftSeconds = 28000 } }
hooks.CancelAuction(wool.auctionID)
owned = {} event("OWNED_AUCTIONS_UPDATED")
check(lost("Wool") == 100, "only the unsold part of a cancelled stack")

-- A fresh character with no transfers.
player = { "Nobody", "Yet" }
check(report():find("No transfers") and report():find("No deposits lost"), "empty tabs")

-- Colours: what you sent is the colour of what you're owed, what you received the colour of what you owe.
local function colours(me)
	local c = {}
	for _, r in ipairs(ns.BalanceRows(me, function() return true end)) do
		local kind = r.text:match("owes you$") or r.text:match("^You owe") or r.text:match("Sent$") or r.text:match("Received$")
		if kind and r.amount then c[kind] = r.color end
	end
	return c
end
local mine, theirs = colours("Ash Rowan"), colours("Birch Hollow")
check(mine["Sent"] and mine["Sent"] == mine["owes you"], "sent is green, like owed to you")
check(theirs["Received"] and theirs["Received"] == theirs["You owe"] and theirs["Received"] ~= mine["Sent"],
	"received is red, like owed by you")

-- The window itself: opens, switches tabs, opens a line, closes.
player = { "Test", "Seller" }
SlashCmdList.DISORDERIOU("")
local function texts()
	local t = {}
	for _, w in ipairs(frames) do
		if w.shown and rawget(w, "text") and w.text.value then t[#t + 1] = w.text.value end
	end
	return table.concat(t, "\n")
end
check(texts():find("No transfers"), "opens on Balances")
for _, w in ipairs(frames) do
	if rawget(w, "label") and w.label.value == "Auctions" then w.scripts.OnClick(w) end
end
check(texts():find("Crest, 2 auctions") and not texts():find("posted,"), "Auctions tab, lines closed")
for _, w in ipairs(frames) do
	if rawget(w, "text") and w.text.value == "Crest, 2 auctions" then w.scripts.OnClick(w) break end
end
check(select(2, texts():gsub("1 posted, expired", "")) == 2, "a clicked line opens")
SlashCmdList.DISORDERIOU("")

out(fails == 0 and "ledger checks OK" or (fails .. " failed"))
os.exit(fails == 0 and 0 or 1)
