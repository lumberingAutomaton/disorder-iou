-- The ledger: an entry for each mail between your characters, its items priced when sent; balances per pair.

local ADDON, ns = ...

-- Auctionator's unit price and its age in days, by link, else by item ID. Its API errors on bad arguments.
local function auctionPrice(link, itemID)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not api then
		return nil
	end
	local price, age
	if link then
		local ok1, p = pcall(api.GetAuctionPriceByItemLink, ADDON, link)
		local ok2, a = pcall(api.GetAuctionAgeByItemLink, ADDON, link)
		if ok1 and ok2 then
			price, age = p, a
		end
	end
	if not price and itemID then
		local ok1, p = pcall(api.GetAuctionPriceByItemID, ADDON, itemID)
		local ok2, a = pcall(api.GetAuctionAgeByItemID, ADDON, itemID)
		if ok1 and ok2 then
			price, age = p, a
		end
	end
	return price, age
end

local function vendorPrice(link, itemID)
	local _, _, _, _, _, _, _, _, _, _, sellPrice = C_Item.GetItemInfo(link or itemID)
	return sellPrice or 0
end

-- Price one item line at send time. A missing or stale Auctionator price: vendor price, pending.
local function priceItem(item)
	local price, age = auctionPrice(item.link, item.itemID)
	if price and age and age <= ns.STALE_DAYS then
		item.unit = price
		item.source = "auction"
	else
		item.unit = vendorPrice(item.link, item.itemID)
		item.source = "vendor"
		item.pending = true
	end
end

-- What the entry is still worth: gold and items that came back in a partly returned mail don't count.
function ns.EntryValue(entry)
	local total, pending = (entry.money or 0) - (entry.moneyBack or 0), 0
	for _, item in ipairs(entry.items) do
		local value = (item.count - (item.back or 0)) * item.unit
		total = total + value
		if item.pending then
			pending = pending + value
		end
	end
	return total, pending
end

-- Sending. SendMail is hooked because the game clears the send form before MAIL_SEND_SUCCESS fires; the capture
-- becomes an entry only if the send succeeds.
local captured

function ns.CaptureSend(recipient)
	captured = nil
	local from = ns.PlayerName()
	local to = ns.FindCharacter(recipient)
	if not to or to == from then
		return
	end
	local entry = { from = from, to = to, money = GetSendMailMoney() or 0, items = {} }
	for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
		if HasSendMailItem(i) then
			local name, itemID, _, count = GetSendMailItem(i)
			entry.items[#entry.items + 1] = {
				itemID = itemID, name = name, count = count, link = GetSendMailItemLink(i),
			}
		end
	end
	for _, item in ipairs(entry.items) do
		priceItem(item)
	end
	if entry.money > 0 or #entry.items > 0 then
		captured = entry
	end
end

function ns.CommitSend()
	if not captured then
		return
	end
	captured.time = time()
	captured.day = ns.Day(captured.time)
	table.insert(ns.db.entries, captured)
	captured = nil
end

function ns.DropSend()
	captured = nil
end

-- Pending prices settle at the first fresh Auctionator price seen on or after the send day.
function ns.ResolvePending()
	local today = ns.Day()
	for _, entry in ipairs(ns.db.entries) do
		for _, item in ipairs(entry.items) do
			if item.pending then
				local price, age = auctionPrice(item.link, item.itemID)
				if price and age and age <= ns.STALE_DAYS and today - age >= entry.day then
					item.unit = price
					item.source = "auction"
					item.pending = nil
				end
			end
		end
	end
end

-- Returned mail: when it reaches the sender's inbox, the matching entry is reversed, or, if the recipient kept some
-- of it, only what came back is taken off. The game gives mail no ID, so a
-- returned mail is known by its sender and when it expires, which stays put between looks. Its contents can only
-- shrink as you take things out, so a mail with less in it is the same mail, not a new one.
local function contents(money, items)
	local counts = { money = money }
	for _, item in ipairs(items) do
		counts[item.itemID] = (counts[item.itemID] or 0) + item.count
	end
	return counts
end

local function same(a, b)
	for k, v in pairs(a) do
		if b[k] ~= v then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function within(small, big)
	for k, v in pairs(small) do
		if (big[k] or 0) < v then
			return false
		end
	end
	return true
end

-- Take what came back off an entry the recipient kept part of. A mail is returned only once, so the entry is then
-- closed to further returns.
function ns.TakeBack(entry, inMail)
	entry.partReturned = time()
	entry.moneyBack = inMail.money
	local left = {}
	for k, v in pairs(inMail) do
		left[k] = v
	end
	for _, item in ipairs(entry.items) do
		local back = math.min(item.count, left[item.itemID] or 0)
		if back > 0 then
			item.back = back
			left[item.itemID] = left[item.itemID] - back
		end
	end
end

-- The newest entry with exactly these contents, else the newest that contained them.
local function reverse(from, to, inMail)
	local partial
	for i = #ns.db.entries, 1, -1 do
		local entry = ns.db.entries[i]
		if not entry.returned and not entry.partReturned and entry.from == from and entry.to == to then
			local sent = contents(entry.money, entry.items)
			if same(sent, inMail) then
				entry.returned = time()
				return
			end
			if not partial and within(inMail, sent) then
				partial = entry
			end
		end
	end
	if partial then
		ns.TakeBack(partial, inMail)
	end
end

function ns.CheckReturns()
	local me = ns.PlayerName()
	for index = 1, GetInboxNumItems() do
		local _, _, sender, _, money, _, daysLeft, itemCount, _, wasReturned = GetInboxHeaderInfo(index)
		local them = wasReturned and ns.FindCharacter(sender)
		if them then
			local items = {}
			for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
				local _, itemID, _, count = GetInboxItem(index, a)
				if itemID then
					items[#items + 1] = { itemID = itemID, count = count }
				end
			end
			local inMail = contents(money, items)
			local expires = time() + daysLeft * 86400
			-- Nothing to take back from an emptied mail, and nothing to judge by until all its items have loaded.
			local seen = #items < (itemCount or 0) or (#items == 0 and money == 0)
			for _, r in ipairs(ns.db.returnsSeen) do
				if r.sender == them and r.contents and math.abs(r.expires - expires) < 120
					and within(inMail, r.contents) then
					seen = true
					break
				end
			end
			if not seen then
				table.insert(ns.db.returnsSeen, { sender = them, expires = expires, contents = inMail })
				reverse(me, them, inMail)
			end
		end
	end
end

-- Net balance between this character and each other one: positive, they owe you. Also how much of the entries
-- behind it is still at a pending price.
function ns.Balances(me)
	local balance, pending = {}, {}
	for _, entry in ipairs(ns.db.entries) do
		if not entry.returned then
			local value, pendingValue = ns.EntryValue(entry)
			local other, sign
			if entry.from == me then
				other, sign = entry.to, 1
			elseif entry.to == me then
				other, sign = entry.from, -1
			end
			if other then
				balance[other] = (balance[other] or 0) + sign * value
				pending[other] = (pending[other] or 0) + pendingValue
			end
		end
	end
	return balance, pending
end
