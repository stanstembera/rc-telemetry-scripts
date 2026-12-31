--[[

  ==================================
  ===        K O R S P M         ===
  ==================================

  Color display widget for EdgeTX for electric gliders: altitude graph, motor
  time left, motor power, start height, flight time and logbook, like KORS.

  The motor is limited by the mixer script /SCRIPTS/MIXES/KORSPM.lua, which works
  even without this widget. The tool "KORSPM setup" sets the switches, limits and
  mixes, everything except the mixes can be changed in the settings of this widget too.
  Stanley J. Stembera

  Needs /WIDGETS/FLTLIB/lib.lua.

--]]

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

local LIB_PATH = "/WIDGETS/FLTLIB/lib.lua"
local libChunk = loadScript(LIB_PATH)
local lib = libChunk and libChunk()

local UP, DOWN = 1, 2				-- values of the position options
local SWITCH, STICK = 1, 2			-- values of the Power option

--	Exactly 10 options, EdgeTX has no room for more
local options = {
	{ "SaveLog",	BOOL, 1 },
	{ "Sound",		BOOL, 1 },
	{ "Time",		VALUE, 30, 1, 600 },
	{ "Alt",		VALUE, 100, 0, 1000 },
	{ "Motor",		SOURCE, 0 },
	{ "MotorOff",	CHOICE, UP, { "NAHORU", "DOLŮ" } },
	{ "Reset",		SOURCE, 0 },
	{ "ResetOn",	CHOICE, DOWN, { "NAHORU", "DOLŮ" } },
	{ "Power",		CHOICE, SWITCH, { "Přepínač", "Páka plynu" } },
	{ "Demo",		SOURCE, 0 }			-- the radio stores options by position, add new ones at the end
}

local labels = {
	SaveLog		= "Ukládat lety",
	Sound		= "Zvuky",
	Time		= "Limit motoru (s)",
	Alt			= "Limit výšky (m), 0 = bez",
	Motor		= "Zámek motoru",
	MotorOff	= "Poloha zamčeno",
	Reset		= "Přepínač reset",
	ResetOn		= "Poloha pro reset",
	Power		= "Výkon motoru řídí",
	Demo		= "Demo přepínač"
}

local LOCKED, READY, RUNNING, DONE = 0, 1, 2, 3		-- states of the mixer script
local CLIMB, GLIDE = 1, 2							-- parts of the flight

local reasons = { "Vypnuto: limit času", "Vypnuto: limit výšky", "Vypnul pilot", "Limit času, bez telemetrie", "Limit času, bez výškoměru" }
local problems = { "V modelu není čidlo Alt", "Model neposílá výšku", "Zamkni motor", "Reset jde jen na zemi", "Spusť v Tools: KORSPM nastavení",
	"Stáhni plyn", "Motor je zamčený, stáhni plyn", "Odemkni motor" }

local floor = math.floor

--	One flight for the whole radio, shared by every instance of the widget.
local f = nil
local flying = nil				-- CLIMB, GLIDE or nil on the ground
local script = nil				-- last values from the mixer script
local shownReady = nil
local shownDemo = false

local function readScript()							-- altitudes and times are in tenths
	local v = {}
	for i = 1, 14 do v[i] = getShmVar(i) or 0 end
	local age = getTime() - v[1]
	return {
		alive = v[1] > 0 and age >= 0 and age < 100,
		state = v[2], reason = v[3], problem = v[4], left = v[5], limitTime = v[6], limitAlt = v[7],
		alt = v[8], runTime = v[9], stopAlt = v[10] / 10, height = v[11], held = v[2] == RUNNING and 0 or v[12], power = v[2] == RUNNING and v[12] or 0, number = v[13],
		link = v[14] % 2 == 1, logError = floor(v[14] / 2) % 2 == 1, resetOn = floor(v[14] / 4) % 2 == 1,
		demo = floor(v[14] / 8) % 2 == 1
	}
end

local function clearFlight(s)
	local top = s and s.limitAlt > 0 and s.limitAlt * 1.1 or 40		-- the limit is visible in the graph
	f.graph = lib.newGraph(settings.xMaxInit, 40)
	f.graph.xScale = 10
	lib.fitY(f.graph, top)
	f.launchAlt, f.maxAlt, f.maxSpeed = 0, 0, 0
	f.stopAlt = nil
	f.duration, f.lap = 0, 0
	f.start = nil								-- time of the take-off, nil: still on the ground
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
	f.motorStart = now - s.runTime / 10
	f.logError = false
	f.demo = s.demo								-- demo flights have their own logbook file
	f.gspdId = lib.fieldId("GSpd")
	flying = CLIMB
end

local function endFlight(now)
	flying = nil
	if not f.start then return end				-- the motor was only tested on the ground
	lib.beep(f.options.Sound == 1, 500)
	if f.options.SaveLog == 1 then
		f.landing = getDateTime()
		f.logError = not lib.writeLog(f)
	end
	if not f.demo then lib.addResult(f.duration) end
end

local function sample(now)
	f.maxSpeed = math.max(f.maxSpeed, lib.number(f.gspdId))
	lib.addSample(f.graph, f.duration, f.alt)
end

--	Follows the mixer script. The flight is measured from the altitude of 2 m like in KORS,
--	the glide from the stop of the motor, it is only written to the logbook.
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
	if flying == nil and s.demo ~= shownDemo then	-- demo flights do not stay on the screen
		shownDemo, shownReady = s.demo, nil
		clearFlight(s)
	end
	if flying == nil then return end

	f.alt = s.alt / 10
	if not f.start then							-- take-off, without telemetry it is the start of the motor
		if f.alt > settings.startAlt then
			f.start = now
		elseif not s.link then
			f.start = f.motorStart
		end
		f.takeOff = f.start and getDateTime()
	end
	f.duration = f.start and now - f.start or 0
	f.maxAlt = math.max(f.maxAlt, f.alt)
	f.launchAlt = s.height / 10					-- maximum until 10 s after the motor stops
	if s.state == DONE then
		f.stopAlt = s.stopAlt > -900 and s.stopAlt or nil	-- where the motor stopped, as spoken
		if flying == CLIMB then
			flying = GLIDE
		end
		f.glideStart = math.max(f.motorStart + s.runTime / 10, f.start or now)	-- the motor may stop before the take-off
		f.lap = now - f.glideStart
		if not s.link or f.alt >= settings.landAlt then
			f.low = nil
		else
			f.low = f.low or now
		end
	end
	if f.start then sample(now) end

	if flying == GLIDE then						-- landing by the altimeter or by the reset switch
		if f.low and now - f.low >= settings.landTime then
			if f.start then						-- the waiting is not counted
				f.duration = math.max(f.low - f.start, 0)
				f.lap = math.max(f.low - f.glideStart, 0)
			end
			endFlight(now)
		elseif s.resetOn then
			endFlight(now)
		end
	end
end

--  ================================
--	  settings of the limiter
--  ================================
--	The settings of the widget are written to the file of the tool "KORSPM setup", never in
--	flight. The mixer script then reads the file again and locks the motor. A widget can not
--	change its own settings, so only what the pilot has changed is written. The rest stays as
--	the tool has set it.
local groups = { Time = "limits", Alt = "limits", Motor = "motor", MotorOff = "motor", Reset = "reset",
	ResetOn = "reset", Power = "power", Demo = "demo" }
local wanted = nil									-- changed settings waiting to be saved
local mixPending = nil								-- the motor switch was changed, its mix not yet
local mixWarning = false
local notice, noticeTime = nil, 0

local function setupName()
	return "/SCRIPTS/MIXES/KORSPM-"..string.gsub(model.getInfo().filename or "", "%.%w+$", "")..".txt"
end

local function readText()
	local file = io.open(setupName(), "r")
	local text = file and io.read(file, 400) or ""
	if file then io.close(file) end
	return text
end

local function readSetup()
	local text = readText()
	local v = {}
	for key, value in string.gmatch(text, "(%a+)=([^\r\n]*)") do v[key] = value end
	if not string.find(text, "^KORSPM 1\r?\n") or not string.find(text, "\nend") or v.model ~= model.getInfo().name
		or not (v.motor and tonumber(v.motorOff) and v.reset and tonumber(v.resetOn) and tonumber(v.time) and tonumber(v.alt)) then
		return nil
	end
	return v
end

local function writeSetup(v)
	local text = "KORSPM 1\nmodel="..model.getInfo().name
		.."\nmotor="..v.motor.."\nmotorOff="..v.motorOff.."\nstick="..(v.stick or "0")
		.."\nreset="..v.reset.."\nresetOn="..v.resetOn
		.."\ntime="..v.time.."\nalt="..v.alt.."\nlead="..(v.lead or 5)
		..(v.demoSwitch and "\ndemoSwitch="..v.demoSwitch or "")
		..(v.mixes and "\nmixes="..v.mixes or "")
		..(script.demo and "\ndemo="..getTime() or "").."\nend\n"		-- a running demo goes on
	local file = io.open(setupName(), "w")
	if file then
		io.write(file, text)
		io.close(file)
	end
	setShmVar(15, getTime())
	return readText() == text						-- a full or locked card is found only by reading
end

local function sourceName(id)						-- nil when nothing usable is chosen
	local info = id and id ~= 0 and getFieldInfo(id)
	local name = info and info.name
	if not name then return nil end
	return lib.fieldId(name) == id and name or lib.fieldId(string.lower(name)) == id and string.lower(name) or nil
end

local function show(text)
	notice, noticeTime = text, getTime()
end

local function saveSettings(w)
	local v = readSetup()
	local o, all = w.values, v == nil
	local motor, reset = sourceName(o.Motor), sourceName(o.Reset)
	if all then										-- the first setup, made only by the widget
		if not motor or not reset or not o.Time or o.Time < 1 then return end
		v = {}
	end
	local oldMotor, oldOff = v.motor, tonumber(v.motorOff)
	if (all or w.motor) and motor then
		v.motor, v.motorOff = motor, o.MotorOff == DOWN and 1024 or -1024
	end
	if (all or w.reset) and reset then
		v.reset, v.resetOn = reset, o.ResetOn == UP and -1024 or 1024
	end
	if (all or w.limits) and o.Time and o.Time > 0 and o.Alt then v.time, v.alt = o.Time, o.Alt end
	if all or w.power then v.stick = o.Power == STICK and "1" or "0" end
	if all or w.demo then v.demoSwitch = sourceName(o.Demo) end
	local a, b, d = lib.fieldId(v.motor), lib.fieldId(v.reset), v.demoSwitch and lib.fieldId(v.demoSwitch)
	if a == b or a == d or b == d then return show("Každý přepínač jen pro jednu věc") end
	if a ~= (oldMotor and lib.fieldId(oldMotor)) or v.motorOff ~= oldOff then v.mixes = "old" end
	if not writeSetup(v) then return show("Limity se neuložily, zkontroluj SD kartu") end
	mixPending = v.mixes and v or nil
	mixWarning = false
end

--	The last mix of the motor channel stops the motor by the switch position. After a change of
--	the switch a new line is added first and then the old one deleted, one of them always works.
local function changeMix(v)							-- returns false when the mixes are not those of the tool
	local maximum, first, output = getFieldInfo("max"), getFieldInfo("sa"), getFieldInfo("lua1")
	if not maximum or not first or not output then return false end
	local name = string.upper(v.motor)
	if not (string.find(name, "^S%a$") or string.find(name, "^SW%d$") or string.find(name, "^FL%d$")) then return false end	-- not a switch
	local position = v.motorOff + 0 > 0 and 3 or 1
	local index = (lib.fieldId(v.motor) - first.id) * 3 + position
	if index < 1 or not getSwitchValue(index) then return false end
	local found = nil
	for channel = 0, 31 do
		if model.getMixesCount(channel) == 3 then
			local a, b, c = model.getMix(channel, 0), model.getMix(channel, 1), model.getMix(channel, 2)
			if a.source == maximum.id and a.weight == -100 and a.multiplex == 0 and a.switch == 0
				and b.source >= output.id and b.source < output.id + 54 and b.weight == 200 and b.multiplex == 0 and b.switch == 0
				and c.source == maximum.id and c.weight == -100 and c.multiplex == 2 and c.switch ~= 0 then
				if found then return false end
				found = channel
				if c.switch == index then index = nil end
			end
		end
	end
	if not found then return false end
	if index == nil then return true end			-- already right
	model.insertMix(found, 3, { name = "KORSPM", source = maximum.id, weight = -100, offset = 0, multiplex = 2, switch = index })
	local new = model.getMixesCount(found) == 4 and model.getMix(found, 3)
	if not new or new.source ~= maximum.id or new.weight ~= -100 or new.multiplex ~= 2 or new.switch ~= index then return false end
	model.deleteMix(found, 2)
	return true
end

local function applySettings(s)						-- waits for the end of the flight
	if not s.alive or flying ~= nil or s.state == RUNNING then return end
	if wanted then
		local w = wanted
		wanted = nil
		saveSettings(w)
	elseif mixPending and s.state ~= READY and math.abs(lib.number(lib.fieldId(mixPending.motor)) - mixPending.motorOff) < 100 then
		local v = mixPending						-- the motor is off by the new switch
		mixPending = nil
		mixWarning = not changeMix(v)
		v.mixes = nil
		if not writeSetup(v) then show("Limity se neuložily, zkontroluj SD kartu") end
	end
	if s.state == READY then mixWarning = false end
end

local function message(s)							-- what happened or what to do
	if not s.alive then return "SKRIPT V MIXU NEBĚŽÍ" end
	if notice and getTime() - noticeTime < 500 then return notice end
	if not flying and mixPending then return problems[3] end
	if not flying and mixWarning then return "Oprav mixy: Tools, KORSPM nastavení" end
	if s.held > 0 then return "Reset "..s.held.." %" end
	if flying == CLIMB then return s.problem == 2 and "Bez výšky, hlídá se jen čas" or nil end
	if flying == GLIDE then
		return f.lap < 10 and reasons[s.reason] or nil
	end
	if f.logError or s.logError then return "LET NEULOŽEN" end
	return problems[s.problem] or s.state ~= READY and "Podrž přepínač reset" or "PŘIPRAVENO KE STARTU"
end

local function bandLines(s)						-- what to do, or the motor power with the time left
	local lines = {}
	if s.alive and s.state == RUNNING then
		local values = s.power.." %  "..lib.decimalZero(s.left / 10).." s"
		lines[1] = { "MOTOR "..values, values, s.power == 0 and COLOR_THEME_SECONDARY1 }
	end
	local text = message(s)
	if text then lines[#lines+1] = { text } end
	return lines
end

local function draw(zone)
	local s = script
	local dec = lib.decimalZero
	local rxBt = s.demo and 5.1 or lib.number(lib.fieldId("RxBt"))
	local motorView = s.alive and (s.state == READY or s.state == RUNNING)
	local limits = s.limitTime.."/"..(s.limitAlt > 0 and s.limitAlt or "-")
	local state = "STOP"
	if flying == GLIDE then
		state = "KLUZ"
	elseif motorView then
		state = s.state == RUNNING and "MOTOR" or "PŘIPRAVEN"
	end

	local alt = flying and f.alt or motorView and s.alt / 10 or f.maxAlt
	local full = zone.w >= 300 and zone.h >= 150
	local high = zone.h >= 244							-- room for the long labels
	local landed = flying == nil and f.start ~= nil		-- the flight time blinks until the next reset
	local stopAlt = f.stopAlt and dec(f.stopAlt).."m" or "-"
	local rows = {
		{ "Let", dec(f.duration).."s", landed },
		{ (flying or motorView) and "Výška" or high and "Max výška" or "Max", dec(alt).."m" },
		{ high and "Výška vypnutí" or "Vyp.", stopAlt },
		{ "Limit", limits },
		{ "RxBt", dec(rxBt).."V", rxBt < settings.lowRxBt }
	}
	if not full then								-- small zones show only the first value
		if not landed then
			rows[1] = rows[2]
		elseif getTime() % 100 >= 60 then
			rows[1][2] = ""
		end
	end
	local brief = motorView and "Let "..dec(f.duration).."s  Limit "..limits
		or "Let "..dec(f.duration).."s  Vyp. "..stopAlt

	lib.drawFlight(zone, {
		title = model.getInfo().name,
		state = s.demo and (zone.w < 300 and "DEMO" or "DEMO "..state) or state,
		active = flying ~= nil or motorView,
		number = s.number,
		rows = rows,
		brief = brief,
		graph = f.graph,
		launchAlt = motorView and s.limitAlt or f.stopAlt,	-- orange line: altitude limit, then the motor stop
	})
	lib.drawBand(zone, bandLines(s))
end

--  ================================
--	  widget interface
--  ================================
local function update(widget, opts)			-- called also without any change
	local seen = widget.seen					-- the radio changes the same table, so a copy
	local now = {}
	for name, group in pairs(groups) do
		now[name] = opts[name]
		if seen and seen[name] ~= now[name] then
			wanted = wanted or {}
			wanted[group] = true
		end
	end
	if wanted then wanted.values = now end
	widget.seen = now
	widget.options = opts
	if f then f.options = opts end
end

local function create(zone, opts)
	local widget = { zone = zone }
	if lib then
		local key = lib.modelKey()
		if f == nil or f.model ~= key then
			newSession(key)
			wanted, notice, mixWarning = nil, nil, false
			mixPending = readSetup()			-- the radio was turned off before the mix was changed
			if mixPending and not mixPending.mixes then mixPending = nil end
		end
	end
	update(widget, opts)
	return widget
end

local function background(widget)
	if not lib then return end
	tick()
	applySettings(script)
end

local function refresh(widget, event)
	if not lib then
		lcd.drawText(4, 4, "Chybí "..LIB_PATH, SMLSIZE + COLOR_THEME_WARNING)
		return
	end
	tick()
	applySettings(script)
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
