--!strict
export type QuestId = number | string
export type Mode = "Chain" | "Set"
export type Filter = { [string]: any }
export type Facts = { [string]: any }

export type Definition = {
	id: QuestId,
	kind: string,
	target: number,
	filter: Filter?,
	rewards: { [string]: any }?,
}

-- A kind with `read` is a value kind (progress = read result, re-read on Refresh).
-- A kind without it is a count kind (progress accumulates from Record).
export type KindSpec = {
	read: ((player: Player, filter: Filter?, quest: Definition) -> number)?,
}

-- Return false (or error) when the reward can't be granted yet; it is kept in State.Pending and retried.
export type RewardHandler = (player: Player, value: any, quest: Definition?) -> boolean?

export type PendingReward = { quest: string, reward: string, value: any }

export type State = {
	Index: number?,
	Progress: { [string]: number },
	Claimed: { [string]: boolean },
	Pending: { PendingReward },
}

export type QuestView = {
	quest: Definition,
	position: number,
	progress: number,
	claimable: boolean,
}

export type Options = {
	name: string,
	mode: Mode?,
	quests: { Definition },
	-- The persisted state table for this board (mutated in place), or nil while the player's data isn't loaded.
	getState: (player: Player) -> any,
	autoClaim: boolean?,
	changedDelay: number?,
	onChanged: ((player: Player) -> ())?,
	onCompleted: ((player: Player, quest: Definition) -> ())?,
	onClaimed: ((player: Player, quest: Definition) -> ())?,
}

export type Entry = { quest: Definition, position: number }

export type BoardData = {
	name: string,
	mode: Mode,
	_options: Options,
	_quests: { Definition },
	_byKey: { [string]: Entry },
	_kinds: { [string]: KindSpec },
	_bound: { [string]: boolean },
	_rewards: { [string]: RewardHandler },
	_connections: { any },
	_scheduled: { [Player]: boolean },
	_claiming: { [Player]: boolean },
	_retrying: { [Player]: boolean },
}

return {}
