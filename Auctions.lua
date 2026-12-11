-- Auctions: the deposit paid on each post, lost if the auction expires or is cancelled, and the total lost per item.
-- A sale gives the deposit back, so an auction costs nothing until one of those two is seen.

local _, ns = ...

-- How far an expired mail's time may be from the auction's own, and how far the same mail's may drift between looks.
local EXPIRY_SLACK = 3600
local SAME_MAIL = 30
-- Still up this long after asking for a cancel: it didn't go through.
local CANCEL_WAIT = 10
-- A sale's mail comes an hour after the sale; two allows for a late one.
local SOLD_DELAY = 2 * 3600
-- Seen in game: duration 2 is 8 hours. For the others the time comes from your auctions list, else any time up to
-- MAX_DURATION after posting matches.
local DURATION = { [2] = 8 * 3600 }
local MAX_DURATION = 48 * 3600

local EXPIRED_PREFIX = (AUCTION_EXPIRED_MAIL_SUBJECT or "Auction expired: %s"):match("^(.-)%%s")

-- Posting: captured when asked for, recorded when the game confirms it with an auction ID.
local posting

local function capture(location, duration, quantity, deposit)
	local link = C_Item.GetItemLink(location)
	posting = nil
	if link and deposit then
		posting = {
			char = ns.PlayerName(), link = link, name = link:match("%[(.-)%]"), itemID = C_Item.GetItemID(location),
			duration = duration, quantity = quantity, deposit = deposit,
		}
	end
end

function ns.CapturePostItem(location, duration, quantity)
	capture(location, duration, quantity, C_AuctionHouse.CalculateItemDeposit(location, duration, quantity))
end

function ns.CapturePostCommodity(location, duration, quantity)
	local itemID = C_Item.GetItemID(location)
	capture(location, duration, quantity,
		itemID and C_AuctionHouse.CalculateCommodityDeposit(itemID, duration, quantity))
end

function ns.AddAuction(auction, auctionID, posted)
	auction.auctionID = auctionID
	auction.posted = posted
	if DURATION[auction.duration] then
		auction.expires = posted + DURATION[auction.duration]
	end
	table.insert(ns.db.auctions, auction)
end

function ns.CommitPost(auctionID)
	if posting then
		ns.AddAuction(posting, auctionID, time())
		posting = nil
	end
end

function ns.DropPost()
	posting = nil
end

local function findOpen(auctionID)
	for i = #ns.db.auctions, 1, -1 do
		local auction = ns.db.auctions[i]
		if auction.auctionID == auctionID and not auction.ended then
			return auction
		end
	end
	return nil
end

-- Only the unsold part of a stack loses its share of the deposit.
local function lose(auction, how, unsold)
	local part = math.min(unsold, auction.quantity) / auction.quantity
	auction.ended = how
	auction.endedAt = time()
	auction.lost = math.floor(auction.deposit * part + 0.5)
end

-- Your auctions list: when each one really ends, and which have sold. A sold row for part of a stack leaves the rest up.
function ns.UpdateOwned(auctionID, status, quantity, timeLeft, at)
	local auction = findOpen(auctionID)
	if not auction then
		return
	end
	if status == 1 then
		if quantity == auction.quantity then
			auction.ended = "sold"
			auction.endedAt = at
		end
	elseif timeLeft then
		auction.expires = at + timeLeft
	end
end

-- Cancelling: AUCTION_CANCELED is no help, it fires for other people's auctions and brings no usable ID for your own.
-- So a cancel counts once you've asked for it and the auction is gone from your list. The request is kept on the
-- record, so it still counts if the list isn't seen until later.
function ns.CaptureCancel(auctionID)
	local auction = findOpen(auctionID)
	if not auction then
		return
	end
	auction.cancelAsked = time()
	auction.cancelUnsold = auction.quantity
	for i = 1, C_AuctionHouse.GetNumOwnedAuctions() do
		local a = C_AuctionHouse.GetOwnedAuctionInfo(i)
		if a and a.auctionID == auctionID and a.status ~= 1 then
			auction.cancelUnsold = a.quantity
		end
	end
end

function ns.CheckOwned()
	local up = {}
	for i = 1, C_AuctionHouse.GetNumOwnedAuctions() do
		local a = C_AuctionHouse.GetOwnedAuctionInfo(i)
		if a then
			if a.status ~= 1 then
				up[a.auctionID] = true
			end
			ns.UpdateOwned(a.auctionID, a.status, a.quantity, a.timeLeftSeconds, time())
		end
	end
	local me = ns.PlayerName()
	for _, auction in ipairs(ns.db.auctions) do
		if auction.cancelAsked and not auction.ended and auction.char == me then
			if not up[auction.auctionID] then
				lose(auction, "cancelled", auction.cancelUnsold)
			elseif time() - auction.cancelAsked > CANCEL_WAIT then
				auction.cancelAsked = nil
			end
		end
	end
end

-- Expired mail has the item but neither an auction ID nor the deposit, so it's matched to a post by item and time.
-- Mail stays in the inbox between looks: one already counted claims its own auction again, and each auction answers
-- for one mail per look, so identical items don't get mixed up.
local firstSeen = {}

-- The game keeps the same daysLeft until it refreshes the inbox, so it's counted from when that value first showed.
-- Values no longer in the inbox are forgotten, so a later mail that happens to show the same one starts afresh.
local function mailArrived(name, daysLeft, seenNow)
	local key = name .. "|" .. daysLeft
	seenNow[key] = firstSeen[key] or time()
	return seenNow[key] - (30 - daysLeft) * 86400
end

local function claim(me, name, count, expired, used)
	local best, bestGap
	for _, auction in ipairs(ns.db.auctions) do
		if auction.char == me and auction.name == name and not used[auction] then
			if auction.mailExpired and math.abs(auction.mailExpired - expired) < SAME_MAIL then
				return auction
			elseif not auction.ended and count <= auction.quantity and expired > auction.posted then
				local gap = auction.expires and math.abs(auction.expires - expired) or expired - auction.posted
				if gap < (auction.expires and EXPIRY_SLACK or MAX_DURATION + EXPIRY_SLACK)
					and (not best or gap < bestGap) then
					best, bestGap = auction, gap
				end
			end
		end
	end
	return best
end

-- A sale's mail names the item and the deposit it pays back, and comes about an hour after the sale. It belongs to an
-- auction the owned list already showed as sold, else to the oldest one still open with that deposit. The whole deposit
-- back means all of it sold; a part-sold stack pays back less and stays open.
local function claimSold(me, name, deposit, arrived, used)
	local known, open
	for _, auction in ipairs(ns.db.auctions) do
		if auction.char == me and auction.name == name and auction.deposit == deposit and not used[auction] then
			if auction.mailSold then
				if math.abs(auction.mailSold - arrived) < SAME_MAIL then
					return auction
				end
			elseif arrived > auction.posted
				and arrived < (auction.expires or auction.posted + MAX_DURATION) + SOLD_DELAY then
				if auction.ended == "sold" then
					known = known or auction
				elseif not auction.ended then
					open = open or auction
				end
			end
		end
	end
	return known or open
end

function ns.CheckAuctionMail()
	local me = ns.PlayerName()
	local used, seenNow = {}, {}
	for index = 1, GetInboxNumItems() do
		local _, _, _, subject, _, _, daysLeft, itemCount, _, _, _, canReply = GetInboxHeaderInfo(index)
		local invoice, soldName, _, _, _, deposit = GetInboxInvoiceInfo(index)
		if invoice == "seller" and soldName then
			local arrived = mailArrived(soldName, daysLeft, seenNow)
			local auction = claimSold(me, soldName, deposit, arrived, used)
			if auction then
				used[auction] = true
				auction.mailSold = auction.mailSold or arrived
				if not auction.ended then
					auction.ended = "sold"
					auction.endedAt = arrived
				end
			end
		elseif subject and not canReply and subject:sub(1, #EXPIRED_PREFIX) == EXPIRED_PREFIX then
			local name
			local count, slots = 0, 0
			for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
				local itemName, _, _, n = GetInboxItem(index, a)
				if itemName then
					name = itemName
					count = count + n
					slots = slots + 1
				end
			end
			if name and slots >= (itemCount or 0) then
				local expired = mailArrived(name, daysLeft, seenNow)
				local auction = claim(me, name, count, expired, used)
				if auction then
					used[auction] = true
					if not auction.ended then
						lose(auction, "expired", count)
						auction.mailExpired = expired
					end
				end
			end
		end
	end
	firstSeen = seenNow
end

-- What this character has lost per item, most first, with the auctions behind it, oldest first.
function ns.LostDeposits(me)
	local byName, list = {}, {}
	for _, auction in ipairs(ns.db.auctions) do
		if auction.char == me and (auction.lost or 0) > 0 then
			local item = byName[auction.name]
			if not item then
				item = { name = auction.name, lost = 0, auctions = {} }
				byName[auction.name] = item
				list[#list + 1] = item
			end
			item.lost = item.lost + auction.lost
			item.auctions[#item.auctions + 1] = auction
		end
	end
	table.sort(list, function(a, b)
		if a.lost ~= b.lost then
			return a.lost > b.lost
		end
		return a.name < b.name
	end)
	return list
end
