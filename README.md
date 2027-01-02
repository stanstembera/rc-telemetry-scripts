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

**KORS is the successor of the DLGF3K script.** They share the screen and the logs and differ in the control:

- `KORS` is for gliders launched by a line or a bungee. Hold the reset switch for 2 s before the start, like in KORSPM.
- `DLGF3K` stays in the repository for hand launched gliders, whose launch mode is on a switch. The switch in the
  launch position arms the flight at once and has to be returned before the landing.

Install just one of them.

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

Real-time altitude graph with flight state tracking for sailplanes.

**Features:**
- Live altitude vs. time graph with auto-scaling axes
- Automatic flight state detection (ready → launch climb → gliding → stopped)
- Tracks launch altitude, max altitude, max GPS speed, flight duration and lap (glide) time
- Flight logbook with CSV export to SD card
- Audio feedback on state changes
- Reset by holding a switch (SA–SH, UP/DOWN), a momentary one is the best
- Configurable stop mode: altimeter-based (ALT) or manual switch (SW)
- Barometric sensor zeroed by the reset
- Messages before the flight in a band across the graph

**Flight:**

1. Hold the reset switch for 2 s. The values and the altitude are zeroed and *READY TO START* appears.
2. Launch. The flight starts above 2 m, the switch is not needed. At the top of the launch, when the altitude
   starts to fall, the radio beeps and says the launch altitude.
3. The flight ends when the model stays below 1 m for 3 s, these 3 s are not counted. A short press of
   the reset switch ends it at once at any altitude, e.g. when the altimeter has drifted or the model landed higher.

A press that ends the flight does not reset, release the switch and hold it again. A lever works too: it may stay
on during the flight, flip it off and on for the next action. The reset needs altitude data from the model.

**Messages** (the same on monochrome and color radios and on Ethos, none of them stops the script):

| Message | Meaning |
|---|---|
| Hold the reset switch | The last flight stays on the screen until the reset |
| Reset 50 % | How much of the 2 s is done |
| READY TO START | Reset done, the flight starts above 2 m |
| No altitude data | The receiver does not send, e.g. the model is off |
| No Alt sensor | The model has no altitude sensor, discover the sensors in the radio |
| LOG NOT SAVED | Only color radios: writing to the SD card failed |

**Setup menu** (long-press **[ENT]** in idle state):

| Setting    | Options    | Description                                      |
|------------|------------|--------------------------------------------------|
| Switch     | SA–SH      | The reset switch                                 |
| Reset      | UP / DOWN  | Position of the switch that resets               |
| Stop       | ALT / SW   | ALT = altimeter or a short press, SW = only a short press |

Use **SW** on a slope, where the model flies below the place of the start.

**User-adjustable settings** (edit in script):

| Variable       | Default | Description                          |
|----------------|---------|--------------------------------------|
| `yMaxInit`     | 40      | Initial max altitude on graph (m)    |
| `xMaxInit`     | 30      | Initial max time on graph (s)        |
| `tresholdAlt`  | 2       | Altitude threshold for detection (m) |
| `holdTime`     | 2       | How long the reset must be held (s)  |
| `landTime`     | 3       | How long the model must stay low (s) |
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
are the altitude and the lap, the duration is at the bottom. After the landing the lap blinks until the next reset, on all displays.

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
| `WIDGETS/DLGF3K/main.lua`    | Hand launched gliders, launch mode on a switch       |
| `WIDGETS/DLGTOUCH/main.lua`  | DLG telemetry controlled by touch, experimental     |
| `WIDGETS/MOTOR/main.lua`     | Motor model telemetry, experimental                 |
| `WIDGETS/EDF/main.lua`       | EDF jets: consumed battery (mAh), experimental      |
| `WIDGETS/KORSPM/main.lua`    | Electric gliders: screen of the motor limiter       |
| `SCRIPTS/MIXES/KORSPM.lua`   | Electric gliders: the motor limiter itself          |
| `SCRIPTS/TOOLS/KORSPSET.lua` | Electric gliders: sets up the motor limiter step by step |
| `WIDGETS/RESULT/main.lua`    | Flight times, longest first                         |
| `WIDGETS/FLTLIB/lib.lua`     | Shared code, **required by all but RESULT**. Update it together with the widgets |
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
| Reset switch                 | KORS          | SC        | Hold: reset, short press: end of the flight |
| Reset position               | KORS          | DOWN      | Position that resets                  |
| Motor switch                 | MOTOR         | SC        | Switch starting the flight            |
| Motor on position            | MOTOR         | UP        | Position that starts the flight       |
| Flight ends by               | KORS          | Altimeter | Altimeter or a short press, Switch: only a short press |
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
> KORS with a reset switch is the recommended way.

The same as DLGF3K, but launch mode is armed by a gesture instead of a switch. Both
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
- A launch switch may be set too, it then works as in DLGF3K. The default is none.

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

- **KORS:** hold the reset switch for 2 s. The glider starts 2 s
  later, climbs for 3 s to 45-60 m, releases from the hook (a beep and the spoken altitude) and glides for
  about 45 s. The flight ends on landing. Hold the reset switch again for another flight.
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

> **This is a first version, tested only on the ground, not yet in flight.** Radios used: RadioMaster GX15
> (color display), Jumper T-Lite, RadioMaster Zorro, FrSky Taranis X9D and X9E (monochrome displays).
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
| `SCRIPTS/TELEMETRY/KORSPM.LUA` (monochrome) or `WIDGETS/KORSPM/main.lua` (color) | Screen like KORS: altitude graph, red band with messages, motor power and time left, flight time, altitude, motor cut-off altitude, flight log |
| `SCRIPTS/TOOLS/KORSPSET` | Tool *KORSPM setup*: sets the switches, limits and mixes and starts the demo |

#### Setup

1. Copy the files to the same folders on the SD card. A color radio also needs `WIDGETS/FLTLIB/lib.lua`. Restart the radio.
2. Turn the model on and discover the sensors on the **Telemetry** page. `Alt` in metres is needed,
   `VSpd` makes the altitude limit more accurate. Then turn the model off.
3. On the model page **MIXER SCRIPTS** choose `KORSPM`. It has no inputs to fill in.
4. Start **KORSPM setup** from the **Tools** menu. It asks one thing at a time:

| Step | Question            | What to do                                                             |
|------|---------------------|------------------------------------------------------------------------|
| 1, 2 | Lock, unlock        | Flip the motor lock, the tool recognizes it                            |
| 3    | Motor power         | *Full power*: the switch runs the motor. *Throttle stick*: the switch is only a safety lock |
| 4    | Reset               | Press the reset switch, a momentary one is the best                    |
| 5    | Motor time          | 1 to 600 s                                                             |
| 6    | Altitude            | Up to 1000 m above the place of the reset, 0 means time only           |
| 7    | Motor channel       | Choose the channel of the speed controller                             |
| 8    | Mixes               | Lock the motor and confirm. **All old mixes of this channel are deleted**, the tool shows how many |

5. Add the screen: type *Script* on the **DISPLAY** page of a monochrome radio, or the `KORSPM` widget on a color one.
6. Try a few flights in the [demo](#korspm-demo), then do the [test without the propeller](#test-without-the-propeller).

- The next time the tool offers to change only the limits, to set up everything again, or a demo flight.
- On a color radio everything except the first creation of the mixes can be set in the
  [widget settings](#korspm-widget-settings) too.
- With a three-position motor lock the middle position means about half power.
- The `KORSPM` screen alone does not limit the motor, the mixer script from point 3 is needed. The radio
  saves the model up to 15 s after a change; the tool waits for it and goes on by itself.
- The settings are in `SCRIPTS/MIXES/KORSPM-<model file>.txt`. Without this file, with a damaged one or
  after renaming the model the motor stays off and the screen asks for the setup.
- The tool refuses to work when a receiver with telemetry is connected.

#### KORSPM widget settings

Color radios with EdgeTX 2.11 or newer, older ones show only the first five items.

| Item                              | Meaning                                                        |
|-----------------------------------|----------------------------------------------------------------|
| Save CSV log, Sounds              | Logbook and sounds of the widget                               |
| Motor limit, Altitude limit       | 1 to 600 s, 0 to 1000 m, 0 m means time only                   |
| Motor lock, Locked position       | Switch that locks the motor and the position where it is locked |
| Reset switch, Reset position      | Switch held for 2 s before the start                           |
| Motor power by                    | *Switch*: full power. *Stick*: the switch is only a safety lock |
| Demo switch                       | Flip it down to start the demo, up to end it, the model must be off |

- Only what you change is saved, when the settings are closed. In flight it waits for the landing. Then the
  motor is locked and has to be reset again. Both limits are always saved together.
- The widget can not take over the values from the tool, so a switch set there is not shown here. An empty
  switch (---) keeps the one from the tool. The limits in use are always in the *Limit* row on the screen.
- After a change of the motor lock lock the motor by the new switch. The widget then changes the last mix
  of the motor channel. If the mixes are not those of the tool, it leaves them alone and asks for the tool.

**Update from an older version:** the inputs of the mixer script are not used any more, run *KORSPM setup*
once for every model. Delete the old tool `SCRIPTS/TOOLS/KORSPMIX` from the card.

The tool creates exactly these three mixes, they can be checked on the mixer page:

| # | Source                     | Weight | Multiplex | Switch                              |
|---|----------------------------|--------|-----------|-------------------------------------|
| 1 | MAX                        | -100   | Add       | none                                |
| 2 | output `Motor` of the script | 200  | Add       | none                                |
| 3 | MAX                        | -100   | Replace   | position of the motor lock where the motor is locked |

Line 1 keeps the motor off when the script is missing, fails or is being loaded. Line 3 stops the
motor directly, without Lua.

Do not use `KORS`, `DLGTOUCH` or `MOTOR` in the same model, they reset the altitude sensor.

#### Use

1. After power up the motor is locked. On the ground, with the motor off, hold the reset
   switch for 2 s. The altitude is zeroed and the screen shows *READY TO START*.
2. Start the motor. With a throttle stick the screen on EdgeTX says what to do: *Throttle down* and *Unlock the motor*.
   Unlocking with an open throttle does not start the motor, close the throttle first. The last 5 seconds beep, a long tone means that the motor was stopped.
3. Until a limit is reached the throttle stick has **full control** of the motor. It can be closed and opened
   again at any time, but the motor time keeps counting from the first start. The band across the screen shows
   the motor power and the time left, e.g. *MOTOR 75 % 13.1 s*. This is the power requested by the radio, not a measured one.
   The motor may run **only once**: turning it off by its switch ends the run before the limit.
4. The altitude where the motor stopped is spoken at once and stays on the screen as *Motor cut-off*. It includes
   the delay of the telemetry (*Lead*), so it may differ a little from the last received altitude.
5. The flight time starts when the model climbs above 2 m, like in KORS. The time limit of the motor always
   counts from the start of the motor. A motor run that stays on the ground is not a flight.
6. The flight ends by itself after 3 s below 2 m, or by the reset switch. The flight time then blinks
   until the next reset. Hold the reset switch for the next start.

- Every model has its own limits. After a change of the model the motor is locked and has to be
  reset again. On EdgeTX a copied model needs its own *KORSPM setup*, on Ethos it takes the limits with it.
- The limiter cannot be reset above 15 m, so not in flight.
- Slow telemetry is fine: with a good link the last altitude is valid for 10 s. The altitude limit then
  reacts later, so set the telemetry ratio of the module as fast as possible.
- When the altitude is lost while the motor runs, **the motor keeps running until the time limit**, so that
  the model does not lose power just above the ground. The altitude limit works again as soon as the altitude
  returns. Without the altitude the limiter cannot be reset, so the motor cannot be started.
  With the altitude limit 0 only the time counts and telemetry is not needed.
- The altitude arrives with a delay, so the script stops the motor earlier by *vertical speed × Lead*.
  If the motor stops too high, increase *Lead*, if too low, decrease it. On EdgeTX it is the line `lead=5`
  (0.5 s) in the settings file.
- The model still climbs after the motor stops, so the highest altitude is above the limit.
- Everything is computed in the radio. The model has no protection of its own, so set the
  receiver failsafe to motor off.
- On a color radio Lua is paused while a tool from the **Tools** menu runs. The limits then do not work, do
  not open tools with the motor running.

#### KORSPM demo

Several starts can be tried on the radio alone, without the model. Leave the model off.

1. On EdgeTX choose *Demo flight* in the tool *KORSPM setup*, or flip the *Demo switch* from the widget settings. On Ethos assign a free switch to
   *Demo switch* and flip it. The screen shows `DEMO`.
2. Hold the reset switch for 2 s, then turn the motor switch on. The model on the screen climbs.
3. The motor stops at a limit, the model climbs a little more, glides for about 45 s and lands.
   Odd starts reach the altitude limit, even ones the time limit.
4. Turn the motor switch off and hold the reset switch for the next start.

- **The real motor stays off during the whole demo**, it runs only on the screen. The demo therefore
  does not replace the test below.
- It starts only with no telemetry from a model and never while the motor runs. It ends when a model
  connects, on EdgeTX also by *End the demo* in the tool or by restarting the radio, on Ethos by the
  switch. The motor is then locked until the next reset.
- Demo flights are logged to separate files `<ModelName>-DEMO-...csv` and are not in the results.

#### Test without the propeller

1. Motor switch on right after power up: the motor must not run.
2. Reset, motor on: it must stop at the time limit. Turning the switch off and on must not start it.
3. Reset, motor on, turn the switch off: it must stop at once and not start again. With a throttle stick also
   close the stick and open it again before the limit: the motor must stop and run again.
4. Reset, motor on, turn off the telemetry (e.g. unplug the altimeter): it must keep running, stop at once by
   the switch, and in a second try stop at the time limit.
5. Set a limit of a few metres and carry the model up the stairs: it must stop at that altitude.
6. Move the script away from the radio and restart: the motor must not run. On EdgeTX move `KORSPM.lua`
   from `SCRIPTS/MIXES`, including the compiled `.luac`. On Ethos move the whole folder, renaming it is not enough.

#### Logs

- `/LOGS/<ModelName>-MotorLimit-YYYY-M-D.csv`: every start with the limits, the motor time,
  what stopped the motor (`TIME`, `ALTITUDE`, `PILOT`, `LINK`, `SENSOR`), the last received altitude at
  the stop and the start height, which is the highest altitude until 10 s after the stop. `LINK` and `SENSOR`
  mean the time limit while the altitude was missing.
- `/LOGS/<ModelName>-LogBook-...csv`: the flight with its graph for LOGVIEW, in the
  [common format](#csv-log-format). `LaunchAltitude` is the start height, `Duration` counts from 2 m
  (from the start of the motor without telemetry), `Lap` the time since the motor stopped.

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

`KORS` and `KORSPM` were tested on a FrSky X20 radio (800x480), `KORSPM` only on the ground. The X18 display
(480x320) and the other scripts were tested **only in the FrSky simulator** (Ethos 26.2.1). Of the older Ethos
versions only `KORSPM` on a FrSky X20R with Ethos 1.5.18 has been tried, with the motor mixes entered by hand.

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
4. Tap the widget there to open its settings and choose the reset switch (KORS) or the switches of the other widgets.
5. Optionally place `KORS results` in another widget of the same model.
6. The viewer is in the *System* menu as *Flight viewer*.

### KORS settings (Ethos)

| Setting         | Default   | Description                                                  |
|-----------------|-----------|--------------------------------------------------------------|
| Reset switch    | SC down   | Hold 2 s: reset, short press: end of the flight              |
| Flight ends by  | Altimeter | Altimeter or a short press, Switch: only a short press       |
| Altitude sensor | none      | None: the FrSky vario or CRSF / ELRS altitude is found automatically |
| Save CSV log    | on        | Write flights to `/logs`, same format as EdgeTX              |
| Sounds          | on        | Beep on state changes                                        |
| Demo switch     | none      | Simulates a flight, see [Demo mode](#demo-mode)              |

- Flights are tracked and logged even when another screen is displayed.
- Several KORS widgets of one model show the same flight and share the settings.
- The reset sets the altitude sensor to zero. If the sensor does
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

> **First version, tested on a FrSky X20 and X20R only on the ground, not yet in flight.** Make the first tests
> **without the propeller**, see the [test](#test-without-the-propeller).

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
| Sounds          | on      | Beeps and the spoken altitude of the motor stop                 |
| Demo switch     | none    | Simulates flights without the model, see [Demo](#korspm-demo)   |

3. Delete all mixes of the motor channel and create **exactly these two** *free* mixes, in this order:

| # | Source                | Weight | Offset | Operation | Active condition                     |
|---|-----------------------|--------|--------|-----------|--------------------------------------|
| 1 | Lua: KORSPM           | 200 %  | -100 % | Add       | Always on                            |
| 2 | Special: Minimum      | 100 %  | 0 %    | Replace   | position of the motor switch where the motor is off |

4. Check in the channel monitor that the motor channel is at -100 % when locked and +100 % at full throttle.
5. Optionally add the `KORSPM` widget to a screen. The limiter works without it.

**Creating the mix by a button (optional, Ethos 26.1 or newer).** Entering the two mixes by hand is the recommended way
and the only one on older Ethos versions, which do not let scripts create mixes.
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
