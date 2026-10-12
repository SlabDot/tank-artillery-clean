--!strict
-- Game-agnostic progression: XP tracks with derived levels, and point ladders with tiers.
local Tracks = require("@game/ServerScriptService/Modules/ProgressionKit/Tracks")
local Ladder = require("@game/ServerScriptService/Modules/ProgressionKit/Ladder")

export type Tracks = Tracks.Tracks
export type TrackProgress = Tracks.TrackProgress
export type TracksOptions = Tracks.Options
export type Ladder = Ladder.Ladder
export type LadderOptions = Ladder.Options

return {
	Tracks = Tracks,
	Ladder = Ladder,
}
