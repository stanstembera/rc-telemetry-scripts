--[[

  ============================
  ===        K O R S         ===
  ============================

  Widget pro barevná rádia s EdgeTX: graf výšky větroně, reset podržením přepínače, sám pozná start
  i přistání. Česká verze. Autor: Stanley J. Stembera, licence MIT.

  Potřebuje /WIDGETS/FLTLIB/lib.lua. Přepínač, poloha a způsob ukončení letu
  se volí v nastavení widgetu (podržet prst na widgetu).

--]]

--  ================================
--	  uživatelské nastavení
--  ================================
local settings = {
	yMaxInit = 40,		-- počáteční rozsah výšky v grafu (m)
	xMaxInit = 30,		-- počáteční rozsah času v grafu (s)
	tresholdAlt = 2,	-- výška, od které se let spustí a pod kterou skončí (m)
	holdTime = 2,		-- jak dlouho se musí držet přepínač reset (s)
	landTime = 3,		-- jak dlouho musí být model nízko, do letu se nepočítá (s)
	lowRxBt = 5			-- varování na nízké napětí přijímače (V)
}

local LIB_PATH = "/WIDGETS/FLTLIB/lib.lua"
local libChunk = loadScript(LIB_PATH)
local lib = libChunk and libChunk()

local UP, DOWN = 1, 2				-- values of the Position option
local STOP_ALT, STOP_SW = 1, 2		-- values of the Stop option

local switchInfo = getFieldInfo("sc")

local options = {
	{ "Switch",		SOURCE, switchInfo and switchInfo.id or 0 },
	{ "Position",	CHOICE, DOWN, { "NAHORU", "DOLŮ" } },
	{ "Stop",		CHOICE, STOP_ALT, { "Výškoměr", "Přepínač" } },
	{ "SaveLog",	BOOL, 1 },
	{ "Sound",		BOOL, 1 },
	{ "Demo",		SOURCE, 0 }			-- keep last, the radio stores options by position
}

local labels = {
	Switch		= "Přepínač reset",
	Position	= "Poloha pro reset",
	Stop		= "Konec letu určí",
	SaveLog		= "Ukládat lety",
	Sound		= "Zvuky",
	Demo		= "Demo přepínač"
}

local STATE_STOP, STATE_READY, STATE_CLIMB, STATE_GLIDE = 0, 1, 2, 3
local stateNames = { [0] = "STOP", "PŘIPRAVEN", "START", "KLUZ" }

--	One flight state for the whole radio: every instance of the widget shows the
--	same flight, so placing it on two screens does not log the flight twice.
local flight = nil

local function resetFlight()
	flight.graph = lib.newGraph(settings.xMaxInit, settings.yMaxInit)
	flight.launchAlt = 0
	flight.maxAlt = 0
	flight.duration = 0
	flight.lap = 0
	flight.maxSpeed = 0
	if not flight.demo then lib.resetBaro() end
end

local function findSensors()
	flight.altId = lib.fieldId("Alt")
	flight.rxBtId = lib.fieldId("RxBt")
	flight.gspdId = lib.fieldId("GSpd")
	flight.searched = getTime()
end

local function newSession(key, demo)
	flight = {
		model = key,
		demo = demo,			-- simulated flight
		state = STATE_STOP,
		number = 0,				-- launch counter
		start = 0,				-- time at start of flight (s)
		hook = 0,				-- time from start to hook release (s)
		held = 0,				-- how much of the reset is held (%)
		alt = 0, rxBt = 0, speed = 0
	}
	logBook = {}				-- shared with the RESULT widget
	findSensors()
	resetFlight()
end

local function startDemo()						-- real flights are put aside and come back unchanged
	local real, results = flight, logBook
	newSession(real.model, true)
	flight.options = real.options
	flight.real, flight.realResults = real, results
end

local function stopDemo()
	local options = flight.options
	logBook = flight.realResults
	flight = flight.real
	flight.options = options
	flight.released = false				-- the press belonged to the demo
end

local function beep(length)
	lib.beep(flight.options.Sound == 1, length)
end

local function sayLaunch(f)						-- the spoken launch altitude
	if f.options.Sound ~= 1 then return end
	playTone(1500, 300, 100, 0)					-- without PLAY_NOW: the altitude is spoken after it, not under it
	playNumber(math.floor(f.launchAlt + 0.5), UNIT_METERS or 0, 0)
end

local function readDemo(f, now)					-- the glider starts 2 s after the reset
	if f.state == STATE_STOP then
		f.demoLaunch = nil
	elseif f.demoLaunch == nil then
		f.demoLaunch = now + 2
		f.demoNumber = f.number + 1
	end
	local t = f.demoLaunch and now - f.demoLaunch or 0
	f.alt = lib.demoGlider(t, f.demoNumber or 1)
	f.rxBt = 5.1
	f.speed = f.alt > 0 and (t < 3 and 90 - 20*t or 28 + 5*math.sin(t/3)) or 0
end

local function dataProblem(f)					-- why it can not be reset
	if f.demo then return nil end
	return f.altId == 0 and "V modelu není čidlo Alt" or getRSSI() == 0 and "Model neposílá výšku" or nil
end

local function tick()
	local demoOn, demoStarted = lib.demoSwitch(flight.options.Demo)
	if flight.demo and not demoOn then
		stopDemo()
	elseif demoStarted and not flight.demo and flight.state <= STATE_READY then	-- never interrupts a real flight
		startDemo()
	end

	local f = flight
	local opt = f.options
	local now = getTime()/100

	if f.state == STATE_STOP and getTime() - f.searched > 200 then
		findSensors()							-- sensors may be discovered after the widget has started
	end

	local switch = lib.number(opt.Switch)
	if f.demo then
		readDemo(f, now)
	else
		f.alt = lib.number(f.altId)
		f.rxBt = lib.number(f.rxBtId)
		f.speed = lib.number(f.gspdId)
	end

	if opt.Position == UP then switch = -switch end		-- EdgeTX: switch up is negative
	local pressed = switch > 0

	--	The switch acts once per press, not when it is already on after power up. A lever may stay on.
	if not pressed then f.released, f.holdFrom = true, nil end
	local press = pressed and f.released
	f.held = 0

	if f.state <= STATE_READY then
		if press and dataProblem(f) == nil then	-- hold: zero the altitude and wait for the start
			f.holdFrom = f.holdFrom or now
			f.held = math.floor(math.min((now - f.holdFrom) / settings.holdTime, 1) * 100)
			if f.held == 100 then
				resetFlight()
				beep(250)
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
			f.takeOff = getDateTime()
			f.number = f.number + 1
			f.low = nil
			f.state = STATE_CLIMB
			if not f.demo then
				model.setTimer(0, { mode = 1 })	-- unlock lap timer
			end
		end

	elseif f.state == STATE_CLIMB and f.alt < f.maxAlt and f.alt > 2*settings.tresholdAlt then
		f.hook = now - f.start					-- altitude decreases: top of launch
		f.launchAlt = f.maxAlt
		f.state = STATE_GLIDE
		sayLaunch(f)

	else
		if opt.Stop == STOP_SW or f.alt >= settings.tresholdAlt - 1 then
			f.low = nil
		elseif f.low == nil then
			f.low = now
			f.landing = getDateTime()
		end
		if press or f.low and now - f.low >= settings.landTime then	-- landing: low for a while or a short press
			f.duration = math.max((f.low or now) - f.start, 0)
			if f.state == STATE_GLIDE then f.lap = math.max(f.duration - f.hook, 0) end
			if f.low == nil then f.landing = getDateTime() end
			f.released = false					-- the reset needs a new press
			f.state = STATE_STOP
			beep(500)
			if opt.SaveLog == 1 then
				f.logError = not lib.writeLog(f)
			end
			lib.addResult(f.lap)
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
		lib.addSample(f.graph, f.duration, f.alt)
	end
end

local function message(f)							-- what to do before the flight
	if f.state >= STATE_CLIMB then return nil end
	if f.held > 0 then return "Reset "..f.held.." %" end
	if f.logError then return "LET NEULOŽEN" end
	return dataProblem(f) or f.state == STATE_READY and "PŘIPRAVENO KE STARTU" or "Podrž přepínač reset"
end

local function draw(widget)
	local f = flight
	local dec = lib.decimalZero
	local flying = f.state >= STATE_CLIMB
	local lowRxBt = f.rxBt < settings.lowRxBt

	local full = widget.zone.w >= 300 and widget.zone.h >= 150
	local landed = f.state == STATE_STOP and f.duration > 0	-- the glide time blinks until the next reset

	local rows = {
		{ "Kluz", dec(f.lap).."s", landed },
		{ "Let", dec(f.duration).."s" },
		{ flying and "Výška" or "Max výška", dec(flying and f.alt or f.maxAlt).."m" },
		{ "Vyhození", dec(f.launchAlt).."m" }
	}
	if not full then								-- small zones show only the first value
		if not landed then
			rows[1] = rows[3]
		elseif getTime() % 100 >= 60 then
			rows[1][2] = ""
		end
	end
	if f.gspdId ~= 0 then
		rows[#rows+1] = { "Max km/h", dec(f.maxSpeed) }
	end
	rows[#rows+1] = { "RxBt", dec(f.rxBt).."V", lowRxBt }

	lib.drawFlight(widget.zone, {
		title = model.getInfo().name,
		state = (f.demo and "DEMO " or "")..stateNames[f.state],
		active = f.state ~= STATE_STOP,
		number = f.number,
		rows = rows,
		brief = "Kluz "..dec(f.lap).."s  Vyh "..dec(f.launchAlt).."m  Rx "..dec(f.rxBt).."V",
		graph = f.graph,
		launchAlt = f.state ~= STATE_CLIMB and f.launchAlt or nil
	})
	local text = message(f)
	if text then lib.drawBand(widget.zone, { { text } }) end
end

--  ================================
--	  widget interface
--  ================================
local function update(widget, opts)
	widget.options = opts
	if flight then flight.options = opts end
end

local function create(zone, opts)
	local widget = { zone = zone }
	if lib then
		local key = lib.modelKey()
		if flight == nil or flight.model ~= key then
			newSession(key)
		end
	end
	update(widget, opts)
	return widget
end

local function background(widget)
	if lib then tick() end
end

local function refresh(widget, event, touchState)
	if not lib then
		lcd.drawText(4, 4, "Chybí "..LIB_PATH, SMLSIZE + COLOR_THEME_WARNING)
		return
	end
	tick()
	draw(widget)
end

return {
	name = "KORS",
	options = options,
	create = create,
	update = update,
	background = background,
	refresh = refresh,
	translate = function(name) return labels[name] end
}
