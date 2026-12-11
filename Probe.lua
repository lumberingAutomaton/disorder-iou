-- Probe: records what the game reports around trades, mail in and out, and auction postings, so the next parts of
-- IOU can be designed on facts. It changes nothing in game. Results go to Disorder_IOUDB.probe, written on /reload
-- or logout. Remove this file once those parts are built.

local _, ns = ...

local MAX_LOG = 300
local probe

local function push(list, entry)
	entry.time = entry.time or time()
	entry.char = entry.char or ns.PlayerName()
	list[#list + 1] = entry
	while #list > MAX_LOG do
		table.remove(list, 1)
	end
end

-- Auction posts, cancels and their events have their own list, so nothing else pushes them out.
local AUCTION = {
	PostItem = true, PostCommodity = true, PostAuction = true, CancelAuction = true,
	AUCTION_HOUSE_AUCTION_CREATED = true, AUCTION_HOUSE_AUCTIONS_EXPIRED = true,
	AUCTION_HOUSE_POST_ERROR = true,
}

local function log(kind, data)
	data = data or {}
	data.kind = kind
	push(AUCTION[kind] and probe.auctions or probe.log, data)
end

-- Move auction entries logged before they had their own list.
local function splitLog()
	local rest = {}
	for _, entry in ipairs(probe.log) do
		local list = AUCTION[entry.kind] and probe.auctions or rest
		list[#list + 1] = entry
	end
	probe.log = rest
end

local function pack(...)
	return { n = select("#", ...), ... }
end

-- What's open, to tag a money change by where it happened. MAIL_CLOSED doesn't fire on this client, so the mailbox is
-- read from its window.
local open = {}

local function updateMailOpen()
	open.mail = MailFrame ~= nil and MailFrame:IsShown()
end

-- Money: every change, with what was open and the last thing done.
local lastMoney, lastAction

local function action(name, data)
	lastAction = { name = name, at = time() }
	log(name, data)
end

local function onMoney()
	local now = GetMoney()
	if lastMoney and now ~= lastMoney then
		local windows = {}
		for name, isOpen in pairs(open) do
			if isOpen then
				windows[#windows + 1] = name
			end
		end
		table.sort(windows)
		log("money", {
			delta = now - lastMoney, money = now, open = table.concat(windows, ","),
			lastAction = lastAction and lastAction.name, lastActionAge = lastAction and (time() - lastAction.at),
		})
	end
	lastMoney = now
end

-- Trade: both sides, read at each accept, and the messages around completion.
local function tradeSide(who)
	local side = { items = {} }
	if who == "player" then
		side.money = GetPlayerTradeMoney()
	else
		side.money = GetTargetTradeMoney and GetTargetTradeMoney()
	end
	for i = 1, (MAX_TRADE_ITEMS or 7) do
		local info, link
		if who == "player" then
			info = pack(GetTradePlayerItemInfo(i))
			link = GetTradePlayerItemLink(i)
		else
			info = pack(GetTradeTargetItemInfo(i))
			link = GetTradeTargetItemLink(i)
		end
		if info[1] then
			side.items[#side.items + 1] = { slot = i, info = info, link = link }
		end
	end
	return side
end

local function tradeSnapshot(reason, ...)
	log("trade", {
		reason = reason, args = pack(...), partner = GetUnitName("NPC", true), partnerName = pack(UnitName("NPC")),
		mine = tradeSide("player"), theirs = tradeSide("target"),
	})
end

-- Mail: every send, and every take from the inbox with the mail's header and any auction invoice.
local function mailHeader(index)
	return {
		header = pack(GetInboxHeaderInfo(index)),
		invoice = pack(GetInboxInvoiceInfo(index)),
	}
end

local function onSendMail(recipient, subject)
	local send = { recipient = recipient, subject = subject, money = GetSendMailMoney(), items = {} }
	for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
		if HasSendMailItem(i) then
			send.items[#send.items + 1] = { slot = i, info = pack(GetSendMailItem(i)), link = GetSendMailItemLink(i) }
		end
	end
	action("SendMail", send)
end

local function onTake(name)
	return function(index, attachment)
		local data = mailHeader(index)
		data.index = index
		data.attachment = attachment
		if attachment then
			data.item = pack(GetInboxItem(index, attachment))
			data.link = GetInboxItemLink(index, attachment)
		end
		action(name, data)
	end
end

-- Auction mail in the inbox, once each: sold, expired, cancelled, outbid.
local seenMail = {}

local function scanInbox()
	for index = 1, GetInboxNumItems() do
		local data = mailHeader(index)
		local h = data.header
		local key = table.concat({ tostring(h[3]), tostring(h[4]), tostring(h[5]), string.format("%.3f", h[7] or 0) },
			"|")
		if h[4] ~= "Retrieving data" and not seenMail[key] then
			seenMail[key] = true
			data.items = {}
			for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
				local item = pack(GetInboxItem(index, a))
				if item[1] then
					data.items[#data.items + 1] = { slot = a, info = item, link = GetInboxItemLink(index, a) }
				end
			end
			log("inbox", data)
		end
	end
end

-- Auctions: posting, with the deposit as the game calculates it, and your own auctions list.
local function itemFrom(location)
	local ok, link = pcall(C_Item.GetItemLink, location)
	local ok2, itemID = pcall(C_Item.GetItemID, location)
	return ok and link or nil, ok2 and itemID or nil
end

local function onPostItem(location, duration, quantity, bid, buyout)
	local link, itemID = itemFrom(location)
	local ok, deposit = pcall(C_AuctionHouse.CalculateItemDeposit, location, duration, quantity)
	action("PostItem", { link = link, itemID = itemID, duration = duration, quantity = quantity, bid = bid,
		buyout = buyout, deposit = ok and deposit or ("error: " .. tostring(deposit)) })
end

local function onPostCommodity(location, duration, quantity, unitPrice)
	local link, itemID = itemFrom(location)
	local ok, deposit = pcall(C_AuctionHouse.CalculateCommodityDeposit, itemID, duration, quantity)
	action("PostCommodity", { link = link, itemID = itemID, duration = duration, quantity = quantity,
		unitPrice = unitPrice, deposit = ok and deposit or ("error: " .. tostring(deposit)) })
end

local function onCancel(auctionID)
	local ok, cost = pcall(C_AuctionHouse.GetCancelCost, auctionID)
	action("CancelAuction", { auctionID = auctionID, cancelCost = ok and cost or nil })
end

local lastOwned

local function ownedSnapshot()
	local list = {}
	for i = 1, C_AuctionHouse.GetNumOwnedAuctions() do
		local a = C_AuctionHouse.GetOwnedAuctionInfo(i)
		if a then
			list[#list + 1] = {
				auctionID = a.auctionID, link = a.itemLink, itemID = a.itemKey and a.itemKey.itemID,
				status = a.status, quantity = a.quantity, timeLeftSeconds = a.timeLeftSeconds, timeLeft = a.timeLeft,
				bid = a.bidAmount, buyout = a.buyoutAmount,
			}
		end
	end
	local parts = {}
	for _, a in ipairs(list) do
		parts[#parts + 1] = a.auctionID .. ":" .. tostring(a.status) .. ":" .. tostring(a.quantity)
	end
	local key = table.concat(parts, ",")
	if key ~= lastOwned then
		lastOwned = key
		log("owned", { auctions = list })
	end
end

local frame = CreateFrame("Frame")
local events = {
	"PLAYER_LOGIN", "PLAYER_MONEY",
	"TRADE_SHOW", "TRADE_CLOSED", "TRADE_ACCEPT_UPDATE", "TRADE_REQUEST_CANCEL", "UI_INFO_MESSAGE", "UI_ERROR_MESSAGE",
	"MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE", "MAIL_SEND_SUCCESS", "MAIL_FAILED",
	"AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_AUCTION_CREATED",
	"AUCTION_HOUSE_AUCTIONS_EXPIRED", "AUCTION_HOUSE_POST_ERROR", "OWNED_AUCTIONS_UPDATED",
	"MERCHANT_SHOW", "MERCHANT_CLOSED",
}
for _, e in ipairs(events) do
	pcall(frame.RegisterEvent, frame, e)
end

local windows = {
	TRADE_SHOW = { "trade", true }, TRADE_CLOSED = { "trade", false },
	AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction", false },
	MERCHANT_SHOW = { "merchant", true }, MERCHANT_CLOSED = { "merchant", false },
}

frame:SetScript("OnEvent", function(_, event, ...)
	if event == "PLAYER_LOGIN" then
		Disorder_IOUDB.probe = Disorder_IOUDB.probe or {}
		probe = Disorder_IOUDB.probe
		probe.log = probe.log or {}
		probe.auctions = probe.auctions or {}
		splitLog()
		probe.client = {
			hasTargetTradeMoney = GetTargetTradeMoney ~= nil,
			hasInvoiceInfo = GetInboxInvoiceInfo ~= nil,
			hasCAuctionHouse = C_AuctionHouse ~= nil,
			hasLegacyPostAuction = PostAuction ~= nil,
			hasMaxTradeItems = MAX_TRADE_ITEMS,
		}
		lastMoney = GetMoney()
		hooksecurefunc("SendMail", onSendMail)
		hooksecurefunc("TakeInboxMoney", onTake("TakeInboxMoney"))
		hooksecurefunc("TakeInboxItem", onTake("TakeInboxItem"))
		hooksecurefunc("AutoLootMailItem", onTake("AutoLootMailItem"))
		if C_AuctionHouse then
			hooksecurefunc(C_AuctionHouse, "PostItem", onPostItem)
			hooksecurefunc(C_AuctionHouse, "PostCommodity", onPostCommodity)
			hooksecurefunc(C_AuctionHouse, "CancelAuction", onCancel)
		end
		if PostAuction then
			hooksecurefunc("PostAuction", function(...)
				action("PostAuction", { args = pack(...) })
			end)
		end
		return
	end
	if not probe then
		return
	end
	local window = windows[event]
	if window then
		open[window[1]] = window[2]
	end
	updateMailOpen()
	if event == "PLAYER_MONEY" then
		onMoney()
	elseif event == "TRADE_ACCEPT_UPDATE" or event == "TRADE_SHOW" then
		tradeSnapshot(event, ...)
	elseif event == "UI_INFO_MESSAGE" or event == "UI_ERROR_MESSAGE" then
		if open.trade or open.mail or open.auction then
			log(event, { args = pack(...) })
		end
	elseif event == "MAIL_INBOX_UPDATE" then
		scanInbox()
	elseif event == "OWNED_AUCTIONS_UPDATED" then
		ownedSnapshot()
	else
		log(event, { args = pack(...) })
	end
end)
