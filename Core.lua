-- Setup: the save, who you are, and the game events the ledger listens to.

local ADDON, ns = ...

-- An Auctionator price older than this many days is treated like no price: vendor price, pending.
ns.STALE_DAYS = 7

-- Forever characters have surnames; UnitName returns it where a realm would be. Mail uses "First Surname".
function ns.FullName(first, surname)
	if surname and surname ~= "" then
		return first .. " " .. surname
	end
	return first
end

function ns.PlayerName()
	return ns.FullName(UnitName("player"))
end

-- Whole days since the epoch, the unit Auctionator's price age is counted in.
function ns.Day(t)
	return math.floor((t or time()) / 86400)
end

-- The character a To: field or a mail sender names, if it's one of yours: the full name in any case, or a first name
-- alone when only one of your characters has it.
function ns.FindCharacter(typed)
	if type(typed) ~= "string" then
		return nil
	end
	typed = typed:match("^%s*(.-)%s*$"):lower()
	local byFirst
	local count = 0
	for name in pairs(ns.db.chars) do
		if name:lower() == typed then
			return name
		end
		if name:match("^%S+"):lower() == typed then
			byFirst = name
			count = count + 1
		end
	end
	if count == 1 then
		return byFirst
	end
	return nil
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("MAIL_SEND_SUCCESS")
frame:RegisterEvent("MAIL_FAILED")
frame:RegisterEvent("MAIL_INBOX_UPDATE")
frame:RegisterEvent("AUCTION_HOUSE_AUCTION_CREATED")
frame:RegisterEvent("AUCTION_HOUSE_POST_ERROR")
frame:RegisterEvent("AUCTION_HOUSE_CLOSED")
frame:RegisterEvent("OWNED_AUCTIONS_UPDATED")

frame:SetScript("OnEvent", function(_, event, ...)
	if event == "ADDON_LOADED" then
		if ... ~= ADDON then
			return
		end
		Disorder_IOUDB = Disorder_IOUDB or {}
		local db = Disorder_IOUDB
		db.chars = db.chars or {}
		db.entries = db.entries or {}
		db.returnsSeen = db.returnsSeen or {}
		db.auctions = db.auctions or {}
		ns.db = db
		hooksecurefunc("SendMail", ns.CaptureSend)
		hooksecurefunc(C_AuctionHouse, "PostItem", ns.CapturePostItem)
		hooksecurefunc(C_AuctionHouse, "PostCommodity", ns.CapturePostCommodity)
		hooksecurefunc(C_AuctionHouse, "CancelAuction", ns.CaptureCancel)
	elseif event == "PLAYER_LOGIN" then
		local _, class = UnitClass("player")
		local me = ns.db.chars[ns.PlayerName()] or {}
		me.guid = UnitGUID("player")
		me.class = class
		me.level = UnitLevel("player")
		me.lastSeen = time()
		ns.db.chars[ns.PlayerName()] = me
		ns.ResolvePending()
	elseif event == "MAIL_SEND_SUCCESS" then
		ns.CommitSend()
	elseif event == "MAIL_FAILED" then
		ns.DropSend()
	elseif event == "MAIL_INBOX_UPDATE" then
		ns.CheckReturns()
		ns.CheckAuctionMail()
	elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
		ns.CommitPost(...)
	elseif event == "AUCTION_HOUSE_POST_ERROR" then
		ns.DropPost()
	elseif event == "AUCTION_HOUSE_CLOSED" then
		ns.DropPost()
	elseif event == "OWNED_AUCTIONS_UPDATED" then
		ns.CheckOwned()
	end
	ns.RefreshWindow()
end)
