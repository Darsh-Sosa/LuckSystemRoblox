local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GlobalChatEvent = ReplicatedStorage:WaitForChild("GlobalChatEvent")

GlobalChatEvent:FireServer("Hello everyone!")

GlobalChatEvent.OnClientEvent:Connect(function(sender, message)
    print(sender .. ": " .. message)
end)