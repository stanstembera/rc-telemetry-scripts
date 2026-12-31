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

  The switches and limits of every model are set by the tool "KORSPM setup"
  (/SCRIPTS/TOOLS/KORSPSET). It saves them to /SCRIPTS/MIXES/KORSPM-<model>.txt.
  Without this file, or with a damaged one, the motor stays off.

  The tool also creates the mixes of the motor channel, they must be exactly:
    1. source MAX,                weight -100
    2. source output "Motor",     weight  200, Add
    3. source MAX,                weight -100, Replace, switch: motor off position
  Without the script (missing file, error, loading) line 1 keeps the motor off.
  Line 3 stops the motor directly, even if Lua does not run at all.

  The demo, started by the same tool, simulates flights without the model. The
  output "Motor" then stays at 0, so the real motor never runs in the demo.

  Always make the first tests WITHOUT THE PROPELLER.

--]]

--  ================================
--	  variables for user to adjust
--  ================================
local settings = {
	altName = "Alt",		-- altitude sensor (m)
	vspdName = "VSpd",		-- vertical speed sensor (m/s), calculated from the altitude if missing
	lostTime = 2,			-- the altitude is lost after this time, then only the time limit stops the motor (s)
	silentTime = 10,		-- with a good link the last altitude is valid this long, slow telemetry sends it only every few seconds (s)
	holdTime = 2,			-- how long the reset switch must be held (s)
	resetMaxAlt = 15,		-- no reset above this altitude, so not in flight (m)
	heightTime = 10,		-- the start height is the maximum until this time after the motor stops (s)
	countdown = 5,			-- beeps in the last seconds
	saveLog = true,			-- write every start to /LOGS
	sound = true			-- beeps and the spoken altitude of the motor stop
}

local LOCKED, READY, RUNNING, DONE = 0, 1, 2, 3						-- states
local BY_TIME, BY_ALT, BY_PILOT, BY_LINK, BY_SENSOR = 1, 2, 3, 4, 5	-- why the motor stopped, the last two: time limit without altitude
local NO_SENSOR, NO_DATA, THROTTLE, TOO_HIGH, NO_SETUP = 1, 2, 3, 4, 5	-- why it can not be reset or started
local STICK, LOCKED_STICK, UNLOCK = 6, 7, 8	-- the same with a throttle stick: close it, close it and unlock, only unlock
local reasonNames = { "TIME", "ALTITUDE", "PILOT", "LINK", "SENSOR" }

local OFF_BELOW, ON_ABOVE = -973, -922		-- throttle -95 % and -90 %
local DRIFT = 0.02							-- the zero follows the barometer drift before the start (m/s)

local floor, max = math.floor, math.max

local outputs = { "Motor" }
local setup = nil							-- from the file of the model, nil: motor off
local setupSignal = nil						-- changed by the setup tool on color radios
local demoAsked = false						-- by the setup tool
local demoSwitch, demoFlipped = nil, false	-- position of the demo switch, turned on since the start of the script

local state = LOCKED
local problem = 0
local reason = 0
local altId, vspdId, searched = 0, 0, nil
local alt, zero = 0, 0						-- sensor altitude, sensor altitude at the ground
local vspd = 0
local lastValid = nil						-- time of the last good altitude
local lastFresh = nil						-- time when the sensor sent it
local prevAlt, prevTime = nil, nil			-- for the calculated vertical speed
local lastRun = nil
local primed = false						-- throttle was off since the reset
local resetFrom, resetReleased = nil, false
local resetFresh = false					-- the reset switch was off since the motor stopped
local startTime, stopTime = 0, 0
local startDate = nil
local runTime, cutAlt, height = 0, 0, 0
local NO_ALT = -999								-- the altitude was lost
local stopAlt = NO_ALT							-- the spoken altitude of the motor stop, for the screen
local number = 0
local power = 0								-- motor power while it may run (%)
local logged = true
local logError = false
local lastBeep, lostBeep = 0, false
local demo = false
local demoNumber = 0						-- demo starts so far, so that the limits alternate also after leaving the demo
local demoWasOn, real = nil, nil				-- last request for the demo, real values put aside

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
	if type(value) ~= "number" then return end
	if fresh then
		lastFresh = now
	elseif not lastFresh or now - lastFresh > settings.silentTime * 100 then
		return								-- the sensor is lost
	end
	alt = value
	lastValid = now
	if not fresh then return end

	if vspdId ~= 0 then
		local v = getValue(vspdId)
		vspd = type(v) == "number" and v or 0
	elseif prevAlt == nil or now - prevTime > settings.silentTime * 100 then
		prevAlt, prevTime, vspd = alt, now, 0
	elseif now - prevTime >= 50 then
		vspd = (vspd + (alt - prevAlt) * 100 / (now - prevTime)) / 2
		prevAlt, prevTime = alt, now
	end
end

local function writeLog(limitTime, limitAlt)
	local t = startDate
	local fileName = "/LOGS/"..model.getInfo().name..(demo and "-DEMO" or "").."-MotorLimit-"..t.year.."-"..t.mon.."-"..t.day..".csv"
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
end

local function stop(why, now, where)			-- where: altitude with the telemetry delay added
	state = DONE
	reason = why
	stopTime = now
	runTime = (now - startTime) / 100
	cutAlt = alt - zero
	stopAlt = lastValid and now - lastValid <= settings.silentTime * 100 and where or NO_ALT
	logged = false
	if settings.sound then playTone(1000, 300, 100, 0) end	-- without PLAY_NOW: the altitude is spoken after it, not under it
	if settings.sound and playNumber and stopAlt ~= NO_ALT then
		playNumber(floor(where + 0.5), UNIT_METERS or 0, 0)	-- at once: where the motor stopped
	end
end

--  ================================
--	  demo mode
--  ================================
--	Starts only when the setup tool asks for it and no model is connected, never while the
--	motor may run. Leaving it always locks the motor, a real start needs a new reset.
local function lock()
	state, reason, logged = LOCKED, 0, true
	runTime, cutAlt, height = 0, 0, 0
	resetFrom, resetReleased, primed = nil, false, false
	lastValid, lastFresh, prevAlt, prevTime, vspd = nil, nil, nil, nil, 0
end

local function checkDemo(on, limitTime, limitAlt)
	local connected = getRSSI() ~= 0
	if demo and (connected or not on) then
		demo, demoNumber = false, number
		alt, zero, number = real.alt, real.zero, real.number
		lock()
	elseif on and demoWasOn == false and not demo and not connected and state ~= RUNNING then
		finish(limitTime, limitAlt)			-- log of the last real start
		demo = true
		real = { alt = alt, zero = zero, number = number }
		alt, zero, number = 0, 0, demoNumber
		lock()
	end
	demoWasOn = on
end

local function simulate(now, dt, limitTime, limitAlt)
	lastValid = now
	if state == LOCKED or state == READY then
		alt, zero, vspd = 0, 0, 0
		return
	end
	local target							-- vertical speed (m/s)
	if state == RUNNING and power == 0 then	-- throttle closed
		target = -1
	elseif state == RUNNING then			-- odd starts reach the altitude limit, even ones the time limit
		target = limitAlt == 0 and 4
			or number % 2 == 1 and max(3, math.min(limitAlt / (0.6 * limitTime), 30))
			or 0.7 * limitAlt / limitTime
	elseif alt == 0 and vspd <= 0 then		-- landed
		return
	else									-- glide for about 45 s with weak thermals
		target = -max(1, cutAlt / 45) * (1 + 1.2 * math.sin((now - stopTime) / 300))
	end
	vspd = vspd + (target - vspd) * math.min(dt, 1)
	alt = max(alt + vspd * math.min(dt, 1), 0)
	if alt == 0 then vspd = 0 end
end

local function publish(now, limitTime, limitAlt, left, held, link, resetOn)
	local data = {
		floor(now), state, reason, problem,
		floor(max(left, 0) * 10 + 0.5), limitTime, limitAlt,
		floor((alt - zero) * 10 + 0.5), floor(runTime * 10 + 0.5),
		floor(stopAlt * 10 + 0.5), floor(height * 10 + 0.5),
		state == RUNNING and power or held, number, (link and 1 or 0) + (logError and 2 or 0) + (resetOn and 4 or 0) + (demo and 8 or 0)
	}
	if setShmVar then							-- color radios: widgets have their own Lua
		for i = 1, #data do setShmVar(i, data[i]) end
	else
		for i = 1, #data do motorLimit[i] = data[i] end
	end
end

--	stickOpen: the motor is off by its switch, but the throttle stick is not closed
--	locked: the stick controls the motor, but the switch has turned it off
--	stick: the switch is on and the stick controls the motor, a closed throttle does not end the run
local function limiter(throttle, reset, limitTime, limitAlt, lead, demoOn, stickOpen, stick, locked)
	local now = getTime()
	local dt = lastRun and (now - lastRun) / 100 or 0
	lastRun = now
	checkDemo(demoOn, limitTime, limitAlt)
	if demo then
		simulate(now, dt, limitTime, limitAlt)
	else
		readAltitude(now)
	end

	local useAlt = limitAlt > 0
	local link = lastValid ~= nil and now - lastValid <= settings.lostTime * 100
	local ready = link or not useAlt			-- a time limit alone works without telemetry
	local off = throttle < OFF_BELOW
	local rel = alt - zero

	problem = 0
	if useAlt and altId == 0 and not demo then
		problem = NO_SENSOR
	elseif not ready then
		problem = NO_DATA
	elseif (state == LOCKED or state == DONE) and link and number > 0 and rel > settings.resetMaxAlt then
		problem = TOO_HIGH
	elseif state ~= RUNNING and (stickOpen or not off and (state ~= READY or not primed)) then
		problem = locked and state == READY and LOCKED_STICK or (locked or stick) and STICK or THROTTLE
	end

	-- ends the flight on the screen: only a new press after the motor stopped, not a switch left on since the reset
	if reset <= 512 or state == RUNNING then resetFresh = reset <= 512 end
	local resetOn = reset > 512 and resetFresh and state ~= RUNNING and problem == 0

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
			primed = off and not stickOpen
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
			primed = ready and not stickOpen	-- after a lost link the throttle must be closed first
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
	if state == RUNNING then					-- losing the altitude never stops the motor, the model may be just above the ground
		if ready then lostBeep = false elseif not lostBeep then lostBeep = true beep(400, 700) end
		runTime = (now - startTime) / 100
		left = limitTime - runTime
		height = max(height, rel)
		local expected = rel + max(0, math.min(vspd, 30)) * lead / 10	-- where the model is by now
		if left <= 0 then
			stop(ready and BY_TIME or getRSSI() == 0 and BY_LINK or BY_SENSOR, now, expected)
		elseif useAlt and expected >= limitAlt then
			stop(BY_ALT, now, expected)
		elseif off and not stick then
			stop(BY_PILOT, now, expected)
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

	local output = 0							-- 0: motor off, 1024: full throttle
	if state == RUNNING and not off then output = max(0, math.min(floor((throttle + 1024) / 2), 1024)) end
	power = floor(output / 10.24 + 0.5)
	if locked and state == READY and problem == 0 then problem = UNLOCK end	-- only a hint for the screen
	publish(now, limitTime, limitAlt, left, held, link, resetOn)
	return demo and 0 or output
end

--  ================================
--	  settings of the model
--  ================================
local function near(value, wanted)
	return type(value) == "number" and math.abs(value - wanted) < 100
end

--	The file is written by the setup tool. Anything unexpected: no settings, motor off.
local function readSetup()
	local info = model.getInfo()
	local file = info.filename and io.open("/SCRIPTS/MIXES/KORSPM-"..string.gsub(info.filename, "%.%w+$", "")..".txt", "r")
	if not file then return nil end
	local text = io.read(file, 400)
	io.close(file)
	if not text or not string.find(text, "^KORSPM 1\r?\n") or not string.find(text, "\nend") then return nil end
	local v = {}
	for key, value in string.gmatch(text, "(%a+)=([^\r\n]*)") do v[key] = value end
	if v.model ~= info.name then return nil end			-- file of another model
	local new = {
		motor = fieldId(v.motor or ""), motorOff = tonumber(v.motorOff),
		reset = fieldId(v.reset or ""), resetOn = tonumber(v.resetOn),
		demoSwitch = v.demoSwitch and fieldId(v.demoSwitch) or 0,
		stick = v.stick == "1" and fieldId("thr") or nil,
		time = tonumber(v.time), alt = tonumber(v.alt), lead = tonumber(v.lead) or 5
	}
	if new.motor == 0 or new.reset == 0 or new.stick == 0 or not new.motorOff or not new.resetOn
		or not new.time or new.time < 1 or not new.alt or new.alt < 0 then return nil end
	new.time, new.alt = floor(new.time), floor(new.alt)
	local asked = tonumber(v.demo)						-- valid only right after the tool has written it
	demoAsked = asked ~= nil and getTime() >= asked and getTime() - asked < 2000
	return new
end

local function loadSetup()
	if setup then finish(setup.time, setup.alt) end		-- log of the last start
	demoAsked = false
	setup = readSetup()
	demoWasOn, demoSwitch, demoFlipped = false, nil, false
	lock()
end

local function init()
	setupSignal = getShmVar and getShmVar(15)
	loadSetup()
end

--	The switch starts the demo only when it is flipped, not when it is on after power up.
local function wantsDemo()
	if setup.demoSwitch ~= 0 then
		local value = getValue(setup.demoSwitch)
		local on = type(value) == "number" and value > 0
		if on and demoSwitch == false then demoFlipped = true end
		if not on then
			demoFlipped = false
			if demoSwitch then demoAsked = false end
		end
		demoSwitch = on
	end
	return demoAsked or demoFlipped
end

local function run()
	if getShmVar and getShmVar(15) ~= setupSignal then init() end
	if not setup then
		state, problem = LOCKED, NO_SETUP
		publish(getTime(), 0, 0, 0, 0, false, false)
		return 0
	end
	local isOff = near(getValue(setup.motor), setup.motorOff)
	local throttle = getValue(setup.stick or setup.motor)
	if type(throttle) ~= "number" then throttle = -1024 end
	if not setup.stick and setup.motorOff > 0 then throttle = -throttle end
	local stickOpen = setup.stick ~= nil and isOff and throttle >= OFF_BELOW
	local wasDemo = demo
	local value = limiter(isOff and -1024 or throttle, near(getValue(setup.reset), setup.resetOn) and 1024 or -1024,
		setup.time, setup.alt, setup.lead, wantsDemo(), stickOpen, setup.stick ~= nil and not isOff, setup.stick ~= nil and isOff)
	if wasDemo and not demo then demoAsked, demoFlipped = false, false end	-- a connected model ended the demo
	return value
end

return { input = {}, output = outputs, init = init, run = run }
