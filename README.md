# Autonomous Maze-Navigating Robot (eebot)

An HCS12 assembly program that drives the eebot mobile robot through a line maze with no human input. The robot follows a black line, turns at junctions, recovers from dead ends and stops at the finish. **It completed the maze in our final demo.**

Built by a 3-person team for COE538 Microprocessor Systems at Toronto Metropolitan University (Nov – Dec 2026).

<!-- Add a photo or GIF of the robot here: ![eebot running the maze](docs/demo.gif) -->

## Features

- **Line following** using photoresistor sensors and bang-bang steering
- **Junction handling** that takes the right-hand branch each time
- **Dead-end recovery** that reverses and turns 180° when the front bumper is hit
- **6-state state machine** with a central dispatcher
- **Live LCD readout** of battery voltage and current state, which was our main debugging tool
- **Per-sensor calibration**, so each sensor has its own black/white threshold

## How it works

The main loop turns on the guider LEDs, reads the sensors, updates the LCD and then runs the code for the current state.

```mermaid
stateDiagram-v2
    [*] --> ALL_STP
    ALL_STP --> START: front bumper pressed
    START --> FWD: front bumper released
    FWD --> ADJUST: drifted off the line
    ADJUST --> FWD: next loop
    FWD --> TURN_R: line found on the right
    TURN_R --> FWD: bow sensor finds the line
    FWD --> REV_TRN: front bumper hit (dead end)
    REV_TRN --> FWD: bow sensor finds the line
    FWD --> ALL_STP: rear bumper hit (finish)
```

| State | What the robot does |
|---|---|
| `ALL_STP` | Motors off, waiting for the front bumper |
| `START` | Waits for the bumper to be released, then drives forward |
| `FWD` | Follows the line and checks the bumpers and sensors |
| `ADJUST` | Corrects the heading for one pass of the main loop |
| `TURN_R` | Turns right until the bow sensor finds the new line |
| `REV_TRN` | Finishes the 180° turn after a dead end |

### Navigation strategy

The robot uses a right-turn-only method. When the starboard sensor sees a line, it drives forward slightly to line up its wheels, then turns right. If that branch is a dead end, it turns around and continues. Branches to the left are ignored.

## Hardware

| Function | Pins |
|---|---|
| Motor direction (left, right) | PA0, PA1 |
| Motor enable | PT4, PT5 |
| Sensor select | PA2 – PA4 |
| Guider LEDs | PA5 |
| Battery voltage (analog) | AN0 |
| Guider sensor (analog) | AN1 |
| Front and rear bumpers | AN2, AN3 (as digital inputs) |
| LCD data | PORTB |
| LCD control (RS, E) | PJ6, PJ7 |

**Microcontroller:** MC9S12C32 (HCS12 family)

## Sensor calibration

Every sensor reads differently on the same surface, so each one has two constants:

- `BASE`: its darkest reading, taken while centred on the black line
- `VAR`: the distance from `BASE` down to the midpoint between black and white

```
VAR = High - (High + Low) / 2
```

A sensor counts as "on the line" when `reading + VAR >= BASE`.

| Sensor | `BASE` | `VAR` | Switching point |
|---|---|---|---|
| A – Bow | `$A0` | `$30` | `$70` |
| B – Port (read but not used for navigation) | `$86` | `$37` | `$4F` |
| C – Middle | `$A0` | `$3D` | `$63` |
| D – Starboard | `$80` | `$39` | `$47` |
| E/F – Line | `$C0` | `$29` | `$97` |

> These values are specific to the robot we used. Recalibrate them for any other eebot.

## Getting started

**You need:** an eebot with an MC9S12C32, and CodeWarrior for HCS12.

1. Clone the repo and open `31659/31659.mcp` in CodeWarrior.
2. In `31659/Sources/main.asm`, update the `BASE_*` and `VAR_*` constants for your robot.
3. Build the project and load it onto the robot.
4. Place the robot on the line at the start of the maze.
5. Press and release the front bumper to start.
6. Tap the rear bumper at the finish to stop.

## Project structure

```
31659/
├── Sources/
│   ├── main.asm         # The full robot program
│   └── derivative.inc   # Microcontroller definitions
├── cmd/                 # Debugger command files
├── prm/                 # Linker settings
└── 31659.mcp            # CodeWarrior project file
```

`31659` is the ID of the robot this version was calibrated for.

## Problems we solved

**The robot spun in circles on the start line.**
We had set `VAR` to `(High + Low) / 2`, which is the threshold itself and not the distance to it. That pushed the switching point below the white reading, so every sensor always "saw" black and the robot kept turning right. Using the formula above fixed it.

**Sensors read all white while the robot was on the line.**
The gaps between sensors are wider than the tape, so the line could sit between two of them. We covered the sensors one at a time to identify each on the LCD, then moved the robot sideways in small steps to find each peak reading.

**Turns changed as the battery drained.**
Fixed delays turn the robot less when the motors slow down. We made turns end when the bow sensor finds the line again, not only when a delay runs out.

## Known limitations

- It doesn't remember the maze or retrace its path.
- Left-hand branches are ignored, so some maze layouts won't work.
- The reverse and the first part of each turn still use fixed delays, so they vary with battery level.
- A timer overflow interrupt runs at about 23 Hz, but its turn limit (`T_TURN`) is never set. In practice, right turns rely on a fixed delay and the bow sensor.

## Possible improvements

- Set `T_TURN` and reset the counter at the start of each turn, so the interrupt times the turns
- Record the correct branch at each junction so the robot can retrace its path
- Use proportional steering for smoother line following

## Team

- Dhruv Singh ([@dheuv0812](https://github.com/dheuv0812))
- Arman Mahdavi
- Fawaaz Kamali Siddiqui
