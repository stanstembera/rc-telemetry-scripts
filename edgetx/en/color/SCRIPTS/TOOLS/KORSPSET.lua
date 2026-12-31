local toolName = "TNS|KORSPM setup|TNE"
--[[

  ==========================================
  ===     K O R S P M :   S E T U P      ===
  ==========================================

  Sets up the motor limiter KORSPM step by step: motor switch, reset switch,
  limits and the mixes of the motor channel. Starts the demo too. Same file for
  monochrome and color radios, started from the Tools menu.
  Stanley J. Stembera

  Lua can not add a mixer script to the model, so choose KORSPM on the page
  Mixer scripts first. The settings are saved for every model separately, to
  /SCRIPTS/MIXES/KORSPM-<model>.txt.

  All old mixes of the motor channel are DELETED after a confirmation.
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
local MAX_TIME, MAX_ALT = 600, 1000

local COLOR = LCD_H > 100

local PAGE_OFF, PAGE_ON, PAGE_POWER, PAGE_RESET, PAGE_TIME, PAGE_ALT, PAGE_CHANNEL, PAGE_CONFIRM = 1, 2, 3, 4, 5, 6, 7, 8
local PAGE_READ, PAGE_MENU, PAGE_DEMO, PAGE_END = 10, 11, 12, 13
local page = PAGE_READ
local text, hint = "", ""				-- shown on the last page

local slot = nil						-- mixer script number, from 0
local file, buffer, section = nil, "", nil
local missing, stamp = false, nil		-- KORSPM not found in the file, its time and size then
local setup = { time = 30, alt = 100, lead = 5, stick = "0" }	-- saved for the mixer script
local onlyLimits = false				-- the switches and mixes stay as they are
local fields = {}						-- all switches: { id, name, value, base }
local motor, reset = nil, nil			-- chosen switches from the list
local again = false						-- another switch was moved together with the motor switch
local onIndexes, offIndex = {}, nil		-- switch positions, for the mix
local channel = nil						-- from 0
local choice = 1						-- on pages with a choice

local floor = math.floor
local open								-- function, opens a page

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

--	Returns step (-1, 0, 1), enter, exit, touched
local function readInput(event, touch)
	if event == nil or event == 0 then return 0 end
	if event == NEXT or not COLOR and event == EVT_VIRTUAL_INC_REPT then return 1 end
	if event == PREV or not COLOR and event == EVT_VIRTUAL_DEC_REPT then return -1 end
	if event == EVT_VIRTUAL_ENTER then return 0, true end
	if event == EVT_VIRTUAL_EXIT then return 0, false, true end
	if COLOR and touch and event == EVT_TOUCH_TAP then
		local left = touch.x < LCD_W / 2
		if touch.y >= LCD_H - FOOT_H then return 0, not left, left end
		if touch.y >= VALUE_Y and touch.y < VALUE_Y + VALUE_H then return left and -1 or 1, false, false, true end
	end
	return 0
end

--  ================================
--	  screen
--  ================================
local function progress()
	if page > PAGE_CONFIRM then return "" end
	return onlyLimits and (page - PAGE_RESET).."/2" or page.."/8"
end

local function draw(line, value, status, back, forward, more)
	if COLOR then
		local small = LCD_W < 400 and SMLSIZE or 0
		local mid = floor(LCD_W / 2)
		lcd.clear(COLOR_THEME_SECONDARY3)
		lcd.drawFilledRectangle(0, 0, LCD_W, BAR_H, COLOR_THEME_SECONDARY1)
		lcd.drawText(10, 6, "KORSPM: setup", COLOR_THEME_PRIMARY2)
		lcd.drawText(LCD_W - 10, 6, progress(), RIGHT + COLOR_THEME_PRIMARY2)
		lcd.drawText(mid, BAR_H + 24, line, CENTER + small + COLOR_THEME_PRIMARY1)
		if value then
			lcd.drawFilledRectangle(20, VALUE_Y, LCD_W - 40, VALUE_H, COLOR_THEME_PRIMARY2)
			if page ~= PAGE_OFF and page ~= PAGE_ON and page ~= PAGE_RESET then	-- these wait for a switch
				lcd.drawText(36, VALUE_Y + 6, "<", MIDSIZE + COLOR_THEME_SECONDARY1)
				lcd.drawText(LCD_W - 36, VALUE_Y + 6, ">", MIDSIZE + RIGHT + COLOR_THEME_SECONDARY1)
			end
			lcd.drawText(mid, VALUE_Y + 6, value, MIDSIZE + CENTER + COLOR_THEME_PRIMARY1)
		end
		lcd.drawText(mid, VALUE_Y + VALUE_H + 14, status or "", CENTER + small + COLOR_THEME_PRIMARY1)
		lcd.drawText(mid, VALUE_Y + VALUE_H + 40, more or "", CENTER + small + COLOR_THEME_PRIMARY1)
		lcd.drawFilledRectangle(0, LCD_H - FOOT_H, LCD_W, FOOT_H, COLOR_THEME_SECONDARY2)
		lcd.drawText(16, LCD_H - FOOT_H + 10, back or "", COLOR_THEME_PRIMARY1)
		lcd.drawText(LCD_W - 16, LCD_H - FOOT_H + 10, forward or "", RIGHT + COLOR_THEME_PRIMARY1)
	else
		lcd.clear()
		lcd.drawFilledRectangle(0, 0, LCD_W, BAR_H)
		lcd.drawText(2, 1, "KORSPM: setup", SMLSIZE + INVERS)
		lcd.drawText(LCD_W - 18, 1, progress(), SMLSIZE + INVERS)
		lcd.drawText(2, 14, line, SMLSIZE)
		if value then lcd.drawText(10, VALUE_Y, value, MIDSIZE) end
		lcd.drawText(2, value and 44 or 26, status or "", SMLSIZE)
		lcd.drawText(2, 38, more or "", SMLSIZE)
		local keys = back and "[EXIT] "..back or ""
		if forward then keys = keys.."  [ENTER] "..forward end
		lcd.drawText(2, 56, keys, SMLSIZE)
	end
end

local function finish(message, note)
	page, text, hint = PAGE_END, message, note or ""
end

--  ================================
--	  settings of the model
--  ================================
local function setupName()
	return "/SCRIPTS/MIXES/KORSPM-"..string.gsub(model.getInfo().filename or "", "%.%w+$", "")..".txt"
end

local function readSetup()
	local f = io.open(setupName(), "r")
	if not f then return false end
	local data = io.read(f, 400) or ""
	io.close(f)
	local v = {}
	for key, value in string.gmatch(data, "(%a+)=([^\r\n]*)") do v[key] = value end
	if not string.find(data, "^KORSPM 1") or not string.find(data, "\nend") or v.model ~= model.getInfo().name
		or not (v.motor and tonumber(v.motorOff) and v.reset and tonumber(v.resetOn) and v.stick) then return false end
	v.time = floor(math.max(1, math.min(tonumber(v.time) or 30, MAX_TIME)))
	v.alt = floor(math.max(0, math.min(tonumber(v.alt) or 100, MAX_ALT)))
	v.lead = tonumber(v.lead) or 5
	setup = v
	return true
end

local function writeSetup(demo)
	local f = io.open(setupName(), "w")
	if f then
		io.write(f, "KORSPM 1\nmodel="..model.getInfo().name
			.."\nmotor="..setup.motor.."\nmotorOff="..setup.motorOff.."\nstick="..setup.stick
			.."\nreset="..setup.reset.."\nresetOn="..setup.resetOn
			.."\ntime="..setup.time.."\nalt="..setup.alt.."\nlead="..setup.lead
			..(setup.demoSwitch and setup.demoSwitch ~= setup.motor and setup.demoSwitch ~= setup.reset
				and "\ndemoSwitch="..setup.demoSwitch or "")		-- from the settings of the widget
			..(setup.mixes and "\nmixes="..setup.mixes or "")
			..(demo and "\ndemo="..getTime() or "").."\nend\n")
		io.close(f)
	end
	if setShmVar then setShmVar(15, getTime()) end	-- the mixer script reads the file again
	f = io.open(setupName(), "r")					-- a full or locked card is found only by reading
	local data = f and io.read(f, 400) or ""
	if f then io.close(f) end
	return string.find(data, "\nend") ~= nil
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

local function fileStamp()							-- does not open the file, so it can not block saving
	local info = fstat and fstat("/MODELS/"..(model.getInfo().filename or ""))
	if not info then return nil end
	local t = info.time
	return info.size..":"..(t and t.day * 86400 + t.hour * 3600 + t.min * 60 + t.sec or 0)
end

--	EdgeTX saves a changed model up to 15 s later. When KORSPM is missing, the file
--	is read again as soon as the radio has saved it.
local function readModel()								-- a part of the file at a time
	if missing then
		if fileStamp() == stamp then return end
		missing, file, buffer, section = false, nil, "", nil
	end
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
				open(readSetup() and PAGE_MENU or PAGE_OFF)
			else
				missing, stamp = true, fileStamp()
			end
			return
		end
	end
end

--  ================================
--	  mixes
--  ================================
local function outputId()
	local output = getFieldInfo("lua1")
	return output and output.id + slot * OUTPUTS
end

local function mix(source, weight, multiplex, switchIndex)
	return { name = SCRIPT, source = source, weight = weight, offset = 0,
		multiplex = multiplex, switch = switchIndex }
end

local function same(got, new)
	return got ~= nil and got.source == new.source and got.weight == new.weight
		and got.multiplex == new.multiplex and got.switch == new.switch
end

local function insert(line, new)						-- true when the mix is really there
	model.insertMix(channel, line, new)
	return same(model.getMix(channel, line), new)
end

local function mixesReady()								-- all three mixes are already there
	local maximum, output = getFieldInfo("max"), outputId()
	return maximum and output and model.getMixesCount(channel) == 3
		and same(model.getMix(channel, 0), mix(maximum.id, -100, ADD, 0))
		and same(model.getMix(channel, 1), mix(output, 200, ADD, 0))
		and same(model.getMix(channel, 2), mix(maximum.id, -100, REPLACE, offIndex))
end

local function findChannel()							-- the one that already uses KORSPM
	local output = outputId()
	for i = 0, CHANNELS - 1 do
		for line = 0, model.getMixesCount(i) - 1 do
			local got = model.getMix(i, line)
			if got and got.source == output then return i end
		end
	end
	return nil
end

--	The motor channel stays at -100 % all the time: first a temporary last line
--	that always replaces everything by -100, then the changes above it.
local function createMixes()
	local maximum = getFieldInfo("max")
	local output = outputId()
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
		and insert(1, mix(output, 200, ADD, 0))
		and insert(2, mix(maximum.id, -100, REPLACE, offIndex))
		and model.getMixesCount(channel) == 4
	if not ok then return finish("Error, check the mixes", "The motor stays off") end	-- the last line still keeps the motor off
	model.deleteMix(channel, 3)
	open(PAGE_DEMO)
end

--  ================================
--	  switches
--  ================================
local function findFields()
	local function add(name)
		local info = getFieldInfo(name)
		if not info then return end
		for _, item in ipairs(fields) do
			if item.id == info.id then return end
		end
		fields[#fields + 1] = { id = info.id, name = name, value = getValue(info.id) }
	end
	for c = string.byte("a"), string.byte("z") do add("s"..string.char(c)) end
	for i = 1, 6 do add("SW"..i) end					-- function buttons of some radios
end

local function moved(except)							-- the switch that the pilot has just moved
	local found = nil
	for _, item in ipairs(fields) do
		local value = getValue(item.id)
		if value ~= item.value then
			item.value = value
			if item ~= except then found = item end
		end
	end
	return found
end

local function switchName(item)
	return item and string.upper(item.name) or "---"
end

local function positionsOn()							-- positions of real switches are first in the list
	local list = {}
	for i = 1, #fields * 3 do
		if getSwitchValue(i) then list[#list + 1] = i end
	end
	return list
end

local function motorIsOff()
	return motor.value == setup.motorOff and (not offIndex or getSwitchValue(offIndex))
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

local function move(index, count, step)
	if step == 0 then return index end
	if not index then return step > 0 and 1 or count end
	return (index - 1 + step) % count + 1
end

local function change(value, step, low, high)
	return math.max(low, math.min(value + step, high))
end

function open(new)
	page, choice = new, 1
	if new == PAGE_OFF then
		motor, offIndex, onlyLimits = nil, nil, false
		moved()
	elseif new == PAGE_POWER then
		choice = setup.stick == "1" and 2 or 1
	elseif new == PAGE_RESET then
		reset = nil
		moved()
		for _, item in ipairs(fields) do item.base = item.value end
	elseif new == PAGE_CHANNEL then
		channel = channel or findChannel()
	elseif new == PAGE_CONFIRM then
		choice = 2										-- NO
	end
end

local function save()									-- then the mixes, if needed
	if not onlyLimits then setup.mixes = nil end			-- a mix waiting for a change by the widget
	if not writeSetup() then return finish("Settings not saved", "Check the SD card") end
	if onlyLimits or mixesReady() then open(PAGE_DEMO) else createMixes() end
end

local function run(event, touch)
	local step, enter, exit, touched = readInput(event, touch)

	if page == PAGE_END then
		draw(text, nil, hint, "Close")
		return (enter or exit) and 1 or 0
	end

	if not (getSwitchValue and SWSRC_LAST) then
		finish("Needs a newer EdgeTX")
	elseif getRSSI() ~= 0 then							-- a connected motor could start
		draw("Turn the model off first", nil, "The motor could start", "Close")
		return exit and 1 or 0

	elseif page == PAGE_READ then
		if missing then
			draw("KORSPM is not among the mixer scripts", nil, "Add it on the page Mixer scripts, a screen is not enough", "Close", nil, "If just added, it loads by itself within 20 s")
		else
			draw("Reading the model...", nil, nil, "Close")
		end
		if exit then
			if file and not missing then io.close(file) end
			return 1
		end
		if #fields == 0 then findFields() end
		readModel()

	elseif page == PAGE_MENU then
		local inDemo = getShmVar and floor((getShmVar(14) or 0) / 8) % 2 == 1
		choice = move(choice, 3, step)
		draw("What to do?", choice == 1 and "Change limits" or choice == 2 and "Set up everything again" or inDemo and "End the demo" or "Demo flight",
			choice == 1 and setup.time.." s, "..(setup.alt > 0 and setup.alt.." m" or "time only") or "", "Close", "Next")
		if exit then return 1 end
		if enter then
			if choice == 1 then
				onlyLimits = true
				open(PAGE_TIME)
			elseif choice == 2 then
				open(PAGE_OFF)
			elseif writeSetup(not inDemo) then
				return 1
			else
				finish("Settings not saved", "Check the SD card")
			end
		end

	elseif page == PAGE_OFF then
		motor = moved() or motor
		local ready = motor and (motor.value == 1024 or motor.value == -1024)
		draw("LOCK the motor by its switch", switchName(motor), motor and (ready and "Is the motor locked in this position?" or "Use an end position, not the middle") or again and "Again, and move only the motor lock" or "If it is there already, flip it there and back", "Close", ready and "Next")
		if exit then return 1 end
		if enter and ready then
			setup.motor, setup.motorOff = motor.name, motor.value
			onIndexes = positionsOn()
			open(PAGE_ON)
		end

	elseif page == PAGE_ON then
		moved()
		local on = motor.value ~= setup.motorOff
		draw("Now UNLOCK the motor by the same switch", switchName(motor), on and "The motor is unlocked" or "Waiting...", "Back", on and "Next")
		if exit then
			open(PAGE_OFF)
		elseif enter and on then						-- the position that is on only when the motor is off
			local count = 0
			for _, index in ipairs(onIndexes) do
				if not getSwitchValue(index) then
					count, offIndex = count + 1, index
				end
			end
			again = count ~= 1
			open(count == 1 and PAGE_POWER or PAGE_OFF)	-- more switches were moved: again
		end

	elseif page == PAGE_POWER then
		choice = move(choice, 2, step)
		setup.stick = choice == 2 and "1" or "0"
		draw("How do you control the motor power?", choice == 1 and "Full power" or "Throttle stick", choice == 1 and "Unlocking starts the motor" or "The lock is only a safety", "Back", "Next")
		if exit then open(PAGE_OFF) elseif enter then open(PAGE_RESET) end

	elseif page == PAGE_RESET then						-- a momentary switch stays chosen after the release
		local item = moved(motor)
		if item and item.value ~= item.base and (item ~= reset
			or math.abs(item.value - item.base) >= math.abs(setup.resetOn - item.base)) then
			reset, setup.reset, setup.resetOn = item, item.name, item.value
		end
		draw("Press the reset switch", switchName(reset), reset and "A momentary switch is the best" or "Waiting...", "Back", reset and "Next")
		if exit then open(PAGE_POWER) elseif enter and reset then open(PAGE_TIME) end

	elseif page == PAGE_TIME then
		setup.time = change(setup.time, step * (touched and 5 or 1), 1, MAX_TIME)
		draw("How long may the motor run?", setup.time.." s", "", "Back", "Next")
		if exit then open(onlyLimits and PAGE_MENU or PAGE_RESET) elseif enter then open(PAGE_ALT) end

	elseif page == PAGE_ALT then
		setup.alt = change(setup.alt, step * (touched and 10 or 5), 0, MAX_ALT)
		draw("Up to what altitude may it run?", setup.alt > 0 and setup.alt.." m" or "time only", "", "Back", onlyLimits and "Save" or "Next")
		if exit then
			open(PAGE_TIME)
		elseif enter then
			if onlyLimits then save() else open(PAGE_CHANNEL) end
		end

	elseif page == PAGE_CHANNEL then
		local number = move(channel and channel + 1, CHANNELS, step)
		channel = number and number - 1
		draw("Motor channel", channelName(), channel and "Mixes to delete: "..model.getMixesCount(channel) or "Turn the wheel or tap an arrow", "Back",
			channel and "Next")
		if exit then open(PAGE_ALT) elseif enter and channel then open(PAGE_CONFIRM) end

	elseif page == PAGE_CONFIRM then
		moved()
		local off, ready = motorIsOff(), mixesReady()
		choice = move(choice, 2, step)
		draw(off and "Create the mixes on "..channelName().."?" or "LOCK the motor first", choice == 1 and "YES" or "NO",
			ready and "The mixes are already right" or "Deletes: "..model.getMixesCount(channel)..", creates: 3", "Back", off and "OK")
		if exit or enter and choice == 2 then
			open(PAGE_CHANNEL)
		elseif enter and off then
			save()
		end

	elseif page == PAGE_DEMO then
		choice = move(choice, 2, step)
		draw("Done. Start a demo flight?", choice == 1 and "YES" or "NO",
			setup.alt > 0 and not getFieldInfo("Alt") and "No Alt sensor, discover it on the page Telemetry" or "Now test it without the propeller", "Close", "OK", COLOR and "In the demo hold reset for 2 s, then unlock the motor")
		if exit or enter and choice == 2 then return 1 end
		if enter then
			if writeSetup(true) then return 1 end
			finish("Settings not saved", "Check the SD card")
		end
	end
	return 0
end

return { run = run }
