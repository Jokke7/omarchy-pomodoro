.pragma library

// Timer state, shared by every bar instance through the state file:
//   phase        "focus" | "shortBreak" | "longBreak"
//   running      counting down towards endsAt
//   endsAt       epoch ms the phase ends at, while running
//   remainingMs  time left while paused; 0 means the phase has not started
//   totalMs      length of the phase when it started, for the progress bar
//   completed    focus sessions finished in the current cycle
//   longNext     the next break is a long one, whatever the session count

var MAX_MINUTES = 180
// A timer found this long past its end (suspend, shell down) is dropped
// rather than announced late.
var STALE_MS = 60000

var DEFAULT_MINUTES = { focus: 25, shortBreak: 5, longBreak: 15 }
var PHASES = ["focus", "shortBreak", "longBreak"]
// The panel steps each duration by this many minutes.
var STEP_MINUTES = { focus: 5, shortBreak: 1, longBreak: 5 }

function clampInt(value, min, max, fallback) {
  var n = Math.round(Number(value))
  return isFinite(n) ? Math.max(min, Math.min(max, n)) : fallback
}

function durationMs(phase, settings) {
  var value = settings ? settings[phase + "Minutes"] : undefined
  return clampInt(value, 1, MAX_MINUTES, DEFAULT_MINUTES[phase]) * 60000
}

// The next duration up or down from the current one, on the phase's step
// grid: 25 goes to 30 or 20, and a hand-set 22 to 25 or 20.
function stepMinutes(phase, settings, direction) {
  var step = STEP_MINUTES[phase]
  var minutes = durationMs(phase, settings) / 60000
  var next = direction > 0 ? Math.floor(minutes / step) * step + step : Math.ceil(minutes / step) * step - step
  return Math.max(step, Math.min(MAX_MINUTES, next))
}

function sessionsPerCycle(settings) {
  return clampInt(settings ? settings.sessionsBeforeLongBreak : undefined, 1, 12, 4)
}

function idle(phase, completed, longNext) {
  return { phase: phase, running: false, endsAt: 0, remainingMs: 0, totalMs: 0, completed: completed, longNext: longNext === true }
}

function started(phase, completed, settings, now) {
  var total = durationMs(phase, settings)
  return { phase: phase, running: true, endsAt: now + total, remainingMs: 0, totalMs: total, completed: completed, longNext: false }
}

// The state file is user-writable, so nothing in it is taken on trust.
function parse(text) {
  var raw
  try { raw = JSON.parse(text) } catch (e) { raw = null }
  if (!raw || typeof raw !== "object" || !(raw.phase in DEFAULT_MINUTES)) return idle("focus", 0)

  var endsAt = Number(raw.endsAt)
  return {
    phase: raw.phase,
    running: raw.running === true && isFinite(endsAt) && endsAt > 0,
    endsAt: isFinite(endsAt) ? endsAt : 0,
    remainingMs: clampInt(raw.remainingMs, 0, MAX_MINUTES * 60000, 0),
    totalMs: clampInt(raw.totalMs, 0, MAX_MINUTES * 60000, 0),
    completed: clampInt(raw.completed, 0, 12, 0),
    longNext: raw.longNext === true
  }
}

function inProgress(state) {
  return state.running || state.remainingMs > 0
}

function remainingMs(state, settings, now) {
  if (state.running) return Math.max(0, Math.min(state.endsAt - now, MAX_MINUTES * 60000))
  return state.remainingMs > 0 ? state.remainingMs : durationMs(state.phase, settings)
}

// Share of the phase already spent, 0..1. Measured against the length the
// phase started with, so changing a duration mid-phase doesn't move the bar.
function progress(state, settings, now) {
  if (!inProgress(state)) return 0
  var total = state.totalMs > 0 ? state.totalMs : durationMs(state.phase, settings)
  return Math.max(0, Math.min(1, 1 - remainingMs(state, settings, now) / total))
}

function toggle(state, settings, now) {
  var left = remainingMs(state, settings, now)
  return {
    phase: state.phase,
    running: !state.running,
    endsAt: state.running ? 0 : now + left,
    remainingMs: state.running ? Math.max(1, left) : 0,
    totalMs: state.totalMs > 0 ? state.totalMs : left,
    completed: state.completed,
    longNext: state.longNext
  }
}

// What follows the current phase: a break starts by itself after focus, and
// focus waits to be started after a break. The break is long at the end of
// the cycle, or when asked for; a long break starts a new cycle.
function next(state, settings, now) {
  if (state.phase === "longBreak") return idle("focus", 0)
  if (state.phase !== "focus") return idle("focus", state.completed, state.longNext)

  var completed = state.completed + 1
  var long = state.longNext || completed >= sessionsPerCycle(settings)
  return started(long ? "longBreak" : "shortBreak", completed, settings, now)
}

function toggleLongNext(state) {
  return Object.assign({}, state, { longNext: !state.longNext })
}

// Null while the running phase still has time left. Otherwise the state to
// move to, and the phase that finished ("" when it went stale unannounced).
function expire(state, settings, now) {
  if (!state.running || now < state.endsAt) return null
  if (now - state.endsAt > STALE_MS) return { state: idle("focus", state.completed, state.longNext), finished: "" }
  return { state: next(state, settings, now), finished: state.phase }
}

// The focus session the cycle is on, 1-based.
function sessionNumber(state, settings) {
  var n = state.phase === "focus" ? state.completed + 1 : state.completed
  return Math.max(1, Math.min(n, sessionsPerCycle(settings)))
}

function pad(n) {
  return n < 10 ? "0" + n : String(n)
}

// "MM:SS", rounded up so a fresh 25 minutes reads 25:00 and 00:00 means done.
function formatTime(ms) {
  var seconds = Math.ceil(Math.max(0, ms) / 1000)
  return pad(Math.floor(seconds / 60)) + ":" + pad(seconds % 60)
}

// Nerd Font (Material Design) glyphs.
var ICON_FOCUS = String.fromCodePoint(0xF051B)   // timer-outline
var ICON_BREAK = String.fromCodePoint(0xF0176)   // coffee
var ICON_PLAY = String.fromCodePoint(0xF040A)    // play
var ICON_PAUSE = String.fromCodePoint(0xF03E4)   // pause
var ICON_SKIP = String.fromCodePoint(0xF04AD)    // skip-next
var ICON_RESET = String.fromCodePoint(0xF0450)   // refresh
var ICON_LONG = String.fromCodePoint(0xF04B9)    // sofa
var ICON_OFF = String.fromCodePoint(0xF0581)     // volume-off
var ICON_RADIO = String.fromCodePoint(0xF0439)   // radio
var ICON_NOISE = String.fromCodePoint(0xF078D)   // waves
var ICON_MINUS = String.fromCodePoint(0xF0374)   // minus
var ICON_PLUS = String.fromCodePoint(0xF0415)    // plus

function phaseIcon(phase) {
  return phase === "focus" ? ICON_FOCUS : ICON_BREAK
}

// Sound for focus sessions, played by mpv: brown noise it generates itself,
// or a radio stream. The stream URL comes from settings, so only https is
// accepted and it is always passed as an argument, never through a shell.
var SOUNDS = ["off", "radio", "noise"]
var DEFAULT_RADIO_URL = "https://ice1.somafm.com/groovesalad-128-mp3"

function sound(settings) {
  var value = settings ? settings.sound : undefined
  return SOUNDS.indexOf(value) > 0 ? value : "off"
}

function soundCommand(settings) {
  var source
  if (sound(settings) === "noise") {
    source = "av://lavfi:anoisesrc=color=brown:amplitude=0.3"
  } else if (sound(settings) === "radio") {
    var url = settings ? String(settings.radioUrl || "") : ""
    source = /^https:\/\/[^\s]+$/.test(url) ? url : DEFAULT_RADIO_URL
  } else {
    return []
  }
  return ["mpv", "--no-config", "--no-video", "--no-terminal", "--ytdl=no", "--audio-client-name=Pomodoro", "--", source]
}
