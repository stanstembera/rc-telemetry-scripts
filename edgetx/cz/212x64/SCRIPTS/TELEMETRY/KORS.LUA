--[[

  ============================
  ===        K O R S         ===
  ============================

  Telemetrie pro větroně kategorie KORS: graf výšky v čase, výška vypnutí,
  doba letu a kluzu, zápis letů na SD kartu. Vysílač s černobílým displejem 212x64.

  Reset podržením přepínače, start i přistání pozná skript sám.
  Graf se zaplněnou osou času se zhustí a osa se prodlouží o třetinu,
  osa výšky roste po 10 m. Skript nepotřebuje žádné další soubory.

  Texty na displeji jsou bez diakritiky, písmo těchto vysílačů ji nemá.

  Autor: Stanley J. Stembera, licence MIT

--]]

--  ================================
--	  uživatelské nastavení
--  ================================
local settings = {
	altRange = 40,		-- výška, na kterou stačí prázdný graf (m)
	timeRange = 30,		-- čas, na který stačí prázdný graf (s)
	startAlt = 2,		-- let začíná nad touto výškou, přistání je o 1 m níž (m)
	holdTime = 2,		-- jak dlouho se musí držet přepínač reset (s)
	landTime = 3,		-- jak dlouho musí být model nízko, do letu se nepočítá (s)
	saveLog = true,		-- true = ukládat lety na SD kartu, false = neukládat
	audioState = true	-- true = pípnout při změně stavu
}

local hardware = {
	launchSwitch = "sc",	-- výchozí přepínač (SA, SB, SC, SD ...), změní se v nastavení na rádiu
}

local function safeGetFieldId(name)
	local info = getFieldInfo(name)
	return info and info.id or 0
end

local function sensorExists(name)
	return getFieldInfo(name) ~= nil
end

local hasGps = sensorExists("GSpd")

local field = {
	altId = safeGetFieldId("Alt"),
	rxBtId = safeGetFieldId("RxBt"),
	gspdId = safeGetFieldId("GSpd"),
	launchSwitchId = safeGetFieldId(hardware.launchSwitch)
}

local GRAPH_LEFT, GRAPH_WIDTH = 14, 128	-- frame of the graph, one column holds one sample
local GRID = {10, 20, 40, 80, 160, 320}	-- distances of the altitude lines (m)
local EMPTY = -10						-- a column without a sample in the logbook
local PANEL, LABEL, NUMBER = 144, 146, 163	-- columns of the info panel

local IDLE, READY, CLIMB, GLIDE = 0, 1, 2, 3

local graph = { alts = {}, count = 0 }	-- samples, the range is in top (m), grid (m) and time (s)

local flight = {
	phase = IDLE,
	number = 0,					-- flights since the script was loaded
	alt = 0,					-- current altitude (m)
	speed = 0,					-- current GPS speed (km/h)
	rxBt = 0,					-- receiver voltage (V)
	held = 0,					-- how much of the reset is held (%)
	armed = false				-- the reset switch was off since its last action
	-- of one flight: start, released, low (s), takeOff, landing (dates),
	-- launchAlt, maxAlt (m), maxSpeed (km/h), duration, glide (s)
}

logBook = {}				-- share flight results with logbook script (global for RESULT.LUA)

local round = function(number, decimals)
  local mult = 10^(decimals or 0)
  return math.floor(number * mult + 0.5) / mult
end

decimalZero = function(number)
  return string.format("%02.01f", number)
end

local getSensorName = function(i)
	return model.getSensor(i).name
end

local resetBaro = function()
  for i = 0, 31 do
    local name = getSensorName(i)

    if string.lower(name) == "alt" then
      model.resetSensor(i)
      break
    end
  end
end

local quickSort
quickSort = function(array, le, ri)
    if ri-le < 1 then
        return array
    end

    local left = le
    local right =  ri
    local pivot = math.random( le, ri )

    array[pivot], array[right] = array[right], array[pivot]

    for i = le, ri do
        if array[i] > array[right] then
            array[left], array[i] = array[i], array[left]

            left = left + 1
        end
    end

    array[left], array[right] = array[right], array[left]

    quickSort(array, le, left-1)
    quickSort(array, left+1, ri)

    return array
end

local writeLog = function()
	local leadZero = function(number) return string.format("%02d", number) end
	local takeOff = flight.takeOff
	local landing = flight.landing
  	local fileName = "/LOGS/"..model.getInfo().name.."-LogBook-"..takeOff.year.."-"..takeOff.mon.."-"..takeOff.day..".csv"
  	local file = io.open(fileName, "r")
	local newFile = true

	if file ~= nil then
		newFile = false
		io.close(file)
	end

	file = io.open(fileName, "a")

	if newFile then io.write(file, "Date,TakeOff,Land,FlightNo,LaunchAltitude,MaxAltitude,MaxSpeed,Duration,Lap,AltGraph\r\n") end

	local date = takeOff.year.."-"..leadZero(takeOff.mon).."-"..leadZero(takeOff.day)
	local takeOff = leadZero(takeOff.hour)..":"..leadZero(takeOff.min)..":"..leadZero(takeOff.sec)
	local land = leadZero(landing.hour)..":"..leadZero(landing.min)..":"..leadZero(landing.sec)
	local flightNumber = flight.number
	local launchAltitude = decimalZero(flight.launchAlt)
	local maxAltitude = decimalZero(flight.maxAlt)
	local maxSpeed = decimalZero(flight.maxSpeed)
	local duration = decimalZero(flight.duration)
	local lap = decimalZero(flight.glide)
	local samples = {}
	for column = 1, GRAPH_WIDTH do
		samples[column] = round(graph.alts[column] or EMPTY, 2)
	end
	local altGraph = table.concat(samples, "_")

	io.write(file, date..","..takeOff..","..land..","..flightNumber..","..launchAltitude..","..maxAltitude..","..maxSpeed..","..duration..","..lap..","..altGraph.."\r\n")
  	io.close(file)
end

local beep = function(length)
	if settings.audioState then
		playTone(1500, length, 0, PLAY_NOW)
	end
end

local dataProblem = function()							-- why it can not be reset
	return field.altId == 0 and "Chybi cidlo Alt" or getRSSI() == 0 and "Nechodi vyska" or nil
end

local sayLaunch = function()							-- the spoken launch altitude
	if not settings.audioState then return end
	playTone(1500, 300, 100, 0)							-- without PLAY_NOW: the altitude is spoken after it, not under it
	playNumber(math.floor(flight.launchAlt + 0.5), UNIT_METERS or 0, 0)
end

--  ================================
--	  altitude graph
--  ================================
local function fitAltitude(alt)							-- whole tens of metres, at most six lines
	graph.top = math.max(graph.top, math.ceil(alt / 10) * 10)
	graph.grid = GRID[#GRID]
	for i = #GRID, 1, -1 do
		if graph.top <= 6 * GRID[i] then graph.grid = GRID[i] end
	end
end

local function condense()								-- three quarters of the columns stay, spread evenly
	local kept = GRAPH_WIDTH * 3 // 4
	for column = 1, GRAPH_WIDTH do
		graph.alts[column] = column <= kept and graph.alts[(4 * column - 1) // 3] or nil
	end
	graph.count = kept
	graph.time = graph.time / 3 * 4
end

local function addSample()								-- the next column is due after its share of the time
	fitAltitude(flight.alt)
	if flight.duration * GRAPH_WIDTH <= (graph.count + 1) * graph.time then return end
	graph.count = graph.count + 1
	graph.alts[graph.count] = flight.alt
	if graph.count == GRAPH_WIDTH then condense() end
end

local function rowOf(alt)
	return 64 - 64 * alt / graph.top
end

local function drawGraph()
	for alt = graph.grid, graph.top, graph.grid do
		local row = rowOf(alt)
		if row > 5 then lcd.drawNumber(0, math.floor(row) - 3, alt, SMLSIZE) end
		if row > 2 then lcd.drawLine(GRAPH_LEFT + 1, math.floor(row), GRAPH_LEFT + GRAPH_WIDTH, math.floor(row), DOTTED, 0) end
	end
	for column = 1, graph.count do
		local row = math.floor(rowOf(graph.alts[column]))
		if row < 63 then lcd.drawLine(GRAPH_LEFT + column, row, GRAPH_LEFT + column, 62, SOLID, 0) end
	end
end

--  ================================
--	  values and messages
--  ================================
local function drawMessage()							-- what to do before the flight, in a dark band across the graph
	if flight.phase >= CLIMB then return end
	local text = flight.held > 0 and "Reset "..flight.held.."%" or dataProblem() or flight.phase == READY and "PRIPRAVENO KE STARTU" or "Podrz reset"
	local hint = flight.phase == IDLE
	local x, y = GRAPH_LEFT + GRAPH_WIDTH // 2 + 1, 24
	lcd.drawFilledRectangle(GRAPH_LEFT, y, GRAPH_WIDTH + 2, hint and 20 or 11, FORCE)
	lcd.drawText(x, y + 2, text, SMLSIZE + INVERS + CENTER)
	if hint then lcd.drawText(x, y + 11, "Podrz ENTER: nastaveni", SMLSIZE + INVERS + CENTER) end
end

local function drawValues()
	local alt = decimalZero(flight.phase >= CLIMB and flight.alt or flight.maxAlt).."m"
	local glide = decimalZero(flight.glide).."s"
	local glideStyle = MIDSIZE + (flight.phase == IDLE and flight.duration > 0 and BLINK or 0)	-- blinks until the next reset
	local rxStyle = MIDSIZE + (flight.rxBt < 5 and BLINK or 0)

	lcd.drawLine(PANEL, 0, PANEL, 63, SOLID, 0)
	lcd.drawText(LABEL, 3, "Let", SMLSIZE)
	lcd.drawNumber(NUMBER, 0, flight.number, MIDSIZE + INVERS)
	lcd.drawText(LABEL, 16, "Klz", SMLSIZE)
	lcd.drawText(NUMBER, 13, glide, glideStyle)
	lcd.drawText(LABEL, 29, "Vys", SMLSIZE)
	lcd.drawText(NUMBER, 26, alt, MIDSIZE)
	lcd.drawText(LABEL, 42, "Vyh", SMLSIZE)
	lcd.drawText(NUMBER, 39, decimalZero(flight.launchAlt).."m", MIDSIZE)
	lcd.drawText(LABEL, 55, "RxB", SMLSIZE)
	lcd.drawText(NUMBER, 52, decimalZero(flight.rxBt).."V", rxStyle)

	-- over the bottom of the graph, inverted to stay readable on the columns
	lcd.drawText(15, 57, "Doba:"..decimalZero(flight.duration).."s", SMLSIZE + INVERS)
	if hasGps then
		lcd.drawText(80, 57, "max:"..decimalZero(flight.maxSpeed).."km/h", SMLSIZE + INVERS)
	end
end

--  ================================
--	  key events
--  ================================
-- one rotary detent / key press produces two events that are aliases of each
-- other (EVT_VIRTUAL_INC is EVT_KEY_FIRST(KEY_PLUS), followed by EVT_PLUS_BREAK),
-- so matching both would advance the selection twice. Match the portable
-- EVT_VIRTUAL_* constants only, and fall back to the legacy names just when the
-- virtual ones are missing.
local EVT_INC		= EVT_VIRTUAL_INC or EVT_PLUS_BREAK
local EVT_INC_REPT	= EVT_VIRTUAL_INC_REPT or EVT_PLUS_REPT
local EVT_DEC		= EVT_VIRTUAL_DEC or EVT_MINUS_BREAK
local EVT_DEC_REPT	= EVT_VIRTUAL_DEC_REPT or EVT_MINUS_REPT
local EVT_ENT		= EVT_VIRTUAL_ENTER or EVT_ENTER_BREAK
local EVT_ENT_LONG	= EVT_VIRTUAL_ENTER_LONG or EVT_ENTER_LONG
local EVT_EXT		= EVT_VIRTUAL_EXIT or EVT_EXIT_BREAK

--  ================================
--	  switch detection & config
--  ================================
local switches = {}
for _, name in ipairs({"sa","sb","sc","sd","se","sf","sg","sh"}) do
	local info = getFieldInfo(name)
	if info then
		switches[#switches+1] = { name = name, id = info.id }
	end
end

local setupMode = false
local setupStep = 1					-- 1=switch, 2=position, 3=stop mode
local switchIndex = 1
local positions = {"up", "down"}
local posLabels = { up = "DOLU", down = "NAHORU" }	-- skutečná poloha páčky, EdgeTX hodnota "up" (+100 %) je páčka dole
local stopLabels = { alt = "VYSKA", sw = "PREPINAC" }
local positionIndex = 1					-- 1=up, 2=down
local launchPosition = "up"				-- which switch position resets ("up"=swSR>0, "down"=swSR<0)
local stopModes = {"alt", "sw"}
local stopModeIndex = 1					-- 1=alt, 2=sw
local stopMode = "alt"					-- "alt"=altimeter landing detection, "sw"=manual switch stop
local CONFIG_PATH = "/SCRIPTS/TELEMETRY/KORS.cfg"

local function findSwitchIndex(name)
	for i, sw in ipairs(switches) do
		if sw.name == name then return i end
	end
	return nil
end

local function findOptionIndex(list, val)
	for i, v in ipairs(list) do
		if v == val then return i end
	end
	return 1
end

local function loadConfig()
	local file = io.open(CONFIG_PATH, "r")
	if file then
		local data = io.read(file, 128)
		io.close(file)
		if data then
			local name, pos, smode = string.match(data, "(%S+)%s+(%S+)%s*(%S*)")
			if not name then
				name = string.gsub(data, "%s+", "")
			end
			if name then
				local idx = findSwitchIndex(name)
				if idx then
					switchIndex = idx
					hardware.launchSwitch = name
					field.launchSwitchId = safeGetFieldId(name)
				end
			end
			if pos and (pos == "up" or pos == "down") then
				launchPosition = pos
				positionIndex = findOptionIndex(positions, pos)
			end
			if smode and (smode == "alt" or smode == "sw") then
				stopMode = smode
				stopModeIndex = findOptionIndex(stopModes, smode)
			end
			return
		end
	end
	local idx = findSwitchIndex(hardware.launchSwitch)
	if idx then
		switchIndex = idx
	elseif #switches > 0 then
		switchIndex = 1
		hardware.launchSwitch = switches[1].name
		field.launchSwitchId = switches[1].id
	end
end

local function saveConfig()
	local file = io.open(CONFIG_PATH, "w")
	if file then
		io.write(file, hardware.launchSwitch.."\n"..launchPosition.."\n"..stopMode)
		io.close(file)
	end
end

local function drawSetup()
	lcd.clear()
	lcd.drawText(62, 0, "NASTAVENI", DBLSIZE)

	local swStyle = setupStep == 1 and INVERS or 0
	local posStyle = setupStep == 2 and INVERS or 0
	local stopStyle = setupStep == 3 and INVERS or 0

	lcd.drawText(46, 20, "Prepinac:", SMLSIZE)
	local name = string.upper(switches[switchIndex].name)
	lcd.drawText(110, 18, name, MIDSIZE+swStyle)

	lcd.drawText(46, 34, "Reset:", SMLSIZE)
	local posLabel = posLabels[positions[positionIndex]]
	lcd.drawText(110, 32, posLabel, MIDSIZE+posStyle)

	lcd.drawText(46, 48, "Konec:", SMLSIZE)
	local stopLabel = stopLabels[stopModes[stopModeIndex]]
	lcd.drawText(110, 46, stopLabel, MIDSIZE+stopStyle)

	lcd.drawText(46, 58, "[+/-] zmena", SMLSIZE)
	lcd.drawText(120, 58, "[ENT] dalsi", SMLSIZE)
end

loadConfig()

--  ================================
--	  flight
--  ================================
local function clearFlight()							-- prepared for the next start
	graph.alts, graph.count, graph.time, graph.top = {}, 0, settings.timeRange, settings.altRange
	fitAltitude(0)
	flight.launchAlt, flight.maxAlt, flight.maxSpeed = 0, 0, 0
	flight.duration, flight.glide = 0, 0
	resetBaro()
end

local function takeOff(now)
	flight.phase, flight.number = CLIMB, flight.number + 1
	flight.start, flight.low = now, nil
	flight.takeOff = getDateTime()
	flight.launchAlt, flight.maxAlt, flight.maxSpeed = flight.alt, flight.alt, flight.speed
	graph.alts[1], graph.count = flight.alt, 1
	model.setTimer(0, {mode=1})							-- the timer of the model runs with the flight
end

local function land(now)								-- the time spent low is not counted
	local finish = flight.low or now
	if flight.low == nil then flight.landing = getDateTime() end
	flight.duration = math.max(finish - flight.start, 0)
	if flight.phase == GLIDE then flight.glide = math.max(finish - flight.released, 0) end
	flight.phase, flight.armed = IDLE, false			-- the reset needs a new press
	beep(500)
	if settings.saveLog then writeLog() end
	logBook[flight.number] = flight.glide
	quickSort(logBook, 1, #logBook)
end

local function waitForStart(pressed, now)				-- hold the switch: zero the altitude, then the model may start
	if not pressed or dataProblem() then
		flight.holdFrom = nil
	else
		flight.holdFrom = flight.holdFrom or now
		flight.held = math.floor(math.min((now - flight.holdFrom) / settings.holdTime, 1) * 100)
		if flight.held == 100 then
			clearFlight()
			beep(250)
			flight.phase, flight.readyFrom = READY, now
			flight.armed, flight.held = false, 0
		end
	end
	if flight.phase == READY and now - flight.readyFrom > 1 and flight.alt > settings.startAlt then	-- the sensor had time to zero
		takeOff(now)
	end
end

local function followFlight(pressed, now)
	flight.duration = now - flight.start
	flight.maxSpeed = math.max(flight.maxSpeed, flight.speed)

	local sinks = flight.alt < flight.maxAlt			-- the first drop is the release from the line
	flight.maxAlt = math.max(flight.maxAlt, flight.alt)
	if flight.phase == CLIMB then
		flight.launchAlt = flight.maxAlt
		if sinks and flight.alt > 2 * settings.startAlt then
			flight.phase, flight.released = GLIDE, now
			sayLaunch()
		end
	else
		flight.glide = now - flight.released
	end

	if stopMode == "sw" or flight.alt >= settings.startAlt - 1 then
		flight.low = nil
	elseif flight.low == nil then
		flight.low, flight.landing = now, getDateTime()
	end
	if pressed or flight.low and now - flight.low >= settings.landTime then
		land(now)
	else
		addSample()
	end
end

local function readSensors()
	flight.alt = getValue(field.altId)
	flight.rxBt = getValue(field.rxBtId)
	flight.speed = hasGps and getValue(field.gspdId) or 0
end

local function resetPressed()							-- once per press, not when it is already on after power up, a lever may stay on
	local position = getValue(field.launchSwitchId)
	local on = launchPosition == "up" and position > 0 or launchPosition == "down" and position < 0
	if not on then flight.armed, flight.holdFrom = true, nil end
	return on and flight.armed
end

--  ================================
--	  screen
--  ================================
local function run(event)

	-- setup mode handling
	if setupMode then
		if event == EVT_INC or event == EVT_INC_REPT then
			if setupStep == 1 then
				switchIndex = switchIndex < #switches and switchIndex + 1 or 1
			elseif setupStep == 2 then
				positionIndex = positionIndex < #positions and positionIndex + 1 or 1
			else
				stopModeIndex = stopModeIndex < #stopModes and stopModeIndex + 1 or 1
			end
		elseif event == EVT_DEC or event == EVT_DEC_REPT then
			if setupStep == 1 then
				switchIndex = switchIndex > 1 and switchIndex - 1 or #switches
			elseif setupStep == 2 then
				positionIndex = positionIndex > 1 and positionIndex - 1 or #positions
			else
				stopModeIndex = stopModeIndex > 1 and stopModeIndex - 1 or #stopModes
			end
		elseif event == EVT_ENT then
			if setupStep < 3 then
				setupStep = setupStep + 1
			else
				hardware.launchSwitch = switches[switchIndex].name
				field.launchSwitchId = switches[switchIndex].id
				launchPosition = positions[positionIndex]
				stopMode = stopModes[stopModeIndex]
				saveConfig()
				flight.armed = false
				beep(200)
				setupStep = 1
				setupMode = false
			end
		elseif event == EVT_EXT then
			switchIndex = findSwitchIndex(hardware.launchSwitch) or 1
			positionIndex = findOptionIndex(positions, launchPosition)
			stopModeIndex = findOptionIndex(stopModes, stopMode)
			setupStep = 1
			setupMode = false
		end
		drawSetup()
		return 0
	end

	-- long-press ENTER to open setup (only in idle state)
	if event == EVT_ENT_LONG and flight.phase < CLIMB then
		setupMode = true
		killEvents(EVT_ENT)
		drawSetup()
		return 0
	end

	local now = getTime() / 100
	readSensors()
	local pressed = resetPressed()
	flight.held = 0
	if flight.phase < CLIMB then
		waitForStart(pressed, now)
	else
		followFlight(pressed, now)
	end

	lcd.clear()
	drawGraph()
	drawValues()
	drawMessage()
	return 0
end

return { init = clearFlight, run = run }
