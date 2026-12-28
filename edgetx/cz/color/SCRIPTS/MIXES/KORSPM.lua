--[[

  ==================================
  ===        K O R S P M         ===
  ==================================

  Mixer script for EdgeTX for electric gliders. The motor may run only once,
  until the time limit or the altitude limit is reached, whichever comes first.
  Then it stays off until the script is reset on the ground.
  Stanley J. Stembera

  The altitude comes from the telemetry sensor "Alt" (vario or altimeter in the
  model). Same file for monochrome and color radios.

  THE MIXES OF THE MOTOR CHANNEL MUST BE SET EXACTLY LIKE THIS:
    1. source MAX,                weight -100
    2. source output "Motor",     weight  200, Add
    3. source MAX,                weight -100, Replace, switch: motor off position
  Without the script (missing file, error, loading) line 1 keeps the motor off.
  Line 3 stops the motor directly, even if Lua does not run at all.

  Always make the first tests WITHOUT THE PROPELLER.

--]]

--  ================================
--	  variables for user to adjust
--  ================================
local settings = {
	altName = "Alt",		-- altitude sensor (m)
	vspdName = "VSpd",		-- vertical speed sensor (m/s), calculated from the altitude if missing
	lostTime = 2,			-- the motor is stopped when the altitude is missing for this time (s)
	holdTime = 2,			-- how long the reset switch must be held (s)
	resetMaxAlt = 15,		-- no reset above this altitude, so not in flight (m)
	heightTime = 10,		-- the start height is the maximum until this time after the motor stops (s)
	countdown = 5,			-- beeps in the last seconds
	saveLog = true,			-- write every start to /LOGS
	sound = true			-- beeps, vibration and spoken start height
}

local LOCKED, READY, RUNNING, DONE = 0, 1, 2, 3						-- states
local BY_TIME, BY_ALT, BY_PILOT, BY_LINK, BY_SENSOR = 1, 2, 3, 4, 5	-- why the motor stopped
local NO_SENSOR, NO_DATA, THROTTLE, TOO_HIGH = 1, 2, 3, 4			-- why it can not be reset or started
local reasonNames = { "TIME", "ALTITUDE", "PILOT", "LINK", "SENSOR" }

local OFF_BELOW, ON_ABOVE = -973, -922		-- throttle -95 % and -90 %
local DRIFT = 0.02							-- the zero follows the barometer drift before the start (m/s)

local floor, max = math.floor, math.max

local inputs = {
	{ "Motor", SOURCE },				-- throttle stick or motor switch
	{ "Reset", SOURCE },				-- reset switch
	{ "Čas s", VALUE, 1, 600, 30 },		-- time limit (s)
	{ "Výška m", VALUE, 0, 1000, 100 },		-- altitude limit (m), 0: time only
	{ "Předstih 0,1 s", VALUE, 0, 30, 5 }			-- telemetry delay (0.1 s)
}
local outputs = { "Motor" }

local state = LOCKED
local problem = 0
local reason = 0
local altId, vspdId, searched = 0, 0, nil
local alt, zero = 0, 0						-- sensor altitude, sensor altitude at the ground
local vspd = 0
local lastValid = nil						-- time of the last good altitude
local prevAlt, prevTime = nil, nil			-- for the calculated vertical speed
local lastRun = nil
local primed = false						-- throttle was off since the reset
local resetFrom, resetReleased = nil, false
local startTime, stopTime = 0, 0
local startDate = nil
local runTime, cutAlt, height = 0, 0, 0
local number = 0
local logged = true
local logError = false
local lastBeep = 0

motorLimit = {}								-- read by the telemetry screen on monochrome radios

local function fieldId(name)
	local info = getFieldInfo(name)
	return info and info.id or 0
end

local function beep(length, frequency)
	if settings.sound then
		playTone(frequency or 1500, length, 0, PLAY_NOW)
	end
end

local function readAltitude(now)
	if altId == 0 or not lastValid or now - lastValid > 200 then	-- sensors may be discovered later
		if not searched or now - searched >= 100 then
			altId, vspdId = fieldId(settings.altName), fieldId(settings.vspdName)
			searched = now
		end
	end
	if altId == 0 or getRSSI() == 0 then return end

	local value, fresh
	if getSourceValue then					-- knows whether the sensor is still sending
		local current
		value, current, fresh = getSourceValue(altId)
	else
		value, fresh = getValue(altId), true
	end
	if type(value) ~= "number" or not fresh then return end
	alt = value
	lastValid = now

	if vspdId ~= 0 then
		local v = getValue(vspdId)
		vspd = type(v) == "number" and v or 0
	elseif prevAlt == nil or now - prevTime > 200 then
		prevAlt, prevTime, vspd = alt, now, 0
	elseif now - prevTime >= 50 then
		vspd = (vspd + (alt - prevAlt) * 100 / (now - prevTime)) / 2
		prevAlt, prevTime = alt, now
	end
end

local function writeLog(limitTime, limitAlt)
	local t = startDate
	local fileName = "/LOGS/"..model.getInfo().name.."-MotorLimit-"..t.year.."-"..t.mon.."-"..t.day..".csv"
	local file = io.open(fileName, "r")
	local newFile = file == nil
	if file then io.close(file) end
	file = io.open(fileName, "a")
	if file == nil then return false end
	if newFile then
		io.write(file, "Date,Start,StartNo,LimitTime,LimitAltitude,MotorTime,StoppedBy,StopAltitude,StartHeight\r\n")
	end
	io.write(file, string.format("%04d-%02d-%02d,%02d:%02d:%02d,%d,%d,%d,%.1f,%s,%.1f,%.1f\r\n",
		t.year, t.mon, t.day, t.hour, t.min, t.sec, number, limitTime, limitAlt,
		runTime, reasonNames[reason], cutAlt, height))
	io.close(file)
	return true
end

local function finish(limitTime, limitAlt)		-- the start height is known
	if logged then return end
	logged = true
	if settings.saveLog then
		logError = not writeLog(limitTime, limitAlt)
	end
	if settings.sound and lastValid and playNumber then
		playNumber(floor(height + 0.5), UNIT_METERS or 0, 0)
	end
end

local function stop(why, now)
	state = DONE
	reason = why
	stopTime = now
	runTime = (now - startTime) / 100
	cutAlt = alt - zero
	logged = false
	beep(800, 1000)
	if settings.sound and playHaptic then playHaptic(400, 0) end
end

local function publish(now, limitTime, limitAlt, left, held, link, resetOn)
	local data = {
		floor(now), state, reason, problem,
		floor(max(left, 0) * 10 + 0.5), limitTime, limitAlt,
		floor((alt - zero) * 10 + 0.5), floor(runTime * 10 + 0.5),
		floor(cutAlt * 10 + 0.5), floor(height * 10 + 0.5),
		held, number, (link and 1 or 0) + (logError and 2 or 0) + (resetOn and 4 or 0)
	}
	if setShmVar then							-- color radios: widgets have their own Lua
		for i = 1, #data do setShmVar(i, data[i]) end
	else
		for i = 1, #data do motorLimit[i] = data[i] end
	end
end

local function run(throttle, reset, limitTime, limitAlt, lead)
	local now = getTime()
	local dt = lastRun and (now - lastRun) / 100 or 0
	lastRun = now
	readAltitude(now)

	local useAlt = limitAlt > 0
	local link = lastValid ~= nil and now - lastValid <= settings.lostTime * 100
	local ready = link or not useAlt			-- a time limit alone works without telemetry
	local off = throttle < OFF_BELOW
	local rel = alt - zero

	problem = 0
	if useAlt and altId == 0 then
		problem = NO_SENSOR
	elseif not ready then
		problem = NO_DATA
	elseif (state == LOCKED or state == DONE) and link and number > 0 and rel > settings.resetMaxAlt then
		problem = TOO_HIGH
	elseif state ~= RUNNING and not off and (state ~= READY or not primed) then
		problem = THROTTLE
	end

	-- reset: hold the switch, only on the ground and with the motor off
	local held = 0
	if reset <= 512 then
		resetReleased = true					-- ignored when already on after power up
		resetFrom = nil
	elseif resetReleased and state ~= RUNNING and problem == 0 then
		resetFrom = resetFrom or now
		held = floor(math.min((now - resetFrom) / settings.holdTime, 100))
		if held >= 100 then
			finish(limitTime, limitAlt)
			state, reason = READY, 0
			zero, rel = alt, 0
			runTime, cutAlt, height = 0, 0, 0
			primed = off
			logError = false
			resetFrom, resetReleased = nil, false
			beep(150)
			beep(150, 2000)
		end
	else
		resetFrom = nil
	end

	if state == READY then
		if link then							-- slow drift of the barometer while waiting
			zero = zero + max(-DRIFT * dt, math.min(rel, DRIFT * dt))
			rel = alt - zero
		end
		if off then
			primed = ready						-- after a lost link the throttle must be closed first
		elseif not ready then
			primed = false
		elseif primed and throttle > ON_ABOVE then
			state = RUNNING
			number = number + 1
			startTime = now
			startDate = getDateTime()
			height = 0
			lastBeep = settings.countdown + 1
		end
	end

	local left = state == DONE and 0 or limitTime
	if state == RUNNING then
		runTime = (now - startTime) / 100
		left = limitTime - runTime
		height = max(height, rel)
		local expected = rel + max(0, math.min(vspd, 30)) * lead / 10	-- where the model is by now
		if left <= 0 then
			stop(BY_TIME, now)
		elseif useAlt and expected >= limitAlt then
			stop(BY_ALT, now)
		elseif not ready then
			stop(getRSSI() == 0 and BY_LINK or BY_SENSOR, now)
		elseif off then
			stop(BY_PILOT, now)
		elseif left <= settings.countdown and math.ceil(left) < lastBeep then
			lastBeep = math.ceil(left)
			beep(60)
		end
	elseif state == DONE and not logged then
		height = max(height, rel)
		if now - stopTime >= settings.heightTime * 100 then
			finish(limitTime, limitAlt)
		end
	end

	publish(now, limitTime, limitAlt, left, held, link, reset > 512 and problem == 0)

	if state ~= RUNNING then return 0 end		-- 0: motor off, 1024: full throttle
	return max(0, math.min(floor((throttle + 1024) / 2), 1024))
end

return { input = inputs, output = outputs, run = run }
