--	Lua source "KORSPM". The motor may run only once, until the time limit or
--	the altitude limit is reached, whichever comes first. Then it stays off until
--	the limiter is reset on the ground.
--
--	Turn it on and set it in Model - Lua. The motor channel needs two free mixes:
--	  1. source Lua "KORSPM", weight 200 %, offset -100 %
--	  2. source Special "Minimum", weight 100 %, operation Replace,
--	     active condition: motor off position of the motor switch
--	The source is 0 (motor off) to 1024 (full throttle). Without the script the first
--	mix keeps the motor off, the second one works even if Lua does not run at all.
--	The button "Create motor mix" makes one equivalent mix instead, see createMix().

local core = ...

--  ================================
--	  variables for user to adjust
--  ================================
local settings = {
	lostTime = 2,			-- the motor is stopped when the altitude is missing for this time (s)
	holdTime = 2,			-- how long the reset switch must be held (s)
	resetMaxAlt = 15,		-- no reset above this altitude, so not in flight (m)
	heightTime = 10,		-- the start height is the maximum until this time after the motor stops (s)
	countdown = 5			-- beeps in the last seconds
}

local LOCKED, READY, RUNNING, DONE = 0, 1, 2, 3						-- states
local BY_TIME, BY_ALT, BY_PILOT, BY_LOST, BY_ERROR = 1, 2, 3, 4, 5	-- why the motor stopped
local NO_SENSOR, NO_DATA, THROTTLE, TOO_HIGH, NO_MOTOR, NO_RESET = 1, 2, 3, 4, 5, 6	-- why it can not be reset or started
local reasonNames = { "TIME", "ALTITUDE", "PILOT", "LINK", "ERROR" }

local OFF_BELOW, ON_ABOVE = -973, -922		-- throttle -95 % and -90 %
local FULL = 1024
local DRIFT = 0.02							-- the zero follows the barometer drift before the start (m/s)

local floor, max, min = math.floor, math.max, math.min

--	Sensors are found by their ids: FrSky, then CRSF / ELRS
local altQueries = { { appIdStart = 0x0100, appIdEnd = 0x010F }, { crsfId = 0x09, subId = 0 }, { name = "Altitude" } }
local vspdQueries = { { appIdStart = 0x0110, appIdEnd = 0x011F }, { crsfId = 0x07, subId = 0 }, { name = "VSpeed" } }

local limiter = { settings = settings }		-- shown by the widget
local options, data, p						-- settings of the model, shown values, private state

--  ================================
--	  texts
--  ================================
local czech = {
	["Motor"] = "Motor",
	["Reset switch"] = "Přepínač reset",
	["Time limit"] = "Limit času",
	["Altitude limit (0 = off)"] = "Limit výšky (0 = vyp)",
	["Telemetry delay"] = "Zpoždění telemetrie",
	["Motor off position"] = "Poloha motor vypnut",
	["Motor mix (optional)"] = "Mix motoru (volitelné)",
	["Create"] = "Vytvořit",
	["Cancel"] = "Zrušit",
	["Close"] = "Zavřít",
	["Motor mix"] = "Mix motoru",
	["Choose the motor off position."] = "Zvol polohu, ve které je motor vypnutý.",
	["Turn the motor switch off."] = "Vypni přepínač motoru.",
	["The mix could not be created."] = "Mix se nepodařilo vytvořit.",
	["The mix has already been created."] = "Mix už je vytvořený.",
	["The mix \"Motor\" will be created on the first free channel from CH5 up."] =
		"Na prvním volném kanálu od CH5 vznikne mix \"Motor\".",
	["Created. Now open Mixer, delete the old motor mixes and set the output of the mix \"Motor\" to the motor channel. Then test it without the propeller."] =
		"Hotovo. Teď otevři Mixér, smaž staré mixy motoru a v mixu \"Motor\" nastav výstup na kanál motoru. Pak ho vyzkoušej bez vrtule.",
	["MOTOR"] = "MOTOR",
	["Start"] = "Start",
	["Limit"] = "Limit",
	["Stopped: time limit"] = "Vypnuto: limit času",
	["Stopped: altitude limit"] = "Vypnuto: limit výšky",
	["Stopped by the pilot"] = "Vypnul pilot",
	["Stopped: altitude lost"] = "Vypnuto: výpadek výšky",
	["Stopped: script error"] = "Vypnuto: chyba skriptu",
	["No altitude sensor"] = "Chybí senzor výšky",
	["No altitude from the model"] = "Model neposílá výšku",
	["Turn the motor switch off"] = "Vypni přepínač motoru",
	["Reset on the ground only"] = "Reset jde jen na zemi",
	["Choose the motor source in Model - Lua"] = "Zvol motor v Model - Lua",
	["Choose the reset switch in Model - Lua"] = "Zvol reset v Model - Lua",
	["Hold the reset switch"] = "Podrž přepínač reset",
	["Turn on KORSPM in Model - Lua"] = "Zapni KORSPM v Model - Lua"
}

local function tr(text)
	return core.language == "cz" and czech[text] or core.tr(text)
end
limiter.tr = tr

--  ================================
--	  sensors
--  ================================
local function firstSource(list)
	for _, query in ipairs(list) do
		query.category = CATEGORY_TELEMETRY_SENSOR
		local source = system.getSource(query)
		if source then return source end
	end
	return nil
end

local function reading(source, unit, factor)	-- nil when the sensor does not send
	if source == nil or source:state() ~= true then return nil end
	local value = source:value()
	local age = source.age and source:age()
	if type(value) ~= "number" or age and age > settings.lostTime * 1000 then return nil end
	if source:unit() == unit then value = value * factor end
	return value, age or 0
end

local function readAltitude(now)
	if now - p.searched >= 2 and data.state ~= RUNNING then	-- sensors may be discovered later
		p.altSensor, p.vspdSensor = firstSource(altQueries), firstSource(vspdQueries)
		p.searched = now
	end
	local value, age = reading(options.altitude or p.altSensor, UNIT_FOOT, 0.3048)
	if value == nil then return end
	p.alt = value
	p.lastValid = max(p.lastValid or 0, now - age / 1000)

	local vspd = reading(p.vspdSensor, UNIT_FOOT_PER_SECOND, 0.3048)
	if vspd then
		p.vspd = vspd
	elseif p.prevTime == nil or now - p.prevTime > 2 then
		p.prevAlt, p.prevTime, p.vspd = value, now, 0
	elseif now - p.prevTime >= 0.5 then
		p.vspd = (p.vspd + (value - p.prevAlt) / (now - p.prevTime)) / 2
		p.prevAlt, p.prevTime = value, now
	end
end

--  ================================
--	  motor
--  ================================
local function readThrottle()				-- -1024 to 1024, sticks and switches have a different range
	local source = options.motor
	local value = source and source:value()
	if type(value) ~= "number" then return -1024 end
	local low, high = source:minimum(), source:maximum()
	if type(low) ~= "number" or type(high) ~= "number" or high <= low then return -1024 end
	return max(-1024, min((value - low) / (high - low) * 2048 - 1024, 1024))
end

local function beep(length, frequency)
	if options.sound then system.playTone(frequency or 1500, length) end
end

local function writeLog()
	local t = p.startDate
	local name = string.gsub(model.name(), '[/\\:*?"<>|]', "_")
	local path = core.logDir.."/"..name.."-MotorLimit-"..t.year.."-"..t.month.."-"..t.day..".csv"
	local file = io.open(path, "r")
	local newFile = file == nil
	if file then file:close() end
	file = io.open(path, "a")
	if file == nil then return false end
	if newFile then
		file:write("Date,Start,StartNo,LimitTime,LimitAltitude,MotorTime,StoppedBy,StopAltitude,StartHeight\r\n")
	end
	file:write(string.format("%04d-%02d-%02d,%02d:%02d:%02d,%d,%d,%d,%.1f,%s,%.1f,%.1f\r\n",
		t.year, t.month, t.day, t.hour, t.min, t.sec, data.number, options.time, options.height,
		data.runTime, reasonNames[data.reason], p.cutAlt, data.height))
	file:close()
	return true
end

local function finish()						-- the start height is known
	if p.logged then return end
	p.logged = true
	if options.saveLog then data.logError = not writeLog() end
	if options.sound and p.lastValid then
		system.playNumber(floor(data.height + 0.5), UNIT_METER, 0)
	end
end

local function stop(why, now)
	data.state, data.reason = DONE, why
	p.stopTime = now
	data.runTime = now - p.startTime
	p.cutAlt = data.alt
	p.logged = false
	beep(800, 1000)
	if options.sound then system.playHaptic(400) end
end

local function restart()						-- new model or new start of the script: locked
	data = {
		state = LOCKED, reason = 0, problem = 0, held = 0, number = 0,
		alt = 0, left = 0, runTime = 0, height = 0, limitTime = 0, limitAlt = 0,
		link = false, resetOn = false, logError = false, beat = nil
	}
	p = { alt = 0, zero = 0, vspd = 0, searched = -10, primed = false, resetReleased = false, logged = true }
	limiter.data = data
end

local function defaults()
	options = { motor = nil, reset = nil, time = 30, height = 100, lead = 5, altitude = nil, saveLog = true, sound = true }
end

local function step()							-- returns the throttle 0 to FULL
	local now = os.clock()
	local dt = p.lastRun and now - p.lastRun or 0
	p.lastRun = now
	readAltitude(now)

	local throttle = readThrottle()
	local reset = options.reset ~= nil and options.reset:state() == true

	local useAlt = options.height > 0
	local link = p.lastValid ~= nil and now - p.lastValid <= settings.lostTime
	local ready = link or not useAlt			-- a time limit alone works without telemetry
	local off = throttle < OFF_BELOW
	local rel = p.alt - p.zero
	local state = data.state

	local problem = 0
	if options.motor == nil then
		problem = NO_MOTOR
	elseif options.reset == nil then
		problem = NO_RESET
	elseif useAlt and (options.altitude or p.altSensor) == nil then
		problem = NO_SENSOR
	elseif not ready then
		problem = NO_DATA
	elseif (state == LOCKED or state == DONE) and link and data.number > 0 and rel > settings.resetMaxAlt then
		problem = TOO_HIGH
	elseif state ~= RUNNING and not off and (state ~= READY or not p.primed) then
		problem = THROTTLE
	end
	data.problem = problem

	-- reset: hold the switch, only on the ground and with the motor off
	data.held = 0
	if not reset then
		p.resetReleased = true					-- ignored when already on after power up
		p.resetFrom = nil
	elseif p.resetReleased and state ~= RUNNING and problem == 0 then
		p.resetFrom = p.resetFrom or now
		data.held = floor(min((now - p.resetFrom) / settings.holdTime, 1) * 100)
		if data.held >= 100 then
			finish()
			data.state, data.reason = READY, 0
			p.zero, rel = p.alt, 0
			data.runTime, p.cutAlt, data.height = 0, 0, 0
			p.primed = off
			data.logError = false
			p.resetFrom, p.resetReleased = nil, false
			beep(300, 2000)
		end
	else
		p.resetFrom = nil
	end
	data.resetOn = reset and problem == 0

	if data.state == READY then
		if link then							-- slow drift of the barometer while waiting
			p.zero = p.zero + max(-DRIFT * dt, min(rel, DRIFT * dt))
			rel = p.alt - p.zero
		end
		if off then
			p.primed = ready					-- after a lost link the throttle must be closed first
		elseif not ready then
			p.primed = false
		elseif p.primed and throttle > ON_ABOVE then
			data.state = RUNNING
			data.number = data.number + 1
			data.height = 0
			p.startTime = now
			p.startDate = os.date("*t")
			p.lastBeep = settings.countdown + 1
		end
	end
	data.alt = rel

	local left = data.state == DONE and 0 or options.time
	if data.state == RUNNING then
		data.runTime = now - p.startTime
		left = options.time - data.runTime
		data.height = max(data.height, rel)
		local expected = rel + max(0, min(p.vspd, 30)) * options.lead / 10	-- where the model is by now
		if left <= 0 then
			stop(BY_TIME, now)
		elseif useAlt and expected >= options.height then
			stop(BY_ALT, now)
		elseif not ready then
			stop(BY_LOST, now)
		elseif off then
			stop(BY_PILOT, now)
		elseif left <= settings.countdown and math.ceil(left) < p.lastBeep then
			p.lastBeep = math.ceil(left)
			beep(60)
		end
	elseif data.state == DONE and not p.logged then
		data.height = max(data.height, rel)
		if now - p.stopTime >= settings.heightTime then finish() end
	end

	data.left = max(left, 0)
	data.limitTime, data.limitAlt = options.time, options.height
	data.link = link
	data.beat = now

	if data.state ~= RUNNING then return 0 end
	return max(0, min(floor((throttle + 1024) / 2), FULL))
end

--  ================================
--	  Lua source interface
--  ================================
local function init(source)
	defaults()								-- read() is called only when the model has saved settings
	restart()
	source:value(0)
end

local function wakeup(source)
	local ok, value = pcall(step)
	if not ok then								-- an error must never leave the motor running
		print("KORSPM error: "..tostring(value))
		if data.state == RUNNING then
			data.runTime = p.lastRun and p.startTime and p.lastRun - p.startTime or 0
			p.logged = true
		end
		data.state, data.reason = DONE, BY_ERROR
		value = 0
	end
	source:value(value)
end

local function done(source)
	source:value(0)
end

--	Optional: Ethos lets a script create a mix, but not choose its channel, change
--	its weight or operation or delete other mixes. So this is one mix that gives the
--	same result as the two from the description above:
--	  -100 % (Special "Minimum")
--	  + 2 x KORSPM, only while the motor switch is not in the off position
--	Without the script the offsets are 0 and the motor stays off.
local offPosition = nil						-- not stored, needed only for the button
local created = false

local function message(text, buttons)
	form.openDialog({ title = tr("Motor mix"), message = tr(text), options = TEXT_LEFT,
		buttons = buttons or { { label = tr("Close"), action = function() return true end } } })
end

local function createMix()
	local limited = system.getSource("KORSPM")
	local minimum = { category = CATEGORY_SPECIAL, member = 2 }
	local offset = { action = "offset", condition = offPosition, active = 0, inactive = limited }
	if not limited or not pcall(model.createMix, "free",
			{ name = "Motor", input = minimum, actions = { offset, offset } }) then
		return message("The mix could not be created.")
	end
	model.dirty()
	created = true
	message("Created. Now open Mixer, delete the old motor mixes and set the output of the mix \"Motor\" to the motor channel. Then test it without the propeller.")
end

local function askMix()
	if created then return message("The mix has already been created.") end
	if not offPosition or offPosition:category() == CATEGORY_NONE or offPosition:category() == CATEGORY_ALWAYS_ON then
		return message("Choose the motor off position.")
	end
	if not offPosition:state() then return message("Turn the motor switch off.") end
	message("The mix \"Motor\" will be created on the first free channel from CH5 up.", {
		{ label = tr("Create"), action = function() createMix() return true end },
		{ label = tr("Cancel"), action = function() return true end }
	})
end

local function configure(source)
	local function field(label, add)
		return add(form.addLine(tr(label)))
	end
	local function get(key) return function() return options[key] end end
	local function set(key) return function(value) options[key] = value end end
	local function number(label, key, low, high, suffix, decimals)
		field(label, function(line)
			local edit = form.addNumberField(line, nil, low, high, get(key), set(key))
			edit:suffix(suffix)
			if decimals then edit:decimals(decimals) end
		end)
	end

	field("Motor", function(line) form.addSourceField(line, nil, get("motor"), set("motor")) end)
	field("Reset switch", function(line) form.addSwitchField(line, nil, get("reset"), set("reset")) end)
	number("Time limit", "time", 1, 600, " s")
	number("Altitude limit (0 = off)", "height", 0, 1000, " m")
	number("Telemetry delay", "lead", 0, 30, " s", 1)
	field("Altitude sensor", function(line) form.addSensorField(line, nil, get("altitude"), set("altitude")) end)
	field("Save CSV log", function(line) form.addBooleanField(line, nil, get("saveLog"), set("saveLog")) end)
	field("Sounds", function(line) form.addBooleanField(line, nil, get("sound"), set("sound")) end)

	offPosition, created = nil, false
	field("Motor off position", function(line)
		form.addSwitchField(line, nil, function() return offPosition end, function(value) offPosition = value end)
	end)
	field("Motor mix (optional)", function(line)
		form.addButton(line, nil, { text = tr("Create"), press = askMix })
	end)
end

--	Always the same order, add new options at the end
local function read(source)
	defaults()
	options.motor = storage.read("motor")
	options.reset = storage.read("reset")
	options.time = storage.read("time") or options.time
	options.height = storage.read("height") or options.height
	options.lead = storage.read("lead") or options.lead
	options.altitude = storage.read("altitude")
	options.saveLog = storage.read("saveLog") ~= false
	options.sound = storage.read("sound") ~= false
end

local function write(source)
	for _, name in ipairs({ "motor", "reset", "time", "height", "lead", "altitude", "saveLog", "sound" }) do
		storage.write(name, options[name])
	end
end

defaults()
restart()

limiter.source = {
	key = "KorsPM",
	name = "KORSPM",
	init = init, wakeup = wakeup, done = done, configure = configure, read = read, write = write
}

return limiter
