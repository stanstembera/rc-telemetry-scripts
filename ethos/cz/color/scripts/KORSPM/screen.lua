--	KORSPM widget: altitude graph, motor time left, motor power, altitude of the motor
--	stop, flight time and logbook, like KORS. The motor is limited even without the widget.

local core, limiter = ...
local tr = limiter.tr

--  ================================
--	  variables for user to adjust
--  ================================
local settings = {
	xMaxInit = 60,		-- initial max time on graph (s)
	startAlt = 2,		-- the flight starts above this altitude (m), like in KORS
	landAlt = 2,		-- the flight ends below this altitude (m) ...
	landTime = 3,		-- ... after this time (s)
	lowRxBt = 5			-- receiver voltage warning (V)
}

local floor = math.floor
local LOCKED, READY, RUNNING, DONE = 0, 1, 2, 3		-- states of the limiter
local CLIMB, GLIDE = 1, 2							-- parts of the flight

local reasons = { "Stopped: time limit", "Stopped: altitude limit", "Stopped by the pilot",
	"Time limit, altitude lost", "Stopped: script error" }
local problems = { "No altitude sensor", "No altitude from the model", "Turn the motor switch off",
	"Reset on the ground only", "Choose the motor source in Model - Lua", "Choose the reset switch in Model - Lua" }

local rxBtQueries = { { appId = 0xF104 }, { crsfId = 0x08, subId = 0 }, { name = "RxBatt" } }
local speedQueries = { { appIdStart = 0x0830, appIdEnd = 0x083F }, { name = "GPS Speed" } }

--	One flight for the whole radio, shared by every instance of the widget.
local f = nil
local flying = nil				-- CLIMB, GLIDE or nil on the ground
local shownReady = nil
local shownDemo = false
local options = { saveLog = true, sound = true }

local function number(queries)
	for _, query in ipairs(queries) do
		query.category = CATEGORY_TELEMETRY_SENSOR
		local source = system.getSource(query)
		if source then
			local value = source:value()
			return type(value) == "number" and value or 0, source:unit()
		end
	end
	return 0
end

local function kmh()							-- a new FrSky GPS sensor shows knots
	local value, unit = number(speedQueries)
	if unit == UNIT_KNOT then return value * 1.852 end
	if unit == UNIT_MILE_PER_HOUR then return value * 1.609 end
	if unit == UNIT_METER_PER_SECOND then return value * 3.6 end
	return value
end

local function alive(s)
	return s.beat ~= nil and os.clock() - s.beat < 1
end

local function clearFlight(s)
	f.graph = core.newGraph(settings.xMaxInit, 40)
	f.graph.xScale = 10
	core.fitY(f.graph, s and s.limitAlt * 1.1 or 40)	-- the limit is visible in the graph
	f.launchAlt, f.maxAlt, f.maxSpeed = 0, 0, 0
	f.stopAlt = nil
	f.duration, f.lap = 0, 0
	f.start = nil								-- time of the take-off, nil: still on the ground
	f.low = nil
end

local function newSession(key)
	f = { model = key, number = 0, alt = 0, rxBt = 0 }
	flying, shownReady = nil, nil
	core.results = {}
	clearFlight()
end

local function startFlight(s, now)
	clearFlight(s)
	f.number = s.number
	f.motorStart = now - s.runTime
	f.logError = false
	f.demo = s.demo								-- demo flights have their own logbook file
	flying = CLIMB
end

local function endFlight()
	flying = nil
	if not f.start then return end				-- the motor was only tested on the ground
	if options.sound then system.playTone(1500, 500) end
	if options.saveLog then
		f.landing = os.date("*t")
		f.logError = not core.writeLog(f)
	end
	if not f.demo then core.addResult(f.duration) end
end

--	Follows the limiter. The flight is measured from the altitude of 2 m like in KORS,
--	the glide from the stop of the motor, it is only written to the logbook.
local function tick()
	local s = limiter.data
	if not alive(s) then return end
	local now = os.clock()

	if f.read == nil or now - f.read >= 0.5 then
		f.read = now
		f.rxBt = s.demo and 5.1 or number(rxBtQueries)
		if flying then f.maxSpeed = math.max(f.maxSpeed, kmh()) end
	end

	if flying == nil then						-- on the ground
		if s.state == RUNNING then
			startFlight(s, now)
		elseif s.state == READY and shownReady ~= s.number then
			shownReady = s.number
			clearFlight(s)						-- prepared for the next start
		end
	elseif s.number ~= f.number or s.state == LOCKED or s.state == READY then
		endFlight()								-- the limiter was reset or loaded again
	end
	if flying == nil and s.demo ~= shownDemo then	-- demo flights do not stay on the screen
		shownDemo, shownReady = s.demo, nil
		clearFlight(s)
	end
	if flying == nil then return end

	f.alt = s.alt
	if not f.start then							-- take-off, without telemetry it is the start of the motor
		if f.alt > settings.startAlt then
			f.start = now
		elseif not s.link then
			f.start = f.motorStart
		end
		f.takeOff = f.start and os.date("*t")
	end
	f.duration = f.start and now - f.start or 0
	f.maxAlt = math.max(f.maxAlt, f.alt)
	f.launchAlt = s.height						-- maximum until 10 s after the motor stops
	if s.state == DONE then
		f.stopAlt = s.stopAlt					-- where the motor stopped, as spoken
		if flying == CLIMB then
			flying = GLIDE
		end
		f.glideStart = math.max(f.motorStart + s.runTime, f.start or now)	-- the motor may stop before the take-off
		f.lap = now - f.glideStart
		if not s.link or f.alt >= settings.landAlt then
			f.low = nil
		else
			f.low = f.low or now
		end
	end
	if f.start then core.addSample(f.graph, f.duration, f.alt) end

	if flying == GLIDE then						-- landing by the altimeter or by the reset switch
		if f.low and now - f.low >= settings.landTime then
			if f.start then						-- the waiting is not counted
				f.duration = math.max(f.low - f.start, 0)
				f.lap = math.max(f.low - f.glideStart, 0)
			end
			endFlight()
		elseif s.resetOn then
			endFlight()
		end
	end
end

local function message(s)						-- what happened or what to do
	if not alive(s) then return "Turn on KORSPM in Model - Lua" end
	if s.held > 0 then return "Reset "..s.held.." %" end
	if flying == CLIMB then return s.problem == 2 and "No altitude, time limit only" or nil end
	if flying == GLIDE then
		return f.lap < 10 and reasons[s.reason] or nil
	end
	if f.logError or s.logError then return "LOG NOT SAVED" end
	if s.demoRefused and s.state ~= READY and s.problem ~= 3 and s.problem ~= 4 then
		return s.link and "Demo: turn off the model" or "Demo: flip the switch again"
	end
	if s.problem == 3 and not limiter.motorIsSwitch() then return "Throttle down" end
	return problems[s.problem] or s.state ~= READY and "Hold the reset switch" or "Ready to start"
end

--  ================================
--	  widget interface
--  ================================
local function create()
	local key = core.modelKey()
	if f == nil or f.model ~= key then newSession(key) end
	return { painted = 0 }
end

local function wakeup(widget)
	tick()
	local now = os.clock()
	if now - widget.painted >= 0.1 and lcd.isVisible() then
		widget.painted = now
		lcd.invalidate()
	end
end

local IDLE_COLOR = lcd.RGB(90, 90, 90)

local function bandLines(s)						-- what to do, or the motor power with the time left
	local lines = {}
	if alive(s) and s.state == RUNNING then
		lines[1] = { "MOTOR "..s.power.." %  "..core.dec(s.left).." s", s.power == 0 and IDLE_COLOR }
	end
	local text = message(s)
	if text then lines[#lines+1] = { tr(text) } end
	return lines
end

local function paint(widget)
	local w, h = lcd.getWindowSize()
	local s = limiter.data
	local dec = core.dec
	local motorView = alive(s) and (s.state == READY or s.state == RUNNING)
	local limits = s.limitTime.."/"..(s.limitAlt > 0 and s.limitAlt or "-")
	local state = "STOP"
	if flying == GLIDE then
		state = tr("GLIDE")
	elseif motorView then
		state = tr(s.state == RUNNING and "MOTOR" or "READY")
	end

	local alt = flying and f.alt or motorView and s.alt or f.maxAlt
	lcd.font(system.getVersion().lcdWidth >= 640 and FONT_S or FONT_XS)
	local _, smallH = lcd.getTextSize("0")		-- the same layout as in core.drawFlight()
	local full = w >= 300 and h >= 10*smallH
	local landed = flying == nil and f.start ~= nil		-- the flight time blinks until the next reset
	local dark = landed and os.clock() % 1 >= 0.6
	local stopAlt = f.stopAlt and dec(f.stopAlt).."m" or "-"
	local rows = {
		{ tr("Flight"), dark and " " or dec(f.duration).."s", landed },
		{ tr((flying or motorView) and "Alt" or "Max alt"), dec(alt).."m" },
		{ tr(h >= 14*smallH and "Motor cut-off" or "Cut-off"), stopAlt },
		{ tr("Limit"), limits },
		{ tr("Receiver"), dec(f.rxBt).."V", f.rxBt < settings.lowRxBt }
	}
	if not full and not landed then rows[1] = rows[2] end	-- small windows show only the first value
	local brief = motorView and tr("Flight").." "..dec(f.duration).."s  "..tr("Limit").." "..limits
		or tr("Flight").." "..dec(f.duration).."s  "..tr("Cut-off").." "..stopAlt

	core.drawFlight(w, h, {
		title = model.name(),
		state = (s.demo and "DEMO " or "")..state,
		active = flying ~= nil or motorView,
		number = s.number,
		rows = rows,
		brief = brief,
		graph = f.graph,
		launchAlt = motorView and s.limitAlt or f.stopAlt or 0,	-- orange line: altitude limit, then the motor stop
	})
	core.drawBand(w, h, bandLines(s))
end

local function configure(widget)
	for _, item in ipairs({ { "Save CSV log", "saveLog" }, { "Sounds", "sound" } }) do
		form.addBooleanField(form.addLine(tr(item[1])), nil,
			function() return options[item[2]] end, function(value) options[item[2]] = value end)
	end
end

local function read(widget)
	options.saveLog = storage.read("saveLog") ~= false
	options.sound = storage.read("sound") ~= false
end

local function write(widget)
	storage.write("saveLog", options.saveLog)
	storage.write("sound", options.sound)
end

return {
	key = "korspm",
	name = "KORSPM",
	create = create,
	wakeup = wakeup,
	paint = paint,
	configure = configure,
	read = read,
	write = write,
	title = false
}
