extends RefCounted
## Central tuning and feature switches for how Lanternfall feels in the hand.
## Every pattern can be turned off here for A/B tests or troubleshooting, and
## every timing or distance carries its unit in its name (_ms, _px, _deg, _db,
## _hz, _k, _n) so the numbers read the same everywhere they are used.

## Master switches for each feel pattern. All start on; tests and tuning
## passes can flip any entry at runtime without restarting.
static var enabled: Dictionary = {
	# Movement and forgiveness
	"socd_newest": true,
	"move_shaping": true,
	"stick_curve": true,
	"action_buffer": true,
	"corner_nudge": true,
	"fixed_step": true,
	"refuse_feedback": true,
	# Motion and surface feel
	"body_lean": true,
	"surface_feel": true,
	"dir_particles": true,
	"muzzle_flash": true,
	"character_cues": true,
	# Fair fights
	"attack_tokens": true,
	"offscreen_grace": true,
	"first_shot_miss": true,
	# Sound
	"audio_anti_repeat": true,
	"streak_pitch": true,
	"mix_ducking": true,
	"slowmo_pitch": true,
	# UI and accessibility
	"flash_safety": true,
	"bar_trail": true,
	"menu_nav": true,
	"hold_skip": true,
	"sound_captions": true,
	"atomic_save": true,
}

## True when a feel switch is enabled (unknown ids default to on).
static func on(id: String) -> bool:
	return bool(enabled.get(id, true))


# --- Movement and forgiveness (16 px tiles, 80 px/s walk, 330 px/s dash) ---

## Time to reach full walk speed, settle to a stop, or reverse direction.
const ACCEL_TIME_MS := 55.0
const DECEL_TIME_MS := 35.0
const TURN_TIME_MS := 28.0

## Radial deadzone and response exponent for analog sticks.
const STICK_DEADZONE_K := 0.16
const STICK_CURVE_POW := 1.65

## Input buffer windows so presses made just before recovery still fire.
const ACTION_BUFFER_MS := 180.0
const DASH_BUFFER_MS := 160.0

## Maximum lateral slide around a wall corner when clipping a doorway edge.
const CORNER_NUDGE_PX := 4.0
const CORNER_NUDGE_DASH_PX := 5.0

## Fixed simulation cadence and per-frame catch-up cap to avoid death spirals.
const SIM_HZ := 60.0
const SIM_MAX_STEPS_N := 4

## Cooldown and HUD rattle when Wren tries a power she cannot spend right now.
const REFUSE_COOLDOWN_MS := 140.0
const REFUSE_SHAKE_MS := 130.0
const REFUSE_SHAKE_PX := 4.0


# --- Motion and surface feel ---

## Subtle sprite tilt into movement and how briskly it settles.
const LEAN_MAX_DEG := 5.5
const LEAN_RATE_K := 16.0

## Per-surface multipliers on acceleration and braking.
const SURFACE_OIL_ACCEL_K := 0.55
const SURFACE_OIL_DECEL_K := 0.38
const SURFACE_WEB_ACCEL_K := 0.50
const SURFACE_WEB_DECEL_K := 1.65
const SURFACE_WATER_ACCEL_K := 0.80
const SURFACE_WATER_DECEL_K := 0.90

## Brief flash at the point of a cast or shot so launches read on frame one.
const MUZZLE_FLASH_MS := 45.0


# --- Fair fights ---

## How many foes may commit to a melee swing or ranged cast at the same time,
## and how many tokens are held back while Wren is near death.
const MELEE_TOKENS_N := 2
const RANGED_TOKENS_N := 2
const LOW_HP_TOKEN_REDUCE_N := 1

## Grace period after entering view before a foe may land its opening shot,
## and the warning angle on a fresh shooter's first volley.
const OFFSCREEN_GRACE_MS := 500.0
const FIRST_SHOT_MISS_DEG := 11.0


# --- Sound ---

## Hit-streak pitch climb window and step cap.
const STREAK_RESET_MS := 850.0
const STREAK_MAX_STEPS_N := 10

## Music duck depth, hold, and recovery around loud combat peaks.
const DUCK_DB := 4.5
const DUCK_HOLD_MS := 180.0
const DUCK_RELEASE_MS := 380.0

## Floor for pitch scaling during brief hit-slow or time dilation.
const SLOWMO_PITCH_MIN_K := 0.78


# --- UI and accessibility (1280x720 HUD) ---

## Flash-intensity profile stops (off, low, full) and rate limit window.
const FLASH_LEVELS := [0.0, 0.45, 1.0]
const FLASH_MAX_PER_SEC_N := 3
const FLASH_WINDOW_MS := 1000.0

## Health and oil bar catch-up trail pause and drain duration.
const BAR_TRAIL_WAIT_MS := 350.0
const BAR_TRAIL_DRAIN_MS := 320.0

## Hold-to-skip duration and keyboard/pad menu key-repeat cadence.
const HOLD_SKIP_MS := 500.0
const MENU_REPEAT_DELAY_MS := 170.0
const MENU_REPEAT_RATE_MS := 50.0

## On-screen sound caption lifetime and simultaneous stack cap.
const CAPTION_DUR_MS := 2200.0
const CAPTION_MAX_N := 3
