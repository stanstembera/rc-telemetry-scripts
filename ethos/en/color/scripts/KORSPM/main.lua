--[[

  ==================================
  ===        K O R S P M         ===
  ==================================

  FrSky Ethos version: stops the motor of an electric glider at the time or
  altitude limit and shows the flight like KORS.
  Stanley J. Stembera

  Copy the whole KORSPM folder to /scripts on the radio. The English and the
  Czech version differ only in the variable "language" in core.lua.

  Ethos keeps a compiled copy of this file (main.luac) and may run it even after
  main.lua is replaced, so leave everything that may change to the other files.

    core.lua     altitude graph, CSV logbook, drawing (the same file as in KORS)
    limiter.lua  Lua source "KORSPM" for the mix of the motor
    screen.lua   KORSPM widget

  THE MIXES OF THE MOTOR CHANNEL MUST BE SET EXACTLY AS DESCRIBED IN limiter.lua.
  Always make the first tests WITHOUT THE PROPELLER.

--]]

local core = assert(loadfile("core.lua"))()
local limiter = assert(loadfile("limiter.lua"))(core)
local screen = assert(loadfile("screen.lua"))(core, limiter)

local function init()
	system.registerSource(limiter.source)
	system.registerWidget(screen)
end

return { init = init }
