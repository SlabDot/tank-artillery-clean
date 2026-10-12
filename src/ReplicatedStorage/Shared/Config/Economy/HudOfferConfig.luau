--!strict
-- The offer card under the lobby's party panel: the limited Starter Pack while it runs (its length is
-- ProfileTemplate's StarterPack.Remaining), then a featured offer that changes every RotateSeconds.

local HudOfferConfig = {}

HudOfferConfig.RotateSeconds = 120
-- Crates featured for accounts that may buy them, in this order (CrateConfig ids; disabled ones are skipped).
-- The Weapons Crate comes round most often; the skin and blast crates are rarer features.
HudOfferConfig.Crates = { "Weapon", "War", "Weapon", "Skin", "Weapon", "FreeSkin", "Weapon", "Explosion", "Weapon", "FreeExplosion" }
-- The countdown turns red and the card shakes gently in the starter offer's last this-many seconds.
HudOfferConfig.HurrySeconds = 120
-- A shine sweeps the card this often while it shows.
HudOfferConfig.ShineSeconds = 5

return HudOfferConfig
