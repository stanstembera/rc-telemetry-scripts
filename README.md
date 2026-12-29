# rc-telemetry-scripts

Telemetry scripts for flight tracking on RC transmitters. The repository has two main parts:

| Platform          | Folder               | Models |
|-------------------|----------------------|--------|
| [EdgeTX](#edgetx) | [`edgetx/`](edgetx/) | DLG sailplanes, motor models, electric gliders, EDF jets |
| [Ethos](#ethos)   | [`ethos/`](ethos/)   | DLG sailplanes, electric gliders, EDF jets |

Both parts are organized the same way, by language and display:

```
edgetx/
  en/   128x64/  212x64/  color/
  cz/   128x64/  212x64/  color/
ethos/
  en/   color/
  cz/   color/
```

The [CSV log format](#csv-log-format) is the same on both platforms.

**KORS is the new name of the DLGF3K script.** `DLGF3K` stays in the repository for those who
already use it. Both do the same, only the name differs, so install just one of them and
prefer `KORS` on a new radio. When changing the code, edit both.

- The recorded flights are shared: the log files have the same names and LOGVIEW shows them all.
- The settings are not taken over. After changing from DLGF3K to KORS select the new script on
  the model screen and set the switch again.
- On Ethos the results widget is called *KORS results* in `KORS` and *DLG results* in `DLGF3K`.
  With both folders installed the *Flight viewer* is in the menu twice.

**`MOTOR`, `EDF` and `DLGTOUCH` are experimental.** They stay in the repository for anyone who wants to try them and
may still change.

The screenshots below come from simulations with sample flights.

## EdgeTX

Both language folders hold three variants by display:

| Folder    | Resolution | Example radios                                     |
|-----------|------------|----------------------------------------------------|
| `128x64/` | 128x64 px  | FrSky Taranis Q X7 / X9 Lite, RadioMaster Zorro    |
| `212x64/` | 212x64 px  | FrSky Taranis X9D / X9D+ / X9D+ SE / X9E           |
| `color/`  | color      | RadioMaster GX15 (480x320), EdgeTX 2.12.3 or newer |

The two monochrome variants are identical in logic and differ only in screen
layout. The color variant is described in [Color radios](#color-radios).

The 212x64 variant uses the extra width for a wider altitude graph (128 px of
samples instead of 92) and a dedicated info panel on the right, so values no
longer overlap the graph.

The paths below are for the English version. For Czech take the same folders from
`edgetx/cz/`, see [Czech version](#czech-version--česká-verze).

`KORS`, `MOTOR` and `RESULT` are telemetry screens and belong in
`SCRIPTS/TELEMETRY/`; `LOGVIEW` is a standalone tool for reviewing the recorded
logbooks and belongs in `SCRIPTS/TOOLS/`. `KORSPM` is a mixer script with its own screen, see
[Motor limiter](#korspm-motor-limiter-for-electric-gliders).

### Installation (monochrome radios)

1. Copy desired scripts from the folder matching your radio (`edgetx/en/128x64/SCRIPTS/TELEMETRY/` or `edgetx/en/212x64/SCRIPTS/TELEMETRY/`) to `SCRIPTS/TELEMETRY/` on your radio's SD card.
2. In EdgeTX, open the model settings, go to the **DISPLAY** page, set a screen to type **Script** and select the script.
3. Optionally add `RESULT` as a second telemetry screen (for KORS).
4. Long-press **[ENT]** on the telemetry screen to configure the switch.
5. For the logbook viewer, copy `LOGVIEW.LUA` from `SCRIPTS/TOOLS/` of the matching folder to `SCRIPTS/TOOLS/` on the SD card. It then appears in **Radio settings → Tools** as *LOGVIEW*; it can also be run straight from the SD browser (**Radio settings → SD card**, long press the file → **Execute**).

### Scripts

#### KORS.LUA — DLG Flight Telemetry

Real-time altitude graph with flight state tracking for DLG sailplanes.

**Features:**
- Live altitude vs. time graph with auto-scaling axes
- Automatic flight state detection (ready → launch climb → gliding → stopped)
- Tracks launch altitude, max altitude, max GPS speed, flight duration and lap (glide) time
- Flight logbook with CSV export to SD card
- Audio feedback on state changes
- Configurable launch switch (SA–SH) with persistent config
- Configurable launch switch position (UP/DOWN)
- Configurable stop mode: altimeter-based (ALT) or manual switch (SW)
- Barometric sensor auto-reset on init

**Setup menu** (long-press **[ENT]** in idle state):

| Setting    | Options    | Description                                      |
|------------|------------|--------------------------------------------------|
| Switch     | SA–SH      | Which switch controls launch                     |
| Launch     | UP / DOWN  | Switch position to activate launch mode          |
| Stop       | ALT / SW   | ALT = altimeter landing detection, SW = manual   |

- **ALT mode** (default): flight stops when altitude drops below threshold AND switch is off
- **SW mode**: flight stops only when switch is flipped off — useful when landing below threshold altitude

**User-adjustable settings** (edit in script):

| Variable       | Default | Description                          |
|----------------|---------|--------------------------------------|
| `yMaxInit`     | 40      | Initial max altitude on graph (m)    |
| `xMaxInit`     | 30      | Initial max time on graph (s)        |
| `tresholdAlt`  | 2       | Altitude threshold for detection (m) |
| `saveLog`      | true    | Enable CSV logging to SD card        |
| `audioState`   | true    | Enable audio feedback                |

**Required sensors:** Alt, VSpd, RxBt

**Optional sensors:** GSpd (ELRS GPS for max speed tracking)

**Display:**

| 128x64 | 212x64 |
|---|---|
| <img src="docs/img/kors-128x64.png" alt="KORS during the glide on a 128x64 display" width="400"> | <img src="docs/img/kors-212x64.png" alt="KORS during the glide on a 212x64 display" width="400"> |

`Flt` flight number, `Alt` altitude, `LnA` launch altitude, `Lap` glide time after the release,
`Dur` flight duration, `max` maximum GPS speed, `RxB` receiver voltage. On 128x64 the large values
are the altitude and the lap, the duration is at the bottom.

**Log files:** `/LOGS/<ModelName>-LogBook-YYYY-MM-DD.csv`

#### MOTOR.LUA — Motor Model Telemetry (experimental)

Real-time altitude graph with flight tracking for motor-powered models.

**Features:**
- Live altitude vs. time graph with auto-scaling axes
- Simple two-state flight tracking (stop ↔ flying)
- 3-position switch support: motor on / off / telemetry reset
- GPS speed display with max speed tracking (requires ELRS GPS)
- Falls back to VSpd display when GPS is not available
- GPS speed blinks when satellite count is low (< 6)
- Battery cell voltage (Cels) and RxBt display with low-voltage warning
- Flight logbook with CSV export to SD card
- Audio feedback on state changes
- Configurable motor switch (SA–SH) and position with persistent config

**Setup menu** (long-press **[ENT]** in idle state):

| Setting    | Options    | Description                                      |
|------------|------------|--------------------------------------------------|
| Switch     | SA–SH      | Which switch controls the motor                  |
| Motor on   | DOWN / UP  | Switch position to activate motor / start flight |

With a 3-position switch, the opposite position resets telemetry (flight counter, barometer, graph).

**Display:**

| 128x64 | 212x64 |
|---|---|
| <img src="docs/img/motor-128x64.png" alt="MOTOR in flight on a 128x64 display" width="400"> | <img src="docs/img/motor-212x64.png" alt="MOTOR in flight on a 212x64 display" width="400"> |

`Dur` flight duration, `Spd` GPS speed (vertical speed without GPS), `mx` / `max` maximum speed,
`B` / `Bat` flight battery voltage, `RxB` receiver voltage.

**User-adjustable settings** (edit in script):

| Variable       | Default | Description                          |
|----------------|---------|--------------------------------------|
| `yMaxInit`     | 40      | Initial max altitude on graph (m)    |
| `xMaxInit`     | 30      | Initial max time on graph (s)        |
| `saveLog`      | true    | Enable CSV logging to SD card        |
| `audioState`   | true    | Enable audio feedback                |

**Required sensors:** Alt, VSpd, RxBt, Cels

**Optional sensors:** GSpd, Sats (ELRS GPS)

**Log files:** `/LOGS/<ModelName>-LogBook-YYYY-MM-DD.csv`

#### RESULT.LUA — Flight Results

Companion telemetry page that displays lap times of the recorded flights. Reads data from the `logBook` populated by KORS.

- **128x64:** 5 flights in a single column
- **212x64:** 10 flights in two numbered columns

| 128x64 | 212x64 |
|---|---|
| <img src="docs/img/result-128x64.png" alt="RESULT with the lap times on a 128x64 display" width="400"> | <img src="docs/img/result-212x64.png" alt="RESULT with the lap times on a 212x64 display" width="400"> |

#### LOGVIEW.LUA — LogBook Viewer

Standalone script that browses the CSV logbooks already stored on the SD card, so
past flights can be reviewed without a computer and without the model being
connected. It is **not** a telemetry screen — it lives in `SCRIPTS/TOOLS/` and is
started from the radio menu.

**Features:**
- Lists the `-LogBook-` files in `/LOGS`, newest first, across all models
- Lists the flights of the selected file with take-off time, max altitude, launch altitude, lap and duration
- Redraws the stored altitude graph of any flight, with auto-scaled Y-axis
- Steps through flights directly from the graph page with **[+/-]**
- Reads the card in small chunks, so large logbooks open without running out of memory
- Rejects files that are not logbooks (an EdgeTX telemetry log also starts with `Date,`)

**Pages and keys:**

| Page     | Keys                                                       |
|----------|------------------------------------------------------------|
| Files    | **[+/-]** select file, **[ENT]** open, **[EXIT]** quit     |
| Flights  | **[+/-]** select flight, **[ENT]** graph, **[EXIT]** back  |
| Detail   | **[+/-]** previous / next flight, **[EXIT]** back          |

**Display:**

| 128x64 | 212x64 |
|---|---|
| <img src="docs/img/logview-flights-128x64.png" alt="LOGVIEW, flights of one file on a 128x64 display" width="400"> | <img src="docs/img/logview-flights-212x64.png" alt="LOGVIEW, flights of one file on a 212x64 display" width="400"> |

| 128x64 | 212x64 |
|---|---|
| <img src="docs/img/logview-detail-128x64.png" alt="LOGVIEW, graph of one flight on a 128x64 display" width="400"> | <img src="docs/img/logview-detail-212x64.png" alt="LOGVIEW, graph of one flight on a 212x64 display" width="400"> |

`Mx` / `Alt` maximum altitude, `Ln` / `LnA` launch altitude, `Lp` / `Lap` glide time, `D` / `Dur` duration,
`S` / `Spd` maximum speed. At the bottom is the take-off time, `4/6` is the position in the list.

**User-adjustable settings** (edit in script):

| Variable      | Default   | Description                                      |
|---------------|-----------|--------------------------------------------------|
| `logDir`      | `/LOGS`   | Directory scanned for logbook files              |
| `maxFlights`  | 200       | Newest flights kept in memory per file           |
| `chunkSize`   | 480       | Bytes read from the card per read call           |
| `chunkPerRun` | 16        | Read calls per screen refresh                    |
| `probeDays`   | 60        | Days searched back if `dir()` is unavailable     |

If a file holds more flights than `maxFlights`, the oldest ones are dropped and the
title shows e.g. `200 of 250`.

On firmware without the `dir()` function the folder cannot be listed, so the viewer
falls back to probing logbook file names of the **current model** for the last
`probeDays` days.

### Color radios

EdgeTX radios with a color display do not run scripts from `SCRIPTS/TELEMETRY/`,
so in `edgetx/en/color/` the telemetry pages are **widgets**:

| File                         | Purpose                                             |
|------------------------------|-----------------------------------------------------|
| `WIDGETS/KORS/main.lua`      | DLG flight telemetry                                |
| `WIDGETS/DLGF3K/main.lua`    | The same under its original name                     |
| `WIDGETS/DLGTOUCH/main.lua`  | DLG telemetry controlled by touch, experimental     |
| `WIDGETS/MOTOR/main.lua`     | Motor model telemetry, experimental                 |
| `WIDGETS/EDF/main.lua`       | EDF jets: consumed battery (mAh), experimental      |
| `WIDGETS/KORSPM/main.lua`    | Electric gliders: screen of the motor limiter       |
| `SCRIPTS/MIXES/KORSPM.lua`   | Electric gliders: the motor limiter itself          |
| `SCRIPTS/TOOLS/KORSPMIX.lua` | Electric gliders: creates the motor mixes, optional |
| `WIDGETS/RESULT/main.lua`    | Flight times, longest first                         |
| `WIDGETS/FLTLIB/lib.lua`     | Shared code, **required by all but RESULT**         |
| `SCRIPTS/TOOLS/LOGVIEW.lua`  | Logbook viewer with touch control                   |

| KORS | MOTOR |
|---|---|
| <img src="docs/img/kors-color.png" alt="KORS during the glide on a color display" width="400"> | <img src="docs/img/motor-color.png" alt="MOTOR in flight on a color display" width="400"> |

| RESULT | LOGVIEW |
|---|---|
| <img src="docs/img/result-color.png" alt="RESULT with the lap times on a color display" width="400"> | <img src="docs/img/logview-detail-color.png" alt="LOGVIEW, graph of one flight on a color display" width="400"> |

Flight detection, sensors and the CSV format are the same as in the monochrome
scripts, `AltGraph` has 160 samples. Differences:

- Settings are in the widget settings, stored separately for each model. There is no `.cfg` file.
- Flights are tracked and logged even when another screen is displayed.
- The layout adapts to the widget size, from full screen down to a small zone.
- The graph is colored by vertical speed: green climbing, pale yellow level, red sinking.
  The full color is reached at 3 m/s (`VARIO_MAX` in `lib.lua`).
- The orange line in the graph marks the launch altitude.

**Widget settings:**

| Setting                      | Widget        | Default   | Description                           |
|------------------------------|---------------|-----------|---------------------------------------|
| Launch switch / Motor switch | KORS, MOTOR   | SC        | Switch starting the flight            |
| Launch position              | KORS          | DOWN      | Position that activates launch mode   |
| Motor on position            | MOTOR         | UP        | Position that starts the flight       |
| Flight ends by               | KORS          | Altimeter | Altimeter landing detection or Switch |
| Save CSV log                 | KORS, MOTOR   | on        | Write flights to `/LOGS`              |
| Sounds                       | KORS, MOTOR   | on        | Beep on state changes                 |
| Demo switch                  | KORS, MOTOR   | none      | Switch simulating a flight, see below |

UP and DOWN are the physical positions of the switch. The monochrome setup menu
names them the other way round (its UP is EdgeTX value +100 %, switch down), the
defaults of both variants are the same physical position.

MOTOR needs a 3-position switch: the middle position ends the flight, the
opposite one also resets the displayed values and the flight counter.

#### DLGTOUCH: launch by touch (experimental)

> An experimental alternative to KORS, only for EdgeTX radios with a color touch display.
> KORS with a launch switch is the recommended way.

The same as KORS, but launch mode is armed by a gesture instead of a switch. Both
widgets can be installed side by side; use only one of them per model. The radio
passes touch to a widget only in **full screen** (long-press the widget and choose
full screen; long-press **[RTN]** to leave).

| Waiting for a swipe | Ready for the launch |
|---|---|
| <img src="docs/img/dlgtouch-stop-color.png" alt="DLGTOUCH before the swipe up on a color display" width="400"> | <img src="docs/img/dlgtouch-ready-color.png" alt="DLGTOUCH ready for the launch on a color display" width="400"> |

| Gesture    | Action                                                          |
|------------|-----------------------------------------------------------------|
| Swipe up   | Get ready for the launch (READY)                                |
| Swipe down | End and save the flight, or cancel READY                        |
| Tap        | Nothing, so an accidental touch does not end the flight         |

- With *Flight ends by: Altimeter* the flight also ends by itself after 3 s below 1 m
  (`landTime` in the script), so a short low pass does not end it. The 3 s are not
  counted in the flight time. If the altimeter has drifted and shows more than 1 m on
  the ground, end the flight with a swipe down.
- With *Manually* only a swipe down (or the switch) ends the flight.
- A launch switch may be set too, it then works as in KORS. The default is none.

#### EDF: battery consumption (experimental)

The main value is the consumed capacity in mAh, with a battery bar, the remaining
capacity and the estimated time to the reserve. The background turns orange at twice
the reserve and red at the reserve.

A LiPo or Li-ion battery must not be discharged to zero, so the bar and *Left* count only
the capacity that can be used, down to the reserve. With 4000 mAh and a reserve of 20 % it is
3200 mAh: `Left 100 %` is a full battery, `Left 0 %` means land. After that the screen shows how
much of the reserve has been used. Enter the capacity printed on the battery.

| In flight | Reserve reached |
|---|---|
| <img src="docs/img/edf-flight-color.png" alt="EDF in flight on a color display" width="400"> | <img src="docs/img/edf-reserve-color.png" alt="EDF at the reserve on a color display" width="400"> |

| Setting                | Default | Description                                               |
|------------------------|---------|-----------------------------------------------------------|
| Battery capacity (mAh) | 4000    | Capacity of the battery in use, see below for more batteries |
| Reserve (%)            | 20      | Part of the capacity that stays in the battery. Beep, vibration and red screen, repeated every 10 s in flight |
| Announce every (mAh)   | 500     | Speaks the consumption, 0 turns it off                    |
| mAh sensor             | none    | None: `Capa`, `EscC`, `RB1C`, `mAh` or `Cnsp` is found by name |
| Reset switch           | none    | Flip it down to start again from zero                     |
| Motor switch           | SC      | Measures the flight time and starts the log               |
| Motor on position      | UP      | Position that starts the flight                           |
| Save CSV log           | on      | `/LOGS/<ModelName>-EDF-YYYY-MM-DD.csv`, not shown by LOGVIEW |
| Sounds                 | on      | Beeps, speech and vibration                               |
| Demo switch            | none    | Simulates a flight that uses up the battery in about 75 s |

**Choice of the battery by touch:** open the widget in full screen (long press, *Full
screen*) before the flight. It offers three batteries:

<img src="docs/img/edf-battery-color.png" alt="EDF, choice of the battery on a color display" width="400">

- Tap the capacity of the battery you have just connected. The consumption starts again from zero.
- *+100* and *-100* above and below a battery change its capacity.
- *No change* closes the choice and keeps the consumption. A tap on the main screen opens it again.
- The choice is locked while the motor switch is on. The battery in use is shown as e.g. `Bat. 4000`.
- The batteries are kept for each model in `/WIDGETS/EDF/<model>.txt`. At first they are
  the capacity from the settings, a smaller and a larger one. Changing the capacity in the
  settings later changes the battery in use.

- Without a mAh sensor the consumption is calculated from the current sensor (`Curr`,
  `EscA`, `RB1A`). It is then less accurate and starts from zero after the radio restarts.
- The consumption keeps adding up over several flights on one battery. With a new battery
  it starts again when the sensor does; for a calculated or persistent sensor use the
  reset switch or reset the sensor in the radio.
- When the sensor or the link is lost, the last value stays on the screen with a warning.
- Compare the shown value with the charger after the first flights and correct the
  sensor ratio if they differ. Do not rely on the alarm before that.

#### Demo mode

Demo mode lets you try the widgets on the radio without a model. Choose a free
switch as *Demo switch* and flip it down; the title bar
shows `DEMO` and simulated values replace the sensors.

- **KORS:** set the launch switch to the launch position. The glider starts 2 s
  later, climbs for 3 s to 45-60 m, releases from the hook (long beep) and glides for
  about 45 s. Return the launch switch after the release, the flight ends on landing.
  Repeat with the launch switch for another flight.
- **MOTOR:** the motor switch starts the climb and ends the flight as usual.
  **The motor switch still works, so keep the model unpowered or the propeller off.**
- Demo flights are logged to a separate `<ModelName>-DEMO-LogBook-...csv`, which the
  viewer lists too. Flipping the switch back ends the demo at once and restores the
  real flight number and results.
- Demo starts only when the switch is flipped, not when it is already down at power
  up, and it never interrupts a real flight in progress.

#### Installation (color radios)

1. Copy the `WIDGETS` and `SCRIPTS` folders from `edgetx/en/color/` to the root of the SD card and restart the radio.
2. Select the model and discover its telemetry sensors (Alt, RxBt, ...).
3. Add a main view screen, preferably with a single full-size zone, and choose the `KORS`, `DLGTOUCH`, `MOTOR` or `EDF` widget. Use only one of them per model.
4. Long-press the widget and open its settings to choose the switch.
5. Optionally place `RESULT` in another zone or screen of the same model.
6. The logbook viewer is in the radio's **Tools** menu.

**Viewer control:** wheel or tap selects, **[ENT]** or tap opens, swipe scrolls a
page or steps through flights, **[RTN]** or a tap on the title bar goes back.

### KORSPM: motor limiter for electric gliders

Stops the motor when the **time limit** or the **altitude limit** is reached, whichever comes
first, and does not let it start again until the limiter is reset on the ground. No device
between the receiver and the speed controller is needed, only an altimeter or vario with telemetry.

> **This is a first version, tested only in simulations, not yet on a radio or in flight.**
> The script controls the motor. Make the first tests **without the propeller** and check
> each point of the [test](#test-without-the-propeller) below.

| Motor running | Glide |
|---|---|
| <img src="docs/img/korspm-motor-color.png" alt="KORSPM with the motor running on a color display" width="400"> | <img src="docs/img/korspm-glide-color.png" alt="KORSPM during the glide on a color display" width="400"> |
| <img src="docs/img/korspm-128x64.png" alt="KORSPM with the motor running on a 128x64 display" width="400"> | <img src="docs/img/korspm-212x64.png" alt="KORSPM during the glide on a 212x64 display" width="400"> |

It has these parts:

| File | Purpose |
|---|---|
| `SCRIPTS/MIXES/KORSPM` | Mixer script that limits the motor, the same on all displays. It works even without the screen. |
| `SCRIPTS/TELEMETRY/KORSPM.LUA` (monochrome) or `WIDGETS/KORSPM/main.lua` (color) | Screen like KORS: altitude graph, motor time left, start height, glide time, flight log |
| `SCRIPTS/TOOLS/KORSPMIX` (optional) | [Creates the mixes](#creating-the-mixes-by-a-tool-optional) of the motor channel instead of entering them by hand |

#### Setup

1. Copy the files to the same folders on the SD card. A color radio also needs `WIDGETS/FLTLIB/lib.lua`. Restart the radio.
2. The model must have the sensor `Alt` in metres. `VSpd` makes the altitude limit more accurate.
3. On the model page **MIXER SCRIPTS** choose `KORSPM` and set its inputs:

| Input       | Default | Description                                                        |
|-------------|---------|--------------------------------------------------------------------|
| Motor       |         | Throttle stick or motor switch. The motor is off at -100 %         |
| Reset       |         | Reset switch, active at +100 %                                     |
| Time s      | 30      | Time limit, 1 to 600 s                                             |
| Height m    | 100     | Altitude limit above the place of the reset, 0 to 1000 m. 0 turns it off |
| Lead 0.1s   | 5       | Telemetry delay in tenths of a second, see below                   |

4. Delete all mixes of the motor channel and create **exactly these three**, in this order:

| # | Source                     | Weight | Multiplex | Switch                              |
|---|----------------------------|--------|-----------|-------------------------------------|
| 1 | MAX                        | -100   | Add       | none                                |
| 2 | output `Motor` of the script | 200  | Add       | none                                |
| 3 | MAX                        | -100   | Replace   | position of the motor switch where the motor is off |

   Line 1 keeps the motor off when the script is missing, fails or is being loaded. Line 3
   stops the motor directly, without Lua. With a throttle stick use a logical switch that is
   on when the stick is fully down, or a separate motor safety switch.
5. Add the screen: type *Script* on the **DISPLAY** page of a monochrome radio, or the `KORSPM` widget on a color one.

Do not use `KORS`, `DLGTOUCH` or `MOTOR` in the same model, they reset the altitude sensor.

#### Use

1. After power up the motor is locked. On the ground, with the motor off, hold the reset
   switch for 2 s. The altitude is zeroed and the screen shows *READY*.
2. Start the motor. The last 5 seconds beep, a long tone means that the motor was stopped.
3. The motor may run **only once**. It is over also when the pilot turns it off before the limit.
4. The start height is the highest altitude until 10 s after the motor stops. It is spoken and stays on the screen.
5. The flight ends by itself after 3 s below 2 m, or by the reset switch. Hold the reset switch for the next start.

- The limits are stored in each model, so every category can have its own. After a change of the
  model the motor is locked and has to be reset again. A copied model takes the limits with it.
- The limiter cannot be reset above 15 m, so not in flight.
- When the altitude is missing for more than 2 s, the motor stops and cannot be started again in that flight.
  With the altitude limit 0 only the time counts and telemetry is not needed.
- The altitude arrives with a delay, so the script stops the motor earlier by *vertical speed × Lead*.
  If the motor stops too high, increase *Lead*, if too low, decrease it.
- The model still climbs after the motor stops, so the start height is above the limit.
- Everything is computed in the radio. The model has no protection of its own, so set the
  receiver failsafe to motor off.
- On a color radio Lua is paused while a tool from the **Tools** menu runs. The limits then do not work, do
  not open tools with the motor running.

#### Creating the mixes by a tool (optional)

The three mixes can also be created by the tool *KORSPM motor mixes* from the **Tools** menu.
Entering them by hand is the recommended way, because you then know what each line does.

1. Use a copy of the model, turn the model off and set up `KORSPM` on the **MIXER SCRIPTS** page first.
   Wait a few seconds so that the radio saves the model.
2. Start the tool and choose the motor channel. **All mixes of this channel will be deleted**, the tool shows how many.
3. Turn the motor off with its switch, the tool selects its position. It goes on only when the switch is in it.
4. Confirm with *YES*, check the three lines on the mixer page and do the whole test below.

The tool refuses to work when a receiver with telemetry is connected or `KORSPM` is not in the model.

#### Test without the propeller

1. Motor switch on right after power up: the motor must not run.
2. Reset, motor on: it must stop at the time limit. Turning the switch off and on must not start it.
3. Reset, motor on, turn the switch off: it must stop at once and not start again.
4. Reset, motor on, turn off the telemetry (e.g. unplug the altimeter): it must stop in about 2 s.
5. Set a limit of a few metres and carry the model up the stairs: it must stop at that altitude.
6. Move the script away from the radio and restart: the motor must not run. On EdgeTX move all `KORSPM` files
   from `SCRIPTS/MIXES`, including the compiled `.luac`. On Ethos move the whole folder, renaming it is not enough.

#### Logs

- `/LOGS/<ModelName>-MotorLimit-YYYY-M-D.csv`: every start with the limits, the motor time,
  what stopped the motor (`TIME`, `ALTITUDE`, `PILOT`, `LINK`, `SENSOR`) and the start height.
- `/LOGS/<ModelName>-LogBook-...csv`: the flight with its graph for LOGVIEW, in the
  [common format](#csv-log-format). `LaunchAltitude` is the start height, `Lap` the time since the motor stopped.

### Czech version / Česká verze

The `edgetx/cz/` folder holds the same scripts with Czech texts: `edgetx/cz/128x64/`,
`edgetx/cz/212x64/` and `edgetx/cz/color/`. Install them as described above, just copy
from `edgetx/cz/`. File names, stored settings and the CSV format are identical, so
either language can overwrite the other on the SD card. Use only one of them at a time.

- Monochrome radios show the texts without diacritics, their fonts do not contain them.
- The Czech monochrome setup names the physical switch position: NAHORU is lever up,
  DOLU lever down. The English one names them the other way round.
- When changing the code, edit both language versions.

**Česky:** zkopíruj složky z `edgetx/cz/128x64`, `edgetx/cz/212x64` nebo
`edgetx/cz/color` (podle displeje) do kořene SD karty. Přepnutí z anglické verze nastavení ani uložené lety nesmaže.

## Ethos

KORS, RESULT, LOGVIEW, EDF and KORSPM for FrSky radios with Ethos. All of them have a color display
and the layout adapts to its size, so there is one variant in each language:

| Folder            | Language |
|-------------------|----------|
| `ethos/en/color/` | English  |
| `ethos/cz/color/` | Czech    |

The two differ only in the variable `language` in `KORS/core.lua`, `DLGF3K/core.lua`, `KORSPM/core.lua` and `EDF/edf.lua`. Stored settings and logs
are identical, so either language can overwrite the other. When changing the code, edit both.

Tested in the FrSky simulator (Ethos 26.2.1) of the X20 (800x480) and X18 (480x320),
**not yet on a real radio**. Older Ethos versions have not been tried.

| KORS | LOGVIEW, one flight |
|---|---|
| <img src="docs/img/kors-ethos.png" alt="KORS during the glide on Ethos" width="400"> | <img src="docs/img/logview-detail-ethos.png" alt="LOGVIEW, graph of one flight on Ethos" width="400"> |

| LOGVIEW, flights | EDF |
|---|---|
| <img src="docs/img/logview-flights-ethos.png" alt="LOGVIEW, flights of one file on Ethos" width="400"> | <img src="docs/img/edf-flight-ethos.png" alt="EDF in flight on Ethos" width="400"> |

### Installation (Ethos)

1. Copy the folders you need (`KORS`, `EDF`, `KORSPM`) from `ethos/en/color/scripts` to `scripts` on the radio, so that e.g. `scripts/KORS/main.lua` exists, and restart the radio.
2. Select the model and discover its telemetry sensors.
3. In *Configure screens* add a screen, preferably with a single full-size widget, and choose `KORS`, `EDF` or `KORSPM`. KORSPM needs [more setup](#korspm-motor-limiter-ethos).
4. Tap the widget there to open its settings and choose the launch or motor switch.
5. Optionally place `KORS results` in another widget of the same model.
6. The viewer is in the *System* menu as *Flight viewer*.

### KORS settings (Ethos)

| Setting         | Default   | Description                                                  |
|-----------------|-----------|--------------------------------------------------------------|
| Launch switch   | SC down   | Switch position that activates launch mode                   |
| Flight ends by  | Altimeter | Altimeter landing detection or Switch                        |
| Altitude sensor | none      | None: the FrSky vario or CRSF / ELRS altitude is found automatically |
| Save CSV log    | on        | Write flights to `/logs`, same format as EdgeTX              |
| Sounds          | on        | Beep on state changes                                        |
| Demo switch     | none      | Simulates a flight, see [Demo mode](#demo-mode)              |

- Flights are tracked and logged even when another screen is displayed.
- Several KORS widgets of one model show the same flight and share the settings.
- When launch mode is activated the altitude sensor is reset to zero. If the sensor does
  not start from zero, turn on its auto offset in the radio.
- The viewer lists the newest flights first. Buttons under the graph step through flights,
  **[RTN]** goes one page back.

### EDF: battery consumption (Ethos, experimental)

Works like the [EdgeTX version](#edf-battery-consumption-experimental): large consumed mAh, a battery bar
and the capacity left to the reserve, the estimated time to the reserve, yellow at twice the reserve and red at the reserve.

| Reserve reached | Choice of the battery |
|---|---|
| <img src="docs/img/edf-reserve-ethos.png" alt="EDF at the reserve on Ethos" width="400"> | <img src="docs/img/edf-battery-ethos.png" alt="EDF, choice of the battery on Ethos" width="400"> |

| Setting               | Default  | Description                                                    |
|-----------------------|----------|----------------------------------------------------------------|
| Battery 1, 2, 3       | 3200, 4000, 5000 mAh | Capacities of your batteries                       |
| Battery in use        | 2        | Easier to choose by touch, see below                           |
| Reserve               | 20 %     | Part of the capacity that stays in the battery. Beep, vibration and red screen, repeated every 10 s in flight  |
| Announce every        | 500 mAh  | Speaks the consumption, 0 turns it off                         |
| mAh or current sensor | none     | None: found automatically. A chosen current sensor is used to calculate the consumption |
| Reset switch          | none     | Flip it to start again from zero                               |
| Motor switch          | SC down  | Switch position that starts the flight, returning it ends and logs it |
| Save CSV log          | on       | `/logs/<ModelName>-EDF-YYYY-M-D.csv`, not shown by LOGVIEW     |
| Sounds                | on       | Beeps, speech and vibration                                    |
| Demo switch           | none     | Simulates a flight that uses up the battery in about 75 s      |

**Choice of the battery by touch:** on a large widget tap anywhere before the flight and then
tap the battery you have just connected, the consumption starts again from zero. *+100* and
*-100* change the capacity, *No change* keeps everything. The choice is locked while the
motor switch is on. Smaller widgets do not react to touch, use the settings there.

- Sensors are found by their unit (mAh, A, V), the FrSky ESC, current sensor and redundancy
  bus first. Their names do not matter.
- Without a mAh sensor the consumption is calculated from the current. It is then less
  accurate and starts from zero after the radio restarts.
- A value older than 5 s counts as lost: the last consumption stays on the screen with a warning.
- Compare the shown value with the charger after the first flights. Do not rely on the alarm before that.

### KORSPM: motor limiter (Ethos)

The same limiter as in [EdgeTX](#korspm-motor-limiter-for-electric-gliders), including its use,
rules, tests and logs. Here it is a Lua *source* used in the mix of the motor channel.

> **First version, tested only in the simulator.** Make the first tests **without the
> propeller**, see the [test](#test-without-the-propeller).

| Motor running | Glide |
|---|---|
| <img src="docs/img/korspm-motor-ethos.png" alt="KORSPM with the motor running on Ethos" width="400"> | <img src="docs/img/korspm-glide-ethos.png" alt="KORSPM during the glide on Ethos" width="400"> |

1. Copy the folder `KORSPM` and restart the radio.
2. In *Model → Lua* (second page) turn on *KORSPM* and set it:

| Setting         | Default | Description                                                     |
|-----------------|---------|-----------------------------------------------------------------|
| Motor           | none    | Throttle stick or motor switch. The motor is off at -100 %      |
| Reset switch    | none    | Switch position held for 2 s to reset the limiter               |
| Time limit      | 30 s    | 1 to 600 s                                                      |
| Altitude limit  | 100 m   | Above the place of the reset, 0 turns it off                    |
| Telemetry delay | 0.5 s   | *Lead* in EdgeTX                                                |
| Altitude sensor | none    | None: the FrSky vario or CRSF / ELRS altitude is found automatically |
| Save CSV log    | on      | `/logs/<ModelName>-MotorLimit-YYYY-M-D.csv`                     |
| Sounds          | on      | Beeps, vibration and spoken start height                        |

3. Delete all mixes of the motor channel and create **exactly these two** *free* mixes, in this order:

| # | Source                | Weight | Offset | Operation | Active condition                     |
|---|-----------------------|--------|--------|-----------|--------------------------------------|
| 1 | Lua: KORSPM           | 200 %  | -100 % | Add       | Always on                            |
| 2 | Special: Minimum      | 100 %  | 0 %    | Replace   | position of the motor switch where the motor is off |

4. Check in the channel monitor that the motor channel is at -100 % when locked and +100 % at full throttle.
5. Optionally add the `KORSPM` widget to a screen. The limiter works without it.

**Creating the mix by a button (optional).** Entering the two mixes by hand is the recommended way.
The settings of KORSPM in *Model → Lua* also have the button *Motor mix (optional)*. Turn the model
off, choose *Motor off position*, turn the motor switch off and press *Create*. Ethos does not let a
script change the weight or operation of a mix, choose its channel or delete other mixes, therefore:

- There is only **one** mix `Motor` with the same result as the two above: the source is *Special:
  Minimum* and KORSPM is added twice as an offset, only while the motor switch is not in the off position.
- It is created on the first free channel from CH5 up. In *Mixer* **delete the old mixes of the motor channel**
  and then set the output of the mix `Motor` to it.
- Then do the point 4 and the whole [test](#test-without-the-propeller).

**Česky:** zkopíruj potřebné složky (`KORS`, `EDF`, `KORSPM`) z `ethos/cz/color/scripts`
do složky `scripts` v rádiu a rádio restartuj. Prohlížeč letů je v menu *Systém*.

## CSV log format

KORS, MOTOR and KORSPM write the same CSV format on EdgeTX and Ethos:

```
Date,TakeOff,Land,FlightNo,LaunchAltitude,MaxAltitude,MaxSpeed,Duration,Lap,AltGraph
```

| Column          | Description                                      |
|-----------------|--------------------------------------------------|
| Date            | Flight date (YYYY-MM-DD)                         |
| TakeOff         | Take-off time (HH:MM:SS)                         |
| Land            | Landing time (HH:MM:SS)                          |
| FlightNo        | Flight number within session                     |
| LaunchAltitude  | Altitude at launch/motor cutoff (m)              |
| MaxAltitude     | Maximum altitude reached (m)                     |
| MaxSpeed        | Maximum GPS speed (km/h), 0 if no GPS            |
| Duration        | Flight duration (s)                              |
| Lap             | Glide time after release (s), 0 for motor models |
| AltGraph        | Altitude samples separated by `_`                |

The number of `AltGraph` samples equals the graph width: 92 on 128x64, 128 on 212x64, 160 on color
displays and Ethos.

## Hardware

- **EdgeTX**, monochrome displays: **128x64** (e.g. FrSky Taranis Q X7, RadioMaster Zorro) and **212x64** (e.g. FrSky Taranis X9D+, X9E)
- **EdgeTX** 2.12 or newer, color displays: designed for the RadioMaster GX15 (480x320, supported since EdgeTX 2.12.3)
- **Ethos**, FrSky radios: designed for 800x480 and 480x320 displays
- Requires a barometric altitude sensor (e.g. FrSky FVAS-02)
- Optional: ELRS GPS module (e.g. RadioMaster ELRS GPS) for speed tracking in MOTOR script

## License

[MIT](LICENSE) — Copyright 2023 stanstembera
