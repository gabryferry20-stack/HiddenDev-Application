local Plots = {}


--varaibles etc--
local Players = game:GetService("Players")
local PlotModel = game:GetService("ReplicatedStorage").Models:FindFirstChild("Plot")
local PlotsFolder = workspace:FindFirstChild("Plots")
local BrainrotsManager = require(script.Parent.BrainRotManager)
local PlayerDataModule = require(game.ServerScriptService.ServerLoader.Data.PlayerData)
local utils = require(game.ServerScriptService.ServerLoader.Utils.ServerUtils)
local BrainrotConfigurations = require(game.ServerScriptService.ServerLoader.Configurations.BrainRotConfiguration)

local SlotConnections = {}
local PromptConnections = {}
local CollectConnections = {}

--assign the chosen plot to the plr--
function Plots.Assign(plr : Player, plot : Model)
	plot:SetAttribute("Owner", plr.UserId)
	Plots.BringPlayerToPlot(plr, plot)
end


--teleport the plr to the plot--
function Plots.BringPlayerToPlot(plr : Player, plot : Model)
	plr.CharacterAdded:Connect(function(Character)
		Character:PivotTo(plot.Spawn.CFrame)
	end)
end


--return the first free plot--
function Plots.GetFreePlot(plr : Player)
	for _,v in pairs(PlotsFolder:GetChildren()) do
		if not v:GetAttribute("Owner") then return v end
	end	
end

--create a nre plot--
function Plots.Create(Pos : CFrame)
	local Plot = PlotModel:Clone()
	Plot:PivotTo(Pos)
	Plot.Parent = PlotsFolder
end



--get the plot of the owner--
function Plots.GetPlotFromOwner(plr : Player)
	for _,v in pairs(PlotsFolder:GetChildren()) do
		if v:GetAttribute("Owner") == plr.UserId then return v end
	end
end


--get the owner of the plot--
function Plots.GetOwnerFromPlot(plot : Model)
	return Players:GetPlayerByUserId(plot:GetAttribute("Owner"))
end


--load the player plot--
function Plots.InitData(plr : Player, PlotData)
	
	if not PlotData then warn("Plot data not found") return end
	
	local plot = Plots.GetPlotFromOwner(plr)
	local Slots = plot:FindFirstChild("Slots")
	for i,v in pairs(PlotData) do
		local slot = Slots:FindFirstChild(i)
		local Brainrot = game.ReplicatedStorage.Models.Brainrots:FindFirstChild(v.Name):Clone()
		Brainrot.Parent = slot
		
		local Base = slot:FindFirstChild("Base")
		local TargetY = (Base.Position.Y + (Base.Size.Y/2)) + (Brainrot.PrimaryPart.Size.Y/2)
		local TargetCFrame = CFrame.new(Base.Position.X, TargetY, Base.Position.Z) * Base.CFrame.LookVector
		
		Brainrot:PivotTo(TargetCFrame)
		
		BrainrotsManager.SetUpUi(Brainrot)
		
		local Money = PlotData[i].Money
		if not Money then warn("Slot money not found") end
		
		local CollectPart = slot:FindFirstChild("Collect") 
		if not CollectPart then wait("Collect part not found") end
		
		local SurfaceGui = CollectPart:FindFirstChild("SurfaceGui")
		if not SurfaceGui then wait("Surface Gui not found") end
		
		local MoneyLabel = SurfaceGui:FindFirstChild("Money")
		if not MoneyLabel then wait("Money text not found") end
		
		MoneyLabel.Text = Money .. "$"
	end
end


--start making money--
function Plots.StartMoneyLoop(plr : Player, slot : Model)
	
	if SlotConnections[plr][slot.Name] then
		task.cancel(SlotConnections[plr][slot.Name])
		SlotConnections[plr][slot.Name] = nil
	end
	
	SlotConnections[plr][slot.Name] = task.spawn(function()
		while task.wait(1) do
			PlayerDataModule.EditPlotSingleData(plr, slot.Name, "Money", slot:GetAttribute("Money")) -- start giving the brainrot money per second to the slot-
			if not PlayerDataModule.GetSlotData(plr, slot.Name) then warn("Slot data not found") return end
			local CurrentSlotMoney = PlayerDataModule.GetSlotData(plr, slot.Name).Money or 0
			slot:FindFirstChild("Collect"):FindFirstChild("SurfaceGui"):FindFirstChild("Money").Text = CurrentSlotMoney .. "$"
		end
	end)
end


--put the brainrot model on the slot--
function Plots.SpawnVisualBrainrot(slot : Model, BrainrotName : string, Mutation : string)
	local NewBrainrot = game.ReplicatedStorage.Models.Brainrots:FindFirstChild(BrainrotName):Clone()
	local Base = slot:FindFirstChild("Base")
	local TargetY = (Base.Position.Y + (Base.Size.Y/2)) + (NewBrainrot.PrimaryPart.Size.Y/2)
	local TargetCFrame = CFrame.new(Base.Position.X, TargetY, Base.Position.Z) * (Base.CFrame - Base.Position)
	
	NewBrainrot.Parent = slot
	NewBrainrot:PivotTo(TargetCFrame)
	
	NewBrainrot.PrimaryPart.Anchored = true

	BrainrotsManager.SetUpUi(NewBrainrot, false)
end


--remove the old brainrot model--
function Plots.RemoveVisualBrainrot(slot : Model)
	local Brainrot
	for _,v in pairs(slot:GetChildren()) do
		if v:IsA("Model") then
			if v.Name ~= "Base" and v.Name ~= "Collect" and v.Name ~= "SpawnPart" then
				v:Destroy()
			end
		end
	end
end


--init the prompts for the slots--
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
				
				
				if slotData.Brainrot == "" or not slotData.Brainrot then
					local EquippedTool = plr.Character:FindFirstChildWhichIsA("Tool")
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
					SlotConnections[plr][slot] = nil
					slot:SetAttribute("Money", 0)
				end		
			end
		end)
	end
end


--let you collect the money--
function Plots.InitCollect(plr : Player, slot : Model)
	local CollectPart = slot:FindFirstChild("Collect")
	if not CollectPart then return end
	
	CollectConnections[plr][slot.Name] = CollectPart.Touched:Connect(function(hit)
		local HitPlayer = utils.GetPlayerByHit(hit)
		if HitPlayer == plr then
			local Money = PlayerDataModule.GetSlotData(plr, slot.Name).Money
			if not Money then Money = 0 end
			PlayerDataModule.EditData(plr, "Money", Money)
			PlayerDataModule.EditPlotSingleData(plr, slot.Name, "Money", Money * -1)
			CollectPart:FindFirstChild("SurfaceGui"):FindFirstChild("Money").Text = "0$"
		end
	end)
end


--remove a brainrot from the slot and give it to the player--
function Plots.ClearSlot(plr : Player, slot : Model)
	
	if CollectConnections[plr] and CollectConnections[plr][slot.Name] then
		CollectConnections[plr][slot.Name]:Disconnect()
		CollectConnections[plr][slot.Name] = nil
	end

	
	local SlotData = PlayerDataModule.GetSlotData(plr, slot.Name)
	local Money = SlotData.Money
	
	if not Money then Money = 0 end
	
	local Brainrot = game.ReplicatedStorage.Models.Brainrots:FindFirstChild(SlotData.Brainrot)
	PlayerDataModule.EditData(plr, "Money", Money)
	PlayerDataModule.EditPlotSingleData(plr, slot.Name, "Money", Money * -1)
	
	PlayerDataModule.EditPlotData(plr, slot.Name, {Brainrot = nil, Mutation = nil, Money = 0})
	
	print(SlotData.Brainrot, Brainrot)
	
	local Attributes = {["Mutation"] = SlotData.Mutation or "Normal"}
	
	utils.ToTool(plr, Brainrot, Attributes)
	
	Plots.RemoveVisualBrainrot(slot)
end


--init the plot--
Players.PlayerAdded:Connect(function(plr)
	Plots.Create(CFrame.new(5,5,5))
	Plots.Assign(plr, Plots.GetFreePlot(plr))
	
	local PlotData = PlayerDataModule.GetPlotData(plr)
	
	Plots.InitData(plr, PlotData)
	
	local AssignedPlot = Plots.GetPlotFromOwner(plr)
	Plots.InitPrompts(plr, AssignedPlot)
	
	SlotConnections[plr] = {}
	CollectConnections[plr] = {}
	
end)


--clear the connections so no lag over time--
Players.PlayerRemoving:Connect(function(plr)
	SlotConnections[plr] = nil
	CollectConnections[plr] = nil
end)

return Plots
