--	KORSPM widget: altitude graph, motor time left, start height, glide time and
--	logbook, like KORS. The motor is limited even without the widget.

local core, limiter = ...
local tr = limiter.tr

--  ================================
--	  variables for user to adjust
--  ================================
local settings = {
	xMaxInit = 60,		-- initial max time on graph (s)
	landAlt = 2,		-- the flight ends below this altitude (m) ...
	landTime = 3,		-- ... after this time (s)
	lowRxBt = 5			-- receiver voltage warning (V)
}

local LOCKED, READY, RUNNING, DONE = 0, 1, 2, 3		-- states of the limiter
local CLIMB, GLIDE = 1, 2							-- parts of the flight

local reasons = { "Stopped: time limit", "Stopped: altitude limit", "Stopped by the pilot",
	"Stopped: altitude lost", "Stopped: script error" }
local problems = { "No altitude sensor", "No altitude from the model", "Turn the motor switch off",
	"Reset on the ground only", "Choose the motor source in Model - Lua", "Choose the reset switch in Model - Lua" }

local rxBtQueries = { { appId = 0xF104 }, { crsfId = 0x08, subId = 0 }, { name = "RxBatt" } }
local speedQueries = { { appIdStart = 0x0830, appIdEnd = 0x083F }, { name = "GPS Speed" } }

--	One flight for the whole radio, shared by every instance of the widget.
local f = nil
local flying = nil				-- CLIMB, GLIDE or nil on the ground
local shownReady = nil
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
	f.duration, f.lap, f.motor = 0, 0, 0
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
	f.start = now - s.runTime
	f.takeOff = os.date("*t")
	f.logError = false
	flying = CLIMB
end

local function endFlight()
	flying = nil
	if options.sound then system.playTone(1500, 500) end
	if options.saveLog then
		f.landing = os.date("*t")
		f.logError = not core.writeLog(f)
	end
	core.addResult(f.lap)
end

--	Follows the limiter: the flight starts with the motor, the glide with its stop.
local function tick()
	local s = limiter.data
	if not alive(s) then return end
	local now = os.clock()

	if f.read == nil or now - f.read >= 0.5 then
		f.read = now
		f.rxBt = number(rxBtQueries)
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
	if flying == nil then return end

	f.alt = s.alt
	f.duration = now - f.start
	f.maxAlt = math.max(f.maxAlt, f.alt)
	f.launchAlt = s.height						-- maximum until 10 s after the motor stops
	if s.state == DONE then
		if flying == CLIMB then
			flying = GLIDE
			f.motor = s.runTime
		end
		f.lap = math.max(f.duration - f.motor, 0)
		if not s.link or f.alt >= settings.landAlt then
			f.low = nil
		else
			f.low = f.low or now
		end
	end
	core.addSample(f.graph, f.duration, f.alt)

	if flying == GLIDE then						-- landing by the altimeter or by the reset switch
		if f.low and now - f.low >= settings.landTime then
			f.duration = f.low - f.start		-- the waiting is not counted
			f.lap = math.max(f.duration - f.motor, 0)
			endFlight()
		elseif s.resetOn then
			endFlight()
		end
	end
end

local function message(s)						-- what happened or what to do
	if not alive(s) then return "Turn on KORSPM in Model - Lua" end
	if s.held > 0 then return "Reset "..s.held.." %" end
	if flying == CLIMB then return nil end
	if flying == GLIDE then
		return f.lap < 10 and reasons[s.reason] or nil
	end
	if f.logError or s.logError then return "LOG NOT SAVED" end
	return problems[s.problem] or s.state ~= READY and "Hold the reset switch" or nil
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
	local rows = {
		{ tr((flying or motorView) and "Alt" or "Max alt"), dec(alt).."m" },
		{ tr(motorView and "Motor" or "Lap"), dec(motorView and s.left or f.lap).."s" },
		{ tr("Start"), dec(f.launchAlt).."m" },
		{ tr("Flight"), dec(f.duration).."s" },
		{ tr("Limit"), limits },
		{ tr("Receiver"), dec(f.rxBt).."V", f.rxBt < settings.lowRxBt }
	}
	local brief = motorView and tr("Motor").." "..dec(s.left).."s  "..tr("Limit").." "..limits
		or tr("Lap").." "..dec(f.lap).."s  "..tr("Start").." "..dec(f.launchAlt).."m"
	local notice = message(s)

	core.drawFlight(w, h, {
		title = model.name(),
		state = state,
		active = flying ~= nil or motorView,
		number = s.number,
		rows = rows,
		brief = brief,
		graph = f.graph,
		launchAlt = motorView and s.limitAlt or f.launchAlt,	-- orange line: altitude limit, then start height
		notice = notice and tr(notice) or nil
	})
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
