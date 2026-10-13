--!strict

local BotConfig = {}

-- Negative so it can never collide with a real account; clients key tanks by userId.
BotConfig.UserId = -1
BotConfig.Name = "Training Bot"
BotConfig.Mode = "Duel"
-- Account level the bot's arsenal is unlocked at.
BotConfig.Level = 5

BotConfig.ThinkSeconds = 1.3
-- Thinking time varies by up to this much either way, so bots never move on a fixed beat.
BotConfig.ThinkJitter = 0.5
-- The barrel sweeps to its aim over this long, relayed like a player's, before the AimSeconds pause.
BotConfig.AimSweepSeconds = 0.6
BotConfig.AimSendGap = 0.1
-- Pause between swinging the barrel and firing, so the human can see the aim.
BotConfig.AimSeconds = 0.35

-- Steepest and flattest barrel the bot tries, in degrees above the horizon toward its target.
BotConfig.AngleLow = 20
BotConfig.AngleHigh = 80
BotConfig.AngleSteps = 13
BotConfig.PowerSteps = 12
-- Simulated shots per server frame while thinking.
BotConfig.PlansPerFrame = 12

-- Chance per turn to spend a limited-ammo weapon instead of the default one.
BotConfig.SpecialChance = 0.45

-- Error added after the best shot is found, so the bot is beatable.
BotConfig.AngleJitter = 4
BotConfig.PowerJitter = 6
-- Each shot a bot has fired shrinks its error by this factor, down to ZeroInFloor of it, so a bot walks its shots in
-- and a match against bots ends instead of trading misses.
BotConfig.ZeroIn = 0.8
BotConfig.ZeroInFloor = 0.3

return BotConfig
