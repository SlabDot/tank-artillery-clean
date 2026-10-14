--!strict
local PartyConfig = {
	MaxSize = 4,
	InviteSeconds = 30,
	InviteCooldownSeconds = 2,
	-- After a player turns an invite down or lets it run out, the same leader can't invite them again for this long.
	DeclineCooldownSeconds = 60,
	-- A member who drops out of the game (a crash, a lost connection) is put back in their party on rejoining within
	-- this long.
	RejoinGraceSeconds = 60,
	SyncGapSeconds = 2,
	VisibleSlots = 4,
	-- Extra reward share per friend in the same server (FriendBoostService).
	FriendBoostPerFriend = 0.05,
}

return PartyConfig
