#!/bin/sh
# Fail if any addon file reads or writes a global that isn't a known WoW API, Lua library or the addon's own.
# Catches a local declared below the function that uses it. Usage: sh dev/check_globals.sh (from the addon folder).
# Add new legitimate names to ALLOWED.
ALLOWED="ipairs pairs print pcall time tostring type table string math
CreateFrame hooksecurefunc UnitName UnitClass UnitLevel UnitGUID C_Item Auctionator SlashCmdList
GetSendMailMoney HasSendMailItem GetSendMailItem GetSendMailItemLink ATTACHMENTS_MAX_SEND
GetInboxNumItems GetInboxHeaderInfo GetInboxItem ATTACHMENTS_MAX_RECEIVE
Disorder_IOUDB SLASH_DISORDERIOU1
select GetMoney GetUnitName GetPlayerTradeMoney GetTargetTradeMoney GetTradePlayerItemInfo GetTradePlayerItemLink
GetTradeTargetItemInfo GetTradeTargetItemLink MAX_TRADE_ITEMS GetInboxInvoiceInfo GetInboxItemLink C_AuctionHouse
PostAuction MailFrame AUCTION_EXPIRED_MAIL_SUBJECT
UIParent UISpecialFrames date"
status=0
for f in *.lua; do
	luac -p "$f" || { status=1; continue; }
	for name in $(luac -p -l "$f" | grep -E '(GET|SET)TABUP.*_ENV' | grep -oE '"[A-Za-z_][A-Za-z_0-9]*"' | tr -d '"' | sort -u); do
		case " $(echo $ALLOWED) " in
			*" $name "*) ;;
			*) echo "$f: unexpected global '$name'"; status=1 ;;
		esac
	done
done
[ $status -eq 0 ] && echo "globals OK"
exit $status
