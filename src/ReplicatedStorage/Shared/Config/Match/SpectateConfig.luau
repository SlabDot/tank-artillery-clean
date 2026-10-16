--!strict

-- Watching a match in progress on this server without playing in it (WatchService). Admins skip every limit here.
local SpectateConfig = {}

SpectateConfig.Enabled = true
SpectateConfig.MaxWatchersPerMatch = 8
-- Which matches the PLAY HERE list offers, by RoundService practice kind; "Real" is a queued match (no kind).
SpectateConfig.Watchable = {
	Real = true,
	Custom = true,
	Bot = true,
	Stage = true,
	Solo = false,
	First = false,
}
SpectateConfig.TestRange = false
-- A game from a friends-only room can be watched only by a friend of one of its players; false hides it from everyone.
SpectateConfig.FriendsOnlyByFriends = true
-- Seconds between a player's watch requests, and between their asks for the list of games in progress.
SpectateConfig.RequestGap = 1
SpectateConfig.ListGap = 2
-- Seconds between PLAY HERE's asks for that list while it is open.
SpectateConfig.ListRefreshSeconds = 5
-- Seconds between an admin panel's asks for everyone's state.
SpectateConfig.AdminListGap = 1

return SpectateConfig
