--[[

  ==================================
  ===        K O R S P M         ===
  ==================================

  Telemetry screen for EdgeTX for electric gliders: altitude graph, motor time
  left, motor power, start height, flight time and logbook, like KORS.

  The motor is limited by the mixer script /SCRIPTS/MIXES/KORSPM.LUA, which works
  even without this screen. The tool "KORSPM setup" sets the switches and limits.
  Stanley J. Stembera

  212x64

--]]

--  ================================
--	  variables for user to adjust
--  ================================
local settings = {
	xMaxInit = 60,		-- initial max time on graph (s)
	startAlt = 2,		-- the flight starts above this altitude (m), like in KORS
	landAlt = 2,		-- the flight ends below this altitude (m) ...
	landTime = 3,		-- ... after this time (s)
	saveLog = true,		-- true = to write LOGs, false disable
	audioState = true	-- true = beep when the flight ends
}

local G_LEFT, G_WIDTH = 14, 128					-- graph: starting column, width = number of samples
local EMPTY = -10									-- value of an unused sample

local LOCKED, READY, RUNNING, DONE = 0, 1, 2, 3		-- states of the mixer script
local CLIMB, GLIDE = 1, 2							-- parts of the flight

local reasons = { "Time limit", "Altitude limit", "Stopped by pilot", "Time, no telem.", "Time, no altitude" }
local problems = { "No Alt sensor", "No altitude data", "Lock the motor", "Reset on ground", "Run KORSPM in Tools",
	"Throttle down", "Locked, thr. down", "READY - UNLOCK" }

local floor = math.floor

local f = { number = 0, alt = 0 }
local flying = nil				-- CLIMB, GLIDE or nil on the ground
local script = nil				-- last values from the mixer script
local shownReady = nil
local shownDemo = false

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
		alt = v[8], runTime = v[9], stopAlt = v[10] / 10, height = v[11], held = v[2] == RUNNING and 0 or v[12], power = v[2] == RUNNING and v[12] or 0, number = v[13],
		link = v[14] % 2 == 1, logError = floor(v[14] / 2) % 2 == 1, resetOn = floor(v[14] / 4) % 2 == 1,
		demo = floor(v[14] / 8) % 2 == 1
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
	f.stopAlt = nil
	f.duration, f.lap = 0, 0
	f.start = nil								-- time of the take-off, nil: still on the ground
	f.low = nil
end

local function startFlight(s, now)
	clearFlight(s)
	f.number = s.number
	f.motorStart = now - s.runTime / 10
	f.logError = false
	f.demo = s.demo								-- demo flights have their own logbook file
	flying = CLIMB
end

local function writeLog()							-- the same file as KORS, for LOGVIEW
	local t, l = f.takeOff, getDateTime()
	local fileName = "/LOGS/"..model.getInfo().name..(f.demo and "-DEMO" or "").."-LogBook-"..t.year.."-"..t.mon.."-"..t.day..".csv"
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
	if not f.start then return end				-- the motor was only tested on the ground
	if settings.audioState then playTone(1500, 500, 0, PLAY_NOW) end
	if settings.saveLog then f.logError = not writeLog() end
	if f.demo then return end
	local i = #logBook + 1							-- longest first
	while i > 1 and logBook[i-1] < f.duration do
		logBook[i] = logBook[i-1]
		i = i - 1
	end
	logBook[i] = f.duration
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

local function message(s)							-- what happened or what to do, up to two lines
	if s.held > 0 then return "Reset "..s.held.."%" end
	local limits = s.limitTime.."s"..(s.limitAlt > 0 and "/"..s.limitAlt.."m" or "")
	if flying == CLIMB then return s.problem == 2 and "NO ALT, time only" or nil end
	if flying == GLIDE then
		return f.lap < 10 and reasons[s.reason] or nil
	end
	if f.logError or s.logError then return "LOG NOT SAVED" end
	return problems[s.problem] or s.state ~= READY and "Hold reset switch" or "READY TO START", s.problem == 0 and s.state == READY and limits or nil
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
	local rxBt = s.demo and 5.1 or sensor("RxBt")
	local rxStyle = MIDSIZE + (rxBt < 5 and BLINK or 0)

	local landed = flying == nil and f.start ~= nil and BLINK or 0	-- the flight time blinks until the next reset
	drawGraph(motorView and s.limitAlt or f.stopAlt or 0)
	lcd.drawLine(144, 0, 144, 63, SOLID, 0)			-- separate graph from info panel
	lcd.drawText(146, 3, "Flt", SMLSIZE)
	lcd.drawNumber(168, 0, s.number, MIDSIZE + INVERS)
	lcd.drawText(146, 16, "Dur", SMLSIZE)
	lcd.drawText(168, 13, dec(f.duration).."s", MIDSIZE + landed)
	lcd.drawText(146, 29, "Alt", SMLSIZE)
	lcd.drawText(168, 26, dec(alt).."m", MIDSIZE)
	lcd.drawText(146, 42, "Off", SMLSIZE)
	lcd.drawText(168, 39, f.stopAlt and dec(f.stopAlt).."m" or "-", MIDSIZE)
	lcd.drawText(146, 55, "RxB", SMLSIZE)
	lcd.drawText(168, 52, dec(rxBt).."V", rxStyle)
	if s.demo then lcd.drawText(G_LEFT + G_WIDTH - 21, 57, "DEMO", SMLSIZE + INVERS) end
	local text, more = message(s)
	if s.state == RUNNING then						-- motor power and the time left
		text, more = "MOTOR "..s.power.."% "..dec(s.left / 10).."s", text
	end
	if text then									-- dark band across the graph
		local y = LCD_W < 200 and 33 or 24
		lcd.drawFilledRectangle(G_LEFT, y, G_WIDTH + 2, more and 20 or 11, FORCE)
		lcd.drawText(G_LEFT + G_WIDTH // 2 + 1, y + 2, text, SMLSIZE + INVERS + CENTER)
		if more then lcd.drawText(G_LEFT + G_WIDTH // 2 + 1, y + 11, more, SMLSIZE + INVERS + CENTER) end
	end
	return 0
end

clearFlight()

return { run = run, background = tick }
