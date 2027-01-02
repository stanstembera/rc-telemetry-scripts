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
	lostTime = 2,			-- the altitude is lost after this time, then only the time limit stops the motor (s)
	silentTime = 10,		-- with a good link the last altitude is valid this long, slow telemetry sends it only every few seconds (s)
	holdTime = 2,			-- how long the reset switch must be held (s)
	resetMaxAlt = 15,		-- no reset above this altitude, so not in flight (m)
	heightTime = 10,		-- the start height is the maximum until this time after the motor stops (s)
	countdown = 5			-- beeps in the last seconds
}

local LOCKED, READY, RUNNING, DONE = 0, 1, 2, 3						-- states
local BY_TIME, BY_ALT, BY_PILOT, BY_LOST, BY_ERROR = 1, 2, 3, 4, 5	-- why the motor stopped, BY_LOST: time limit without altitude
local NO_SENSOR, NO_DATA, THROTTLE, TOO_HIGH, NO_MOTOR, NO_RESET = 1, 2, 3, 4, 5, 6	-- why it can not be reset or started
local reasonNames = { "TIME", "ALTITUDE", "PILOT", "LINK", "ERROR" }

local OFF_BELOW, ON_ABOVE = -973, -922		-- throttle -95 % and -90 %
local FULL = 1024
local DRIFT = 0.02							-- the zero follows the barometer drift before the start (m/s)

local floor, max, min = math.floor, math.max, math.min

--	Sensors are found by their ids: FrSky, then CRSF / ELRS
local altQueries = { { appIdStart = 0x0100, appIdEnd = 0x010F }, { crsfId = 0x09, subId = 0 }, { name = "Altitude" } }
local vspdQueries = { { appIdStart = 0x0110, appIdEnd = 0x011F }, { crsfId = 0x07, subId = 0 }, { name = "VSpeed" } }

local linkQuery = { appIdStart = 0xF101, appIdEnd = 0xF101 }	-- RSSI: a model is connected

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
	["This needs Ethos 26.1 or newer. Update the radio or create both motor mixes by hand as described in the guide."] =
		"Tlačítko potřebuje Ethos 26.1 nebo novější. Aktualizuj vysílač, nebo založ oba mixy motoru ručně podle návodu.",
	["The mix has already been created."] = "Mix už je vytvořený.",
	["The mix \"Motor\" will be created on the first free channel from CH5 up."] =
		"Na prvním volném kanálu od CH5 vznikne mix \"Motor\".",
	["Created. Now open Mixer, delete the old motor mixes and set the output of the mix \"Motor\" to the motor channel. Then test it without the propeller."] =
		"Hotovo. Teď otevři Mixér, smaž staré mixy motoru a v mixu \"Motor\" nastav výstup na kanál motoru. Pak ho vyzkoušej bez vrtule.",
	["MOTOR"] = "MOTOR",
	["Motor cut-off"] = "Výška vypnutí",
	["Cut-off"] = "Vypnutí",
	["Limit"] = "Limit",
	["Stopped: time limit"] = "Vypnuto: limit času",
	["Stopped: altitude limit"] = "Vypnuto: limit výšky",
	["Stopped by the pilot"] = "Vypnul pilot",
	["Time limit, altitude lost"] = "Limit času, bez výšky",
	["No altitude, time limit only"] = "Bez výšky, hlídá se jen čas",
	["Stopped: script error"] = "Vypnuto: chyba skriptu",
	["No altitude sensor"] = "Chybí senzor výšky",
	["No altitude from the model"] = "Model neposílá výšku",
	["Turn the motor switch off"] = "Vypni přepínač motoru",
	["Throttle down"] = "Stáhni plyn",
	["Ready to start"] = "Připraveno ke startu",
	["Reset on the ground only"] = "Reset jde jen na zemi",
	["Choose the motor source in Model - Lua"] = "Zvol motor v Model - Lua",
	["Choose the reset switch in Model - Lua"] = "Zvol reset v Model - Lua",
	["Demo: turn off the model"] = "Demo: vypni model",
	["Demo: flip the switch again"] = "Demo: přepni znovu",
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
	if type(value) ~= "number" or age and age > settings.silentTime * 1000 then return nil end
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
	p.lastValid = now
	local sent = now - age / 1000

	local vspd = reading(p.vspdSensor, UNIT_FOOT_PER_SECOND, 0.3048)
	if vspd then
		p.vspd = vspd
	elseif p.prevTime == nil or sent - p.prevTime > settings.silentTime then
		p.prevAlt, p.prevTime, p.vspd = value, sent, 0
	elseif sent - p.prevTime >= 0.5 then
		p.vspd = (p.vspd + (value - p.prevAlt) / (sent - p.prevTime)) / 2
		p.prevAlt, p.prevTime = value, sent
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

--	A switch turned off ends the run. A closed stick does not, the pilot keeps full control
--	of the motor until a limit is reached.
local function isSwitch(source)
	local category = source and source.category and source:category()
	return category ~= nil and (category == CATEGORY_SWITCH or category == CATEGORY_SWITCH_POSITION
		or category == CATEGORY_FUNCTION_SWITCH or category == CATEGORY_LOGIC_SWITCH)
end
limiter.motorIsSwitch = function() return isSwitch(options.motor) end

local function beep(length, frequency)
	if options.sound then system.playTone(frequency or 1500, length) end
end

local function writeLog()
	local t = p.startDate
	local name = string.gsub(model.name(), '[/\\:*?"<>|]', "_")
	local path = core.logDir.."/"..name..(data.demo and "-DEMO" or "").."-MotorLimit-"..t.year.."-"..t.month.."-"..t.day..".csv"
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
end

local function stop(why, now, where)			-- where: altitude with the telemetry delay added
	data.state, data.reason = DONE, why
	p.stopTime = now
	data.runTime = now - p.startTime
	p.cutAlt = data.alt
	data.stopAlt = p.lastValid and now - p.lastValid <= settings.silentTime and where or nil	-- for the screen
	p.logged = false
	beep(300, 1000)
	if options.sound and data.stopAlt then
		system.playNumber(floor(where + 0.5), UNIT_METER, 0)	-- at once: where the motor stopped
	end
end

local function restart()						-- new model or new start of the script: locked
	data = {
		state = LOCKED, reason = 0, problem = 0, held = 0, number = 0,
		alt = 0, left = 0, runTime = 0, height = 0, limitTime = 0, limitAlt = 0,
		power = 0,							-- motor power while it may run (%)
		link = false, resetOn = false, logError = false, beat = nil,
		demo = false, demoRefused = false
	}
	p = { alt = 0, zero = 0, vspd = 0, searched = -10, primed = false, resetReleased = false, logged = true }
	limiter.data = data
end

local function defaults()
	options = { motor = nil, reset = nil, time = 30, height = 100, lead = 5, altitude = nil, saveLog = true, sound = true, demo = nil }
end

--  ================================
--	  demo mode
--  ================================
--	Simulates flights without the model, the value of the source stays 0, so the real
--	motor never runs. Starts only when the switch is flipped and no model is connected,
--	never while the motor may run. Leaving it always locks the motor.
local function lock()
	data.state, data.reason, p.logged = LOCKED, 0, true
	data.runTime, p.cutAlt, data.height = 0, 0, 0
	p.resetFrom, p.resetReleased, p.primed = nil, false, false
	p.lastValid, p.prevAlt, p.prevTime, p.vspd = nil, nil, nil, 0
end

local function connected()
	return reading(options.altitude or p.altSensor or firstSource(altQueries)) ~= nil
		or reading(firstSource({ linkQuery })) ~= nil
end

local function checkDemo()
	local on = options.demo ~= nil and options.demo:state() == true
	if data.demo or on and p.demoWasOn == false then
		local live = connected()
		if data.demo and (live or not on) then
			data.demo, p.demoNumber = false, data.number	-- the limits alternate also after leaving the demo
			p.alt, p.zero, data.number = p.real.alt, p.real.zero, p.real.number
			lock()
		elseif not data.demo and not live and data.state ~= RUNNING then
			finish()						-- log of the last real start
			data.demo = true
			p.real = { alt = p.alt, zero = p.zero, number = data.number }
			p.alt, p.zero, data.number = 0, 0, p.demoNumber or 0
			lock()
		end
	end
	p.demoWasOn = on
	data.demoRefused = on and not data.demo
end

local function simulate(now, dt)
	p.lastValid = now
	if data.state == LOCKED or data.state == READY then
		p.alt, p.zero, p.vspd = 0, 0, 0
		return
	end
	local target							-- vertical speed (m/s)
	if data.state == RUNNING and data.power == 0 then	-- throttle closed
		target = -1
	elseif data.state == RUNNING then		-- odd starts reach the altitude limit, even ones the time limit
		target = options.height == 0 and 4
			or data.number % 2 == 1 and max(3, min(options.height / (0.6 * options.time), 30))
			or 0.7 * options.height / options.time
	elseif p.alt == 0 and p.vspd <= 0 then	-- landed
		return
	else									-- glide for about 45 s with weak thermals
		target = -max(1, p.cutAlt / 45) * (1 + 1.2 * math.sin((now - p.stopTime) / 3))
	end
	p.vspd = p.vspd + (target - p.vspd) * min(dt, 1)
	p.alt = max(p.alt + p.vspd * min(dt, 1), 0)
	if p.alt == 0 then p.vspd = 0 end
end

local function step()							-- returns the throttle 0 to FULL
	local now = os.clock()
	local dt = p.lastRun and now - p.lastRun or 0
	p.lastRun = now
	checkDemo()
	if data.demo then
		simulate(now, dt)
	else
		readAltitude(now)
	end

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
	elseif useAlt and not data.demo and (options.altitude or p.altSensor) == nil then
		problem = NO_SENSOR
	elseif not ready then
		problem = NO_DATA
	elseif (state == LOCKED or state == DONE) and link and data.number > 0 and rel > settings.resetMaxAlt then
		problem = TOO_HIGH
	elseif state ~= RUNNING and not off and (state ~= READY or not p.primed) then
		problem = THROTTLE
	end
	data.problem = problem

	-- ends the flight on the screen: only a new press after the motor stopped, not a switch left on since the reset
	if not reset or state == RUNNING then p.resetFresh = not reset end
	data.resetOn = reset and p.resetFresh == true and state ~= RUNNING and problem == 0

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
	if data.state == RUNNING then				-- losing the altitude never stops the motor, the model may be just above the ground
		if ready then p.lostBeep = false elseif not p.lostBeep then p.lostBeep = true beep(400, 700) end
		data.runTime = now - p.startTime
		left = options.time - data.runTime
		data.height = max(data.height, rel)
		local expected = rel + max(0, min(p.vspd, 30)) * options.lead / 10	-- where the model is by now
		if left <= 0 then
			stop(ready and BY_TIME or BY_LOST, now, expected)
		elseif useAlt and expected >= options.height then
			stop(BY_ALT, now, expected)
		elseif off and isSwitch(options.motor) then
			stop(BY_PILOT, now, expected)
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

	local output = 0
	if data.state == RUNNING and not off then output = max(0, min(floor((throttle + 1024) / 2), FULL)) end
	data.power = floor(output / FULL * 100 + 0.5)
	return data.demo and 0 or output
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
	if not model.createMix then					-- older Ethos
		return message("This needs Ethos 26.1 or newer. Update the radio or create both motor mixes by hand as described in the guide.")
	end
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

local function chosen(source)				-- an empty field may be a source of the category "none", not nil
	if source and source.category and source:category() == CATEGORY_NONE then return nil end
	return source
end

local function configure(source)
	local function field(label, add)
		return add(form.addLine(tr(label)))
	end
	local function get(key) return function() return options[key] end end
	local function set(key) return function(value) options[key] = value end end
	local function pick(key) return function(value) options[key] = chosen(value) end end
	local function number(label, key, low, high, suffix, decimals)
		field(label, function(line)
			local edit = form.addNumberField(line, nil, low, high, get(key), set(key))
			edit:suffix(suffix)
			if decimals then edit:decimals(decimals) end
		end)
	end

	field("Motor", function(line) form.addSourceField(line, nil, get("motor"), pick("motor")) end)
	field("Reset switch", function(line) form.addSwitchField(line, nil, get("reset"), pick("reset")) end)
	number("Time limit", "time", 1, 600, " s")
	number("Altitude limit (0 = off)", "height", 0, 1000, " m")
	number("Telemetry delay", "lead", 0, 30, " s", 1)
	field("Altitude sensor", function(line) form.addSensorField(line, nil, get("altitude"), pick("altitude")) end)
	field("Save CSV log", function(line) form.addBooleanField(line, nil, get("saveLog"), set("saveLog")) end)
	field("Sounds", function(line) form.addBooleanField(line, nil, get("sound"), set("sound")) end)
	field("Demo switch", function(line) form.addSwitchField(line, nil, get("demo"), pick("demo")) end)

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
	options.motor = chosen(storage.read("motor"))
	options.reset = chosen(storage.read("reset"))
	options.time = storage.read("time") or options.time
	options.height = storage.read("height") or options.height
	options.lead = storage.read("lead") or options.lead
	options.altitude = chosen(storage.read("altitude"))
	options.saveLog = storage.read("saveLog") ~= false
	options.sound = storage.read("sound") ~= false
	options.demo = chosen(storage.read("demo"))
end

local function write(source)
	for _, name in ipairs({ "motor", "reset", "time", "height", "lead", "altitude", "saveLog", "sound", "demo" }) do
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
