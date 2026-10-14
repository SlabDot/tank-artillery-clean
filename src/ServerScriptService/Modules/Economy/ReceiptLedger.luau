--!strict
-- Idempotent developer-product receipts over ProfileService meta tags. The purchase id is stored in
-- the same save as the grant, and PurchaseGranted is returned only once that save is confirmed,
-- so a crash before the save re-delivers the receipt and a crash after it cannot grant twice.
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local ReceiptLedger = {}

local TAG = "ProcessedPurchaseIds"
local HISTORY_SIZE = 50
local SAVE_WAIT_SECONDS = 60
local POLL_SECONDS = 0.25

local log = Log.new("ReceiptLedger")

local function savedIds(profile: any): { string }?
	local latest = profile.MetaData and profile.MetaData.MetaTagsLatest
	local ids = latest and latest[TAG]
	return if type(ids) == "table" then ids else nil
end

local function isSaved(profile: any, purchaseId: string): boolean
	local ids = savedIds(profile)
	return ids ~= nil and table.find(ids, purchaseId) ~= nil
end

-- `grant` must not yield, so the grant and the purchase id always land in the same save.
function ReceiptLedger.Process(profile: any, purchaseId: string, grant: () -> boolean): Enum.ProductPurchaseDecision
	if not profile or not profile:IsActive() then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local tags = profile.MetaData.MetaTags
	local ids = tags[TAG]
	if type(ids) ~= "table" then
		ids = {}
		tags[TAG] = ids
	end
	if not table.find(ids, purchaseId) then
		local ok, granted = pcall(grant)
		if not ok then
			log:Error(
				"grant for purchase %s errored; anything paid before the error is paid again on the retry: %s",
				purchaseId,
				tostring(granted)
			)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		if not granted then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		while #ids >= HISTORY_SIZE do
			table.remove(ids, 1)
		end
		table.insert(ids, purchaseId)
		profile:Save()
	end

	local waited = 0
	while not isSaved(profile, purchaseId) do
		if not profile:IsActive() or waited >= SAVE_WAIT_SECONDS then
			log:Warn("purchase %s granted but its save is unconfirmed after %.1fs; receipt left for a retry", purchaseId, waited)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		task.wait(POLL_SECONDS)
		waited += POLL_SECONDS
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

return ReceiptLedger
