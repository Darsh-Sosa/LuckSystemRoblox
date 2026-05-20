--[[
	Connected Discord-Github
	Dicord Username: devlapar.
	Roblox Username: Devlapar
	CHAT COMMANDS:
	!roll
	!luck 5
	!luck 10   -- maximum allowed luck
	!inventory
	!stats
	!reset
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local TextService = game:GetService("TextService")

math.randomseed(tick())

-- DataStore used to save player progress
local DataStore = DataStoreService:GetDataStore("LuckSystemDataV1")

-- Create or get RemoteEvent used for GUI integration if needed later
local RollEvent = ReplicatedStorage:FindFirstChild("RollItem")
if not RollEvent then
	RollEvent = Instance.new("RemoteEvent")
	RollEvent.Name = "RollItem"
	RollEvent.Parent = ReplicatedStorage
end

-- Create or get RemoteEvent used to send inventory to the client
local InventoryEvent = ReplicatedStorage:FindFirstChild("InventoryUpdate")
if not InventoryEvent then
	InventoryEvent = Instance.new("RemoteEvent")
	InventoryEvent.Name = "InventoryUpdate"
	InventoryEvent.Parent = ReplicatedStorage
end

-- Configuration settings
local Settings = {
	Cooldown = 1,                 -- Seconds between rolls
	PityStart = 25,               -- Pity bonus starts after this many failed rolls
	PityGuarantee = 100,          -- Guarantees Legendary or better
	LegendaryWeightThreshold = 5, -- RarityOrder value for Legendary
	MaxLuck = 10,                 -- !luck cannot exceed this value

	AnnouncementRarities = {
		Legendary = true,
		Mythic = true,
		Secret = true
	}
}

-- Loot table.
-- Name must exactly match an object inside ReplicatedStorage.Items
-- Weight determines how common the item is.
local LootTable = {
	{Name = "Sword1", Rarity = "Common",    Weight = 6000},
	{Name = "Sword2", Rarity = "Common",    Weight = 4000},
	{Name = "Sword3", Rarity = "Uncommon",  Weight = 2500},
	{Name = "Sword4", Rarity = "Rare",      Weight = 1000},
	{Name = "Sword5", Rarity = "Epic",      Weight = 400},
	{Name = "Sword6", Rarity = "Legendary", Weight = 90},
	{Name = "Sword7", Rarity = "Mythic",    Weight = 9},
	{Name = "Sword8", Rarity = "Secret",    Weight = 1}
}

-- Rarity ranking
local RarityOrder = {
	Common = 1,
	Uncommon = 2,
	Rare = 3,
	Epic = 4,
	Legendary = 5,
	Mythic = 6,
	Secret = 7
}

-- Runtime storage
local PlayerData = {}
local LastRollTime = {}

-- Creates a blank data table for new players
local function GetDefaultData()
	return {
		Luck = 1,
		Rolls = 0,
		Pity = 0,
		Inventory = {},
		Stats = {
			Common = 0,
			Uncommon = 0,
			Rare = 0,
			Epic = 0,
			Legendary = 0,
			Mythic = 0,
			Secret = 0
		}
	}
end

-- Returns the player's data table
local function GetData(player)
	if not PlayerData[player] then
		PlayerData[player] = GetDefaultData()
	end
	return PlayerData[player]
end

-- Saves player data to DataStore
local function SaveData(player)
	local data = PlayerData[player]
	if not data then
		return
	end

	local success, err = pcall(function()
		DataStore:SetAsync(player.UserId, data)
	end)

	if not success then
		warn("Failed to save data for " .. player.Name .. ": " .. tostring(err))
	end
end

-- Loads player data from DataStore
local function LoadData(player)
	local data = GetDefaultData()

	local success, result = pcall(function()
		return DataStore:GetAsync(player.UserId)
	end)

	if success and type(result) == "table" then
		for key, value in pairs(result) do
			data[key] = value
		end
	end

	PlayerData[player] = data
end

-- Creates leaderstats visible on the Roblox leaderboard
local function SetupLeaderstats(player)
	local data = GetData(player)

	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	leaderstats.Parent = player

	local rolls = Instance.new("IntValue")
	rolls.Name = "Rolls"
	rolls.Value = data.Rolls
	rolls.Parent = leaderstats

	local luck = Instance.new("NumberValue")
	luck.Name = "Luck"
	luck.Value = data.Luck
	luck.Parent = leaderstats
end

-- Updates leaderboard values
local function UpdateLeaderstats(player)
	local data = GetData(player)
	local leaderstats = player:FindFirstChild("leaderstats")

	if not leaderstats then
		return
	end

	local rolls = leaderstats:FindFirstChild("Rolls")
	if rolls then
		rolls.Value = data.Rolls
	end

	local luck = leaderstats:FindFirstChild("Luck")
	if luck then
		luck.Value = data.Luck
	end
end

-- Adds item to inventory count and clones the matching object from ReplicatedStorage.Items
local function AddToInventory(player, itemName)
	local data = GetData(player)

	if not data.Inventory[itemName] then
		data.Inventory[itemName] = 0
	end

	data.Inventory[itemName] += 1

	local itemsFolder = ReplicatedStorage:FindFirstChild("Items")
	if not itemsFolder then
		warn("ReplicatedStorage.Items folder not found")
		return
	end

	local item = itemsFolder:FindFirstChild(itemName)
	if not item then
		warn("Item '" .. itemName .. "' not found in ReplicatedStorage.Items")
		return
	end

	local clone = item:Clone()
	clone.Parent = player:WaitForChild("Backpack")
end

-- Sends inventory data to the client (optional for future GUI use)
local function SendInventory(player)
	local data = GetData(player)
	InventoryEvent:FireClient(player, data.Inventory, data.Stats)
end

-- Checks if an item is Legendary or better
local function IsLegendaryOrBetter(entry)
	return RarityOrder[entry.Rarity] >= Settings.LegendaryWeightThreshold
end

-- Returns the eligible pool of items to roll from
local function GetEligiblePool(forceLegendary)
	local pool = {}

	for _, entry in ipairs(LootTable) do
		if not forceLegendary or IsLegendaryOrBetter(entry) then
			table.insert(pool, entry)
		end
	end

	return pool
end

-- Calculates adjusted weight based on luck and pity
local function GetModifiedWeight(entry, luckMultiplier, pity)
	local weight = entry.Weight

	-- Balanced luck scaling
	if entry.Rarity == "Uncommon" then
		weight *= 1 + (luckMultiplier - 1) * 0.10
	elseif entry.Rarity == "Rare" then
		weight *= 1 + (luckMultiplier - 1) * 0.25
	elseif entry.Rarity == "Epic" then
		weight *= 1 + (luckMultiplier - 1) * 0.50
	elseif entry.Rarity == "Legendary" then
		weight *= 1 + (luckMultiplier - 1) * 1.00
	elseif entry.Rarity == "Mythic" then
		weight *= 1 + (luckMultiplier - 1) * 2.00
	elseif entry.Rarity == "Secret" then
		weight *= 1 + (luckMultiplier - 1) * 3.00
	end

	-- Pity bonus for Epic and above
	if pity >= Settings.PityStart then
		local bonus = 1 + (pity - Settings.PityStart) * 0.05
		if RarityOrder[entry.Rarity] >= RarityOrder.Epic then
			weight *= bonus
		end
	end

	return weight
end

-- Weighted random selection
local function SelectWeighted(pool, luckMultiplier, pity)
	local totalWeight = 0

	for _, entry in ipairs(pool) do
		totalWeight += GetModifiedWeight(entry, luckMultiplier, pity)
	end

	local randomValue = math.random() * totalWeight
	local cumulative = 0

	for _, entry in ipairs(pool) do
		cumulative += GetModifiedWeight(entry, luckMultiplier, pity)
		if randomValue <= cumulative then
			return entry
		end
	end

	return pool[#pool]
end

-- Announces rare drops in Output
local function BroadcastRareDrop(player, entry)
	if Settings.AnnouncementRarities[entry.Rarity] then
		print("[GLOBAL ANNOUNCEMENT] " .. player.Name ..
			" rolled " .. entry.Name ..
			" [" .. entry.Rarity .. "]!")
	end
end

-- Filters text before processing commands
local function FilterText(player, text)
	local success, result = pcall(function()
		local filter = TextService:FilterStringAsync(text, player.UserId)
		return filter:GetNonChatStringForBroadcastAsync()
	end)

	if success then
		return result
	end

	return text
end

-- Performs one loot roll
local function PerformRoll(player)
	local now = tick()

	-- Cooldown protection
	if LastRollTime[player] and now - LastRollTime[player] < Settings.Cooldown then
		return
	end

	LastRollTime[player] = now

	local data = GetData(player)

	-- Force Legendary or better if pity reached guarantee threshold
	local forceLegendary = data.Pity >= Settings.PityGuarantee
	local pool = GetEligiblePool(forceLegendary)

	-- Select item
	local entry = SelectWeighted(pool, data.Luck, data.Pity)

	-- Update stats
	data.Rolls += 1

	if IsLegendaryOrBetter(entry) then
		data.Pity = 0
	else
		data.Pity += 1
	end

	AddToInventory(player, entry.Name)

	data.Stats[entry.Rarity] += 1

	-- Update displays
	UpdateLeaderstats(player)
	SendInventory(player)
	BroadcastRareDrop(player, entry)

	-- Print result to Output
	print(player.Name .. " rolled " .. entry.Name .. " [" .. entry.Rarity .. "]")

	-- Send result to client if a GUI is added later
	RollEvent:FireClient(
		player,
		entry.Name,
		entry.Rarity,
		data.Inventory[entry.Name],
		data.Pity,
		data.Rolls
	)
end

-- Handles chat commands
local function HandleCommand(player, message)
	local lower = string.lower(message)

	-- Roll an item
	if lower == "!roll" then
		PerformRoll(player)
		return
	end

	-- Set luck (maximum 10)
	if string.sub(lower, 1, 6) == "!luck " then
		local value = tonumber(string.sub(message, 7))

		if value and value > 0 then
			if value > Settings.MaxLuck then
				value = Settings.MaxLuck
			end

			local data = GetData(player)
			data.Luck = value

			UpdateLeaderstats(player)

			print(player.Name .. " set luck to " .. value .. "x")
		end

		return
	end

	-- Print inventory
	if lower == "!inventory" then
		local data = GetData(player)

		print("=== " .. player.Name .. "'s Inventory ===")
		for itemName, amount in pairs(data.Inventory) do
			print(amount .. "x " .. itemName)
		end

		return
	end

	-- Print rarity stats
	if lower == "!stats" then
		local data = GetData(player)

		print("=== " .. player.Name .. "'s Stats ===")
		for rarity, amount in pairs(data.Stats) do
			print(rarity .. ": " .. amount)
		end

		return
	end

	-- Reset data
	if lower == "!reset" then
		PlayerData[player] = GetDefaultData()

		UpdateLeaderstats(player)
		SendInventory(player)

		print(player.Name .. " reset their data")
		return
	end
end

-- Player joined
Players.PlayerAdded:Connect(function(player)
	LoadData(player)
	SetupLeaderstats(player)
	SendInventory(player)

	player.Chatted:Connect(function(message)
		local filtered = FilterText(player, message)
		HandleCommand(player, filtered)
	end)
end)

-- Player leaving
Players.PlayerRemoving:Connect(function(player)
	SaveData(player)
	PlayerData[player] = nil
	LastRollTime[player] = nil
end)

-- Save everyone when server shuts down
game:BindToClose(function()
	for _, player in ipairs(Players:GetPlayers()) do
		SaveData(player)
	end
end)

-- Allows GUI buttons to trigger rolls
RollEvent.OnServerEvent:Connect(function(player)
	PerformRoll(player)
end)

-- Autosave every 60 seconds
while true do
	task.wait(60)

	for _, player in ipairs(Players:GetPlayers()) do
		SaveData(player)
	end
end
