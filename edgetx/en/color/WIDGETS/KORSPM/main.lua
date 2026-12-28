--[[

  ==================================
  ===        K O R S P M         ===
  ==================================

  Color display widget for EdgeTX for electric gliders: altitude graph, motor
  time left, start height, glide time and logbook, like KORS.

  The motor is limited by the mixer script /SCRIPTS/MIXES/KORSPM.lua, which works
  even without this widget. The limits are set there.
  Stanley J. Stembera

  Needs /WIDGETS/FLTLIB/lib.lua.

--]]

--  ================================
--	  variables for user to adjust
--  ================================
local settings = {
	xMaxInit = 60,		-- initial max time on graph (s)
	landAlt = 2,		-- the flight ends below this altitude (m) ...
	landTime = 3,		-- ... after this time (s)
	lowRxBt = 5			-- receiver voltage warning (V)
}

local LIB_PATH = "/WIDGETS/FLTLIB/lib.lua"
local libChunk = loadScript(LIB_PATH)
local lib = libChunk and libChunk()

local options = {
	{ "SaveLog",	BOOL, 1 },
	{ "Sound",		BOOL, 1 }			-- the radio stores options by position, add new ones at the end
}

local labels = { SaveLog = "Save CSV log", Sound = "Sounds" }

local LOCKED, READY, RUNNING, DONE = 0, 1, 2, 3		-- states of the mixer script
local CLIMB, GLIDE = 1, 2							-- parts of the flight

local reasons = { "Stopped: time limit", "Stopped: altitude limit", "Stopped by the pilot", "Stopped: telemetry lost", "Stopped: altimeter lost" }
local problems = { "No Alt sensor in the model", "No altitude from the model", "Turn the motor switch off", "Reset on the ground only" }

local floor = math.floor

--	One flight for the whole radio, shared by every instance of the widget.
local f = nil
local flying = nil				-- CLIMB, GLIDE or nil on the ground
local script = nil				-- last values from the mixer script
local shownReady = nil

local function readScript()							-- altitudes and times are in tenths
	local v = {}
	for i = 1, 14 do v[i] = getShmVar(i) or 0 end
	local age = getTime() - v[1]
	return {
		alive = v[1] > 0 and age >= 0 and age < 100,
		state = v[2], reason = v[3], problem = v[4], left = v[5], limitTime = v[6], limitAlt = v[7],
		alt = v[8], runTime = v[9], height = v[11], held = v[12], number = v[13],
		link = v[14] % 2 == 1, logError = floor(v[14] / 2) % 2 == 1, resetOn = floor(v[14] / 4) % 2 == 1
	}
end

local function clearFlight(s)
	local top = s and s.limitAlt > 0 and s.limitAlt * 1.1 or 40		-- the limit is visible in the graph
	f.graph = lib.newGraph(settings.xMaxInit, 40)
	f.graph.xScale = 10
	lib.fitY(f.graph, top)
	f.launchAlt, f.maxAlt, f.maxSpeed = 0, 0, 0
	f.duration, f.lap, f.motor = 0, 0, 0
	f.low = nil
end

local function newSession(key)
	f = { model = key, number = 0, alt = 0 }
	flying, script, shownReady = nil, nil, nil
	logBook = {}				-- shared with the RESULT widget
	clearFlight()
end

local function startFlight(s, now)
	clearFlight(s)
	f.number = s.number
	f.start = now - s.runTime / 10
	f.takeOff = getDateTime()
	f.logError = false
	f.gspdId = lib.fieldId("GSpd")
	flying = CLIMB
end

local function endFlight(now)
	flying = nil
	lib.beep(f.options.Sound == 1, 500)
	if f.options.SaveLog == 1 then
		f.landing = getDateTime()
		f.logError = not lib.writeLog(f)
	end
	lib.addResult(f.lap)
end

local function sample(now)
	f.maxSpeed = math.max(f.maxSpeed, lib.number(f.gspdId))
	lib.addSample(f.graph, f.duration, f.alt)
end

--	Follows the mixer script: the flight starts with the motor, the glide with its stop.
local function tick()
	local s = readScript()
	script = s
	if not s.alive then return end
	local now = getTime() / 100

	if flying == nil then						-- on the ground
		if s.state == RUNNING then
			startFlight(s, now)
		elseif s.state == READY and shownReady ~= s.number then
			shownReady = s.number
			clearFlight(s)						-- prepared for the next start
		end
	elseif s.number ~= f.number or s.state == LOCKED or s.state == READY then
		endFlight(now)							-- the script was reset or loaded again
	end
	if flying == nil then return end

	f.alt = s.alt / 10
	f.duration = now - f.start
	f.maxAlt = math.max(f.maxAlt, f.alt)
	f.launchAlt = s.height / 10					-- maximum until 10 s after the motor stops
	if s.state == DONE then
		if flying == CLIMB then
			flying = GLIDE
			f.motor = s.runTime / 10
		end
		f.lap = math.max(f.duration - f.motor, 0)
		if not s.link or f.alt >= settings.landAlt then
			f.low = nil
		else
			f.low = f.low or now
		end
	end
	sample(now)

	if flying == GLIDE then						-- landing by the altimeter or by the reset switch
		if f.low and now - f.low >= settings.landTime then
			f.duration = f.low - f.start		-- the waiting is not counted
			f.lap = math.max(f.duration - f.motor, 0)
			endFlight(now)
		elseif s.resetOn then
			endFlight(now)
		end
	end
end

local function message(s)							-- what happened or what to do
	if not s.alive then return "MIXER SCRIPT NOT RUNNING" end
	if s.held > 0 then return "Reset "..s.held.." %" end
	if flying == CLIMB then return nil end
	if flying == GLIDE then
		return f.lap < 10 and reasons[s.reason] or nil
	end
	if f.logError or s.logError then return "LOG NOT SAVED" end
	return problems[s.problem] or s.state ~= READY and "Hold the reset switch" or nil
end

local function draw(zone)
	local s = script
	local dec = lib.decimalZero
	local rxBt = lib.number(lib.fieldId("RxBt"))
	local motorView = s.alive and (s.state == READY or s.state == RUNNING)
	local limits = s.limitTime.."/"..(s.limitAlt > 0 and s.limitAlt or "-")
	local state = "STOP"
	if flying == GLIDE then
		state = "GLIDE"
	elseif motorView then
		state = s.state == RUNNING and "MOTOR" or "READY"
	end

	local alt = flying and f.alt or motorView and s.alt / 10 or f.maxAlt
	local rows = {
		{ (flying or motorView) and "Alt" or "Max alt", dec(alt).."m" },
		{ motorView and "Motor" or "Lap", dec(motorView and s.left / 10 or f.lap).."s" },
		{ "Start", dec(f.launchAlt).."m" },
		{ "Flight", dec(f.duration).."s" },
		{ "Limit", limits },
		{ "RxBt", dec(rxBt).."V", rxBt < settings.lowRxBt }
	}
	local brief = motorView and "Motor "..dec(s.left / 10).."s  Limit "..limits
		or "Lap "..dec(f.lap).."s  Start "..dec(f.launchAlt).."m"

	lib.drawFlight(zone, {
		title = model.getInfo().name,
		state = state,
		active = flying ~= nil or motorView,
		number = s.number,
		rows = rows,
		brief = brief,
		graph = f.graph,
		launchAlt = motorView and s.limitAlt or f.launchAlt,	-- orange line: altitude limit, then start height
		notice = message(s)
	})
end

--  ================================
--	  widget interface
--  ================================
local function update(widget, opts)
	widget.options = opts
	if f then f.options = opts end
end

local function create(zone, opts)
	local widget = { zone = zone }
	if lib then
		local key = lib.modelKey()
		if f == nil or f.model ~= key then
			newSession(key)
		end
	end
	update(widget, opts)
	return widget
end

local function background(widget)
	if lib then tick() end
end

local function refresh(widget, event)
	if not lib then
		lcd.drawText(4, 4, "Missing "..LIB_PATH, SMLSIZE + COLOR_THEME_WARNING)
		return
	end
	tick()
	draw(event == nil and widget.zone or { w = LCD_W, h = LCD_H })
end

return {
	name = "KORSPM",
	options = options,
	create = create,
	update = update,
	background = background,
	refresh = refresh,
	translate = function(name) return labels[name] end
}
