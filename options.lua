-- AI Clickers options (Mod Manager): how many roam each map, the gold a killed one leaves.

function draw()
	local n = HasKey("savegame.mod.roam") and GetInt("savegame.mod.roam") or 1
	UiTranslate(UiCenter(), 260)
	UiAlign("center middle")
	UiFont("bold.ttf", 48)
	UiText("AI Clickers")
	UiTranslate(0, 80)
	UiFont("regular.ttf", 28)
	UiText("Clickers roaming each map (0: only the ones you place)")
	UiTranslate(0, 60)
	UiFont("bold.ttf", 40)
	UiPush()
	for i = 0, 4 do
		UiPush()
		UiTranslate((i - 2) * 110, 0)
		if i == n then UiColor(1, 0.4, 0.3) else UiColor(0.8, 0.8, 0.8) end
		if UiTextButton(tostring(i), 80, 60) then SetInt("savegame.mod.roam", i) end
		UiPop()
	end
	UiPop()
	UiTranslate(0, 90)
	UiFont("regular.ttf", 28)
	UiColor(1, 1, 1)
	UiText("Gold a killed one leaves (McPuppet Inventory System)")
	UiTranslate(0, 60)
	UiFont("bold.ttf", 36)
	local g = GetInt("savegame.mod.gold")
	local cur = g > 0 and g - 1 or 50
	for i, amt in ipairs({0, 50, 100, 200}) do
		UiPush()
		UiTranslate((i - 2.5) * 130, 0)
		if amt == cur then UiColor(1, 0.4, 0.3) else UiColor(0.8, 0.8, 0.8) end
		if UiTextButton(tostring(amt), 110, 56) then SetInt("savegame.mod.gold", amt + 1) end
		UiPop()
	end
	UiTranslate(0, 70)
	UiFont("regular.ttf", 22)
	UiColor(0.8, 0.8, 0.8)
	UiText("Place more from the spawn menu (Creatures > Clicker), up to 8 at once.")
	UiTranslate(0, 100)
	UiColor(1, 1, 1)
	UiFont("bold.ttf", 32)
	if UiTextButton("Close", 200, 50) then Menu() end
end
