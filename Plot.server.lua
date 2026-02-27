local Plots = {}

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local PlotModel = game:GetService("ReplicatedStorage").Models:FindFirstChild("Plot")
local PlotsFolder = workspace:FindFirstChild("Plots")
local BrainrotsManager = require(script.Parent.BrainRotManager)
local PlayerDataModule = require(game.ServerScriptService.ServerLoader.Data.PlayerData)
local utils = require(game.ServerScriptService.ServerLoader.Utils.ServerUtils)
local BrainrotConfigurations = require(game.ServerScriptService.ServerLoader.Configurations.BrainRotConfiguration)
local NotificationEvent = game.ReplicatedStorage.Remotes.Notification

local SlotConnections = {}
local PromptConnections = {}
local CollectConnections = {}
local SlotDebounces = {}

local PlotPos = {
	[1] = CFrame.new(-42.221, 10.549, 168.752),
	[2] = CFrame.new(-6.221, 10.549, 168.752),
	[3] = CFrame.new(33.379, 10.549, 168.752),
	[4] = CFrame.new(69.379, 10.549, 168.752)
}

-- assign the chosen plot to the player
function Plots.Assign(plr : Player, plot : Model)
	if not plot then warn("No free plots available for " .. plr.Name) return end
	plot:SetAttribute("Owner", plr.UserId)
	Plots.BringPlayerToPlot(plr, plot)
end

-- teleport the player to the plot
function Plots.BringPlayerToPlot(plr : Player, plot : Model)
	plr.CharacterAdded:Connect(function(Character)
		Character:PivotTo(plot.Spawn.CFrame)
	end)

	task.wait(0.5)

	if plr.Character then
		plr.Character:PivotTo(plot.Spawn.CFrame)
	end
end

-- return the first free plot
function Plots.GetFreePlot(plr : Player)
	for _,v in pairs(PlotsFolder:GetChildren()) do
		if not v:GetAttribute("Owner") then return v end
	end
end

-- create a new plot
function Plots.Create(Pos : CFrame)
	local Plot = PlotModel:Clone()
	Plot:PivotTo(Pos)
	Plot.Parent = PlotsFolder
end

-- get the plot of the owner
function Plots.GetPlotFromOwner(plr : Player)
	for _,v in pairs(PlotsFolder:GetChildren()) do
		if v:GetAttribute("Owner") == plr.UserId then return v end
	end
end

-- get the owner of the plot
function Plots.GetOwnerFromPlot(plot : Model)
	return Players:GetPlayerByUserId(plot:GetAttribute("Owner"))
end

-- count how many slots are currently occupied on a plot
function Plots.CountOccupiedSlots(plr : Player)
	local plot = Plots.GetPlotFromOwner(plr)
	if not plot then return 0 end
	local count = 0
	local Slots = plot:FindFirstChild("Slots")
	if not Slots then return 0 end
	for _, slot in pairs(Slots:GetChildren()) do
		local slotData = PlayerDataModule.GetSlotData(plr, slot.Name)
		if slotData and slotData.Brainrot and slotData.Brainrot ~= "" then
			count += 1
		end
	end
	return count
end

-- get total money accumulated across all slots
function Plots.GetTotalPendingMoney(plr : Player)
	local PlotData = PlayerDataModule.GetPlotData(plr)
	if not PlotData then return 0 end
	local total = 0
	for _, slotData in pairs(PlotData) do
		if slotData.Money then
			total += slotData.Money
		end
	end
	return total
end

-- collect all money from all slots at once
function Plots.CollectAll(plr : Player)
	local plot = Plots.GetPlotFromOwner(plr)
	if not plot then return end
	local Slots = plot:FindFirstChild("Slots")
	if not Slots then return end

	local totalCollected = 0

	for _, slot in pairs(Slots:GetChildren()) do
		local slotData = PlayerDataModule.GetSlotData(plr, slot.Name)
		if slotData and slotData.Brainrot and slotData.Brainrot ~= "" then
			local money = slotData.Money or 0
			if money > 0 then
				totalCollected += money
				PlayerDataModule.EditPlotSingleData(plr, slot.Name, "Money", money * -1)
				local collectPart = slot:FindFirstChild("Collect")
				if collectPart then
					local gui = collectPart:FindFirstChild("SurfaceGui")
					if gui and gui:FindFirstChild("Money") then
						gui.Money.Text = "0$"
					end
				end
			end
		end
	end

	if totalCollected > 0 then
		PlayerDataModule.EditData(plr, "Money", totalCollected)
		NotificationEvent:FireClient(plr, "Collected all: " .. totalCollected .. "$!", 3, Color3.new(0.568627, 1, 0))
	end
end

-- remove all brainrots from every slot and give them back
function Plots.ClearAll(plr : Player)
	local plot = Plots.GetPlotFromOwner(plr)
	if not plot then return end
	local Slots = plot:FindFirstChild("Slots")
	if not Slots then return end

	for _, slot in pairs(Slots:GetChildren()) do
		local slotData = PlayerDataModule.GetSlotData(plr, slot.Name)
		if slotData and slotData.Brainrot and slotData.Brainrot ~= "" then
			Plots.ClearSlot(plr, slot)
			if SlotConnections[plr] then
				SlotConnections[plr][slot.Name] = nil
			end
			slot:SetAttribute("Money", 0)
		end
	end

	NotificationEvent:FireClient(plr, "All slots cleared!", 3, Color3.new(1, 0.6, 0))
end

-- get stats summary for a player's plot
function Plots.GetPlotStats(plr : Player)
	local occupied = Plots.CountOccupiedSlots(plr)
	local pending = Plots.GetTotalPendingMoney(plr)
	local PlotData = PlayerDataModule.GetPlotData(plr)
	local totalIncome = 0
	if PlotData then
		for _, slotData in pairs(PlotData) do
			if slotData.Brainrot and slotData.Brainrot ~= "" then
				local brainrotData = BrainrotConfigurations.BrainRotList[slotData.Brainrot]
				if brainrotData then
					local multiplier = BrainrotConfigurations.MutationMultipliers[slotData.Mutation or "Normal"] or 1
					totalIncome += brainrotData.Income * multiplier
				end
			end
		end
	end
	return {
		OccupiedSlots = occupied,
		PendingMoney = pending,
		TotalIncomePerSecond = totalIncome
	}
end

-- load the player plot
function Plots.InitData(plr : Player, PlotData)
	if not PlotData then warn("Plot data not found") return end

	local plot = Plots.GetPlotFromOwner(plr)
	if not plot then return end
	local Slots = plot:FindFirstChild("Slots")
	for i,v in pairs(PlotData) do
		if v.Brainrot and v.Brainrot ~= "" then
			local slot = Slots:FindFirstChild(i)
			if not slot then continue end
			local brainrotFolder = game.ReplicatedStorage.Models.Brainrots:FindFirstChild("Normal")
			if not brainrotFolder then continue end
			local brainrotModel = brainrotFolder:FindFirstChild(v.Brainrot)
			if not brainrotModel then continue end
			local Brainrot = brainrotModel:Clone()
			Brainrot.Parent = slot

			local Base = slot:FindFirstChild("Base")
			local TargetY = (Base.Position.Y + (Base.Size.Y/2)) + (Brainrot.PrimaryPart.Size.Y/2)
			local TargetCFrame = CFrame.new(Base.Position.X, TargetY, Base.Position.Z)

			Brainrot:PivotTo(TargetCFrame)

			BrainrotsManager.SetUpUi(Brainrot)

			local Money = PlotData[i].Money

			local CollectPart = slot:FindFirstChild("Collect")
			if not CollectPart then warn("Collect part not found") continue end

			local SurfaceGui = CollectPart:FindFirstChild("SurfaceGui")
			if not SurfaceGui then warn("Surface Gui not found") continue end

			local MoneyLabel = SurfaceGui:FindFirstChild("Money")
			if not MoneyLabel then warn("Money text not found") continue end

			MoneyLabel.Text = (Money or 0) .. "$"

			Plots.StartMoneyLoop(plr, slot)
			Plots.InitCollect(plr, slot)
		end
	end
end

-- start making money
function Plots.StartMoneyLoop(plr : Player, slot : Model)
	if not SlotConnections[plr] then SlotConnections[plr] = {} end

	if SlotConnections[plr][slot.Name] then
		task.cancel(SlotConnections[plr][slot.Name])
		SlotConnections[plr][slot.Name] = nil
	end

	SlotConnections[plr][slot.Name] = task.spawn(function()
		while task.wait(1) do
			if not Players:GetPlayerByUserId(plr.UserId) then break end
			if not PlayerDataModule.GetSlotData(plr, slot.Name) then warn("Slot data not found") break end
			local moneyPerSecond = slot:GetAttribute("Money") or 0
			PlayerDataModule.EditPlotSingleData(plr, slot.Name, "Money", moneyPerSecond)
			local CurrentSlotMoney = PlayerDataModule.GetSlotData(plr, slot.Name).Money or 0
			local collectPart = slot:FindFirstChild("Collect")
			if collectPart then
				local gui = collectPart:FindFirstChild("SurfaceGui")
				if gui and gui:FindFirstChild("Money") then
					gui.Money.Text = CurrentSlotMoney .. "$"
				end
			end
		end
	end)
end

-- put the brainrot model on the slot
function Plots.SpawnVisualBrainrot(slot : Model, BrainrotName : string, Mutation : string)
	local mutFolder = game.ReplicatedStorage.Models.Brainrots:FindFirstChild(Mutation)
	if not mutFolder then return end
	local brainrotModel = mutFolder:FindFirstChild(BrainrotName)
	if not brainrotModel then return end
	local NewBrainrot = brainrotModel:Clone()
	local Base = slot:FindFirstChild("Base")
	local TargetY = (Base.Position.Y + (Base.Size.Y/2)) + (NewBrainrot.PrimaryPart.Size.Y/2)
	local TargetCFrame = CFrame.new(Base.Position.X, TargetY, Base.Position.Z) * (Base.CFrame - Base.Position)

	NewBrainrot.Parent = slot

	for _, part in pairs(NewBrainrot:GetDescendants()) do
		if part:IsA("BasePart") and part ~= NewBrainrot.PrimaryPart then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = NewBrainrot.PrimaryPart
			weld.Part1 = part
			weld.Parent = NewBrainrot.PrimaryPart
		end
	end
	NewBrainrot.PrimaryPart.Anchored = true

	NewBrainrot:PivotTo(TargetCFrame)

	BrainrotsManager.SetUpUi(NewBrainrot, false)
end

-- remove the old brainrot model
function Plots.RemoveVisualBrainrot(slot : Model)
	for _,v in pairs(slot:GetChildren()) do
		if v:IsA("Model") then
			if v.Name ~= "Base" and v.Name ~= "Collect" and v.Name ~= "SpawnPart" then
				v:Destroy()
			end
		end
	end
end

-- init the prompts for the slots
function Plots.InitPrompts(plr : Player, plot : Model)
	local Slots = plot:FindFirstChild("Slots")
	for _,v in pairs(Slots:GetChildren()) do
		local Prompt = Instance.new("ProximityPrompt")
		local SpawnPart = v:FindFirstChild("SpawnPart")
		Prompt.Parent = SpawnPart
		Prompt.ActionText = "Place/Pick Up"
		Prompt.ObjectText = "Brainrot"
		Prompt.HoldDuration = 0.5
		Prompt.RequiresLineOfSight = false

		Prompt.Triggered:Connect(function(TriggerPlr)
			if TriggerPlr == plr then
				local slot = v
				local slotData = PlayerDataModule.GetSlotData(plr, slot.Name)
				if not slotData then return end

				if slotData.Brainrot == "" or not slotData.Brainrot then
					local EquippedTool = plr.Character and plr.Character:FindFirstChildWhichIsA("Tool")
					if not EquippedTool then return end
					local BrainrotName = EquippedTool.Name
					if not BrainrotName then return end

					local Mutation = EquippedTool:GetAttribute("Mutation") or "Normal"

					Plots.SpawnVisualBrainrot(slot, BrainrotName, Mutation)
					Plots.StartMoneyLoop(plr, slot)
					slot:SetAttribute("Money", BrainrotConfigurations.BrainRotList[BrainrotName].Income * BrainrotConfigurations.MutationMultipliers[Mutation])
					PlayerDataModule.EditPlotData(plr, slot.Name, {Brainrot = BrainrotName, Mutation = Mutation, Money = 0})
					EquippedTool:Destroy()
					Plots.InitCollect(plr, slot)
				else
					Plots.ClearSlot(plr, slot)
					if SlotConnections[plr] then
						SlotConnections[plr][slot.Name] = nil
					end
					slot:SetAttribute("Money", 0)
				end
			end
		end)
	end
end

-- let you collect the money
function Plots.InitCollect(plr : Player, slot : Model)
	local CollectPart = slot:FindFirstChild("Collect")
	if not CollectPart then return end

	if not CollectConnections[plr] then CollectConnections[plr] = {} end

	if CollectConnections[plr][slot.Name] then
		CollectConnections[plr][slot.Name]:Disconnect()
		CollectConnections[plr][slot.Name] = nil
	end

	CollectConnections[plr][slot.Name] = CollectPart.Touched:Connect(function(hit)
		local HitPlayer = utils.GetPlayerByHit(hit)
		if HitPlayer == plr then
			if not SlotDebounces[plr] then
				local Money = PlayerDataModule.GetSlotData(plr, slot.Name)
				Money = Money and Money.Money or 0
				if Money <= 0 then return end
				PlayerDataModule.EditData(plr, "Money", Money)
				PlayerDataModule.EditPlotSingleData(plr, slot.Name, "Money", Money * -1)
				local gui = CollectPart:FindFirstChild("SurfaceGui")
				if gui and gui:FindFirstChild("Money") then
					gui.Money.Text = "0$"
				end

				NotificationEvent:FireClient(plr, "Collected " .. Money .. "$!", 3, Color3.new(0.568627, 1, 0))

				SlotDebounces[plr] = true

				task.spawn(function()
					task.wait(0.5)
					SlotDebounces[plr] = nil
				end)
			end
		end
	end)
end

-- remove a brainrot from the slot and give it to the player
function Plots.ClearSlot(plr : Player, slot : Model)
	if CollectConnections[plr] and CollectConnections[plr][slot.Name] then
		CollectConnections[plr][slot.Name]:Disconnect()
		CollectConnections[plr][slot.Name] = nil
	end

	if SlotConnections[plr] and SlotConnections[plr][slot.Name] then
		task.cancel(SlotConnections[plr][slot.Name])
		SlotConnections[plr][slot.Name] = nil
	end

	local SlotData = PlayerDataModule.GetSlotData(plr, slot.Name)
	if not SlotData then return end
	local Money = SlotData.Money or 0

	local mutFolder = game.ReplicatedStorage.Models.Brainrots:FindFirstChild(SlotData.Mutation or "Normal")
	local Brainrot = mutFolder and mutFolder:FindFirstChild(SlotData.Brainrot)

	if Money > 0 then
		PlayerDataModule.EditData(plr, "Money", Money)
		PlayerDataModule.EditPlotSingleData(plr, slot.Name, "Money", Money * -1)
	end

	PlayerDataModule.EditPlotData(plr, slot.Name, {Brainrot = nil, Mutation = nil, Money = 0})

	local Attributes = {["Mutation"] = SlotData.Mutation or "Normal"}

	if Brainrot then
		utils.ToTool(plr, Brainrot, Attributes)
	end

	Plots.RemoveVisualBrainrot(slot)
end

-- init the plot
Players.PlayerAdded:Connect(function(plr)
	task.wait(5)

	SlotConnections[plr] = {}
	CollectConnections[plr] = {}

	Plots.Assign(plr, Plots.GetFreePlot(plr))

	local PlotData = PlayerDataModule.GetPlotData(plr)

	Plots.InitData(plr, PlotData)

	local AssignedPlot = Plots.GetPlotFromOwner(plr)
	if AssignedPlot then
		Plots.InitPrompts(plr, AssignedPlot)
	end
end)

-- clear the connections so no lag over time
Players.PlayerRemoving:Connect(function(plr)
	-- cancel all active money loops
	if SlotConnections[plr] then
		for _, conn in pairs(SlotConnections[plr]) do
			if conn then task.cancel(conn) end
		end
		SlotConnections[plr] = nil
	end

	-- disconnect all collect connections
	if CollectConnections[plr] then
		for _, conn in pairs(CollectConnections[plr]) do
			if conn then conn:Disconnect() end
		end
		CollectConnections[plr] = nil
	end

	SlotDebounces[plr] = nil

	-- free the plot
	local plot = Plots.GetPlotFromOwner(plr)
	if plot then
		plot:SetAttribute("Owner", nil)
	end
end)

for i,v in pairs(PlotPos) do
	Plots.Create(v)
end

return Plots
