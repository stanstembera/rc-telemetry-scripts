--	KORS widget: altitude vs time of a sailplane, reset by holding a switch.

local core = ...
local tr = core.tr

--  ================================
--	  variables for user to adjust
--  ================================
local settings = {
	yMaxInit = 40,		-- initial max altitude on graph (m)
	xMaxInit = 30,		-- initial max time on graph (seconds)
	tresholdAlt = 2,	-- altitude threshold for starting and stopping the flight (m)
	holdTime = 2,		-- how long the reset switch must be held (s)
	landTime = 3,		-- how long the model must stay low, not counted in the flight (s)
	silentTime = 10,	-- slow telemetry sends the altitude only every few seconds (s)
	lowRxBt = 5			-- receiver voltage warning (V)
}

--	Sensors are found by their ids, their names depend on the language of the radio.
--	First the FrSky sensor, then the CRSF / ELRS one, then the usual name.
local sensors = {
	alt = { { appIdStart = 0x0100, appIdEnd = 0x010F }, { crsfId = 0x09, subId = 0 }, { name = "Altitude" } },
	rxBt = { { appId = 0xF104 }, { crsfId = 0x08, subId = 0 }, { name = "RxBatt" } },
	speed = { { appIdStart = 0x0830, appIdEnd = 0x083F }, { name = "GPS Speed" } }
}

local STOP_ALT, STOP_SW = 1, 2					-- values of the option "Flight ends by"

local STATE_STOP, STATE_READY, STATE_CLIMB, STATE_GLIDE = 0, 1, 2, 3
local stateNames = { [0] = "STOP", "READY", "LAUNCH", "GLIDE" }

--	One flight state for the whole radio: every instance of the widget shows the
--	same flight, so placing it on two screens does not log the flight twice.
local flight = nil

--	The options are shared too: a change made in one instance is copied to the others.
local optionNames = { "switch", "stop", "altitude", "saveLog", "sound", "demo" }
local instances = setmetatable({}, { __mode = "k" })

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

local function findSensors(f)
	f.altSensor = firstSource(sensors.alt)
	f.rxBtSensor = firstSource(sensors.rxBt)
	f.speedSensor = firstSource(sensors.speed)
	f.searched = os.clock()
end

local function number(source)					-- 0 without a sensor or before its first value
	local value = source and source:value()
	return type(value) == "number" and value or 0
end

local function altSource(f)
	return f.options.altitude or f.altSensor
end

local function meters(source)					-- the radio may be set to feet
	local value = number(source)
	if source and source:unit() == UNIT_FOOT then
		value = value * 0.3048
	end
	return value
end

local function kmh(source)						-- a new FrSky GPS sensor shows knots
	local value = number(source)
	local unit = source and source:unit()
	if unit == UNIT_KNOT then return value * 1.852 end
	if unit == UNIT_MILE_PER_HOUR then return value * 1.609 end
	if unit == UNIT_METER_PER_SECOND then return value * 3.6 end
	return value
end

local function isOn(switch)
	return switch ~= nil and switch:state() == true
end

--  ================================
--	  flight
--  ================================
local function resetFlight(f)
	f.graph = core.newGraph(settings.xMaxInit, settings.yMaxInit)
	f.launchAlt = 0
	f.maxAlt = 0
	f.duration = 0
	f.lap = 0
	f.maxSpeed = 0
	if not f.demo then
		findSensors(f)
		local sensor = altSource(f)
		if sensor and sensor.reset then sensor:reset() end		-- zero altitude at the launch place
	end
end

local function newSession(key, options, demo)
	local f = {
		model = key,
		options = options,
		demo = demo,			-- simulated flight
		state = STATE_STOP,
		number = 0,				-- launch counter
		start = 0,				-- time at start of flight (s)
		hook = 0,				-- time from start to hook release (s)
		held = 0,				-- how much of the reset is held (%)
		alt = 0, rxBt = 0, speed = 0
	}
	core.results = {}			-- shown by the RESULT widget
	findSensors(f)
	f.graph = core.newGraph(settings.xMaxInit, settings.yMaxInit)
	f.launchAlt, f.maxAlt, f.duration, f.lap, f.maxSpeed = 0, 0, 0, 0, 0
	return f
end

local function beep(f, length)
	if f.options.sound then
		system.playTone(1500, length)
	end
end

local function sayLaunch(f)						-- the spoken launch altitude
	if not f.options.sound then return end
	system.playTone(1500, 300)
	system.playNumber(math.floor(f.launchAlt + 0.5), UNIT_METER, 0)
end

local function readDemo(f, now)					-- the glider starts 2 s after the reset
	if f.state == STATE_STOP then
		f.demoLaunch = nil
	elseif f.demoLaunch == nil then
		f.demoLaunch = now + 2
		f.demoNumber = f.number + 1
	end
	local t = f.demoLaunch and now - f.demoLaunch or 0
	f.alt = core.demoGlider(t, f.demoNumber or 1)
	f.rxBt = 5.1
	f.speed = f.alt > 0 and (t < 3 and 90 - 20*t or 28 + 5*math.sin(t/3)) or 0
end

local function checkDemo()						-- real flights are put aside and come back unchanged
	local options = flight.options
	local on = isOn(options.demo)
	if flight.demo and not on then
		core.results = flight.realResults
		flight = flight.real
		flight.options = options
		flight.released = false			-- the press belonged to the demo
	elseif on and flight.demoWasOn == false and not flight.demo and flight.state <= STATE_READY then
		local real, results = flight, core.results
		flight = newSession(real.model, options, true)
		flight.real, flight.realResults = real, results
	end
	flight.demoWasOn = on						-- starts only when flipped, not when already on after power up
end

local function dataProblem(f)					-- why it can not be reset
	if f.demo then return nil end
	local source = altSource(f)
	if source == nil then return "No altitude sensor" end
	local age = source.age and source:age()
	if source:state() ~= true or age and age > settings.silentTime * 1000 then return "No altitude from the model" end
	return nil
end

local function tick()
	checkDemo()

	local f = flight
	local options = f.options
	local now = os.clock()

	if f.demo then
		readDemo(f, now)
	else
		if now - f.searched > 2 and (f.state == STATE_STOP or altSource(f) == nil) then
			findSensors(f)						-- sensors may be discovered after the widget has started
		end
		f.alt = meters(altSource(f))
		f.rxBt = number(f.rxBtSensor)
		f.speed = kmh(f.speedSensor)
	end

	local pressed = isOn(options.switch)

	--	The switch acts once per press, not when it is already on after power up. A lever may stay on.
	if not pressed then f.released, f.holdFrom = true, nil end
	local press = pressed and f.released
	f.held = 0

	if f.state <= STATE_READY then
		if press and dataProblem(f) == nil then	-- hold: zero the altitude and wait for the start
			f.holdFrom = f.holdFrom or now
			f.held = math.floor(math.min((now - f.holdFrom) / settings.holdTime, 1) * 100)
			if f.held == 100 then
				resetFlight(f)
				beep(f, 250)
				f.logError = false
				f.state = STATE_READY
				f.readyFrom = now
				f.released, f.held, f.demoLaunch = false, 0, nil
			end
		else
			f.holdFrom = nil
		end
		if f.state == STATE_READY and f.alt > settings.tresholdAlt and now - f.readyFrom > 1 then	-- start detected, the sensor had time to zero
			f.start = now
			f.takeOff = os.date("*t")
			f.number = f.number + 1
			f.low = nil
			f.state = STATE_CLIMB
		end

	elseif f.state == STATE_CLIMB and f.alt < f.maxAlt and f.alt > 2*settings.tresholdAlt then
		f.hook = now - f.start					-- altitude decreases: top of launch
		f.launchAlt = f.maxAlt
		f.state = STATE_GLIDE
		sayLaunch(f)

	else
		if options.stop == STOP_SW or f.alt >= settings.tresholdAlt - 1 then
			f.low = nil
		elseif f.low == nil then
			f.low = now
			f.landing = os.date("*t")
		end
		if press or f.low and now - f.low >= settings.landTime then	-- landing: low for a while or a short press
			f.duration = math.max((f.low or now) - f.start, 0)
			if f.state == STATE_GLIDE then f.lap = math.max(f.duration - f.hook, 0) end
			if f.low == nil then f.landing = os.date("*t") end
			f.released = false					-- the reset needs a new press
			f.state = STATE_STOP
			beep(f, 500)
			if options.saveLog then
				f.logError = not core.writeLog(f)
			end
			core.addResult(f.lap)
		end
	end

	if f.state >= STATE_CLIMB then
		f.duration = now - f.start
		f.maxAlt = math.max(f.alt, f.maxAlt)
		f.maxSpeed = math.max(f.speed, f.maxSpeed)
		if f.state == STATE_CLIMB then
			f.launchAlt = f.alt
		else
			f.lap = f.duration - f.hook
		end
		core.addSample(f.graph, f.duration, f.alt)
	end
end

--  ================================
--	  widget interface
--  ================================
local function create()
	local widget = {
		switch = system.getSource({ category = CATEGORY_SWITCH_POSITION, member = 8 }),	-- SC down
		stop = STOP_ALT,
		altitude = nil,							-- nil: found automatically
		saveLog = true,
		sound = true,
		demo = nil,
		painted = 0
	}
	local key = core.modelKey()
	if flight == nil or flight.model ~= key then
		flight = newSession(key, widget)
		instances = setmetatable({}, { __mode = "k" })
	else
		for _, name in ipairs(optionNames) do	-- one more widget: start with the current options
			widget[name] = flight.options[name]
		end
	end
	instances[widget] = true
	flight.options = widget
	return widget
end

local function wakeup(widget)
	tick()
	local now = os.clock()
	if now - widget.painted >= 0.1 and lcd.isVisible() then
		widget.painted = now
		lcd.invalidate()
	end
end

local function message(f)						-- what to do before the flight
	if f.held > 0 then return "Reset "..f.held.." %" end
	if f.logError then return "LOG NOT SAVED" end
	if f.options.switch == nil then return "Choose the reset switch" end
	if f.state >= STATE_CLIMB then
		return not f.demo and altSource(f) == nil and "No altitude sensor" or nil
	end
	return dataProblem(f) or f.state == STATE_READY and "Ready to start" or "Hold the reset switch"
end

local function paint(widget)
	local w, h = lcd.getWindowSize()
	local f = flight
	local dec = core.dec
	local flying = f.state >= STATE_CLIMB

	lcd.font(system.getVersion().lcdWidth >= 640 and FONT_S or FONT_XS)
	local _, smallH = lcd.getTextSize("0")		-- the same layout as in core.drawFlight()
	local full = w >= 300 and h >= 10*smallH
	local landed = f.state == STATE_STOP and f.duration > 0	-- the glide time blinks until the next reset
	local dark = landed and os.clock() % 1 >= 0.6

	local rows = {
		{ tr("Lap"), dark and " " or dec(f.lap).."s", landed },
		{ tr("Flight"), dec(f.duration).."s" },
		{ tr(flying and "Alt" or "Max alt"), dec(flying and f.alt or f.maxAlt).."m" },
		{ tr("Launch"), dec(f.launchAlt).."m" }
	}
	if not full and not landed then rows[1] = rows[3] end	-- small windows show only the first value
	if f.speedSensor then
		rows[#rows+1] = { "Max km/h", dec(f.maxSpeed) }
	end
	rows[#rows+1] = { tr("Receiver"), dec(f.rxBt).."V", f.rxBt < settings.lowRxBt }

	core.drawFlight(w, h, {
		title = model.name(),
		state = (f.demo and "DEMO " or "")..tr(stateNames[f.state]),
		active = f.state ~= STATE_STOP,
		number = f.number,
		rows = rows,
		brief = tr("Lap").." "..dec(f.lap).."s  "..tr("Launch").." "..dec(f.launchAlt).."m  Rx "..dec(f.rxBt).."V",
		graph = f.graph,
		launchAlt = f.state ~= STATE_CLIMB and f.launchAlt or nil
	})
	local text = message(f)
	if text then core.drawBand(w, h, { { tr(text) } }) end
end

local function configure(widget)
	local function field(label, add)
		add(form.addLine(tr(label)))
	end
	local function get(key) return function() return widget[key] end end
	local function set(key)
		return function(value)
			for instance in pairs(instances) do
				instance[key] = value
			end
			widget[key] = value
		end
	end

	field("Reset switch", function(line) form.addSwitchField(line, nil, get("switch"), set("switch")) end)
	field("Flight ends by", function(line)
		form.addChoiceField(line, nil, { { tr("Altimeter"), STOP_ALT }, { tr("Switch"), STOP_SW } }, get("stop"), set("stop"))
	end)
	field("Altitude sensor", function(line) form.addSensorField(line, nil, get("altitude"), set("altitude")) end)
	field("Save CSV log", function(line) form.addBooleanField(line, nil, get("saveLog"), set("saveLog")) end)
	field("Sounds", function(line) form.addBooleanField(line, nil, get("sound"), set("sound")) end)
	field("Demo switch", function(line) form.addSwitchField(line, nil, get("demo"), set("demo")) end)
end

--	Read in the order of optionNames, add new options at the end
local function read(widget)
	widget.switch = storage.read("switch")
	widget.stop = storage.read("stop") or STOP_ALT
	widget.altitude = storage.read("altitude")
	widget.saveLog = storage.read("saveLog") ~= false
	widget.sound = storage.read("sound") ~= false
	widget.demo = storage.read("demo")
end

local function write(widget)
	for _, name in ipairs(optionNames) do
		storage.write(name, widget[name])
	end
end

return {
	key = "kors",
	name = "KORS",
	create = create,
	wakeup = wakeup,
	paint = paint,
	configure = configure,
	read = read,
	write = write,
	title = false
}
