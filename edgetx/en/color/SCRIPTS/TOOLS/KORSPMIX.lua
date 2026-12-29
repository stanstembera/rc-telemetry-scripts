local toolName = "TNS|KORSPM motor mixes|TNE"
--[[

  ==========================================
  ===   K O R S P M :  M O T O R  M I X  ===
  ==========================================

  Optional tool for EdgeTX. Creates the three mixes that the motor limiter
  KORSPM needs, instead of entering them by hand. Same file for monochrome and
  color radios, started from the Tools menu.
  Stanley J. Stembera

  All old mixes of the chosen channel are DELETED, so use a copy of the model.
  The tool works only when the model is turned off.

    1. source MAX,                weight -100
    2. source output "Motor",     weight  200, Add
    3. source MAX,                weight -100, Replace, switch: motor off position

  Always make the first tests WITHOUT THE PROPELLER.

--]]

local SCRIPT = "KORSPM"					-- file name in /SCRIPTS/MIXES
local OUTPUTS = 6						-- outputs reserved by EdgeTX for one mixer script
local CHANNELS, MIXES = 32, 64			-- limits of EdgeTX
local ADD, REPLACE = 0, 2				-- multiplex

local COLOR = LCD_H > 100

local PAGE_READ, PAGE_CHANNEL, PAGE_SWITCH, PAGE_CONFIRM, PAGE_END = 1, 2, 3, 4, 5
local page = PAGE_READ
local text, hint = "", ""				-- shown on the last page

local slot = nil						-- mixer script number, from 0
local file, buffer, section = nil, "", nil
local channel = nil						-- from 0
local switches_, switch = {}, nil		-- { index, name, on }, position in the list
local yes = false

local floor = math.floor

--  ================================
--	  keys and touch
--  ================================
--	Only the portable names: a key also produces events that are their aliases
local NEXT, PREV
if COLOR then
	NEXT, PREV = EVT_VIRTUAL_NEXT, EVT_VIRTUAL_PREV
else
	NEXT, PREV = EVT_VIRTUAL_INC, EVT_VIRTUAL_DEC
end

local BAR_H = COLOR and 32 or 9
local FOOT_H = COLOR and 40 or 8
local VALUE_Y = COLOR and floor(LCD_H * 0.42) or 28
local VALUE_H = COLOR and 44 or 14

--	Returns step (-1, 0, 1), enter, exit
local function readInput(event, touch)
	if event == nil or event == 0 then return 0 end
	if event == NEXT or not COLOR and event == EVT_VIRTUAL_INC_REPT then return 1 end
	if event == PREV or not COLOR and event == EVT_VIRTUAL_DEC_REPT then return -1 end
	if event == EVT_VIRTUAL_ENTER then return 0, true end
	if event == EVT_VIRTUAL_EXIT then return 0, false, true end
	if COLOR and touch and event == EVT_TOUCH_TAP then
		local left = touch.x < LCD_W / 2
		if touch.y >= LCD_H - FOOT_H then return 0, not left, left end
		if touch.y >= VALUE_Y and touch.y < VALUE_Y + VALUE_H then return left and -1 or 1 end
	end
	return 0
end

--  ================================
--	  screen
--  ================================
local function draw(line, value, status, back, forward)
	if COLOR then
		local small = LCD_W < 400 and SMLSIZE or 0
		local mid = floor(LCD_W / 2)
		lcd.clear(COLOR_THEME_SECONDARY3)
		lcd.drawFilledRectangle(0, 0, LCD_W, BAR_H, COLOR_THEME_SECONDARY1)
		lcd.drawText(10, 6, "KORSPM: motor mixes", COLOR_THEME_PRIMARY2)
		lcd.drawText(mid, BAR_H + 24, line, CENTER + small + COLOR_THEME_PRIMARY1)
		if value then
			lcd.drawFilledRectangle(20, VALUE_Y, LCD_W - 40, VALUE_H, COLOR_THEME_PRIMARY2)
			lcd.drawText(36, VALUE_Y + 6, "<", MIDSIZE + COLOR_THEME_SECONDARY1)
			lcd.drawText(LCD_W - 36, VALUE_Y + 6, ">", MIDSIZE + RIGHT + COLOR_THEME_SECONDARY1)
			lcd.drawText(mid, VALUE_Y + 6, value, MIDSIZE + CENTER + COLOR_THEME_PRIMARY1)
		end
		lcd.drawText(mid, VALUE_Y + VALUE_H + 14, status or "", CENTER + small + COLOR_THEME_PRIMARY1)
		lcd.drawFilledRectangle(0, LCD_H - FOOT_H, LCD_W, FOOT_H, COLOR_THEME_SECONDARY2)
		lcd.drawText(16, LCD_H - FOOT_H + 10, back or "", COLOR_THEME_PRIMARY1)
		lcd.drawText(LCD_W - 16, LCD_H - FOOT_H + 10, forward or "", RIGHT + COLOR_THEME_PRIMARY1)
	else
		lcd.clear()
		lcd.drawFilledRectangle(0, 0, LCD_W, BAR_H)
		lcd.drawText(2, 1, "KORSPM: motor mixes", SMLSIZE + INVERS)
		lcd.drawText(2, 14, line, SMLSIZE)
		if value then lcd.drawText(10, VALUE_Y, value, MIDSIZE) end
		lcd.drawText(2, value and 44 or 26, status or "", SMLSIZE)
		local keys = back and "[EXIT] "..back or ""
		if forward then keys = keys.."  [ENTER] "..forward end
		lcd.drawText(2, 56, keys, SMLSIZE)
	end
end

local function finish(message, note)
	page, text, hint = PAGE_END, message, note or ""
end

--  ================================
--	  position of KORSPM among the mixer scripts
--  ================================
--	The outputs of mixer scripts have no names while a tool runs on a monochrome
--	radio, so the position is read from the file of the model.
local function readLine(line)
	if string.match(line, "^%a") then					-- a new section of the file
		if section then section = "done" end
		if string.match(line, "^scriptsData:") then section = "" end
	elseif section and section ~= "done" then
		local number = string.match(line, "^%s+(%d+):%s*$")
		local indent = number and #string.match(line, "^%s+")
		if number and (section == "" or indent <= section.indent) then
			section = { indent = indent, number = tonumber(number) }
		elseif section ~= "" and not slot then
			local name = string.match(line, '^%s+file:%s*"?([^"%s]*)')
			if name and string.upper(name) == SCRIPT then slot = section.number end
		end
	end
end

local function readModel()								-- a part of the file at a time
	if not file then
		local name = model.getInfo().filename
		file = name and io.open("/MODELS/"..name, "r")
		if not file then return finish("Cannot read the model file") end
	end
	for _ = 1, COLOR and 8 or 3 do
		local data = io.read(file, 240)
		local last = data == nil or #data == 0
		buffer = buffer..(last and "\n" or data)
		local from = 1
		while true do
			local stop = string.find(buffer, "\n", from, true)
			if not stop then break end
			readLine((string.gsub(string.sub(buffer, from, stop - 1), "\r", "")))
			from = stop + 1
		end
		buffer = string.sub(buffer, from)
		if last or slot or section == "done" then
			io.close(file)
			if slot then
				page = PAGE_CHANNEL
			else
				finish("KORSPM is not in the model", "Choose it on the page Mixer scripts")
			end
			return
		end
	end
end

--  ================================
--	  mixes
--  ================================
local function mix(source, weight, multiplex, switchIndex)
	return { name = SCRIPT, source = source, weight = weight, offset = 0,
		multiplex = multiplex, switch = switchIndex }
end

local function insert(line, new)						-- true when the mix is really there
	model.insertMix(channel, line, new)
	local got = model.getMix(channel, line)
	return got ~= nil and got.source == new.source and got.weight == new.weight
		and got.multiplex == new.multiplex and got.switch == new.switch
end

--	The motor channel stays at -100 % all the time: first a temporary last line
--	that always replaces everything by -100, then the changes above it.
local function createMixes()
	local maximum = getFieldInfo("max")
	local output = getFieldInfo("lua1")
	local old = model.getMixesCount(channel)
	local total = 0
	for i = 0, CHANNELS - 1 do total = total + model.getMixesCount(i) end
	if not maximum or not output then return finish("Mixes not changed", "Needs a newer EdgeTX") end
	if total + 1 > MIXES or total - old + 4 > MIXES then return finish("Mixes not changed", "No room for the mixes") end

	if not insert(old, mix(maximum.id, -100, REPLACE, 0)) then
		if model.getMixesCount(channel) > old then model.deleteMix(channel, old) end
		return finish("Mixes not changed")
	end
	for _ = 1, old do model.deleteMix(channel, 0) end
	local ok = insert(0, mix(maximum.id, -100, ADD, 0))
		and insert(1, mix(output.id + slot * OUTPUTS, 200, ADD, 0))
		and insert(2, mix(maximum.id, -100, REPLACE, switches_[switch].index))
		and model.getMixesCount(channel) == 4
	if not ok then return finish("Error, check the mixes", "The motor stays off") end	-- the last line still keeps the motor off
	model.deleteMix(channel, 3)
	finish("Mixes created", "Now test it without the propeller")
end

--  ================================
--	  pages
--  ================================
local function channelName()
	if not channel then return "---" end
	local output = model.getOutput(channel)
	local name = output and output.name or ""
	return "CH"..(channel + 1)..(name ~= "" and " "..name or "")
end

local function findSwitches()
	for index, name in switches(1, SWSRC_LAST) do		-- switches, trims and logical switches
		switches_[#switches_ + 1] = { index = index, name = name, on = getSwitchValue(index) }
	end
end

local function followSwitch()							-- a moved switch selects itself
	for i, item in ipairs(switches_) do
		local on = getSwitchValue(item.index)
		if on and not item.on then switch = i end
		item.on = on
	end
end

local function move(index, count, step)
	if step == 0 or count == 0 then return index end
	if not index then return step > 0 and 1 or count end
	return (index - 1 + step) % count + 1
end

local function run(event, touch)
	local step, enter, exit = readInput(event, touch)

	if page == PAGE_END then
		draw(text, nil, hint, "Close")
		return (enter or exit) and 1 or 0
	end

	if not (switches and getSwitchValue and SWSRC_LAST) then
		finish("Needs a newer EdgeTX")
	elseif getRSSI() ~= 0 then							-- a connected motor could start
		draw("Turn the model off first", nil, "The motor could start", "Close")
		return exit and 1 or 0

	elseif page == PAGE_READ then
		draw("Reading the model...", nil, nil, "Close")
		if exit then
			if file then io.close(file) end
			return 1
		end
		readModel()

	elseif page == PAGE_CHANNEL then
		if exit then return 1 end
		local number = move(channel and channel + 1, CHANNELS, step)
		channel = number and number - 1
		if enter and channel then
			page = PAGE_SWITCH
			if #switches_ == 0 then findSwitches() end
		end
		draw("Motor channel", channelName(), channel and "Mixes to delete: "..model.getMixesCount(channel), "Close",
			channel and "Next")

	elseif page == PAGE_SWITCH then
		followSwitch()
		switch = move(switch, #switches_, step)
		local item = switches_[switch]
		if exit then
			page = PAGE_CHANNEL
		elseif enter and item and item.on then
			page, yes = PAGE_CONFIRM, false
		end
		draw("Turn the motor switch off", item and item.name or "---", item and (item.on and "The motor is off in this position" or "The switch is in another position") or "",
			"Back", item and item.on and "Next")

	elseif page == PAGE_CONFIRM then
		if step ~= 0 then yes = not yes end
		if exit or enter and not yes then
			page = PAGE_SWITCH
		elseif enter then
			if getSwitchValue(switches_[switch].index) then
				createMixes()
			else
				page = PAGE_SWITCH						-- the motor was turned on meanwhile
			end
			return 0
		end
		draw("Create mixes: "..channelName()..", "..switches_[switch].name, yes and "YES" or "NO",
			"Deletes: "..model.getMixesCount(channel)..", creates: 3", "Back", "OK")
	end
	return 0
end

return { run = run }
