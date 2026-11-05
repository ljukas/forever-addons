local ADDON_NAME, ns = ...

-- The herb and ore nodes Find Herbs and Find Minerals show, by enUS name: their kind (the tracking
-- icon, "herb" or "ore", when the item has no icon) and the item gathering them gives, whose icon
-- they get. Only names in this list get an icon, so party members, NPCs and quest objects under
-- a minimap probe are left alone. A deliberate copy of the names in ForeverProfessions'
-- Data/GatherNodes.lua: the addons don't depend on each other (ADR 0001).
ns.Nodes = {
	-- Mining
	["Copper Vein"] = { kind = "ore", item = 2770 },
	["Poor Copper Vein"] = { kind = "ore", item = 2770 }, -- Forever-only (seen in game 2026-11-05)
	["Tin Vein"] = { kind = "ore", item = 2771 },
	["Incendicite Mineral Vein"] = { kind = "ore", item = 3340 },
	["Silver Vein"] = { kind = "ore", item = 2775 },
	["Ooze Covered Silver Vein"] = { kind = "ore", item = 2775 },
	["Lesser Bloodstone Deposit"] = { kind = "ore", item = 4278 },
	["Iron Deposit"] = { kind = "ore", item = 2772 },
	["Indurium Mineral Vein"] = { kind = "ore", item = 5833 },
	["Gold Vein"] = { kind = "ore", item = 2776 },
	["Ooze Covered Gold Vein"] = { kind = "ore", item = 2776 },
	["Mithril Deposit"] = { kind = "ore", item = 3858 },
	["Ooze Covered Mithril Deposit"] = { kind = "ore", item = 3858 },
	["Truesilver Deposit"] = { kind = "ore", item = 7911 },
	["Ooze Covered Truesilver Deposit"] = { kind = "ore", item = 7911 },
	["Dark Iron Deposit"] = { kind = "ore", item = 11370 },
	["Small Thorium Vein"] = { kind = "ore", item = 10620 },
	["Ooze Covered Thorium Vein"] = { kind = "ore", item = 10620 },
	["Rich Thorium Vein"] = { kind = "ore", item = 10620 },
	["Ooze Covered Rich Thorium Vein"] = { kind = "ore", item = 10620 },
	["Small Obsidian Chunk"] = { kind = "ore", item = 22202 },
	["Large Obsidian Chunk"] = { kind = "ore", item = 22203 },

	-- Herbalism
	["Peacebloom"] = { kind = "herb", item = 2447 },
	["Silverleaf"] = { kind = "herb", item = 765 },
	["Earthroot"] = { kind = "herb", item = 2449 },
	["Mageroyal"] = { kind = "herb", item = 785 },
	["Briarthorn"] = { kind = "herb", item = 2450 },
	["Stranglekelp"] = { kind = "herb", item = 3820 },
	["Bruiseweed"] = { kind = "herb", item = 2453 },
	["Wild Steelbloom"] = { kind = "herb", item = 3355 },
	["Grave Moss"] = { kind = "herb", item = 3369 },
	["Kingsblood"] = { kind = "herb", item = 3356 },
	["Liferoot"] = { kind = "herb", item = 3357 },
	["Fadeleaf"] = { kind = "herb", item = 3818 },
	["Goldthorn"] = { kind = "herb", item = 3821 },
	["Khadgar's Whisker"] = { kind = "herb", item = 3358 },
	["Wintersbite"] = { kind = "herb", item = 3819 },
	["Firebloom"] = { kind = "herb", item = 4625 },
	["Purple Lotus"] = { kind = "herb", item = 8831 },
	["Arthas' Tears"] = { kind = "herb", item = 8836 },
	["Sungrass"] = { kind = "herb", item = 8838 },
	["Blindweed"] = { kind = "herb", item = 8839 },
	["Ghost Mushroom"] = { kind = "herb", item = 8845 },
	["Gromsblood"] = { kind = "herb", item = 8846 },
	["Golden Sansam"] = { kind = "herb", item = 13464 },
	["Dreamfoil"] = { kind = "herb", item = 13463 },
	["Mountain Silversage"] = { kind = "herb", item = 13465 },
	["Plaguebloom"] = { kind = "herb", item = 13466 },
	["Icecap"] = { kind = "herb", item = 13467 },
	["Black Lotus"] = { kind = "herb", item = 13468 },
}
