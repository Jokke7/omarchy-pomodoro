# Pomodoro for Omarchy

A focus timer for the Omarchy bar. It counts down focus sessions and breaks, with a long break after every few sessions. Do not disturb is on while you focus, and it can play a radio stream or brown noise while you work.

![The Pomodoro panel](docs/panel.png)

## Install

Requires Omarchy 4 (the Quickshell bar).

```sh
omarchy plugin add https://github.com/Jokke7/omarchy-pomodoro --enable
```

`mpv` plays the focus sound. Omarchy ships it; without it the timer works and stays silent.

## Use

- Click the bar icon to open the panel, and right-click to start or pause.
- The panel has start, skip and reset, the focus sound, and the length of each phase in minutes. The arrow keys (or `hjkl`) move between buttons, and Enter or Space presses one.
- A break starts by itself when a focus session ends. The next focus session waits until you start it.
- Every fourth focus session ends in a long break, and the count starts over. `sessionsBeforeLongBreak` sets how many.
- **LFB** (long fucking break) makes the next break a long one, whatever the count. Press it again to change your mind.
- While the timer runs, the bar shows the time left.

The timer is kept in `~/.local/state/omarchy/jokke82.pomodoro.json`, so every monitor shows the same timer and it survives a shell restart.

### Do not disturb

The plugin turns Omarchy's do not disturb on when a focus session starts. It turns it off again at a break, on pause and on reset.

### Keybindings and scripts

```sh
omarchy-shell jokke82.pomodoro toggle           # open or close the panel
omarchy-shell jokke82.pomodoro toggleTimer      # start or pause
omarchy-shell jokke82.pomodoro toggleWithNoise  # start with brown noise, or pause
omarchy-shell jokke82.pomodoro skip
omarchy-shell jokke82.pomodoro toggleLongNext  # LFB
omarchy-shell jokke82.pomodoro reset
```

## Settings

The panel saves its choices to the widget's entry in `~/.config/omarchy/shell.json`. You can also set them there:

| Key | Default | |
|---|---|---|
| `focusMinutes` | 25 | 1 to 180 |
| `shortBreakMinutes` | 5 | 1 to 180 |
| `longBreakMinutes` | 15 | 1 to 180 |
| `sessionsBeforeLongBreak` | 4 | 1 to 12 |
| `sound` | `off` | `off`, `radio` or `noise` |
| `radioUrl` | SomaFM Groove Salad | an `https` stream URL |

A new length applies from the next phase. A phase that has already started keeps its length.

## Remove

```sh
omarchy plugin remove jokke82.pomodoro
```

This also removes the widget from the bar. The state file can be deleted by hand.

## License

MIT. See [LICENSE](LICENSE).
