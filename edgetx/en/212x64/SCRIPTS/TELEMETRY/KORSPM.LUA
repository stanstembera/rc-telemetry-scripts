--[[

  ==================================
  ===        K O R S P M         ===
  ==================================

  Telemetry screen for EdgeTX for electric gliders: altitude graph, motor time
  left, start height, glide time and logbook, like KORS.

  The motor is limited by the mixer script /SCRIPTS/MIXES/KORSPM.LUA, which works
  even without this screen. The limits are set there.
  Stanley J. Stembera

  212x64

--]]

--  ================================
--	  variables for user to adjust
--  ================================
local settings = {
	xMaxInit = 60,		-- initial max time on graph (s)
	landAlt = 2,		-- the flight ends below this altitude (m) ...
	landTime = 3,		-- ... after this time (s)
	saveLog = true,		-- true = to write LOGs, false disable
	audioState = true	-- true = beep when the flight ends
}

local G_LEFT, G_WIDTH = 14, 128					-- graph: starting column, width = number of samples
local EMPTY = -10									-- value of an unused sample

local LOCKED, READY, RUNNING, DONE = 0, 1, 2, 3		-- states of the mixer script
local CLIMB, GLIDE = 1, 2							-- parts of the flight

local reasons = { "Time limit", "Altitude limit", "Stopped by pilot", "Telemetry lost", "Altimeter lost" }
local problems = { "No Alt sensor", "No altitude data", "Turn motor off", "Reset on ground" }

local floor = math.floor

local f = { number = 0, alt = 0 }
local flying = nil				-- CLIMB, GLIDE or nil on the ground
local script = nil				-- last values from the mixer script
local shownReady = nil

logBook = {}					-- share flight results with RESULT.LUA

local function dec(number)
	return string.format("%.1f", number)
end

local function sensor(name)
	local info = getFieldInfo(name)
	local v = info and getValue(info.id)
	return type(v) == "number" and v or 0
end

local function readScript()							-- altitudes and times are in tenths
	local v = motorLimit							-- global table of the mixer script
	if v == nil or v[1] == nil then return { alive = false } end
	return {
		alive = getTime() - v[1] < 100,
		state = v[2], reason = v[3], problem = v[4], left = v[5], limitTime = v[6], limitAlt = v[7],
		alt = v[8], runTime = v[9], height = v[11], held = v[12], number = v[13],
		link = v[14] % 2 == 1, logError = floor(v[14] / 2) % 2 == 1, resetOn = floor(v[14] / 4) % 2 == 1
	}
end

local function fitY(altitude)
	while altitude > f.yMax do f.yMax = f.yMax + 10 end
	f.yScale = 10
	while f.yMax / f.yScale > 6 do f.yScale = f.yScale * 2 end
end

local function clearFlight(s)
	f.alts, f.count = {}, 0
	f.xMax, f.yMax = settings.xMaxInit, 40
	fitY(s and s.limitAlt > 0 and s.limitAlt * 1.1 or 40)			-- the limit is visible in the graph
	f.launchAlt, f.maxAlt, f.maxSpeed = 0, 0, 0
	f.duration, f.lap, f.motor = 0, 0, 0
	f.low = nil
end

local function startFlight(s, now)
	clearFlight(s)
	f.number = s.number
	f.start = now - s.runTime / 10
	f.takeOff = getDateTime()
	f.logError = false
	flying = CLIMB
end

local function writeLog()							-- the same file as KORS, for LOGVIEW
	local t, l = f.takeOff, getDateTime()
	local fileName = "/LOGS/"..model.getInfo().name.."-LogBook-"..t.year.."-"..t.mon.."-"..t.day..".csv"
	local file = io.open(fileName, "r")
	local newFile = file == nil
	if file then io.close(file) end
	file = io.open(fileName, "a")
	if file == nil then return false end
	if newFile then io.write(file, "Date,TakeOff,Land,FlightNo,LaunchAltitude,MaxAltitude,MaxSpeed,Duration,Lap,AltGraph\r\n") end
	io.write(file, string.format("%04d-%02d-%02d,%02d:%02d:%02d,%02d:%02d:%02d,",
		t.year, t.mon, t.day, t.hour, t.min, t.sec, l.hour, l.min, l.sec)
		..f.number..","..dec(f.launchAlt)..","..dec(f.maxAlt)..","..dec(f.maxSpeed)..","..dec(f.duration)..","..dec(f.lap)..",")
	for i = 1, G_WIDTH do
		io.write(file, (i > 1 and "_" or "")..floor((f.alts[i] or EMPTY) * 100 + 0.5) / 100)
	end
	io.write(file, "\r\n")
	io.close(file)
	return true
end

local function endFlight(now)
	flying = nil
	if settings.audioState then playTone(1500, 500, 0, PLAY_NOW) end
	if settings.saveLog then f.logError = not writeLog() end
	local i = #logBook + 1							-- longest first
	while i > 1 and logBook[i-1] < f.lap do
		logBook[i] = logBook[i-1]
		i = i - 1
	end
	logBook[i] = f.lap
end

local function sample(now)
	f.maxSpeed = math.max(f.maxSpeed, sensor("GSpd"))
	fitY(f.alt)
	if f.duration <= (f.count + 1) * f.xMax / G_WIDTH then return end
	if f.count >= G_WIDTH then						-- graph is full: drop every 4th sample, X-axis +33 %
		local j = 0
		for i = 1, f.count do
			if i % 4 ~= 0 then
				j = j + 1
				f.alts[j] = f.alts[i]
			end
		end
		for i = j + 1, f.count do f.alts[i] = nil end
		f.count = j
		f.xMax = f.xMax * 4/3
	end
	f.count = f.count + 1
	f.alts[f.count] = f.alt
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

--  ================================
--	  drawing
--  ================================
local function rowOf(altitude)
	return floor(64 - 64 * altitude / f.yMax)
end

local function drawGraph(line)
	for i = f.yScale, f.yMax, f.yScale do
		local y = rowOf(i)
		if y > 5 then lcd.drawNumber(0, y - 3, i, SMLSIZE) end
		if y > 2 then lcd.drawLine(G_LEFT + 1, y, G_LEFT + G_WIDTH, y, DOTTED, 0) end
	end
	for i = 1, f.count do
		local y = math.max(rowOf(f.alts[i]), 0)
		if y < 63 then lcd.drawLine(G_LEFT + i, y, G_LEFT + i, 62, SOLID, 0) end
	end
	if line and line > 0 and line <= f.yMax then	-- altitude limit, then start height
		local y = math.max(rowOf(line), 0)
		lcd.drawLine(G_LEFT + 1, y, G_LEFT + G_WIDTH, y, SOLID, 0)
	end
end

local function message(s)							-- what happened or what to do
	if s.held > 0 then return "Reset "..s.held.."%" end
	local limits = s.limitTime.."s"..(s.limitAlt > 0 and "/"..s.limitAlt.."m" or "")
	if flying == CLIMB then return "MOTOR "..limits end
	if flying == GLIDE then
		return f.lap < 10 and reasons[s.reason] or nil
	end
	if f.logError or s.logError then return "LOG NOT SAVED" end
	return problems[s.problem] or s.state == READY and "READY "..limits or "Hold reset switch"
end

local function run(event)
	tick()
	lcd.clear()
	local s = script
	if not s.alive then
		lcd.drawText(2, 2, "NO SCRIPT", MIDSIZE)
		lcd.drawText(2, 24, "Choose KORSPM in", SMLSIZE)
		lcd.drawText(2, 36, "model, MIXER SCRIPTS", SMLSIZE)
		return 0
	end

	local motorView = s.state == READY or s.state == RUNNING
	local alt = flying and f.alt or motorView and s.alt / 10 or f.maxAlt
	local time = motorView and s.left / 10 or f.lap		-- motor time left, then the glide time
	local rxBt = sensor("RxBt")
	local rxStyle = MIDSIZE + (rxBt < 5 and BLINK or 0)

	drawGraph(motorView and s.limitAlt or f.launchAlt)
	lcd.drawLine(144, 0, 144, 63, SOLID, 0)			-- separate graph from info panel
	lcd.drawText(146, 3, "Flt", SMLSIZE)
	lcd.drawNumber(168, 0, s.number, MIDSIZE + INVERS)
	lcd.drawText(146, 16, "Alt", SMLSIZE)
	lcd.drawText(168, 13, dec(alt).."m", MIDSIZE)
	lcd.drawText(146, 29, "StA", SMLSIZE)
	lcd.drawText(168, 26, dec(f.launchAlt).."m", MIDSIZE)
	lcd.drawText(146, 42, motorView and "Mot" or "Lap", SMLSIZE)
	lcd.drawText(168, 39, dec(time).."s", MIDSIZE)
	lcd.drawText(146, 55, "RxB", SMLSIZE)
	lcd.drawText(168, 52, dec(rxBt).."V", rxStyle)
	lcd.drawText(15, 57, "Dur:"..dec(f.duration).."s", SMLSIZE + INVERS)
	local text = message(s)
	if text then lcd.drawText(16, 38, text, SMLSIZE + INVERS) end
	return 0
end

clearFlight()

return { run = run, background = tick }
