-- The window: /iou opens and closes it. Two tabs for the character you're on: Balances, what you and each of your other
-- characters owe, and Auctions, deposits lost per item. Click a line for the transfers or postings behind it.
-- What a tab shows is a list of rows (level, text, amount) built first, then drawn; dev/ledger_check.lua reads the rows.

local _, ns = ...

local WIDTH, HEIGHT = 520, 460
local ROW_HEIGHT = 20
local ROW_WIDTH = WIDTH - 56
local INDENT = { 24, 40, 60 }
-- Balances: green is owed to you, red is owed by you. What you sent is green and what you received red, so a balance is
-- its greens less its reds.
local GREEN, RED = { 0.25, 0.9, 0.35 }, { 1, 0.35, 0.3 }

function ns.Money(copper)
	local gold = math.floor(copper / 10000)
	local silver = math.floor(copper / 100) % 100
	local rest = copper % 100
	local parts = {}
	if gold > 0 then
		parts[#parts + 1] = gold .. "g"
	end
	if silver > 0 then
		parts[#parts + 1] = silver .. "s"
	end
	if rest > 0 or #parts == 0 then
		parts[#parts + 1] = rest .. "c"
	end
	return table.concat(parts, " ")
end

local function when(t)
	return date("%b %d %H:%M", t)
end

local function add(rows, level, text, amount, key, open, color)
	rows[#rows + 1] = {
		level = level, text = text, amount = amount and ns.Money(amount), key = key, open = open, color = color,
	}
end

-- One mail: its line, then its gold and items, stacks of one item at one price together. What came back is left out.
local function addTransfer(rows, me, entry)
	local sent = entry.from == me
	local color = sent and GREEN or RED
	add(rows, 2, when(entry.time) .. "  " .. (sent and "Sent" or "Received"), (ns.EntryValue(entry)), nil, nil, color)
	local gold = (entry.money or 0) - (entry.moneyBack or 0)
	if gold > 0 then
		add(rows, 3, "Gold", gold, nil, nil, color)
	end
	local lines, byKey = {}, {}
	for _, item in ipairs(entry.items) do
		local count = item.count - (item.back or 0)
		if count > 0 then
			local name = item.name or (item.link and item.link:match("%[(.-)%]")) or ("item " .. item.itemID)
			local key = name .. "|" .. item.unit
			if not byKey[key] then
				byKey[key] = { name = name, unit = item.unit, count = 0 }
				lines[#lines + 1] = byKey[key]
			end
			byKey[key].count = byKey[key].count + count
		end
	end
	for _, line in ipairs(lines) do
		add(rows, 3, line.count .. " " .. line.name, line.count * line.unit, nil, nil, color)
	end
end

function ns.BalanceRows(me, isOpen)
	local rows, names = {}, {}
	local balance = ns.Balances(me)
	for name in pairs(balance) do
		names[#names + 1] = name
	end
	table.sort(names)
	for _, name in ipairs(names) do
		local amount = balance[name]
		local key = "balance " .. name
		local open = isOpen(key)
		if amount > 0 then
			add(rows, 1, name .. " owes you", amount, key, open, GREEN)
		elseif amount < 0 then
			add(rows, 1, "You owe " .. name, -amount, key, open, RED)
		else
			add(rows, 1, "You and " .. name .. " are even", nil, key, open)
		end
		if open then
			for i = #ns.db.entries, 1, -1 do
				local entry = ns.db.entries[i]
				if not entry.returned and ((entry.from == me and entry.to == name)
					or (entry.from == name and entry.to == me)) then
					addTransfer(rows, me, entry)
				end
			end
		end
	end
	if #rows == 0 then
		add(rows, 1, "No transfers with your other characters yet.")
	end
	return rows
end

function ns.AuctionRows(me, isOpen)
	local rows = {}
	for _, item in ipairs(ns.LostDeposits(me)) do
		local key = "auction " .. item.name
		local open = isOpen(key)
		add(rows, 1, item.name .. ", " .. #item.auctions .. (#item.auctions == 1 and " auction" or " auctions"),
			item.lost, key, open)
		if open then
			for i = #item.auctions, 1, -1 do
				local auction = item.auctions[i]
				add(rows, 2, when(auction.posted) .. "  " .. auction.quantity .. " posted, " .. auction.ended, auction.lost)
			end
		end
	end
	if #rows == 0 then
		add(rows, 1, "No deposits lost yet.")
	end
	return rows
end

local TABS = {
	{ name = "Balances", rows = ns.BalanceRows },
	{ name = "Auctions", rows = ns.AuctionRows },
}

local frame
local current = TABS[1]
local opened = {} -- lines clicked open, until /reload
local drawn = {}

local function isOpen(key)
	return opened[key]
end

local function getRow(i)
	local row = drawn[i]
	if row then
		return row
	end
	row = CreateFrame("Button", nil, frame.child)
	row:SetSize(ROW_WIDTH, ROW_HEIGHT)
	row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
	row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	row.bg = row:CreateTexture(nil, "BACKGROUND")
	row.bg:SetAllPoints()
	row.bg:SetColorTexture(1, 1, 1, 0.05)
	row.sign = row:CreateTexture(nil, "ARTWORK")
	row.sign:SetSize(14, 14)
	row.sign:SetPoint("LEFT", 4, 0)
	row.amount = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.amount:SetPoint("RIGHT", -6, 0)
	row.amount:SetJustifyH("RIGHT")
	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)
	row:SetScript("OnClick", function(self)
		opened[self.key] = not opened[self.key] or nil
		ns.RefreshWindow()
	end)
	drawn[i] = row
	return row
end

local function drawRow(row, data)
	row.key = data.key
	row:EnableMouse(data.key ~= nil)
	row.bg:SetShown(data.key ~= nil)
	row.sign:SetShown(data.key ~= nil)
	row.sign:SetTexture(data.open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
	local font = data.level == 1 and "GameFontNormal" or data.level == 2 and "GameFontHighlight" or "GameFontDisable"
	row.text:SetFontObject(font)
	row.amount:SetFontObject(font)
	if data.color then
		row.amount:SetTextColor(data.color[1], data.color[2], data.color[3])
	else
		row.amount:SetTextColor(row.text:GetTextColor()) -- rows are reused: back to the font's own
	end
	row.amount:SetText(data.amount or "")
	row.text:ClearAllPoints()
	row.text:SetPoint("LEFT", INDENT[data.level], 0)
	row.text:SetPoint("RIGHT", row.amount, "LEFT", -8, 0)
	row.text:SetText(data.text)
	row:Show()
end

function ns.RefreshWindow()
	if not frame or not frame:IsShown() then
		return
	end
	local me = ns.PlayerName()
	frame.who:SetText(me)
	for _, tab in ipairs(TABS) do
		tab.button.selected:SetShown(tab == current)
	end
	local rows = current.rows(me, isOpen)
	for i, data in ipairs(rows) do
		drawRow(getRow(i), data)
	end
	for i = #rows + 1, #drawn do
		drawn[i]:Hide()
	end
	frame.child:SetHeight(#rows * ROW_HEIGHT)
end

local function build()
	frame = CreateFrame("Frame", "DisorderIOUWindow", UIParent, "BackdropTemplate")
	frame:Hide()
	frame:SetSize(WIDTH, HEIGHT)
	local pos = ns.db.windowPos
	if pos then
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.x, pos.y)
	else
		frame:SetPoint("CENTER")
	end
	frame:SetFrameStrata("HIGH")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		ns.db.windowPos = { x = self:GetLeft(), y = self:GetTop() }
	end)
	-- The same look as Disorder - Item Manager's window.
	frame:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	frame:SetBackdropColor(0.05, 0.05, 0.05, 1)
	table.insert(UISpecialFrames, "DisorderIOUWindow") -- Escape closes it

	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 14, -12)
	title:SetText("Disorder - IOU")
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -2)

	for i, tab in ipairs(TABS) do
		local b = CreateFrame("Button", nil, frame)
		b:SetSize(100, 24)
		b:SetPoint("TOPLEFT", 14 + (i - 1) * 104, -38)
		b.bg = b:CreateTexture(nil, "BACKGROUND")
		b.bg:SetAllPoints()
		b.bg:SetColorTexture(1, 1, 1, 0.06)
		b.selected = b:CreateTexture(nil, "BORDER")
		b.selected:SetAllPoints()
		b.selected:SetColorTexture(1, 0.82, 0, 0.25)
		b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		b.label:SetPoint("CENTER")
		b.label:SetText(tab.name)
		b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		b:SetScript("OnClick", function()
			current = tab
			frame.scroll:SetVerticalScroll(0)
			ns.RefreshWindow()
		end)
		tab.button = b
	end
	frame.who = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	frame.who:SetPoint("TOPRIGHT", -16, -44)
	local line = frame:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(1, 0.82, 0, 0.25)
	line:SetHeight(1)
	line:SetPoint("TOPLEFT", 14, -64)
	line:SetPoint("TOPRIGHT", -14, -64)

	frame.scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
	frame.scroll:SetPoint("TOPLEFT", 14, -72)
	frame.scroll:SetPoint("BOTTOMRIGHT", -34, 14)
	frame.child = CreateFrame("Frame", nil, frame.scroll)
	frame.child:SetSize(ROW_WIDTH, ROW_HEIGHT)
	frame.scroll:SetScrollChild(frame.child)

	frame:SetScript("OnShow", function()
		ns.ResolvePending()
		ns.RefreshWindow()
	end)
end

function ns.ToggleWindow()
	if not frame then
		build()
	end
	frame:SetShown(not frame:IsShown())
end
