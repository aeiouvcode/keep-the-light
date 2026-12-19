extends Node3D
# KEEP THE LIGHT - a storm-night errand. Everything generated in code.

const TAU2 = PI*2.0
const R_SHELL = 5.6
const WALL_R = 7.0
const GAP = [10.0, 10.3]
const SURF = [
  {a0=0.0, a1=3.2,  y0=0.0,  y1=3.8,  gap=false},
  {a0=3.2, a1=4.0,  y0=3.8,  y1=3.8,  gap=false},
  {a0=4.0, a1=5.65, y0=3.8,  y1=6.175, gap=false},
  {a0=5.65, a1=6.35, y0=6.175, y1=6.175, gap=false},  # the window landing: a flat rest at the gallery vista
  {a0=6.35, a1=7.2, y0=6.175, y1=7.6,  gap=false},
  {a0=7.2, a1=8.0,  y0=7.6,  y1=7.6,  gap=false},
  {a0=8.0, a1=11.2, y0=7.6,  y1=11.4, gap=true},
  {a0=11.2,a1=12.0, y0=11.4, y1=11.4, gap=false},
  {a0=12.0,a1=15.2, y0=11.4, y1=15.2, gap=false},
  {a0=15.2,a1=16.0, y0=15.2, y1=15.2, gap=false},
  {a0=16.0,a1=19.2, y0=15.2, y1=19.0, gap=false},
  {a0=19.2,a1=1e9,  y0=19.0, y1=19.0, gap=false},
]
const MISSING = [1,3,5,8,10]
# sea-glass hues: one identity per pane (shard glow, HUD pip silhouette, fitted lens facet)
const PANE_COLORS = [Color(1.0,0.78,0.42), Color(0.45,0.85,0.80), Color(0.95,0.55,0.60), Color(0.65,0.62,0.95), Color(0.62,0.90,0.60)]
var AUTO = false
var FAST = false
var GUSTHOLD = false
var LANDHOLD = false
var squashV = 1.0
var dust_t = 0.0
var dust_sp = null
var kshadow = null
var ksh_h = 0.0
var SHAKEHOLD = false
var shake_cur = 0.0
var sputter_t = 0.0
var sputter_n = 0
var BURSTHOLD = false
var BALCONYHOLD = false
var bursts = []
var muted = false
var CLICKLOG = false
var FINECAP = false
var DOORSHUT = false
var DOOROPEN = false
var DROPTEST = false
var dropped = false
var START_OIL = 80.0
# the escalation ladder: consecutive wins raise the storm (I-V), a fail takes the streak
const STORM_MAX = 5
var storm_level = 1
var storm_base = 0.0
var gust_scale = 1.0
var STORM_OVERRIDE = 0
var storm_rain_lvl = 1
var title_lvl = 0
var title_audio_t = 0.0
var calm_sea = false
var ship_traced = false
var ship_trace_t = 0.0
var SHIPZ = 0.0
var startoil_given = false

func surf_y(s, th):
  var t = clamp((th - s.a0) / (s.a1 - s.a0), 0.0, 1.0)
  return lerp(s.y0, s.y1, t)

func floor_at(th, y_ref):
  var best = 0.0
  for s in SURF:
    if th < s.a0 - 1e-6 or th > s.a1 + 1e-6: continue
    if s.gap and th > GAP[0] and th < GAP[1]: continue
    var y = surf_y(s, th)
    if y <= y_ref + 0.35 and y > best: best = y
  return best

var panes = []
var drops = []
var layout_rng = RandomNumberGenerator.new()
# CHAPTERS c98: layout is a pure function of the tower seed - same seed, same climb
# every session; a different tower, a different climb. Tower 1 keeps the original
# base points and jitter RANGES (the distribution is unchanged; positions were
# drawn from the time-seeded global RNG before, so they are deterministic now).
# c99 XORs the date onto this for the daily variant.
func today_int():
  if DAY_OVERRIDE > 0: return DAY_OVERRIDE
  if not OS.has_feature("web"): return 19700101
  var d = Time.get_datetime_dict_from_system()
  return int(d.year) * 10000 + int(d.month) * 100 + int(d.day)

func layout_seed(): return (tower_id().seed * 1000003) ^ (today_int() if daily_mode else 0)

func seed_positions(list, bases, jitter, last_jitter, spread, y_off, rng_salt):
  layout_rng.seed = layout_seed() + rng_salt
  for i in list.size():
    var th = bases[i]
    if tower_id().seed != 1: th += layout_rng.randf_range(-spread, spread)
    var j = jitter if i < bases.size() - 1 else last_jitter
    th += layout_rng.randf_range(-j, j)
    var guard = 0
    while floor_at(th, 99.0) < 0.5 and guard < 20:
      th += 0.15
      guard += 1
    list[i].th = th
    list[i].y = floor_at(th, 99.0) + y_off

func seed_layout():
  seed_positions(panes, [1.7, 7.6, 9.5, 16.3, 18.3], 0.45, 0.25, 0.85, 1.15, 0)
  seed_positions(drops, [4.5, 12.5, 17.0], 0.6, 0.6, 0.7, 0.95, 500)
  for p in panes:
    if p.node: p.node.position = Vector3(R_SHELL*cos(p.th), p.y, R_SHELL*sin(p.th))
  for d in drops:
    if d.node: d.node.position = Vector3(R_SHELL*cos(d.th), d.y, R_SHELL*sin(d.th))
  var lay = []
  for p in panes: lay.append(snapped(p.th, 0.01))
  var lay2 = []
  for d in drops: lay2.append(snapped(d.th, 0.01))
  print("[KTL] layout seed=", layout_seed(), " daily=", (today_int() if daily_mode else 0), " panes=", lay, " drops=", lay2)

func place_radial(n, th, r, y):
  n.position = Vector3(r * cos(th), y, r * sin(th))
  n.rotation.y = -th - PI/2.0

func cyl_between(a, b, r, mat):
  var dir = b - a
  var len = dir.length()
  var mesh = CylinderMesh.new()
  mesh.top_radius = r; mesh.bottom_radius = r; mesh.height = len; mesh.radial_segments = 6
  var mi = MeshInstance3D.new()
  mi.mesh = mesh
  if mat: mi.material_override = mat
  var up = dir.normalized()
  var right = up.cross(Vector3.UP)
  if right.length() < 0.01: right = Vector3.RIGHT
  right = right.normalized()
  var forward = right.cross(up).normalized()
  mi.transform = Transform3D(Basis(right, up, forward), (a + b) * 0.5)
  return mi

# ---------- procedural audio: pre-rendered wavs ----------
var SR = 22050
var SND = {}
func make_wav(samples):
  var w = AudioStreamWAV.new()
  w.format = AudioStreamWAV.FORMAT_16_BITS
  w.mix_rate = SR
  w.stereo = false
  var data = PackedByteArray()
  data.resize(samples.size() * 2)
  for i in samples.size():
    data.encode_s16(i * 2, int(clamp(samples[i], -1.0, 1.0) * 32000))
  w.data = data
  return w
func synth(dur, fn):
  var n = int(dur * SR)
  var samples = []
  samples.resize(n)
  var lp = 0.0
  for i in n:
    var t = float(i) / SR
    samples[i] = fn.call(t, i, n, lp)
    lp = lerp(lp, samples[i], 0.12)
  return samples
func build_audio():
  # rain bed: looped filtered noise
  var rain = synth(2.3, func(t, i, n, lp):
    return (randf() * 2.0 - 1.0) * 0.14 * sin(PI * float(i) / n))
  # wind: slow swell noise
  var wind = synth(3.1, func(t, i, n, lp):
    var sw = 0.5 + 0.5 * sin(t * 0.9) * sin(t * 0.37 + 1.3)
    return (randf() * 2.0 - 1.0) * 0.10 * sw * sin(PI * float(i) / n))
  SND.rain = make_wav(rain); SND.rain.loop_mode = AudioStreamWAV.LOOP_FORWARD; SND.rain.loop_end = rain.size()
  SND.wind = make_wav(wind); SND.wind.loop_mode = AudioStreamWAV.LOOP_FORWARD; SND.wind.loop_end = wind.size()
  # gust: a short soft swell that telegraphs a push of wind
  SND.gust = make_wav(synth(0.9, func(t, i, n, lp):
    var env = sin(PI * float(i) / n)
    return (randf() * 2.0 - 1.0) * 0.12 * env * env))
  SND.surf = make_wav(synth(4.0, func(t, i, n, lp):
    var sw = 0.5 + 0.5 * sin(t * 0.55 + sin(t * 0.23) * 1.5)
    return ((randf() * 2.0 - 1.0) * 0.22 + lp * 1.7) * 0.08 * sw * sin(PI * float(i) / n)))
  SND.surf.loop_mode = AudioStreamWAV.LOOP_FORWARD; SND.surf.loop_end = int(4.0 * SR)
  # the crossing's water: a low bed, a hull lap on steer, a soft plash on hits
  SND.rowwater = make_wav(synth(3.4, func(t, i, n, lp):
    var lap = 0.55 + 0.45 * sin(t * 1.9 + sin(t * 0.7) * 1.2)
    return ((randf() * 2.0 - 1.0) * 0.16 + lp * 1.9) * 0.07 * lap * sin(PI * float(i) / n)))
  SND.rowwater.loop_mode = AudioStreamWAV.LOOP_FORWARD; SND.rowwater.loop_end = int(3.4 * SR)
  SND.lap = make_wav(synth(0.28, func(t, i, n, lp):
    var env = exp(-t * 14.0)
    return (sin(TAU2 * (220.0 - t * 300.0) * t) * 0.4 + (randf() * 2.0 - 1.0 - lp * 0.8) * 0.3) * env * 0.5))
  SND.plash = make_wav(synth(0.5, func(t, i, n, lp):
    var env = exp(-t * 8.0)
    return ((randf() * 2.0 - 1.0) * 0.5 + lp * 1.1) * env * 0.4))
  SND.thunder = make_wav(synth(2.8, func(t, i, n, lp):
    var env = exp(-t * 1.6)
    var r = (randf() * 2.0 - 1.0)
    return (r * 0.35 + lp * 1.4) * env * 0.45))
  # the distant horn: a low two-tone foghorn that swells and lets go
  SND.horn = make_wav(synth(3.2, func(t, i, n, lp):
    var a = min(1.0, t / 0.55)
    var d = exp(-max(0.0, t - 1.6) * 1.1)
    return (sin(TAU * 62.0 * t) * 0.6 + sin(TAU * 93.0 * t) * 0.3) * a * d * 0.35))
  # the tower itself answers high storms: a low structural groan, pitch sagging
  # under the wind's push, kept dark and quiet under the low-pass feedback
  SND.groan = make_wav(synth(1.7, func(t, i, n, lp):
    var u = t / 1.7
    var f = 86.0 - 22.0 * u + 6.0 * sin(t * 9.0)
    var creak = sin(TAU2 * f * t) * 0.5 + sin(TAU2 * f * 2.7 * t) * 0.06
    var env2 = sin(PI * u) * sin(PI * u)
    return (creak * env2 * 0.5 + lp * 0.9) * 0.28))
  # per-pane chime ladder: A-C-D-E-G pentatonic, ascending with each pane.
  # upper partials shrink as pitch rises so high notes stay soft on phone speakers.
  var ladder = [[440.0, 0.15], [523.25, 0.13], [587.33, 0.11], [659.25, 0.09], [783.99, 0.11]]
  for li in ladder.size():
    var f = ladder[li][0]; var br = ladder[li][1]
    var tail = 2.4 if li < 4 else 2.0
    var dur = 1.4 if li < 4 else 1.7
    SND["chime" + str(li + 1)] = make_wav(synth(dur, func(t, i, n, lp):
      var body = sin(TAU2 * f * t) * 0.5 + sin(TAU2 * f * 2.0 * t) * br * 0.7 + sin(TAU2 * f * 2.76 * t) * br
      return body * exp(-t * tail) * 0.7))
  SND.clink = make_wav(synth(0.3, func(t, i, n, lp):
    return (sin(TAU2 * 1700.0 * t) * 0.3 + sin(TAU2 * 2550.0 * t) * 0.15) * exp(-t * 18.0) * 0.6))
  SND.jump = make_wav(synth(0.22, func(t, i, n, lp):
    return (randf() * 2.0 - 1.0 - lp * 0.7) * exp(-t * 9.0) * 0.25))
  SND.land = make_wav(synth(0.16, func(t, i, n, lp):
    return sin(TAU2 * (90.0 - t * 200.0) * t) * exp(-t * 22.0) * 0.5))
  SND.step = make_wav(synth(0.09, func(t, i, n, lp):
    return ((randf() * 2.0 - 1.0) * 0.4 + lp * 1.3) * exp(-t * 60.0) * 0.15 + sin(TAU2 * 75.0 * t) * exp(-t * 50.0) * 0.2))
  SND.ignite = make_wav(synth(1.5, func(t, i, n, lp):
    var r = (randf() * 2.0 - 1.0)
    var env = min(t * 6.0, 1.0) * exp(-t * 1.5)
    return (r * 0.3 + lp * 0.9) * env * 0.5 + sin(TAU2 * 110.0 * t) * env * 0.25))
  SND.drone = make_wav(synth(2.6, func(t, i, n, lp):
    return (sin(TAU2 * 110.0 * t) * 0.4 + sin(TAU2 * 164.8 * t) * 0.22) * 0.3 * sin(PI * float(i) / n)))
  SND.drone.loop_mode = AudioStreamWAV.LOOP_FORWARD; SND.drone.loop_end = int(2.6 * SR)
  SND.bell = make_wav(synth(3.2, func(t, i, n, lp):
    return (sin(TAU2 * 659.0 * t) * 0.4 + sin(TAU2 * 988.0 * t) * 0.18) * exp(-t * 1.1) * 0.55))
  # foghorn: the ship out in the storm - low root + fifth, slow swell, soft.
  # heard during the climb; the same ship that sets her course for home at the end.
  SND.horn = make_wav(synth(2.4, func(t, i, n, lp):
    var env = sin(PI * float(i) / n)
    return (sin(TAU2 * 98.0 * t) * 0.5 + sin(TAU2 * 147.0 * t) * 0.22) * env * env * 0.4))
  SND.sip = make_wav(synth(0.55, func(t, i, n, lp):
    return (sin(TAU2 * 261.6 * t) * 0.5 + sin(TAU2 * 392.0 * t) * 0.14) * exp(-t * 7.0) * 0.5))
  SND.sputter = make_wav(synth(0.12, func(t, i, n, lp):
    return ((randf() * 2.0 - 1.0) * 0.4 + lp * 1.2) * exp(-t * 45.0) * 0.35))
  SND.gutter = make_wav(synth(1.3, func(t, i, n, lp):
    return (sin(TAU2 * (150.0 - t * 90.0) * t) * 0.4 + (randf() * 2.0 - 1.0) * 0.2) * exp(-t * 2.4) * 0.6))
func set_ext_lit(lit):
  # the tower's lamp is dark until the relight - the title shows the storm-lashed
  # shell with the light OUT (the premise), the ending shows it lit (the payoff)
  EXT.glass_mat.albedo_color = Color(1.0, 0.77, 0.42, 0.55) if lit else Color(0.45, 0.55, 0.72, 0.30)
  EXT.glass_mat.emission = Color(1.0, 0.77, 0.42) if lit else Color(0.45, 0.55, 0.72)
  EXT.glass_mat.emission_energy_multiplier = 1.2 if lit else 0.10
  EXT.lg.modulate.a = 0.95 if lit else 0.0
  EXT.lp.light_energy = 6.0 if lit else 0.0
  EXT.keeperfig.visible = lit
  EXT.keeperbrim.visible = lit
  EXT.keeperlamp.modulate.a = 0.85 if lit else 0.0
  EXT.beams.visible = lit

var players = {}
var base_rainv = -13.0
var base_surfv = -20.0
var win_swell_prev = 0.0
func sfx(name, vol_db = 0.0, pitch = 1.0):
  if not SND.has(name):
    print("[KTL] WARN sfx missing stream: ", name)
    return
  var p = players.get(name)
  if p == null:
    p = AudioStreamPlayer.new()
    p.stream = SND[name]
    add_child(p)
    players[name] = p
  p.volume_db = vol_db
  p.pitch_scale = pitch
  p.play()
func loop_sfx(name, vol_db):
  var p = AudioStreamPlayer.new()
  p.stream = SND[name]
  p.volume_db = vol_db
  add_child(p)
  players[name] = p
  p.play()
  return p

# the keeper's motif: a four-note music-box phrase in the tower's root, hummed
# in pieces - begin sounds note 1, every pane answers with notes 1-2, a win
# extends to 1-3, and the fourth note exists only at the capstone. The steps
# are minor-pentatonic, so at tower 1 they land on the pane ladder's own tones.
const MOTIF_STEPS = [0, 3, 7, 10]
const MOTIF_GAP = 0.42
const MOTIF_VOL = -14.0  # music, not feedback - under the pane chime's -6 dB
var motif_built_root = -1
func motif_build():
  var root = tower_id().motif_root
  if motif_built_root == root: return
  motif_built_root = root
  for i in MOTIF_STEPS.size():
    var f = 440.0 * pow(2.0, float(root - 69 + MOTIF_STEPS[i]) / 12.0)
    SND["motif" + str(i + 1)] = make_wav(synth(1.9, func(t, i2, n, lp):
      var env = min(t * 250.0, 1.0) * exp(-t * 2.3)
      var body = sin(TAU2 * f * t) + sin(TAU2 * f * 2.0 * t) * 0.28 + sin(TAU2 * f * 3.98 * t) * 0.10 + sin(TAU2 * f * 7.9 * t) * 0.03
      return body * env * 0.4))
func motif_play(count):
  motif_build()
  var root = tower_id().motif_root
  print("[KTL] motif play notes=", count, " root=", root, " freq0=", snapped(440.0 * pow(2.0, float(root - 69) / 12.0), 0.01), " vol=", MOTIF_VOL)
  for i in mini(count, MOTIF_STEPS.size()):
    var nm = "motif" + str(i + 1)
    if i == 0:
      sfx(nm, MOTIF_VOL)
    else:
      var mtw = create_tween()
      mtw.tween_interval(MOTIF_GAP * i)
      mtw.tween_callback(func(): sfx(nm, MOTIF_VOL))

# each storm owns a night: the five seas tint the sky, the moon and the dark itself
const STORM_TINTS = [
  Color(1.0, 1.0, 1.0),     # I - the indigo they know
  Color(0.80, 1.02, 0.94),  # II - cold teal
  Color(0.90, 0.80, 1.12),  # III - violet
  Color(1.10, 0.83, 0.85),  # IV - rose
  Color(1.18, 0.70, 0.60),  # V - bruised ember
]
# CHAPTERS: tower identities. Tower 1 is the original night (identity multipliers);
# 2 and 3 take hold when the voyage unlocks them (cycle 97). seed/motif_root are
# wired in their own cycles - this cycle introduces the table + tint substitution.
const TOWERS = [
  {name="THE FIRST LIGHT", tint=Color(1,1,1), moon=Color(1,1,1), gust=1.0, spark=1.0, groan=1.0, seed=1, motif_root=69, charge=0.0, squall=0.0},
  {name="THE BASALT WATCH", tint=Color(0.82,0.90,1.10), moon=Color(0.90,0.95,1.10), gust=1.0, spark=1.6, groan=0.9, seed=2, motif_root=64, charge=1.0, squall=0.0},
  {name="THE EMBER SHOAL", tint=Color(1.12,0.92,0.78), moon=Color(1.10,0.95,0.80), gust=1.5, spark=0.9, groan=1.1, seed=3, motif_root=67, charge=0.0, squall=1.4},
]
const LAMP_COLS = [Color(1.0, 0.9, 0.7), Color(0.62, 0.74, 1.0), Color(1.0, 0.66, 0.45)]  # tower lights (coast map + crossing lamp)
var CHAPTER = 0
var CHAPTER_OVERRIDE = -1
var sail_pending = -1
var end_to_coast = false
var arrival_oil = -1.0  # the crossing's gift: -1 = none, else the next run's starting oil
var cross_sel = -1
var cross_water = null
var last_lap_t = -9.0
var finale_pending = false  # storm V at the last tower, no debug - the voyage's final capstone
var PERF = false
var DAILYHOOK = false
var perf_acc = []
var perf_t = 0.0
var daily_mode = false
var DAY_OVERRIDE = 0
func tower_id(): return TOWERS[clampi(CHAPTER, 0, TOWERS.size() - 1)]

func apply_storm_identity(lvl, for_title=false):
  var t = STORM_TINTS[clampi(lvl, 1, STORM_MAX) - 1] * tower_id().tint
  var dark = 1.0 - 0.075 * (clampi(lvl, 1, STORM_MAX) - 1)  # the storm eats the sky
  if for_title: dark = maxf(dark, 0.82)  # the title may menace, not erase - the unlit tower survives as a silhouette
  var bgt = Color(0.047, 0.067, 0.098) * t * dark
  env_tower.background_color = bgt
  env_tower.fog_light_color = bgt
  var bge = Color(0.039, 0.059, 0.094) * t * dark
  env_ext.background_color = bge
  env_ext.fog_light_color = bge
  if tower.has("rain_mats") and lvl != storm_rain_lvl:
    storm_rain_lvl = lvl
    var rt = tex_rain_streaks(lvl)
    for rm2 in tower.rain_mats: rm2.albedo_texture = rt
  if hemi_moon_ref: hemi_moon_ref.light_color = Color(0.729, 0.788, 0.910) * t * tower_id().moon
  if tower.has("sky_mats"):
    var sd = Color(t.r * dark, t.g * dark, t.b * dark)
    for sm in tower.sky_mats:
      sm.albedo_color = sd
      if sm.emission_enabled: sm.emission = sd  # the balcony vista emits its own moonlight - tint that channel too
  if EXT.has("moon_mats"):
    for i2 in EXT.moon_mats.size():
      EXT.moon_mats[i2].emission = EXT.moon_base[i2] * t
  print("[KTL] storm identity lvl=", lvl, " tint=", t, " dark=", snapped(dark, 0.01), " tower=", tower_id().name)

func apply_storm_audio():
  # the storm has a voice: deeper wind bed, denser rain and surf as the level rises
  var L = storm_level_get()
  var windp = 1.0 - 0.025 * (L - 1)
  var windv = -17.0 + 0.4 * (L - 1)
  var rainv = -13.0 + 0.5 * (L - 1)
  var surfv = -20.0 + 0.5 * (L - 1)
  if players.get("wind"):
    players["wind"].pitch_scale = windp
    players["wind"].volume_db = windv
  base_rainv = rainv
  base_surfv = surfv
  if players.get("rain"):
    players["rain"].volume_db = rainv
  if players.get("surf"):
    players["surf"].volume_db = surfv
  print("[KTL] storm audio lvl=", L, " windp=", snapped(windp, 0.001), " rainv=", snapped(rainv, 0.1), " surfv=", snapped(surfv, 0.1))

func buzz(pattern):
  # phone haptics under the tactile beats - touch devices only, honors the mute toggle
  if muted: return
  if not OS.has_feature("web") or not is_touch: return
  var nav = JavaScriptBridge.get_interface("navigator")
  if nav != null and nav.vibrate != null:
    nav.vibrate(pattern)

# ---------- procedural textures ----------
func tex_brick():
  var img = Image.create(512, 512, false, Image.FORMAT_RGBA8)
  img.fill(Color(0.25, 0.235, 0.275))
  var rows = 16
  var bh = 512.0 / rows
  for r in rows:
    var off = (r % 2) * 40
    for x in range(-80, 592, 80):
      var L = randf_range(-0.035, 0.035)
      img.fill_rect(Rect2i(x + off + 2, int(r * bh) + 2, 76, int(bh) - 4), Color(0.30 + L, 0.28 + L, 0.33 + L))
      if randf() < 0.12:
        img.fill_rect(Rect2i(x + off + 2, int(r * bh) + 2, 76, int(bh) - 4), Color(0.10, 0.09, 0.11, 0.25))
  return ImageTexture.create_from_image(img)
func tex_floor():
  var img = Image.create(512, 512, false, Image.FORMAT_RGBA8)
  img.fill(Color(0.20, 0.20, 0.235))
  for i in 4:
    for j in 4:
      var L = randf_range(-0.03, 0.03)
      img.fill_rect(Rect2i(i * 128 + 3, j * 128 + 3, 122, 122), Color(0.235 + L, 0.23 + L, 0.27 + L))
  for i in 14:
    var p = Vector2(randf() * 512, randf() * 512)
    for k in 5:
      var q = p + Vector2(randf_range(-40, 40), randf_range(-40, 40))
      img.fill_rect(Rect2i(int(min(p.x,q.x)), int(min(p.y,q.y)), int(abs(q.x-p.x))+2, int(abs(q.y-p.y))+2), Color(0.05,0.05,0.07,0.5))
      p = q
  return ImageTexture.create_from_image(img)
func tex_glow():
  var img = Image.create(128, 128, false, Image.FORMAT_RGBA8)
  for y in 128:
    for x in 128:
      var d = Vector2(x - 64, y - 64).length() / 62.0
      var a = clamp(1.0 - d, 0.0, 1.0)
      a = a * a * (3.0 - 2.0 * a)
      img.set_pixel(x, y, Color(1, 1, 1, a))
  return ImageTexture.create_from_image(img)
func tex_skywin():
  var img = Image.create(128, 256, false, Image.FORMAT_RGBA8)
  for y in 256:
    var t = y / 255.0
    var c = Color(0.027, 0.047, 0.086)
    if t > 0.55 and t < 0.72: c = Color(0.10, 0.16, 0.26).lerp(Color(0.22, 0.33, 0.44), (t - 0.55) / 0.17)
    elif t >= 0.72 and t < 0.78: c = Color(0.09, 0.135, 0.20)
    img.fill_rect(Rect2i(0, y, 128, 1), c)
  for i in 30:
    img.set_pixel(randi_range(0,127), randi_range(0,127), Color(1,1,1,0.6))
  for my in range(88 - 4, 88 + 22):  # c127: soft moon disc - lerp RGB, opaque materials ignore alpha
    for mx in range(84 - 4, 84 + 22):
      var d = Vector2(mx - 93, my - 97).length() / 13.0
      if d < 1.0: img.set_pixel(mx, my, Color(0.027, 0.047, 0.086).lerp(Color(0.9, 0.94, 0.97), smoothstep(1.0, 0.55, d)))
  for gy in range(int(256*0.72), int(256*0.72) + 70):  # c127: feathered glint column melts into the sea
    var t2 = gy / 255.0
    var base = Color(0.09, 0.135, 0.20) if t2 < 0.78 else Color(0.027, 0.047, 0.086)
    for gx in range(78, 106):
      var ex = minf(minf(gx - 78, 106 - gx) / 7.0, 1.0)
      var ey = minf(minf(gy - int(256*0.72), int(256*0.72) + 70 - gy) / 9.0, 1.0)
      img.set_pixel(gx, gy, base.lerp(Color(0.59, 0.75, 0.86), 0.55 * ex * ey))
  return ImageTexture.create_from_image(img)

func tex_lampsky():
  # the night waiting outside the lamp-room glass: storm sky, stars, slant rain
  var img = Image.create(256, 128, false, Image.FORMAT_RGBA8)
  for y in 128:
    var t = y / 127.0
    var c = Color(0.024, 0.043, 0.082)
    if t > 0.62: c = Color(0.024, 0.043, 0.082).lerp(Color(0.105, 0.155, 0.225), (t - 0.62) / 0.38)
    img.fill_rect(Rect2i(0, y, 256, 1), c)
  for i in 70:
    img.set_pixel(randi_range(0, 255), randi_range(0, 74), Color(1, 1, 1, randf_range(0.3, 0.7)))
  for i in 26:
    var rx = randi_range(0, 255); var ry = randi_range(10, 108)
    for k in 5:
      img.set_pixel(clampi(rx + k / 3, 0, 255), clampi(ry + k, 0, 127), Color(0.7, 0.8, 0.9, 0.10))
  return ImageTexture.create_from_image(img)
func tex_vista():
  # the second-landing gallery window: big moon, moonlit sea, stars.
  # composed for the mid band - the follow camera mostly shows the texture's middle.
  var img = Image.create(256, 256, false, Image.FORMAT_RGBA8)
  for y in 256:
    var t = y / 255.0
    var c
    if t < 0.60: c = Color(0.075, 0.115, 0.20).lerp(Color(0.16, 0.235, 0.345), pow(t / 0.60, 1.5))
    elif t < 0.645: c = Color(0.30, 0.40, 0.52)  # horizon haze line
    else: c = Color(0.085, 0.14, 0.215).lerp(Color(0.045, 0.075, 0.13), (t - 0.645) / 0.355)  # sea
    img.fill_rect(Rect2i(0, y, 256, 1), c)
  # stars
  for i in 80:
    var sx = randi_range(0, 255); var sy = randi_range(0, 148)
    img.set_pixel(sx, sy, Color(1, 1, 1, randf_range(0.35, 0.85)))
    if i % 5 == 0: img.set_pixel((sx + 1) % 256, sy, Color(1, 1, 1, 0.4))
  # moon + halo, centered in the visible band
  var mx = 150.0; var my = 118.0
  for dy in range(-50, 51):
    for dx in range(-50, 51):
      var d = sqrt(dx * dx + dy * dy)
      var px2 = int(mx + dx); var py2 = int(my + dy)
      if px2 < 0 or px2 > 255 or py2 < 0 or py2 > 162: continue
      if d <= 26: img.set_pixel(px2, py2, Color(0.94, 0.96, 1.0, 1.0))
      elif d <= 50:
        var cur = img.get_pixel(px2, py2)
        img.set_pixel(px2, py2, cur.lerp(Color(0.72, 0.81, 0.94, 1.0), 0.55 * (1.0 - (d - 26.0) / 24.0)))
  # moon reflection shimmer on the sea
  for i in 110:
    var ry = randi_range(168, 252)
    var spread = 7.0 + (ry - 168) * 0.24
    var rx = int(mx + randf_range(-spread, spread))
    var rw = randi_range(2, 9)
    img.fill_rect(Rect2i(clamp(rx, 0, 248), ry, rw, 1), Color(0.66, 0.79, 0.92, randf_range(0.2, 0.55)))
  # the distant ship: a small warm light low on the sea with a faint reflection -
  # the foghorn you hear out there has a source when you look
  var shx = 66; var shy = 176
  img.fill_rect(Rect2i(shx, shy, 3, 2), Color(1.0, 0.74, 0.45, 0.9))
  img.fill_rect(Rect2i(shx + 1, shy - 1, 1, 1), Color(1.0, 0.8, 0.55, 0.7))
  for i in 4:
    img.fill_rect(Rect2i(shx + (i % 2), shy + 3 + i * 2, 1, 1), Color(0.9, 0.64, 0.4, 0.28 - i * 0.05))
  return ImageTexture.create_from_image(img)

func tex_rain_streaks(lvl = 1):
  # storm identity in the rain itself: higher storms throw more, longer, harder-slanted streaks
  var img = Image.create(128, 128, false, Image.FORMAT_RGBA8)
  img.fill(Color(0,0,0,0))
  var n = 14 + 8 * lvl
  var slant = 0.15 + 0.12 * (lvl - 1)
  var a0 = 0.38 + 0.05 * lvl
  for i in n:
    var x = randf() * 128; var y = randf() * 128
    for k in 12 + 2 * lvl:
      img.set_pixel(int(x + k*slant) % 128, (int(y) + k) % 128, Color(0.62, 0.72, 0.83, a0 - k*0.025))
  return ImageTexture.create_from_image(img)

func tex_beam():
  var img = Image.create(64, 256, false, Image.FORMAT_RGBA8)
  for y in 256:
    for x in 64:
      var across = 1.0 - abs(x - 32) / 32.0
      var along = 1.0 - y / 255.0
      var a = pow(across, 1.6) * (0.25 + 0.75 * along) * 0.85
      img.set_pixel(x, y, Color(1, 1, 1, a))
  return ImageTexture.create_from_image(img)

func mat_lam(color, tex = null):
  var m = StandardMaterial3D.new()
  m.albedo_color = color
  if tex: m.albedo_texture = tex
  m.roughness = 0.9
  return m
func mat_glow(color, energy = 1.0, alpha = 1.0, additive = false):
  var m = StandardMaterial3D.new()
  m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
  m.albedo_color = Color(color.r, color.g, color.b, alpha)
  m.emission_enabled = true
  m.emission = color
  m.emission_energy_multiplier = energy
  if alpha < 1.0 or additive:
    m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
  if additive:
    m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
  m.disable_fog = false
  return m

func box(sz, mat):
  var b = BoxMesh.new(); b.size = sz
  var mi = MeshInstance3D.new(); mi.mesh = b
  if mat: mi.material_override = mat
  return mi

# ---------- tower ----------
var tower = {}
var tower_root = null
func build_tower(root):
  var brick = tex_brick()
  var floor_t = tex_floor()
  var sky = tex_skywin()
  var vista = tex_vista()
  var rain_t = tex_rain_streaks()
  tower.glow_tex = tex_glow()

  var wall_m = CylinderMesh.new()
  wall_m.top_radius = WALL_R; wall_m.bottom_radius = WALL_R; wall_m.height = 26
  wall_m.radial_segments = 56; wall_m.flip_faces = true
  var wall = MeshInstance3D.new(); wall.mesh = wall_m
  var wallmat = mat_lam(Color.WHITE, brick)
  wallmat.uv1_scale = Vector3(14, 6, 1)
  wall.material_override = wallmat
  wall.position.y = 12
  root.add_child(wall)

  var base = MeshInstance3D.new()
  var disc = CylinderMesh.new(); disc.top_radius = WALL_R; disc.bottom_radius = WALL_R; disc.height = 0.1
  base.mesh = disc
  var bmat = mat_lam(Color.WHITE, floor_t); bmat.uv1_scale = Vector3(2,2,1)
  base.material_override = bmat
  base.position.y = -0.05
  root.add_child(base)

  # door
  var door = Node3D.new()
  var dframe = mat_lam(Color(0.165,0.176,0.22))
  var wood = mat_lam(Color(0.29,0.22,0.15))
  var dl = box(Vector3(0.28,3.2,0.5), dframe); dl.position.x = -1.05; door.add_child(dl)
  var dr = box(Vector3(0.28,3.2,0.5), dframe); dr.position.x = 1.05; door.add_child(dr)
  var dt2 = box(Vector3(2.4,0.3,0.5), dframe); dt2.position.y = 1.65; door.add_child(dt2)
  var hinge = Node3D.new(); hinge.position = Vector3(-0.9, 0.05, 0.18); hinge.rotation.y = 0.5; door.add_child(hinge)
  var panel = box(Vector3(1.8,3.1,0.12), wood); panel.position = Vector3(0.9, 0, 0); hinge.add_child(panel)
  tower.door_panel = hinge
  place_radial(door, 0, 6.75, 1.6)
  root.add_child(door)

  # steps via MultiMesh
  var steps = []
  var stepD = 0.107
  for s in SURF:
    if s.a1 > 100: continue
    var th = s.a0
    while th < s.a1 - 0.02:
      var mid = th + stepD / 2.0
      if not (s.gap and mid > GAP[0] - 0.05 and mid < GAP[1] + 0.05):
        steps.append([mid, surf_y(s, mid)])
      th += stepD
  var mm = MultiMesh.new()
  mm.transform_format = MultiMesh.TRANSFORM_3D
  mm.use_colors = true
  var stepmesh = BoxMesh.new(); stepmesh.size = Vector3(1.45, 0.16, 2.35)
  mm.mesh = stepmesh
  mm.instance_count = steps.size()
  var i = 0
  for st in steps:
    var b = Basis(Vector3.UP, -st[0] - PI/2.0)
    mm.set_instance_transform(i, Transform3D(b, Vector3(R_SHELL * cos(st[0]), st[1] - 0.08, R_SHELL * sin(st[0]))))
    var L = 0.42 + randf_range(-0.04, 0.04)
    mm.set_instance_color(i, Color(L * 1.04, L * 1.0, L * 0.98))
    i += 1
  var mmi = MultiMeshInstance3D.new(); mmi.multimesh = mm
  var smat = mat_lam(Color.WHITE); smat.vertex_color_use_as_albedo = true
  mmi.material_override = smat
  root.add_child(mmi)
  # broken stubs + debris
  var stubmat = mat_lam(Color(0.50,0.49,0.55))
  for pair in [[GAP[0]-0.06, 0.5],[GAP[1]+0.06, -0.5]]:
    var yv = floor_at(pair[0] + (0.2 if pair[1] < 0 else -0.2), 99.0)
    var stub = box(Vector3(0.55,0.14,1.4), stubmat)
    stub.position = Vector3(R_SHELL*cos(pair[0]), yv - 0.1, R_SHELL*sin(pair[0]))
    stub.rotation = Vector3(0, -pair[0]-PI/2.0, pair[1])
    root.add_child(stub)
  for k in 4:
    var th2 = randf_range(9.6, 10.8); var rr = randf_range(3.5, 6.2)
    var d = box(Vector3(randf_range(0.4,0.9), 0.14, randf_range(0.5,1.2)), stubmat)
    d.position = Vector3(rr*cos(th2), 0.07, rr*sin(th2)); d.rotation.y = randf()*TAU2
    root.add_child(d)
  # railings
  var railmat = mat_lam(Color(0.20,0.21,0.26))
  for s in SURF:
    if s.a1 > 100: continue
    var spans = [[s.a0, s.a1]]
    if s.gap: spans = [[s.a0, GAP[0]-0.05],[GAP[1]+0.05, s.a1]]
    for sp in spans:
      var prev = null
      var th3 = sp[0]
      while th3 <= sp[1] + 0.01:
        var p = Vector3(4.62*cos(th3), surf_y(s, th3) + 1.0, 4.62*sin(th3))
        if prev != null:
          root.add_child(cyl_between(prev, p, 0.045, railmat))
        if int(th3 * 100) % 32 < int((sp[1]-sp[0]) * 100 / 14.0):
          var post = CylinderMesh.new(); post.top_radius = 0.035; post.bottom_radius = 0.045; post.height = 1.0; post.radial_segments = 6
          var pi2 = MeshInstance3D.new(); pi2.mesh = post; pi2.material_override = railmat
          pi2.position = Vector3(4.62*cos(th3), surf_y(s, th3) + 0.5, 4.62*sin(th3))
          root.add_child(pi2)
        prev = p
        th3 += (sp[1]-sp[0]) / 14.0
  # windows
  tower.win_rain = []
  tower.win_pos = []
  for th4 in [1.6, 6.0, 10.9, 15.0]:
    var y4 = floor_at(th4, 99.0) + 2.7
    tower.win_pos.append([th4, y4])
    var wf = 1.9 if abs(th4 - 6.0) < 0.01 else 1.0
    var g = Node3D.new()
    var fr = mat_lam(Color(0.13,0.145,0.18))
    var mk = func(sz, x2, y2):
      var m = box(sz, fr); m.position = Vector3(x2, y2, 0); g.add_child(m)
    mk.call(Vector3(0.22,2.9,0.34), -0.95 * wf, 0)
    mk.call(Vector3(0.22,2.9,0.34), 0.95 * wf, 0)
    mk.call(Vector3(2.1 * wf,0.22,0.34), 0, 1.5)
    mk.call(Vector3(2.3 * wf,0.26,0.34), 0, -1.42)
    var skyq = MeshInstance3D.new()
    var pm = PlaneMesh.new(); pm.size = Vector2(1.75 * wf, 3.1); pm.orientation = PlaneMesh.FACE_Z  # c123: PlaneMesh defaults to FACE_Y (flat) - face the room
    skyq.mesh = pm
    var skym = StandardMaterial3D.new()
    skym.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    skym.albedo_texture = vista if wf > 1.0 else sky
    skyq.material_override = skym
    if not tower.has("sky_mats"): tower.sky_mats = []
    tower.sky_mats.append(skym)
    var fq = MeshInstance3D.new()
    var fpm = PlaneMesh.new(); fpm.size = Vector2(1.75 * wf, 3.1); fpm.orientation = PlaneMesh.FACE_Z  # c123
    fq.mesh = fpm
    var fmt = StandardMaterial3D.new()
    fmt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    fmt.cull_mode = BaseMaterial3D.CULL_DISABLED
    fmt.albedo_color = Color(0.82, 0.88, 1.0, 0.0)
    fmt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    fmt.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
    fq.material_override = fmt
    fq.position.z = 0.14
    g.add_child(fq)
    if not tower.has("win_flash"): tower.win_flash = []
    tower.win_flash.append(fmt)
    skyq.position.z = 0.06
    g.add_child(skyq)
    var rainq = MeshInstance3D.new()
    var pm2 = PlaneMesh.new(); pm2.size = Vector2(1.75 * wf, 3.1); pm2.orientation = PlaneMesh.FACE_Z  # c123
    rainq.mesh = pm2
    var rainm = StandardMaterial3D.new()
    rainm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    rainm.albedo_texture = rain_t
    if not tower.has("rain_mats"): tower.rain_mats = []
    tower.rain_mats.append(rainm)
    rainm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    rainm.uv1_scale = Vector3(1, 3, 1)
    rainq.material_override = rainm
    rainq.position.z = 0.10
    g.add_child(rainq)
    tower.win_rain.append(rainm)
    # run-off: rain streaks the wall below the sill
    if not tower.has("win_drips"): tower.win_drips = []
    var dq = MeshInstance3D.new()
    var dpm = PlaneMesh.new(); dpm.size = Vector2(1.5 * wf, 2.3); dpm.orientation = PlaneMesh.FACE_Z  # c124
    dq.mesh = dpm
    var dmt = StandardMaterial3D.new()
    dmt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    dmt.albedo_texture = rain_t
    if not tower.has("rain_mats"): tower.rain_mats = []
    tower.rain_mats.append(dmt)
    dmt.albedo_color = Color(0.75, 0.82, 0.95, 0.12)
    dmt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    dmt.uv1_scale = Vector3(1, 2, 1)
    dq.material_override = dmt
    dq.position = Vector3(0, -2.6, 0.16)
    g.add_child(dq)
    tower.win_drips.append({m=dmt, th=th4, y=y4 - 2.6})
    # the world outside is alive: village hearth-lights twinkle low, and out on
    # the water a distant ship light answers the foghorn with a slow blink
    if not tower.has("win_lights"): tower.win_lights = []
    var vl = [[-0.42 * wf, -0.9, Color(1.0, 0.72, 0.42), 0], [0.31 * wf, -1.05, Color(1.0, 0.78, 0.5), 1]]
    for v in vl:
      var vq = MeshInstance3D.new()
      var vpm = PlaneMesh.new(); vpm.size = Vector2(0.30, 0.30); vpm.orientation = PlaneMesh.FACE_Z  # c124
      vq.mesh = vpm
      var vmt = StandardMaterial3D.new()
      vmt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
      vmt.albedo_texture = tower.glow_tex
      vmt.albedo_color = Color(v[2].r, v[2].g, v[2].b, 0.75)
      vmt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
      vmt.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
      vq.material_override = vmt
      vq.position = Vector3(v[0], v[1], 0.12)
      g.add_child(vq)
      tower.win_lights.append({m=vmt, ph=v[0] * 7.7, kind="village"})
    if wf > 1.0:
      var sq = MeshInstance3D.new()
      var spm2 = PlaneMesh.new(); spm2.size = Vector2(0.34, 0.34); spm2.orientation = PlaneMesh.FACE_Z  # c124
      sq.mesh = spm2
      var smt = StandardMaterial3D.new()
      smt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
      smt.albedo_texture = tower.glow_tex
      smt.albedo_color = Color(0.85, 0.92, 1.0, 0.6)
      smt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
      smt.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
      sq.material_override = smt
      sq.position = Vector3(0.55, -0.62, 0.12)
      g.add_child(sq)
      tower.win_lights.append({m=smt, ph=0.0, kind="ship"})
    if wf > 1.0:
      var spill = MeshInstance3D.new()
      var spm = PlaneMesh.new(); spm.size = Vector2(3.6, 4.4); spm.orientation = PlaneMesh.FACE_Z  # c124
      spill.mesh = spm
      var spmt = StandardMaterial3D.new()
      spmt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
      spmt.albedo_texture = tower.glow_tex
      spmt.albedo_color = Color(0.62, 0.74, 0.88, 0.26)  # c128: pool, don't wash - 0.4 blew the lamp-lit floor to white up close
      spmt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
      spmt.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
      spill.material_override = spmt
      spill.rotation.x = -PI / 2.0
      spill.rotation.z = 0.22
      spill.position = Vector3(0.2, -2.62, 2.0)
      g.add_child(spill)
      tower.spill_mat = spmt
      # a slanted shaft of moonlight from the window head down to the stair
      var beam = MeshInstance3D.new()
      var bm2 = PlaneMesh.new(); bm2.size = Vector2(3.0, 3.9); bm2.orientation = PlaneMesh.FACE_Z  # c124
      beam.mesh = bm2
      var bmt = StandardMaterial3D.new()
      bmt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
      bmt.cull_mode = BaseMaterial3D.CULL_DISABLED
      bmt.albedo_texture = tower.glow_tex
      bmt.albedo_color = Color(0.62, 0.74, 0.88, 0.35)
      bmt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
      bmt.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
      beam.material_override = bmt
      beam.rotation.x = -1.12
      beam.rotation.z = 0.18
      beam.position = Vector3(0.1, -0.7, 1.3)
      g.add_child(beam)
      tower.beam_mat = bmt
    place_radial(g, th4, 6.97, y4)
    if wf > 1.0:
      g.rotation.y += 0.38  # bay the gallery window toward the climbing approach
      tower.vista_node = skyq
    root.add_child(g)

  # the balcony door: the tower opens to the storm at the second landing -
  # a full-height doorway framing the moonlit sea, a rail to lean on, rain off the head
  var bd = Node3D.new()
  var bfr = mat_lam(Color(0.13,0.145,0.18))
  var bmk = func(sz, x2, y2, z2):
    var m = box(sz, bfr); m.position = Vector3(x2, y2, z2); bd.add_child(m)
  bmk.call(Vector3(0.24,4.2,0.4), -0.85, 2.1, 0.0)
  bmk.call(Vector3(0.24,4.2,0.4), 0.85, 2.1, 0.0)
  bmk.call(Vector3(1.95,0.24,0.4), 0, 4.25, 0.0)
  bmk.call(Vector3(2.1,0.14,0.55), 0, 0.07, 0.05)
  var bq = MeshInstance3D.new()
  var bpm = PlaneMesh.new(); bpm.size = Vector2(1.6, 3.6); bpm.orientation = PlaneMesh.FACE_Z; bq.mesh = bpm  # c125
  var bqm = StandardMaterial3D.new()
  bqm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
  bqm.albedo_texture = vista
  # the reveal must READ from the stair: the vista lifts toward its own light
  bqm.emission_enabled = true
  bqm.emission_texture = vista
  bqm.emission_energy_multiplier = 0.55
  bq.material_override = bqm
  if not tower.has("sky_mats"): tower.sky_mats = []
  tower.sky_mats.append(bqm)  # c131: the balcony vista was invisible to storm identity
  bq.position = Vector3(0, 2.3, 0.08)
  bd.add_child(bq)
  var brq = MeshInstance3D.new()
  var brpm = PlaneMesh.new(); brpm.size = Vector2(1.6, 3.6); brpm.orientation = PlaneMesh.FACE_Z; brq.mesh = brpm  # c125
  var brm = StandardMaterial3D.new()
  brm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
  brm.albedo_texture = rain_t
  if not tower.has("rain_mats"): tower.rain_mats = []
  tower.rain_mats.append(brm)
  brm.albedo_color = Color(1,1,1,0.5)
  brm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
  brm.uv1_scale = Vector3(1, 3, 1)
  brq.material_override = brm
  brq.position = Vector3(0, 2.3, 0.14)
  bd.add_child(brq)
  tower.win_rain.append(brm)
  # Juliet rail across the opening, a breath proud of the reveal
  var brail = mat_lam(Color(0.20,0.21,0.26))
  var bar2 = box(Vector3(1.6,0.055,0.055), brail); bar2.position = Vector3(0, 1.12, 0.3); bd.add_child(bar2)
  for px in [-0.72, 0.0, 0.72]:
    var bp = box(Vector3(0.05,1.12,0.05), brail); bp.position = Vector3(px, 0.56, 0.3); bd.add_child(bp)
  # moon-spill pooled on the landing at the threshold
  var bs = MeshInstance3D.new()
  var bspm = PlaneMesh.new(); bspm.size = Vector2(2.6, 2.2); bspm.orientation = PlaneMesh.FACE_Z; bs.mesh = bspm  # c125
  var bsm = StandardMaterial3D.new()
  bsm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
  bsm.albedo_texture = tower.glow_tex
  bsm.albedo_color = Color(0.62, 0.74, 0.88, 0.42)
  bsm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
  bsm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
  bs.material_override = bsm
  bs.rotation.x = -PI / 2.0
  bs.position = Vector3(0, 0.1, 1.0)
  bd.add_child(bs)
  place_radial(bd, 7.6, 6.97, 7.62)
  bd.rotation.y += 0.34  # bay the doorway toward the climbing approach
  root.add_child(bd)

func build_lamp_room(root):
  var lr = Node3D.new()
  lr.position.y = 19.0
  root.add_child(lr)
  tower.lamp_room = lr
  var floor_t = tex_floor()
  var lfm = mat_lam(Color.WHITE, floor_t); lfm.uv1_scale = Vector3(3,3,1)
  var lf = MeshInstance3D.new()
  var dc = CylinderMesh.new(); dc.top_radius = 6.95; dc.bottom_radius = 6.95; dc.height = 0.12
  lf.mesh = dc; lf.material_override = lfm; lf.position.y = -0.06
  lr.add_child(lf)
  var drumm = StandardMaterial3D.new()
  drumm.albedo_color = Color(0.62, 0.76, 0.85, 0.16)
  drumm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
  drumm.cull_mode = BaseMaterial3D.CULL_DISABLED
  var drum = MeshInstance3D.new()
  var dm = CylinderMesh.new(); dm.top_radius = 5.3; dm.bottom_radius = 5.3; dm.height = 2.2; dm.radial_segments = 24
  drum.mesh = dm; drum.material_override = drumm; drum.position.y = 1.6
  lr.add_child(drum)
  var mull = mat_lam(Color(0.23,0.20,0.13))
  for k in 12:
    var a = k / 12.0 * TAU2
    var m = box(Vector3(0.09,2.2,0.09), mull)
    m.position = Vector3(5.3*cos(a), 1.6, 5.3*sin(a))
    lr.add_child(m)
  var roof = MeshInstance3D.new()
  var cm = CylinderMesh.new(); cm.top_radius = 0.1; cm.bottom_radius = 5.6; cm.height = 1.8; cm.radial_segments = 24
  roof.mesh = cm; roof.material_override = mat_lam(Color(0.17,0.185,0.227)); roof.position.y = 3.6
  lr.add_child(roof)
  var ped = MeshInstance3D.new()
  var pm = CylinderMesh.new(); pm.top_radius = 0.85; pm.bottom_radius = 1.05; pm.height = 1.05
  ped.mesh = pm; ped.material_override = mat_lam(Color(0.21,0.22,0.27)); ped.position.y = 0.52
  lr.add_child(ped)
  var bronze = mat_lam(Color(0.54,0.42,0.18))
  for ry in [1.35, 2.85]:
    var ring = MeshInstance3D.new()
    var tm = TorusMesh.new(); tm.inner_radius = 1.22; tm.outer_radius = 1.30
    ring.mesh = tm; ring.material_override = bronze
    ring.rotation.x = PI/2.0; ring.position.y = ry
    lr.add_child(ring)
  for k in 12:
    var a2 = k / 12.0 * TAU2
    var bar = box(Vector3(0.06,1.5,0.06), bronze)
    bar.position = Vector3(1.28*cos(a2), 2.1, 1.28*sin(a2))
    lr.add_child(bar)
  # lens panes (flat facets), 5 missing
  tower.lens_panes = []
  var lensmat = StandardMaterial3D.new()
  lensmat.albedo_color = Color(0.97, 0.93, 0.82, 0.55)
  lensmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
  lensmat.cull_mode = BaseMaterial3D.CULL_DISABLED
  for k in 12:
    var a3 = k / 12.0 * TAU2
    var p = box(Vector3(0.60, 1.42, 0.045), lensmat.duplicate())
    p.position = Vector3(1.24*cos(a3 + TAU2/24.0), 2.1, 1.24*sin(a3 + TAU2/24.0))
    p.rotation.y = -a3 - TAU2/24.0 - PI/2.0
    if k in MISSING:
      p.visible = false
      var fh = PANE_COLORS[MISSING.find(k) % PANE_COLORS.size()]
      p.material_override.albedo_color = Color(fh.r, fh.g, fh.b, 0.6)
    lr.add_child(p)
    tower.lens_panes.append(p)
  var core = MeshInstance3D.new()
  var sm = SphereMesh.new(); sm.radius = 0.34; sm.height = 0.68
  core.mesh = sm; core.material_override = mat_glow(Color(0.08,0.086,0.11), 1.0)
  core.position.y = 2.1
  lr.add_child(core)
  tower.core = core
  var glow = Sprite3D.new()
  glow.texture = tower.glow_tex
  glow.modulate = Color(1.0, 0.85, 0.63, 0.0)
  glow.scale = Vector3(5,5,1)
  glow.position.y = 2.1
  lr.add_child(glow)
  tower.core_glow = glow
  var lamp = OmniLight3D.new()
  lamp.light_color = Color(1.0, 0.75, 0.42)
  lamp.light_energy = 0.0
  lamp.omni_range = 30.0
  lamp.omni_attenuation = 1.4
  lamp.position.y = 2.2
  lr.add_child(lamp)
  tower.lamp_light = lamp
  # rotating beams
  var bg = Node3D.new()
  bg.position.y = 2.1
  bg.visible = false
  lr.add_child(bg)
  var bm = StandardMaterial3D.new()
  bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
  bm.albedo_color = Color(1.0, 0.94, 0.78, 0.0)
  bm.emission_enabled = true
  bm.emission = Color(1.0, 0.94, 0.78)
  bm.emission_energy_multiplier = 0.8
  bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
  bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
  bm.cull_mode = BaseMaterial3D.CULL_DISABLED
  bm.disable_fog = true
  bm.albedo_texture = tex_beam()
  bm.emission_texture = bm.albedo_texture
  for d in [1, -1]:
    var cone = MeshInstance3D.new()
    var cc = CylinderMesh.new(); cc.top_radius = 0.35; cc.bottom_radius = 2.6; cc.height = 16; cc.radial_segments = 14
    cone.mesh = cc; cone.material_override = bm
    cone.rotation.z = d * PI/2.0
    cone.position.x = d * 8.0
    bg.add_child(cone)
  tower.beam_group = bg
  tower.beam_mat = bm
  # the storm waits outside the glass: a night-sky band above the lamp-room floor,
  # tinted by the same storm identity as every other sky in the tower
  var lskym = StandardMaterial3D.new()
  lskym.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
  lskym.albedo_texture = tex_lampsky()
  lskym.uv1_scale = Vector3(6, 1, 1)
  var lsky = MeshInstance3D.new()
  var lsm = CylinderMesh.new(); lsm.top_radius = 6.94; lsm.bottom_radius = 6.94; lsm.height = 6.0; lsm.radial_segments = 40; lsm.flip_faces = true
  lsky.mesh = lsm; lsky.material_override = lskym; lsky.position.y = 3.0
  lr.add_child(lsky)
  if not tower.has("sky_mats"): tower.sky_mats = []
  tower.sky_mats.append(lskym)
  # and the rain reaches the lamp glass itself
  var lstreakm = StandardMaterial3D.new()
  lstreakm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
  lstreakm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
  lstreakm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
  lstreakm.cull_mode = BaseMaterial3D.CULL_DISABLED
  lstreakm.albedo_color = Color(1, 1, 1, 0.10)
  lstreakm.albedo_texture = tex_rain_streaks()
  if not tower.has("rain_mats"): tower.rain_mats = []
  tower.rain_mats.append(lstreakm)
  lstreakm.uv1_scale = Vector3(12, 1, 1)
  var lstreak = MeshInstance3D.new()
  var lstm = CylinderMesh.new(); lstm.top_radius = 5.34; lstm.bottom_radius = 5.34; lstm.height = 2.2; lstm.radial_segments = 24
  lstreak.mesh = lstm; lstreak.material_override = lstreakm; lstreak.position.y = 1.6
  lr.add_child(lstreak)

func build_shards(root):
  tower.shards = []
  var shardmat = mat_glow(Color(1.0, 0.96, 0.85), 1.2)
  var pi = 0
  for p in panes:
    var hue = PANE_COLORS[pi % PANE_COLORS.size()]
    var g = Node3D.new()
    var pr = MeshInstance3D.new()
    var pm = PrismMesh.new(); pm.size = Vector3(0.5, 0.85, 0.5)
    pr.mesh = pm; pr.material_override = mat_glow(hue, 1.2)
    g.add_child(pr)
    var gl = Sprite3D.new()
    gl.texture = tower.glow_tex
    gl.modulate = Color(hue.r, hue.g, hue.b, 0.85)
    pi += 1
    gl.scale = Vector3(1.7, 1.7, 1)
    g.add_child(gl)
    g.position = Vector3(R_SHELL*cos(p.th), p.y, R_SHELL*sin(p.th))
    root.add_child(g)
    p.node = g
    tower.shards.append(g)

func build_drops(root):
  tower.drops = []
  var amberglow = Color(1.0, 0.72, 0.35)
  for d in drops:
    var g = Node3D.new()
    var b = MeshInstance3D.new()
    var sm = SphereMesh.new(); sm.radius = 0.11; sm.height = 0.22; sm.radial_segments = 8; sm.rings = 6
    b.mesh = sm; b.material_override = mat_glow(amberglow, 1.5)
    g.add_child(b)
    var gl = Sprite3D.new()
    gl.texture = tower.glow_tex
    gl.modulate = Color(amberglow.r, amberglow.g, amberglow.b, 0.7)
    gl.scale = Vector3(0.9, 0.9, 1)
    g.add_child(gl)
    g.position = Vector3(R_SHELL*cos(d.th), d.y, R_SHELL*sin(d.th))
    root.add_child(g)
    d.node = g
    tower.drops.append(g)

func build_sconces(root):
  # unlit wall sconces - the keeper's lantern warms each one as he passes
  tower.sconces = []
  var darkm2 = mat_lam(Color(0.118, 0.125, 0.161))
  for th in [2.5, 5.0, 8.5, 11.5, 14.5, 17.5]:
    var y = floor_at(th, 99.0) + 1.55
    var g = Node3D.new()
    var cup = box(Vector3(0.12, 0.16, 0.12), darkm2); g.add_child(cup)
    var gl = Sprite3D.new()
    gl.texture = tower.glow_tex
    gl.modulate = Color(1.0, 0.72, 0.42, 0.06)
    gl.scale = Vector3(0.8, 0.8, 1)
    g.add_child(gl)
    g.position = Vector3(6.72 * cos(th), y, 6.72 * sin(th))
    root.add_child(g)
    tower.sconces.append({th=th, y=y, glow=gl})

# ---------- keeper ----------
func build_keeper(root):
  var g = Node3D.new()
  var coatm = mat_lam(Color(0.169,0.180,0.227))
  var darkm = mat_lam(Color(0.118,0.125,0.161))
  var coat = MeshInstance3D.new()
  var c1 = CylinderMesh.new(); c1.top_radius = 0.26; c1.bottom_radius = 0.42; c1.height = 0.95; c1.radial_segments = 10
  coat.mesh = c1; coat.material_override = coatm; coat.position.y = 0.85
  g.add_child(coat)
  var chest = MeshInstance3D.new()
  var s2 = SphereMesh.new(); s2.radius = 0.27; s2.height = 0.44
  chest.mesh = s2; chest.material_override = coatm; chest.position.y = 1.32
  g.add_child(chest)
  var head = MeshInstance3D.new()
  var s3 = SphereMesh.new(); s3.radius = 0.19; s3.height = 0.38
  head.mesh = s3; head.material_override = mat_lam(Color(0.54,0.435,0.34)); head.position.y = 1.62
  g.add_child(head)
  var cap = MeshInstance3D.new()
  var c4 = CylinderMesh.new(); c4.top_radius = 0.20; c4.bottom_radius = 0.21; c4.height = 0.14
  cap.mesh = c4; cap.material_override = darkm; cap.position.y = 1.76
  g.add_child(cap)
  var brim = MeshInstance3D.new()
  var c5 = CylinderMesh.new(); c5.top_radius = 0.26; c5.bottom_radius = 0.26; c5.height = 0.03
  brim.mesh = c5; brim.material_override = darkm; brim.position = Vector3(0, 1.70, 0.08)
  g.add_child(brim)
  var legs = []
  for sd in [-1, 1]:
    var legpiv = Node3D.new(); legpiv.position = Vector3(sd*0.13, 0.52, 0)
    var leg = box(Vector3(0.13,0.5,0.16), darkm); leg.position.y = -0.25
    legpiv.add_child(leg); g.add_child(legpiv); legs.append(legpiv)
  var armL = Node3D.new(); armL.position = Vector3(-0.30, 1.35, 0)
  var alm = box(Vector3(0.10,0.5,0.12), coatm); alm.position.y = -0.22; armL.add_child(alm)
  g.add_child(armL)
  var armR = Node3D.new(); armR.position = Vector3(0.30, 1.35, 0); armR.rotation.x = -0.5
  var arm = box(Vector3(0.10,0.5,0.12), coatm); arm.position.y = -0.22; armR.add_child(arm)
  g.add_child(armR)
  var pole = MeshInstance3D.new()
  var pm2 = CylinderMesh.new(); pm2.top_radius = 0.02; pm2.bottom_radius = 0.02; pm2.height = 0.7
  pole.mesh = pm2; pole.material_override = darkm
  pole.position = Vector3(0.36, 1.05, 0.28); pole.rotation.x = 0.5
  g.add_child(pole)
  var lampg = Node3D.new(); lampg.position = Vector3(0.36, 0.72, 0.55)
  var cage = box(Vector3(0.16,0.22,0.16), darkm); lampg.add_child(cage)
  var flame = box(Vector3(0.09,0.13,0.09), mat_glow(Color(1.0,0.85,0.63), 1.4)); lampg.add_child(flame)
  var ltop = MeshInstance3D.new()
  var cm2 = CylinderMesh.new(); cm2.top_radius = 0.02; cm2.bottom_radius = 0.11; cm2.height = 0.09; cm2.radial_segments = 4
  ltop.mesh = cm2; ltop.material_override = darkm; ltop.position.y = 0.16
  lampg.add_child(ltop)
  var lglow = Sprite3D.new(); lglow.texture = tower.glow_tex
  lglow.modulate = Color(1.0, 0.79, 0.54, 0.9); lglow.scale = Vector3(1.1,1.1,1)
  lampg.add_child(lglow)
  g.add_child(lampg)
  root.add_child(g)
  return {g=g, legs=legs, armL=armL, lamp=lampg, lglow=lglow, flame=flame, head=head, cap=cap, brim=brim}

# ---------- HUD ----------
var ui = {}
func cream(): return Color(0.957, 0.918, 0.847)
func ink(): return Color(0.141, 0.122, 0.102)
func chip_style():
  var s = StyleBoxFlat.new()
  s.bg_color = Color(0.957, 0.918, 0.847, 0.92)
  s.corner_radius_top_left = 10; s.corner_radius_top_right = 10
  s.corner_radius_bottom_left = 10; s.corner_radius_bottom_right = 10
  s.content_margin_left = 12; s.content_margin_right = 12
  s.content_margin_top = 8; s.content_margin_bottom = 8
  return s
func card_style():
  var s = chip_style()
  s.bg_color = cream()
  s.corner_radius_top_left = 18; s.corner_radius_top_right = 18
  s.corner_radius_bottom_left = 18; s.corner_radius_bottom_right = 18
  s.content_margin_left = 26; s.content_margin_right = 26
  s.content_margin_top = 24; s.content_margin_bottom = 22
  s.shadow_color = Color(0,0,0,0.5); s.shadow_size = 24
  return s
func mk_card_shell(dim_alpha = 0.35):
  var center = CenterContainer.new()
  center.set_anchors_preset(Control.PRESET_FULL_RECT)
  var dim = ColorRect.new()
  dim.color = Color(0.02, 0.027, 0.043, dim_alpha)
  dim.set_anchors_preset(Control.PRESET_FULL_RECT)
  center.add_child(dim)
  var pc = PanelContainer.new()
  pc.add_theme_stylebox_override("panel", card_style())
  pc.custom_minimum_size = Vector2(340, 0)
  var vb = VBoxContainer.new()
  vb.add_theme_constant_override("separation", 10)
  vb.alignment = BoxContainer.ALIGNMENT_CENTER
  return [center, pc, vb]
func card_shell_finish(sh):
  sh[1].add_child(sh[2])
  sh[0].add_child(sh[1])
  return sh[0]
func mk_label(txt, size, col, spacing = 0):
  var l = Label.new()
  l.text = txt
  l.add_theme_font_size_override("font_size", size)
  l.add_theme_color_override("font_color", col)
  if spacing > 0: l.add_theme_constant_override("font_spacing" if false else "outline_size", 0)
  l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  return l
func mk_button(txt):
  var b = Button.new()
  b.text = txt
  var st = StyleBoxFlat.new()
  st.bg_color = ink()
  st.corner_radius_top_left = 12; st.corner_radius_top_right = 12
  st.corner_radius_bottom_left = 12; st.corner_radius_bottom_right = 12
  st.content_margin_left = 28; st.content_margin_right = 28
  st.content_margin_top = 12; st.content_margin_bottom = 12
  b.add_theme_stylebox_override("normal", st)
  b.add_theme_stylebox_override("hover", st)
  b.add_theme_stylebox_override("pressed", st)
  b.add_theme_color_override("font_color", cream())
  b.add_theme_font_size_override("font_size", 14)
  b.custom_minimum_size = Vector2(220, 44)
  return b
func mk_card(title, sub, body, btn):
  var sh = mk_card_shell()
  var vb = sh[2]
  var glyph = Control.new(); glyph.custom_minimum_size = Vector2(64,64)
  glyph.set_script(GlyphDraw)
  vb.add_child(glyph); glyph.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
  var h = mk_label(title, 27, ink()); vb.add_child(h)
  var su = mk_label(sub, 11, Color(0.29,0.26,0.22,0.75)); vb.add_child(su)
  var p = mk_label(body, 13, Color(0.29,0.26,0.22))
  p.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  p.custom_minimum_size = Vector2(280, 0)
  vb.add_child(p)
  vb.add_child(btn); btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
  return card_shell_finish(sh)


var MapDraw = GDScript.new()
var CrossDraw = GDScript.new()
func mk_map():
  MapDraw.source_code = "extends Control\nsignal picked(i)\nvar unlocked = 0\nvar sel = 0\nvar cols = []  # set from LAMP_COLS at build - one canonical source\nfunc lamp(i):\n\treturn Vector2(size.x * (0.19 + i * 0.31), size.y * 0.78 - 86.0 * clampf(size.x / 320.0, 1.0, 2.2))\nfunc _ready():\n\tmouse_filter = Control.MOUSE_FILTER_STOP\nfunc _draw():\n\tvar w = size.x\n\tvar h = size.y\n\tvar u = clampf(w / 320.0, 1.0, 2.2)\n\tvar hs = h * 0.78\n\tdraw_rect(Rect2(0, 0, w, h), Color(0.035, 0.05, 0.078))\n\tfor sp in [Vector2(28, 18), Vector2(66, 40), Vector2(120, 14), Vector2(180, 30), Vector2(232, 12), Vector2(92, 56), Vector2(268, 46)]:\n\t\tdraw_circle(Vector2(sp.x * u, sp.y * u), 1.5 * u, Color(0.7, 0.75, 0.85, 0.5))\n\tdraw_circle(Vector2(w - 46.0 * u, 30.0 * u), 15.0 * u, Color(0.85, 0.88, 0.95, 0.10))\n\tdraw_circle(Vector2(w - 46.0 * u, 30.0 * u), 9.0 * u, Color(0.85, 0.88, 0.95, 0.9))\n\tdraw_rect(Rect2(0, hs - 44.0 * u, w, h - hs + 44.0 * u), Color(0.05, 0.075, 0.11))\n\tfor gy in [hs - 34.0 * u, hs - 24.0 * u, hs - 14.0 * u, hs + 10.0, hs + 34.0]:\n\t\tdraw_line(Vector2(0, gy), Vector2(w, gy), Color(0.5, 0.62, 0.78, 0.12), 1.0)\n\tfor gi in 12:\n\t\tvar gy2 = 56.0 + gi * (hs - 100.0) / 12.0\n\t\tdraw_line(Vector2(w - 52.0 * u, gy2), Vector2(w - 40.0 * u, gy2), Color(0.85, 0.88, 0.95, 0.045), 1.0)\n\tdraw_line(Vector2(w - 56.0 * u, hs + 4.0), Vector2(w - 36.0 * u, hs + 4.0), Color(0.85, 0.88, 0.95, 0.22), 2.0)\n\tdraw_colored_polygon(PackedVector2Array([Vector2(0, hs - 40.0 * u), Vector2(34.0 * u, hs - 52.0 * u), Vector2(60.0 * u, hs - 58.0 * u), Vector2(96.0 * u, hs - 48.0 * u), Vector2(130.0 * u, hs - 55.0 * u), Vector2(155.0 * u, hs - 62.0 * u), Vector2(185.0 * u, hs - 50.0 * u), Vector2(220.0 * u, hs - 56.0 * u), Vector2(250.0 * u, hs - 60.0 * u), Vector2(286.0 * u, hs - 46.0 * u), Vector2(w, hs - 42.0 * u), Vector2(w, hs - 44.0 * u), Vector2(0, hs - 44.0 * u)]), Color(0.02, 0.03, 0.05))\n\tfor i in 3:\n\t\tvar lp = lamp(i)\n\t\tvar lit = i <= unlocked\n\t\tvar c = cols[i] if lit else Color(0.42, 0.44, 0.5)\n\t\tvar base = lp + Vector2(0, 40.0 * u)\n\t\tdraw_colored_polygon(PackedVector2Array([base + Vector2(-5.0 * u, 0), lp + Vector2(-3.0 * u, 6.0 * u), lp + Vector2(3.0 * u, 6.0 * u), base + Vector2(5.0 * u, 0)]), c.darkened(0.6))\n\t\tvar d = 5.0 * u\n\t\tdraw_colored_polygon(PackedVector2Array([lp + Vector2(0, -d), lp + Vector2(d, 0), lp + Vector2(0, d), lp + Vector2(-d, 0)]), c)\n\t\tif lit:\n\t\t\tdraw_circle(lp, 9.0 * u, Color(c.r, c.g, c.b, 0.15))\n\t\t\tdraw_colored_polygon(PackedVector2Array([lp + Vector2(4.0 * u, -2.0 * u), lp + Vector2(46.0 * u, -12.0 * u), lp + Vector2(46.0 * u, 4.0 * u), lp + Vector2(4.0 * u, 2.0 * u)]), Color(c.r, c.g, c.b, 0.10))\n\t\tif i == sel:\n\t\t\tdraw_arc(lp, 13.0 * u, 0.0, TAU, 24, Color(0.95, 0.92, 0.85, 0.9), 1.6 * u)\nfunc _gui_input(ev):\n\tvar pos = Vector2(-1, -1)\n\tif ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:\n\t\tpos = ev.position\n\tif ev is InputEventScreenTouch and ev.pressed:\n\t\tpos = ev.position\n\tif pos.x < 0.0:\n\t\treturn\n\tfor i in 3:\n\t\tif pos.distance_to(lamp(i)) < 26.0 * clampf(size.x / 320.0, 1.0, 2.2):\n\t\t\tif i <= unlocked:\n\t\t\t\tsel = i\n\t\t\t\tqueue_redraw()\n\t\t\tpicked.emit(i)"
  MapDraw.reload()
  var ov = Control.new()
  ov.set_anchors_preset(Control.PRESET_FULL_RECT)
  ov.visible = false
  var md = Control.new()
  md.set_anchors_preset(Control.PRESET_FULL_RECT)
  md.set_script(MapDraw)
  md.set("cols", LAMP_COLS)
  ov.add_child(md)
  var vb = VBoxContainer.new()
  vb.set_anchors_preset(Control.PRESET_CENTER_TOP)
  vb.offset_left = -200
  vb.offset_right = 200
  vb.offset_top = 20
  vb.offset_bottom = 110
  vb.alignment = BoxContainer.ALIGNMENT_CENTER
  vb.add_child(mk_label("THE COAST", 24, cream()))
  var nm = mk_label("", 14, cream())
  vb.add_child(nm)
  var stl = mk_label("", 11, Color(cream(), 0.6))
  vb.add_child(stl)
  ov.add_child(vb)
  var row = HBoxContainer.new()
  row.alignment = BoxContainer.ALIGNMENT_CENTER
  row.add_theme_constant_override("separation", 10)
  var back = mk_button("BACK")
  back.custom_minimum_size = Vector2(110, 44)
  var sail = mk_button("SAIL")
  sail.custom_minimum_size = Vector2(160, 44)
  var sd = StyleBoxFlat.new()
  sd.bg_color = ink().darkened(0.4)
  sd.corner_radius_top_left = 12; sd.corner_radius_top_right = 12
  sd.corner_radius_bottom_left = 12; sd.corner_radius_bottom_right = 12
  sd.content_margin_left = 28; sd.content_margin_right = 28
  sd.content_margin_top = 12; sd.content_margin_bottom = 12
  sail.add_theme_stylebox_override("disabled", sd)
  sail.add_theme_color_override("font_disabled_color", cream().darkened(0.35))
  row.add_child(back)
  row.add_child(sail)
  row.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
  row.offset_left = -160
  row.offset_right = 160
  row.offset_top = -92
  row.offset_bottom = -30
  ov.add_child(row)
  ui.map_md = md
  ui.map_name = nm
  ui.map_sub = stl
  ui.map_sail = sail
  md.connect("picked", _on_coast_pick)
  back.pressed.connect(_on_coast_back)
  sail.pressed.connect(_on_sail)
  return ov

func mk_cross():
  CrossDraw.source_code = "extends Control\nsignal arrived(h)\nsignal splashed(h)\nsignal steered(l)\nsignal settled(l, ms)\nvar running = false\nvar t = 0.0\nvar dur = 14.0\nvar lane = 1.0\nvar target_lane = 1\nvar hits = 0\nvar bands = []\nvar spawn_t = 0.0\nvar rng = RandomNumberGenerator.new()\nvar spray = 0.0\nvar steer_t0 = -1.0\nvar rect_traced = false\nvar lamp_col = Color(1.0, 0.9, 0.7)\nfunc _ready():\n	mouse_filter = Control.MOUSE_FILTER_STOP\nfunc begin(seed_n, col = Color(1.0, 0.9, 0.7)):\n	lamp_col = col\n	print('[KTL] cross lamp col=', lamp_col)\n	rng.seed = seed_n\n	t = 0.0; hits = 0; bands.clear(); lane = 1.0; target_lane = 1; spray = 0.0\n	spawn_t = 0.6\n	running = true\n	rect_traced = false\n	queue_redraw()\nfunc _process(dt):\n	if not running: return\n	t += dt\n	spray = max(0.0, spray - dt * 2.5)\n	lane = lerp(lane, float(target_lane), min(1.0, dt * 7.5))\n	if steer_t0 >= 0.0 and abs(lane - float(target_lane)) < 0.05:\n		settled.emit(target_lane, int((t - steer_t0) * 1000.0))\n		steer_t0 = -1.0\n	spawn_t -= dt\n	if spawn_t <= 0.0 and t < dur - 1.2:\n		spawn_t = rng.randf_range(0.7, 1.1)\n		bands.append([rng.randi_range(0, 2), -12.0, false])\n		print('[KTL] cross wave lane=', bands[-1][0])\n	var yb = size.y * 0.80\n	for b in bands:\n		b[1] += dt * size.y * 0.30\n		if not b[2] and b[1] > yb - 7.0 and b[1] < yb + 7.0 and b[0] == int(lane + 0.5):\n			b[2] = true\n			hits += 1\n			spray = 1.0\n			splashed.emit(hits)\n			print('[KTL] cross splash hits=', hits, ' lane=', b[0])\n	if t >= dur:\n		running = false\n		arrived.emit(hits)\n	queue_redraw()\nfunc _gui_input(ev):\n	print('[KTL] cross ev ', ev.get_class(), ' pos=', (ev.position if (ev is InputEventMouseButton or ev is InputEventMouseMotion) else Vector2(-9,-9)))\n	if not running: return\n	var pos = Vector2(-1, -1)\n	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT: pos = ev.position\n	elif ev is InputEventMouseMotion: pos = ev.position\n	elif ev is InputEventScreenTouch and ev.pressed: pos = ev.position\n	elif ev is InputEventScreenDrag: pos = ev.position\n	if pos.x < 0.0: return\n	var nl = clampi(int(pos.x / size.x * 3.0), 0, 2)\n	if nl != target_lane: steer_t0 = t\n	target_lane = nl\n	steered.emit(target_lane)\nfunc _draw():\n	var w = size.x\n	var h = size.y\n	var u = clampf(w / 320.0, 1.0, 2.2)\n	draw_rect(Rect2(0, 0, w, h), Color(0.035, 0.05, 0.078))\n	draw_circle(Vector2(w - 40.0 * u, 26.0 * u), 8.0 * u, Color(0.85, 0.88, 0.95, 0.8))\n	var glow = 0.25 + 0.75 * min(1.0, t / dur)\n	draw_circle(Vector2(w * 0.5, h * 0.14), 6.0 * u, Color(lamp_col, 0.25 * glow))\n	draw_colored_polygon(PackedVector2Array([Vector2(w * 0.5 - 3.0 * u, h * 0.14 + 6.0 * u), Vector2(w * 0.5 + 3.0 * u, h * 0.14 + 6.0 * u), Vector2(w * 0.5 + 2.0 * u, h * 0.14 - 4.0 * u), Vector2(w * 0.5 - 2.0 * u, h * 0.14 - 4.0 * u)]), Color(lamp_col, 0.8))\n	for i in 5:\n		var yy = h * 0.25 + i * h * 0.13 + sin(t * 0.9 + i * 1.7) * 3.0\n		draw_line(Vector2(0, yy), Vector2(w, yy), Color(0.5, 0.62, 0.78, 0.10 + 0.03 * i), 1.0)\n	for b in bands:\n		var lx = b[0] * w / 3.0\n		var al = 0.55 if not b[2] else 0.18\n		draw_line(Vector2(lx + 6, b[1]), Vector2(lx + w / 3.0 - 6, b[1] + 3.0), Color(0.72, 0.82, 0.95, al), 3.0 * u)\n	var bx = (lane + 0.5) * w / 3.0\n	var by = h * 0.80\n	var bob = sin(t * 2.2) * 2.0\n	var heel = clampf((float(target_lane) - lane) * 0.4, -0.45, 0.45)\n	draw_set_transform(Vector2(bx, by + bob), heel, Vector2.ONE * u)\n	draw_colored_polygon(PackedVector2Array([Vector2(-11, 0), Vector2(11, 0), Vector2(7, 7), Vector2(-7, 7)]), Color(0.16, 0.13, 0.10))\n	draw_circle(Vector2(0, -5), 3.0, Color(1.0, 0.85, 0.55, 0.95))\n	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)\n	if spray > 0.0:\n		draw_circle(Vector2(bx, by - 2.0 * u), 10.0 * u * spray, Color(0.75, 0.85, 0.95, 0.35 * spray))\n	draw_arc(Vector2(w * 0.5, h * 0.14), 12.0 * u, -PI / 2.0, -PI / 2.0 + TAU * min(1.0, t / dur), 24, Color(lamp_col, 0.6), 2.0 * u)"
  CrossDraw.reload()
  var ov = Control.new()
  ov.set_anchors_preset(Control.PRESET_FULL_RECT)
  ov.visible = false
  var cd = Control.new()
  cd.set_anchors_preset(Control.PRESET_FULL_RECT)
  cd.set_script(CrossDraw)
  ov.add_child(cd)
  var vb = VBoxContainer.new()
  vb.set_anchors_preset(Control.PRESET_CENTER_TOP)
  vb.offset_left = -200
  vb.offset_right = 200
  vb.offset_top = 20
  vb.offset_bottom = 100
  vb.alignment = BoxContainer.ALIGNMENT_CENTER
  vb.add_child(mk_label("THE CROSSING", 24, cream()))
  vb.add_child(mk_label("RIDE THE CALM WATER", 11, Color(cream(), 0.6)))
  ov.add_child(vb)
  ui.cross_md = cd
  cd.connect("arrived", _on_cross_arrived)
  cd.connect("splashed", _on_cross_splash)
  cd.connect("steered", func(l): print("[KTL] cross steer lane=", l))
  cd.connect("steered", func(l): _on_cross_steered(l))
  cd.connect("settled", func(l, ms): print("[KTL] cross lane settled lane=", l, " ms=", ms))
  return ov

func _on_end_pressed():
  if end_to_coast: _on_coast(true)
  else: _on_begin()

func _on_coast(from_capstone):
  var cur = chapter_get()
  var unlocked = mini(cur + (1 if from_capstone else 0), TOWERS.size() - 1)
  ui.map_md.set("unlocked", unlocked)
  ui.map_md.set("sel", unlocked)
  ui.map_md.queue_redraw()
  _coast_refresh(unlocked)
  if from_capstone and cur == TOWERS.size() - 1 and finale_get() > 0:
    # the voyage's last frame: the coast itself closes the story
    ui.map_sub.text = "THE LIGHTS ALL BURN - THE VOYAGE IS HERS"
    motif_play(4)
    print("[KTL] coast finale - the voyage is hers")
  ui.title.visible = false; ui.end.visible = false; ui.fail.visible = false
  ui.map.visible = true
  print("[KTL] coast shown chapter=", cur, " unlocked=", unlocked, " capstone=", from_capstone)

func _coast_refresh(i):
  var cur = chapter_get()
  ui.map_name.text = TOWERS[i].name
  if i == cur:
    ui.map_sub.text = "THE KEEPER STANDS HERE"
    ui.map_sail.disabled = true
    ui.map_sail.text = "YOU ARE HERE"
  elif i < cur:
    ui.map_sub.text = "ITS LIGHT STILL BURNS"
    ui.map_sail.disabled = false
    ui.map_sail.text = "SAIL BACK"
  else:
    ui.map_sub.text = "THE NEXT LIGHT"
    ui.map_sail.disabled = false
    ui.map_sail.text = "SAIL"

func _on_coast_pick(i):
  if i > int(ui.map_md.get("unlocked")):
    toast("THAT LIGHT IS NOT LIT YET")
    print("[KTL] coast locked pick i=", i)
    return
  _coast_refresh(i)
  print("[KTL] coast select i=", i, " name=", TOWERS[i].name)

func _on_coast_back():
  ui.map.visible = false
  if ST.phase == "won":
    ui.end.visible = true
  else:
    ui.title.visible = true
  print("[KTL] coast back phase=", ST.phase)

func _on_sail():
  var sel = int(ui.map_md.get("sel"))
  if STORM_OVERRIDE > 0 or FAST:
    chapter_set(sel)  # emits the guarded-write trace
    print("[KTL] sail guarded (debug) - staying ashore")
    return
  if sel > chapter_get():
    _on_cross_start(sel)  # sailing forward earns the crossing; the light you leave still burns
    return
  chapter_set(sel)
  sail_pending = sel
  print("[KTL] sail to chapter=", sel, " name=", TOWERS[sel].name, " (instant)")
  _on_begin()

func _on_cross_start(sel):
  cross_sel = sel
  ui.map.visible = false
  ui.cross.visible = true
  ui.cross_md.call("begin", sel * 7919 + 5, LAMP_COLS[clampi(sel, 0, LAMP_COLS.size() - 1)])  # the sea is the sea - seeded per destination
  cross_water = loop_sfx("rowwater", -20.0)
  print("[KTL] cross water on")
  print("[KTL] cross begin to=", sel, " name=", TOWERS[sel].name)

func _on_cross_steered(l):
  var now_s = Time.get_ticks_msec() / 1000.0
  if now_s - last_lap_t < 0.3: return  # a drag is one lap, not a machine gun
  last_lap_t = now_s
  sfx("lap", -15.0, 0.9 + randf() * 0.25)
  print("[KTL] cross lap lane=", l)

func _on_cross_splash(h):
  sfx("gust", -13.0, 0.7)  # spray over the bow
  sfx("plash", -13.0, 0.9 + randf() * 0.2)
  print("[KTL] cross splash h=", h)

func _on_cross_arrived(h):
  var oil = 90.0 if h == 0 else (80.0 if h <= 2 else 68.0)
  arrival_oil = oil
  ui.cross.visible = false
  if cross_water != null:
    cross_water.stop()
    cross_water.queue_free()
    players.erase("rowwater")
    cross_water = null
    print("[KTL] cross water off")
  chapter_set(cross_sel)
  sail_pending = cross_sel
  print("[KTL] cross arrived hits=", h, " oil=", oil, " to=", TOWERS[cross_sel].name)
  _on_begin()

var GlyphDraw = GDScript.new()
func build_hud():
  var src = "extends Control\nfunc _draw():\n\tvar c = Color(0.141,0.122,0.102)\n\tdraw_line(Vector2(26,58),Vector2(29,22),c,2)\n\tdraw_line(Vector2(38,58),Vector2(35,22),c,2)\n\tdraw_line(Vector2(29,22),Vector2(35,22),c,2)\n\tdraw_line(Vector2(24,58),Vector2(40,58),c,2)\n\tdraw_rect(Rect2(27,14,10,8),c,false,2)\n\tdraw_line(Vector2(25,14),Vector2(39,14),c,2)\n\tdraw_line(Vector2(32,6),Vector2(32,14),c,2)\n\tdraw_line(Vector2(37,17),Vector2(54,13),c,1.6)\n\tdraw_line(Vector2(37,19),Vector2(54,21),c,1.6)\n"
  GlyphDraw.source_code = src
  GlyphDraw.reload()
  var layer = CanvasLayer.new()
  add_child(layer)
  ui.layer = layer
  # low-oil vignette: the dark closes in from the edges as the lamp dies
  var vim = Image.create(128, 128, false, Image.FORMAT_RGBA8)
  for vx in 128:
    for vy in 128:
      var vd = Vector2(vx - 63.5, vy - 63.5).length() / 90.0
      vim.set_pixel(vx, vy, Color(0.02, 0.015, 0.03, smoothstep(0.62, 1.05, vd)))
  var vtr = TextureRect.new()
  vtr.texture = ImageTexture.create_from_image(vim)
  vtr.set_anchors_preset(Control.PRESET_FULL_RECT)
  vtr.mouse_filter = Control.MOUSE_FILTER_IGNORE
  vtr.stretch_mode = TextureRect.STRETCH_SCALE
  vtr.modulate.a = 0.0
  layer.add_child(vtr)
  ui.vignette = vtr
  # oil chip
  var oilc = PanelContainer.new()
  oilc.add_theme_stylebox_override("panel", chip_style())
  oilc.set_anchors_preset(Control.PRESET_TOP_LEFT)
  oilc.position = Vector2(12, 12)
  var hb = HBoxContainer.new()
  hb.add_theme_constant_override("separation", 8)
  hb.add_child(mk_label("OIL", 11, ink()))
  var barbg = ColorRect.new(); barbg.color = Color(0.141,0.122,0.102,0.22)
  barbg.custom_minimum_size = Vector2(74, 5)
  var fill = ColorRect.new(); fill.color = Color(0.541,0.353,0.118)
  fill.set_anchors_preset(Control.PRESET_FULL_RECT)
  barbg.add_child(fill)
  fill.anchor_right = 1.0
  hb.add_child(barbg)
  oilc.add_child(hb)
  layer.add_child(oilc)
  ui.oilfill = fill; ui.oilchip = oilc
  # pips
  var pips = HBoxContainer.new()
  pips.add_theme_constant_override("separation", 7)
  pips.set_anchors_preset(Control.PRESET_TOP_RIGHT)
  pips.position = Vector2(-160, 18)
  pips.grow_horizontal = Control.GROW_DIRECTION_BEGIN
  ui.pips = []
  for k in 5:
    var pp = PanelContainer.new()
    var ps = StyleBoxFlat.new()
    ps.bg_color = Color(0.957,0.918,0.847,0.40)
    pp.add_theme_stylebox_override("panel", ps)
    var inner = ColorRect.new()
    var hc = PANE_COLORS[k % PANE_COLORS.size()]
    inner.color = Color(hc.r, hc.g, hc.b, 0.22)
    inner.custom_minimum_size = Vector2(10,10)
    pp.add_child(inner)
    pp.pivot_offset = Vector2(8,8)
    pp.rotation = PI/4.0
    pips.add_child(pp)
    ui.pips.append(inner)
  layer.add_child(pips)
  # the escalation chip: names the storm once the streak passes I
  var stormchip = mk_label("", 11, Color(0.957, 0.918, 0.847, 0.55))
  stormchip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
  stormchip.position = Vector2(-160, 42)
  stormchip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
  stormchip.visible = false
  layer.add_child(stormchip)
  ui.stormchip = stormchip
  var pauseb = Button.new()
  pauseb.text = "II"
  var pbs = chip_style()
  pauseb.add_theme_stylebox_override("normal", pbs)
  pauseb.add_theme_stylebox_override("hover", pbs)
  pauseb.add_theme_stylebox_override("pressed", pbs)
  pauseb.add_theme_color_override("font_color", ink())
  pauseb.add_theme_font_size_override("font_size", 11)
  pauseb.custom_minimum_size = Vector2(34, 26)
  pauseb.set_anchors_preset(Control.PRESET_TOP_RIGHT)
  pauseb.position = Vector2(-14, 12)
  pauseb.grow_horizontal = Control.GROW_DIRECTION_BEGIN
  pauseb.pressed.connect(toggle_pause)
  layer.add_child(pauseb)
  ui.pauseb = pauseb
  var muteb = Button.new()
  muteb.text = "S"
  var mbs = chip_style()
  muteb.add_theme_stylebox_override("normal", mbs)
  muteb.add_theme_stylebox_override("hover", mbs)
  muteb.add_theme_stylebox_override("pressed", mbs)
  muteb.add_theme_color_override("font_color", ink())
  muteb.add_theme_font_size_override("font_size", 11)
  muteb.custom_minimum_size = Vector2(34, 26)
  muteb.set_anchors_preset(Control.PRESET_TOP_RIGHT)
  muteb.position = Vector2(-56, 12)
  muteb.grow_horizontal = Control.GROW_DIRECTION_BEGIN
  muteb.mouse_filter = Control.MOUSE_FILTER_IGNORE
  layer.add_child(muteb)
  ui.muteb = muteb
  # toast
  var toastc = PanelContainer.new()
  toastc.add_theme_stylebox_override("panel", chip_style())
  toastc.set_anchors_preset(Control.PRESET_CENTER_TOP)
  toastc.position = Vector2(0, 100)
  toastc.grow_horizontal = Control.GROW_DIRECTION_BOTH
  var tl = mk_label("", 12, ink())
  toastc.add_child(tl)
  toastc.modulate.a = 0
  layer.add_child(toastc)
  ui.toast = toastc; ui.toast_label = tl
  # notch
  var notch = ColorRect.new()
  notch.color = Color(1.0, 0.85, 0.63, 0.0)
  notch.custom_minimum_size = Vector2(14,14)
  notch.size = Vector2(14,14)
  notch.pivot_offset = Vector2(7,7)
  notch.rotation = PI/4.0
  layer.add_child(notch)
  ui.notch = notch
  # dim
  var dimf = ColorRect.new()
  dimf.color = Color(0.02,0.027,0.043,0.0)
  dimf.set_anchors_preset(Control.PRESET_FULL_RECT)
  layer.add_child(dimf)
  ui.dim = dimf
  # touch controls
  var stick = ColorRect.new()
  stick.color = Color(0.957,0.918,0.847,0.14)
  stick.custom_minimum_size = Vector2(118,118); stick.size = Vector2(118,118)
  layer.add_child(stick)
  var knob = ColorRect.new()
  knob.color = Color(0.957,0.918,0.847,0.5)
  knob.custom_minimum_size = Vector2(40,40); knob.size = Vector2(40,40)
  layer.add_child(knob)
  var jumpb = mk_button("JUMP")
  layer.add_child(jumpb)
  ui.stick = stick; ui.knob = knob; ui.jumpb = jumpb
  # cards
  var b1 = mk_button("BEGIN THE CLIMB"); b1.pressed.connect(_on_begin_title)
  ui.title = mk_card("KEEP THE LIGHT", "A STORM-NIGHT ERRAND",
    "The lamp is out. Five lens panes lie scattered on the stair. Climb, gather them, and relight the light before the oil is gone.", b1)
  layer.add_child(ui.title)
  var tbest = best_time()
  var tlevel = storm_level_get()
  var tsu = ui.title.get_child(1).get_child(0).get_child(2)
  var held_frag = ""
  var held_t = storms_held_get()
  if held_t > 0:
    held_frag = " - " + str(held_t) + " HELD"
  if tlevel > 1:
    # a streak in progress: the title names the storm awaiting the keeper
    tsu.text = "STORM " + roman(tlevel) + (" - BEST " + fmt_time(tbest) if tbest > 0.0 else " - THE SEA TESTS YOU AGAIN") + held_frag
    print("[KTL] title remembers storm=", roman(tlevel), " held=", held_t)
  elif tbest > 0.0:
    # a return visit remembers: the title sub carries the best climb (ktl_best in localStorage)
    tsu.text = "A STORM-NIGHT ERRAND - BEST " + fmt_time(tbest) + held_frag
    print("[KTL] title remembers best=", fmt_time(tbest), " held=", held_t)
  if held_t > 0:
    # the trophy row: one lit pane per storm held at the peak (cap 10 - the sub carries the number)
    var heldrow = HBoxContainer.new()
    heldrow.add_theme_constant_override("separation", 6)
    heldrow.alignment = BoxContainer.ALIGNMENT_CENTER
    for hk in mini(held_t, 10):
      var hp = ColorRect.new()
      var hc2 = PANE_COLORS[hk % PANE_COLORS.size()]
      hp.color = Color(hc2.r, hc2.g, hc2.b, 0.85)
      hp.custom_minimum_size = Vector2(9, 9)
      hp.pivot_offset = Vector2(4.5, 4.5)
      hp.rotation = PI / 4.0
      heldrow.add_child(hp)
    var tvb = ui.title.get_child(1).get_child(0)
    tvb.add_child(heldrow)
    tvb.move_child(heldrow, 3)
    print("[KTL] title held pips=", mini(held_t, 10))
  if finale_get() > 0:
    tsu.text = "THE LIGHTS ALL BURN - THE VOYAGE IS HERS"
    print("[KTL] title finale - the lights all burn")
  var tch = chapter_get()
  if tch > 0:
    tsu.text = TOWERS[tch].name + " - " + tsu.text
    var bc = mk_button("THE COAST")
    bc.pressed.connect(_on_coast.bind(false))
    var tvb2 = ui.title.get_child(1).get_child(0)
    tvb2.add_child(bc)
    bc.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
    print("[KTL] title tower=", TOWERS[tch].name, " coast button on")
  var bd = mk_button("TODAY'S CLIMB")
  bd.pressed.connect(_on_begin_daily)
  var tvbd = ui.title.get_child(1).get_child(0)
  tvbd.add_child(bd)
  tvbd.move_child(bd, tvbd.get_children().find(b1) + 1)
  bd.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
  var dbest = daily_best()
  if dbest > 0.0:
    bd.text = "TODAY'S CLIMB - " + fmt_time(dbest)
  var st0 = daily_streak()
  if st0 >= 7:
    bd.text += " - A WEEK OF LIGHT"
    print("[KTL] week of light streak=", st0)
    sfx("chime1", -14.0, 0.9)
  elif st0 >= 2:
    bd.text += " - " + str(st0) + " DAYS RUNNING"
  print("[KTL] title daily chip best=", fmt_time(dbest) if dbest > 0.0 else "none", " streak=", st0)
  var b2 = mk_button("KEEP IT AGAIN"); b2.pressed.connect(_on_end_pressed)
  ui.end = mk_card("THE LIGHT HOLDS", "",
    "The beam turns again over black water. Somewhere out in the rain, a ship sets her course for home.", b2)
  ui.end_btn = b2
  ui.end.visible = false
  layer.add_child(ui.end)
  var b3 = mk_button("TRY AGAIN"); b3.pressed.connect(_on_begin)
  ui.fail = mk_card("THE LAMP GUTTERED", "THE OIL RAN OUT ON THE STAIR",
    "The tower goes dark, and the rain keeps what it took. Another can of oil, another climb.", b3)
  ui.fail.visible = false
  layer.add_child(ui.fail)
  ui.map = mk_map()
  ui.map.visible = false
  ui.cross = mk_cross()
  ui.cross.visible = false
  layer.add_child(ui.cross)
  print("[KTL] hud check map=", ui.map != null, " cross=", ui.cross != null, " cross_md=", ui.cross_md != null)
  layer.add_child(ui.map)
  var b4 = mk_button("RESUME"); b4.pressed.connect(toggle_pause)
  var controls_txt = "A/D, arrows or left stick - climb. SPACE or JUMP - jump. Drag - peek around the curve. Walk into a pane to take it. ESC - back to the stair."
  if is_touch:
    controls_txt = "Drag the left half of the screen - climb. JUMP - jump. Drag the right half - peek around the curve. Walk into a pane to take it."
  print("[KTL] controls card touch=", is_touch)
  ui.paused = mk_card("PAUSED", "THE STORM WAITS", controls_txt, b4)
  ui.paused.visible = false
  layer.add_child(ui.paused)

# ---------- exterior ending ----------
var EXT = {win_glows=[]}
func build_exterior():
  var g = Node3D.new()
  g.visible = false
  add_child(g)
  EXT.root = g
  var sea = MeshInstance3D.new()
  var sp = PlaneMesh.new(); sp.size = Vector2(700,700); sp.subdivide_depth = 4; sp.subdivide_width = 4
  sea.mesh = sp
  var sm = StandardMaterial3D.new()
  sm.albedo_color = Color(0.13, 0.18, 0.25)
  sm.roughness = 0.25; sm.metallic = 0.35
  sea.material_override = sm
  g.add_child(sea)
  # moon glint road: scrolling additive plane
  var road = MeshInstance3D.new()
  var rp = PlaneMesh.new(); rp.size = Vector2(10, 140); rp.orientation = PlaneMesh.FACE_Z  # c126: then rotation.x lays it flat on the sea
  road.mesh = rp
  var rm = StandardMaterial3D.new()
  rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
  rm.albedo_color = Color(0.74, 0.82, 0.91, 0.16)
  rm.emission_enabled = true; rm.emission = Color(0.74,0.82,0.91); rm.emission_energy_multiplier = 0.5
  rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
  rm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
  rm.albedo_texture = tex_rain_streaks()
  if not tower.has("rain_mats"): tower.rain_mats = []
  tower.rain_mats.append(rm)
  rm.uv1_scale = Vector3(1, 6, 1)
  road.material_override = rm
  road.rotation.x = -PI/2.0; road.rotation.z = 0.18
  road.position = Vector3(-46, 0.35, -90)
  g.add_child(road)
  EXT.road_mat = rm
  # moon + halo (unfogged unshaded quads)
  EXT.moon_mats = []
  EXT.moon_base = []
  for spec in [[20.0, 0.93, 0.95, 0.98, 0.95], [60.0, 0.62, 0.71, 0.85, 0.22]]:
    var q = MeshInstance3D.new()
    var qp = PlaneMesh.new(); qp.size = Vector2(spec[0], spec[0]); qp.orientation = PlaneMesh.FACE_Z  # c126: face the camera
    q.mesh = qp
    var qm = StandardMaterial3D.new()
    qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    qm.albedo_color = Color(1,1,1,spec[4])
    qm.albedo_texture = tower.glow_tex
    qm.emission_enabled = true
    qm.emission = Color(spec[1], spec[2], spec[3])
    EXT.moon_mats.append(qm)
    EXT.moon_base.append(Color(spec[1], spec[2], spec[3]))
    qm.emission_energy_multiplier = 1.2
    qm.emission_texture = tower.glow_tex
    qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
    qm.disable_fog = true
    q.material_override = qm
    q.position = Vector3(-40, 34, -120)
    g.add_child(q)
  # stars
  var stars = ImmediateMesh.new()
  stars.surface_begin(Mesh.PRIMITIVE_POINTS, mat_glow(Color(0.8,0.85,0.92), 0.8))
  for k in 240:
    stars.surface_add_vertex(Vector3(randf_range(-260,260), randf_range(20,180), randf_range(-280,-40)))
  stars.surface_end()
  var stmi = MeshInstance3D.new(); stmi.mesh = stars
  var stmat = stmi.material_override
  g.add_child(stmi)
  # tower silhouette + light
  var tw = Node3D.new(); tw.position = Vector3(20, 0, -42); g.add_child(tw)
  var bodym = mat_lam(Color(0.067,0.082,0.114))
  var body = MeshInstance3D.new()
  var bm2 = CylinderMesh.new(); bm2.top_radius = 2.2; bm2.bottom_radius = 3.0; bm2.height = 26; bm2.radial_segments = 14
  body.mesh = bm2; body.material_override = bodym; body.position.y = 13
  tw.add_child(body)
  var gal = MeshInstance3D.new()
  var gm = CylinderMesh.new(); gm.top_radius = 3.0; gm.bottom_radius = 3.0; gm.height = 0.4
  gal.mesh = gm; gal.material_override = bodym; gal.position.y = 26
  tw.add_child(gal)
  var glass = MeshInstance3D.new()
  var gm2 = CylinderMesh.new(); gm2.top_radius = 2.3; gm2.bottom_radius = 2.3; gm2.height = 2.8; gm2.radial_segments = 14
  glass.mesh = gm2
  var glm = mat_glow(Color(1.0, 0.77, 0.42), 1.2, 0.55)
  glm.cull_mode = BaseMaterial3D.CULL_DISABLED
  glass.material_override = glm; glass.position.y = 27.6
  tw.add_child(glass)
  EXT.glass_mat = glm
  var dome = MeshInstance3D.new()
  var dm3 = CylinderMesh.new(); dm3.top_radius = 0.1; dm3.bottom_radius = 2.8; dm3.height = 2.2; dm3.radial_segments = 14
  dome.mesh = dm3; dome.material_override = bodym; dome.position.y = 30
  tw.add_child(dome)
  var lg = Sprite3D.new(); lg.texture = tower.glow_tex
  lg.modulate = Color(1.0,0.85,0.63,0.95); lg.scale = Vector3(16,16,1); lg.position.y = 27.6
  tw.add_child(lg)
  EXT.lg = lg
  var lp = OmniLight3D.new(); lp.light_color = Color(1.0,0.75,0.42); lp.light_energy = 6.0
  lp.omni_range = 220; lp.omni_attenuation = 0.7; lp.position.y = 27.6
  tw.add_child(lp)
  EXT.lp = lp
  # the keeper takes the watch: his silhouette stands by the lamp once it is relit
  var kfig = MeshInstance3D.new()
  var kcap = CapsuleMesh.new(); kcap.radius = 0.34; kcap.height = 1.8; kcap.radial_segments = 8
  kfig.mesh = kcap; kfig.material_override = bodym
  kfig.position = Vector3(1.55, 27.05, 2.15)
  tw.add_child(kfig)
  var kbrim = MeshInstance3D.new()
  var kbm = CylinderMesh.new(); kbm.top_radius = 0.24; kbm.bottom_radius = 0.42; kbm.height = 0.14; kbm.radial_segments = 8
  kbrim.mesh = kbm; kbrim.material_override = bodym
  kbrim.position = Vector3(1.55, 27.85, 2.15)
  tw.add_child(kbrim)
  EXT.keeperfig = kfig
  EXT.keeperbrim = kbrim
  var kl = Sprite3D.new(); kl.texture = tower.glow_tex
  kl.modulate = Color(1.0, 0.72, 0.35, 0.0); kl.scale = Vector3(0.9, 0.9, 1)
  kl.position = Vector3(2.05, 27.2, 2.3)
  tw.add_child(kl)
  EXT.keeperlamp = kl
  # the tower answers: warm windows kindle up the shell once the light is relit
  var wspec = [[3.2, -0.50], [7.6, -0.06], [12.0, -0.42], [16.4, -0.14], [20.8, -0.36]]
  for ws in wspec:
    var wy = ws[0]; var wa = ws[1]
    var wr = (3.0 - (3.0 - 2.2) * wy / 26.0) + 0.12
    var wpos = Vector3(wr * sin(wa), wy, wr * cos(wa))
    var wcore = Sprite3D.new(); wcore.texture = tower.glow_tex
    wcore.modulate = Color(1.0, 0.72, 0.35, 0.0); wcore.scale = Vector3(0.55, 0.75, 1)
    wcore.position = wpos
    tw.add_child(wcore)
    var whalo = Sprite3D.new(); whalo.texture = tower.glow_tex
    whalo.modulate = Color(1.0, 0.72, 0.35, 0.0); whalo.scale = Vector3(2.0, 2.0, 1)
    whalo.position = wpos
    tw.add_child(whalo)
    EXT.win_glows.append({core=wcore, halo=whalo, traced=false})
  var beams = Node3D.new(); beams.position.y = 27.6; tw.add_child(beams)
  var ebm = StandardMaterial3D.new()
  ebm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
  ebm.albedo_color = Color(1.0,0.94,0.78,0.5)
  ebm.emission_enabled = true; ebm.emission = Color(1.0,0.94,0.78); ebm.emission_energy_multiplier = 0.9
  ebm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
  ebm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
  ebm.cull_mode = BaseMaterial3D.CULL_DISABLED
  ebm.disable_fog = true
  ebm.albedo_texture = tex_beam()
  ebm.emission_texture = ebm.albedo_texture
  ebm.albedo_color = Color(1.0,0.94,0.78,0.35)
  for d in [1,-1]:
    var c = MeshInstance3D.new()
    var cc = CylinderMesh.new(); cc.top_radius = 1.2; cc.bottom_radius = 9; cc.height = 90; cc.radial_segments = 14
    c.mesh = cc; c.material_override = ebm
    c.rotation.z = d * PI/2.0; c.position.x = d * 45
    beams.add_child(c)
  EXT.beams = beams
  # rocks, each with a breathing surf-foam ring at its base
  EXT.foam = []
  for k in 5:
    var rk = MeshInstance3D.new()
    var rrad = randf_range(3,7)
    var rc = CylinderMesh.new(); rc.top_radius = 0.2; rc.bottom_radius = rrad; rc.height = randf_range(3,8); rc.radial_segments = 7
    rk.mesh = rc; rk.material_override = mat_lam(Color(0.055,0.07,0.094))
    rk.position = Vector3(randf_range(-30,45), 0, randf_range(-60,-25))
    g.add_child(rk)
    var fq = MeshInstance3D.new()
    var fp = PlaneMesh.new(); fp.size = Vector2(rrad * 3.0, rrad * 3.0); fp.orientation = PlaneMesh.FACE_Z  # c126: then rotation.x lays it flat
    fq.mesh = fp
    var fm = StandardMaterial3D.new()
    fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    fm.albedo_color = Color(0.72, 0.80, 0.88, 0.14)
    fm.emission_enabled = true; fm.emission = Color(0.72, 0.80, 0.88); fm.emission_energy_multiplier = 0.4
    fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
    fm.albedo_texture = tower.glow_tex
    fq.material_override = fm
    fq.rotation.x = -PI / 2.0
    fq.position = Vector3(rk.position.x, 0.28, rk.position.z)
    g.add_child(fq)
    EXT.foam.append(fm)
  # moonlight rim: a soft blue key from the moon so the tower reads as form, not cutout
  var mrim = DirectionalLight3D.new()
  mrim.light_color = Color(0.62, 0.72, 0.88)
  mrim.light_energy = 0.5
  mrim.position = Vector3(-40, 34, -120)
  g.add_child(mrim)
  mrim.look_at(Vector3(20, 12, -42), Vector3.UP)
  # rain (immediate lines, rebuilt each frame)
  var rainmi = MeshInstance3D.new()
  rainmi.mesh = ImmediateMesh.new()
  rainmi.material_override = mat_glow(Color(0.56,0.65,0.76), 0.5, 0.4)
  g.add_child(rainmi)
  EXT.rain_mesh = rainmi.mesh
  EXT.rain_mi = rainmi
  EXT.rain_mat = rainmi.material_override
  EXT.rain_drops = []
  for k in 300:
    EXT.rain_drops.append(Vector3(randf_range(-50,70), randf_range(0,45), randf_range(-80,20)))
  # the rain is one static mesh, tiled for seamless wrap: per frame we scroll the
  # node, not rebuild the buffer (600 verts/frame clear+upload -> two fmods)
  EXT.rain_scroll = Vector2.ZERO
  var rim = EXT.rain_mesh
  rim.clear_surfaces()
  rim.surface_begin(Mesh.PRIMITIVE_LINES, EXT.rain_mat)
  for d0 in EXT.rain_drops:
    for xt in [-120.0, 0.0, 120.0]:
      for yt in [0.0, 49.0]:
        var p0 = Vector3(d0.x + xt, d0.y + yt, d0.z)
        rim.surface_add_vertex(p0)
        rim.surface_add_vertex(p0 + Vector3(0.14, -1.0, 0))
  rim.surface_end()
  # clouds
  EXT.clouds = []
  for k in 6:
    var c2 = MeshInstance3D.new()
    var cp = PlaneMesh.new(); cp.size = Vector2(randf_range(30,60), randf_range(6,11)); cp.orientation = PlaneMesh.FACE_Z  # c126: face the camera
    c2.mesh = cp
    var cm2 = mat_glow(Color(0.05,0.078,0.125), 1.0, 0.85)
    cm2.albedo_texture = tower.glow_tex  # c129: soft banks, not rectangles (alpha mode on, glow fades to 0)
    c2.material_override = cm2
    c2.position = Vector3(randf_range(-90,90), randf_range(28,48), randf_range(-140,-80))
    g.add_child(c2)
    EXT.clouds.append(c2)
  # ship
  var ship = Node3D.new()
  var hull = MeshInstance3D.new()
  var hm = CylinderMesh.new(); hm.top_radius = 1.1; hm.bottom_radius = 0.5; hm.height = 5.2; hm.radial_segments = 6
  hull.mesh = hm; hull.material_override = mat_lam(Color(0.078,0.102,0.141))
  hull.rotation.z = PI/2.0; hull.position.y = 0.8
  ship.add_child(hull)
  var cab = box(Vector3(1.6,1.1,1.2), mat_lam(Color(0.102,0.133,0.188)))
  cab.position = Vector3(-0.4, 1.6, 0); ship.add_child(cab)
  var mast = MeshInstance3D.new()
  var mm4 = CylinderMesh.new(); mm4.top_radius = 0.06; mm4.bottom_radius = 0.06; mm4.height = 4.4
  mast.mesh = mm4; mast.material_override = mat_lam(Color(0.063,0.086,0.125)); mast.position = Vector3(0.8, 3, 0)
  ship.add_child(mast)
  var win = Sprite3D.new(); win.texture = tower.glow_tex
  win.modulate = Color(1.0,0.79,0.54,0.9); win.scale = Vector3(0.9,0.9,1); win.position = Vector3(-0.4,1.7,0.7)
  ship.add_child(win)
  var nav = Sprite3D.new(); nav.texture = tower.glow_tex
  nav.modulate = Color(1.0,0.85,0.60,0.95); nav.scale = Vector3(0.7,0.7,1); nav.position = Vector3(0.8,5.2,0)
  ship.add_child(nav)
  EXT.ship_nav = nav
  EXT.ship_win = win
  ship.position = Vector3(-58, 0, -105)
  g.add_child(ship)
  EXT.ship = ship; EXT.ship_vx = 3.0; EXT.ship_turn = 0.0; EXT.belled = false

# ---------- state, input, loop ----------
var ST = {phase="title", th=0.0, y=0.0, vy=0.0, grounded=true, coyote=0.0, oil=80.0,
  panes=0, elapsed=0.0, faceDir=1, walkPh=0.0, stepT=0.0, relightT=0.0, lowWarned=false, gust_v=0.0,
  warnedTop=false, endT=0.0, warnedGap=false}
var keeper = {}
var cam = Camera3D.new()
var wenv = WorldEnvironment.new()
var env_tower = Environment.new()
var env_ext = Environment.new()
var hemi_moon_ref = null
var flash_light = DirectionalLight3D.new()
var lantern = OmniLight3D.new()
var flashV = 0.0
var camTh = 0.0
var peek = 0.0
var peek_traced = false
var camY = 2.5
var camRcur = 0.4
var phase2T = 0.0
var fly = []
var keys = {}
var jumpBuf = 0.0
var stick_id = -1
var stick_x = 0.0
var stick_origin = Vector2.ZERO
var peek_id = -1
var mouse_lb = false
var is_touch = false
var toast_t = 0.0
var thunder_t = 7.0
var charge_t = 0.0     # BASALT setpiece: seconds left in the charged window
var charge_move = 0.0  # movement accumulated inside the window
var charge_jolted = false  # one snap per window
var squall_t = 0.0     # EMBER setpiece: lull countdown before the back-gust
var squall_dir = 0.0   # back-gust direction (reverse of the first shove)
var squall_mag = 0.0   # back-gust magnitude (1.4x the first shove)
var gust_t = 6.0
var gust_vis = 0.0
var ambient_hi_traced = false
var shard_flare_traced = false
var drop_flare_traced = false
var storm_gives_traced = false
var touch_hint_done = false
var idle_t = 0.0
var look_up = 0.0
var idle_traced = false
var vignette_traced = false
var VIGHOLD = false
var VISTADBG = false
var VISTAHOLD = 0  # freeze harness: 1 = gallery vista, 2 = balcony door
var vista_dbg_done = false
var FLASHHOLD = false
var GROANHOLD = false
var CROSSHOOK = false
var COASTHOOK = false
var CROSS2 = false
var groan_t = 9.0
var flameLow = false
var horn_t = 24.0
var gust_dir = 1.0
var gust_pending = 0.0
var gap_air = false
var gap_cleared = false
var balcony_traced = false
var wind_marks = {}
var gap_glow = 0.0
var thunder_pending = -1.0
var thunder_vol = -8.0
var thunder_pitch = 1.0
var flash2_armed = false
var title_t = 0.0
var stat_t = 0.0

func press_jump():
  jumpBuf = 0.12
  print("[KTL] JUMPBUF set")

func _ready():
  randomize()
  if OS.has_feature("web"):
    var q = ""
    var win = JavaScriptBridge.get_interface("window")
    if win != null:
      var loc = win.location
      if loc != null: q = str(loc.search)
    AUTO = "auto=1" in q
    FAST = "fast=1" in q
    PERF = "perf=1" in q
    DAILYHOOK = "daily=1" in q
    var mo = q.find("startoil=")
    if mo >= 0: START_OIL = clamp(q.substr(mo + 9, 4).to_float(), 5.0, 80.0); startoil_given = true
    var mst = q.find("storm=")
    if mst >= 0: STORM_OVERRIDE = clampi(q.substr(mst + 6, 2).to_int(), 1, 5)
    var mch = q.find("chapter=")
    if mch >= 0: CHAPTER_OVERRIDE = clampi(q.substr(mch + 8, 2).to_int(), 0, TOWERS.size() - 1)
    var mdy = q.find("day=")
    if mdy >= 0: DAY_OVERRIDE = clampi(q.substr(mdy + 4, 8).to_int(), 0, 99999999)
    GUSTHOLD = "gusthold=1" in q
    LANDHOLD = "landhold=1" in q
    SHAKEHOLD = "shakehold=1" in q
    BURSTHOLD = "bursthold=1" in q
    BALCONYHOLD = "balconyhold=1" in q
    CLICKLOG = "clicklog=1" in q
    CROSSHOOK = "cross=1" in q
    CROSS2 = "cross=2" in q
    COASTHOOK = "coast=1" in q
    FINECAP = "finecap=1" in q
    VIGHOLD = "vighold=1" in q
    VISTADBG = "vistadebug=1" in q
    if "vistahold=4" in q: VISTAHOLD = 4
    elif "vistahold=3" in q: VISTAHOLD = 3
    elif "vistahold=2" in q: VISTAHOLD = 2
    elif "vistahold=1" in q: VISTAHOLD = 1
    FLASHHOLD = "flashhold=1" in q
    GROANHOLD = "groanhold=1" in q
    if GROANHOLD: groan_t = 0.5
    DOORSHUT = "doorshut=1" in q
    DOOROPEN = "dooropen=1" in q
    DROPTEST = "droptest=1" in q
    if "shipz=" in q:
      SHIPZ = float(q.split("shipz=")[1].split("&")[0])
  else:
    var args = OS.get_cmdline_user_args()
    AUTO = "--auto" in args
    FAST = "--fast" in args
  CHAPTER = chapter_get()
  is_touch = DisplayServer.is_touchscreen_available()
  build_audio()
  loop_sfx("rain", -13.0)
  loop_sfx("wind", -17.0)
  loop_sfx("surf", -20.0)
  for i in 5: panes.append({th=0.0, y=0.0, got=false, node=null})
  for i in 3: drops.append({th=0.0, y=0.0, got=false, node=null})
  seed_layout()
  # tower environment
  env_tower.background_mode = Environment.BG_COLOR
  env_tower.background_color = Color(0.047, 0.067, 0.098)
  env_tower.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
  env_tower.ambient_light_color = Color(0.576, 0.643, 0.769)
  env_tower.ambient_light_energy = 0.75
  env_tower.fog_enabled = true
  env_tower.fog_mode = Environment.FOG_MODE_EXPONENTIAL
  env_tower.fog_density = 0.018
  env_tower.fog_light_color = Color(0.047, 0.067, 0.098)
  env_tower.tonemap_mode = Environment.TONE_MAPPER_ACES
  env_tower.adjustment_enabled = true
  env_tower.adjustment_brightness = 1.14
  env_ext.background_mode = Environment.BG_COLOR
  env_ext.background_color = Color(0.039, 0.059, 0.094)
  env_ext.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
  env_ext.ambient_light_color = Color(0.45, 0.53, 0.66)
  env_ext.ambient_light_energy = 0.5
  env_ext.fog_enabled = true
  env_ext.fog_mode = Environment.FOG_MODE_EXPONENTIAL
  env_ext.fog_density = 0.010
  env_ext.fog_light_color = Color(0.039, 0.059, 0.094)
  env_ext.tonemap_mode = Environment.TONE_MAPPER_ACES
  wenv.environment = env_tower
  add_child(wenv)
  var hemi_moon = DirectionalLight3D.new()
  hemi_moon_ref = hemi_moon
  hemi_moon.light_color = Color(0.729, 0.788, 0.910)
  hemi_moon.light_energy = 0.7
  hemi_moon.rotation = Vector3(-0.9, 0.5, 0)
  add_child(hemi_moon)
  flash_light.light_color = Color(0.894, 0.925, 1.0)
  flash_light.light_energy = 0.0
  flash_light.rotation = Vector3(-0.8, 0.3, 0)
  add_child(flash_light)
  lantern.light_color = Color(1.0, 0.69, 0.40)
  lantern.light_energy = 2.2
  lantern.omni_range = 14.0
  lantern.omni_attenuation = 1.6
  add_child(lantern)
  tower_root = Node3D.new()
  add_child(tower_root)
  build_tower(tower_root)
  build_lamp_room(tower_root)
  build_shards(tower_root)
  # wind streaks: thin unshaded quads that stream past during gusts
  tower.wind_streaks = []
  for wi in 6:
    var ws = MeshInstance3D.new()
    var wm = BoxMesh.new(); wm.size = Vector3(2.6, 0.045, 0.045)
    var wmat = StandardMaterial3D.new()
    wmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    wmat.albedo_color = Color(0.82, 0.88, 1.0, 0.0)
    ws.mesh = wm; ws.material_override = wmat
    tower_root.add_child(ws)
    tower.wind_streaks.append({n=ws, ph=wi * 1.13})
  build_drops(tower_root)
  build_sconces(tower_root)
  keeper = build_keeper(tower_root)
  build_exterior()
  set_ext_lit(false)
  EXT.root.visible = true
  tower_root.visible = false
  lantern.visible = false
  wenv.environment = env_ext
  print("[KTL] title exterior storm")
  build_hud()
  cam.far = 700
  add_child(cam)
  cam.current = true
  layout_hud()
  get_viewport().size_changed.connect(layout_hud)
  ui.title.modulate.a = 0.0
  var etw = create_tween()
  etw.tween_property(ui.title, "modulate:a", 1.0, 0.9).set_delay(0.15)
  if OS.has_feature("web") and store_get("ktl_mute") == "1":
    apply_mute(true, true)
    print("[KTL] mute restored off")
  print("[KTL] ready")
  if CROSSHOOK or CROSS2:
    _on_cross_start(2 if CROSS2 else 1)  # debug: open the crossing directly (capture hook)
    print("[KTL] cross hook open (debug)")
  if COASTHOOK:
    _on_coast(false)  # debug: open the coast map directly (capture hook)
    print("[KTL] coast hook open (debug)")
  if AUTO:
    await get_tree().create_timer(0.4).timeout
    if DAILYHOOK:
      daily_mode = true  # debug hook: auto takes the daily path
      print("[KTL] daily begin day=", today_int())
    reset_run()

func layout_hud():
  var vs = get_viewport().get_visible_rect().size
  ui.stick.visible = is_touch
  ui.knob.visible = is_touch
  ui.jumpb.visible = is_touch
  ui.stick.position = Vector2(26, vs.y - 152)
  ui.knob.position = ui.stick.position + Vector2(39, 39)
  ui.jumpb.position = Vector2(vs.x - 26 - 96, vs.y - 44 - 96)
  ui.jumpb.custom_minimum_size = Vector2(96, 96)
  ui.jumpb.size = Vector2(96, 96)
  cam.fov = 68 if vs.x / vs.y < 0.75 else (62 if vs.x / vs.y < 1.05 else 55)

func toggle_mute():
  muted = not muted
  AudioServer.set_bus_mute(0, muted)
  ui.muteb.modulate.a = 0.45 if muted else 1.0
  toast("SOUND OFF" if muted else "SOUND ON")
  print("[KTL] mute ", "off" if muted else "on")
  store_set("ktl_mute", "1" if muted else "0")

func apply_mute(m, quiet = false):
  muted = m
  AudioServer.set_bus_mute(0, muted)
  if ui.has("muteb"): ui.muteb.modulate.a = 0.45 if muted else 1.0
  if not quiet: print("[KTL] mute ", "off" if muted else "on")

func toggle_pause():
  if ST.phase == "play":
    ST.phase = "pause"
    var pl = []
    _collect_labels(ui.paused, pl)
    if pl.size() > 1:
      pl[1].text = str(ST.panes) + "/5 PANES - " + fmt_time(ST.elapsed) + " - OIL " + str(int(ST.oil))
    ui.paused.visible = true
    print("[KTL] paused panes=", ST.panes, " t=", fmt_time(ST.elapsed), " oil=", int(ST.oil))
  elif ST.phase == "pause":
    ST.phase = "play"
    ui.paused.visible = false
    print("[KTL] resumed")

func mute_chip_hit(pos):
  var vs4 = get_viewport().get_visible_rect().size
  return abs(pos.x - (vs4.x - 52.0)) < 15.0 and abs(pos.y - 25.0) < 15.0

var last_chip_t = -10.0
var last_chip_pos = Vector2(-99999, -99999)
func chip_tap_guard(pos):
  var t = Time.get_ticks_msec() / 1000.0
  if t - last_chip_t < 0.6 and pos.distance_to(last_chip_pos) < 40.0: return false
  last_chip_t = t; last_chip_pos = pos
  return true

func pause_chip_hit(pos):
  var vs3 = get_viewport().get_visible_rect().size
  return (pos - Vector2(vs3.x - 31.0, 25.0)).length() < 30.0

func _input(ev):
  if CLICKLOG and ev is InputEventMouseButton and ev.pressed: print("[KTL] click ", ev.position)
  if ev is InputEventKey:
    keys[ev.physical_keycode] = ev.pressed
    if ev.pressed and ev.physical_keycode == KEY_SPACE: press_jump()
    if ev.pressed and ev.physical_keycode == KEY_ESCAPE: toggle_pause()
  if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
    mouse_lb = ev.pressed  # web MouseMotion carries button_mask 0, so track the button ourselves
  if ev is InputEventMouseButton and ev.pressed:
    # mobile browsers also fire a compatibility mouse click for every tap, and
    # the event order varies - so chip taps dedupe both directions: one tap is
    # one toggle, whatever arrives second within the window is the same finger
    if chip_tap_guard(ev.position):
      if mute_chip_hit(ev.position): toggle_mute()
      elif pause_chip_hit(ev.position): toggle_pause()
  if ev is InputEventScreenTouch:
    if ev.pressed:
      print("[KTL] touch idx=", ev.index, " pos=", ev.position, " vs=", get_viewport().get_visible_rect().size)
      var vs = get_viewport().get_visible_rect().size
      var chip_ok = chip_tap_guard(ev.position)
      if chip_ok and mute_chip_hit(ev.position):
        toggle_mute()
      elif chip_ok and pause_chip_hit(ev.position):
        toggle_pause()
      elif ev.position.x < vs.x * 0.45:
        # the newest left-half touch always takes the stick - a stale or
        # unnoticed resting touch (palm, second finger) must not lock climbing
        stick_id = ev.index
        stick_origin = ev.position
        stick_x = 0.0
        is_touch = true
        layout_hud()
      else:
        peek_id = ev.index
        if (ev.position - ui.jumpb.position - Vector2(48,48)).length() < 70:
          press_jump()
    else:
      if ev.index == stick_id:
        stick_id = -1
        stick_x = 0.0
      if ev.index == peek_id:
        peek_id = -1
  if ev is InputEventMouseMotion and mouse_lb and not is_touch and ST.phase == "play":
    peek = clamp(peek + ev.relative.x * 0.004, -1.1, 1.1)
    if abs(peek) > 0.5 and not peek_traced:
      peek_traced = true
      print("[KTL] peek=", snapped(peek, 0.01))
  if ev is InputEventScreenDrag and ev.index == stick_id:
    stick_x = clamp((ev.position.x - stick_origin.x) / 55.0, -1.0, 1.0)
    ui.knob.position = ui.stick.position + Vector2(39, 39) + Vector2(stick_x * 32, 0)
  elif ev is InputEventScreenDrag and ev.index == peek_id and ST.phase == "play":
    peek = clamp(peek + ev.relative.x * 0.005, -1.1, 1.1)
    if abs(peek) > 0.5 and not peek_traced:
      peek_traced = true
      print("[KTL] peek=", snapped(peek, 0.01))

func _on_begin_title():
  daily_mode = false
  _on_begin()

func _on_begin_daily():
  daily_mode = true
  print("[KTL] daily begin day=", today_int())
  _on_begin()

func _on_begin():
  reset_run()

func toast(msg):
  ui.toast_label.text = msg
  ui.toast.modulate.a = 1.0
  toast_t = 1.8

func reset_run():
  ST.phase = "play"; ST.th = 0.0; ST.y = 0.0; ST.vy = 0.0; ST.grounded = true
  # the door swings shut behind the keeper - the night is outside now
  if tower.has("door_panel"):
    tower.door_panel.rotation.y = 0.5
    if DOORSHUT:  # debug: skip the swing for capture
      tower.door_panel.rotation.y = 0.0
    if not DOOROPEN:  # DOOROPEN holds the door ajar for capture
      var dtw = create_tween()
      dtw.tween_interval(0.35)
      # heavy wood: swing a breath PAST shut; the frame throws it back once
      dtw.tween_property(tower.door_panel, "rotation:y", -0.045, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
      dtw.tween_callback(func(): sfx("land", -13.0, 0.62); print("[KTL] door shut"))
      dtw.tween_property(tower.door_panel, "rotation:y", 0.0, 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
      dtw.tween_callback(func(): sfx("clink", -19.0, 0.85); print("[KTL] door latched"))
  storm_level = storm_level_get()
  CHAPTER = sail_pending if sail_pending >= 0 else chapter_get()
  sail_pending = -1
  seed_layout()
  apply_storm_audio()
  EXT.ship.position = Vector3(-58, 0, -105)
  EXT.ship.rotation = Vector3.ZERO
  EXT.ship_turn = 0.0; EXT.belled = false
  ship_traced = false
  EXT.ship_win.scale = Vector3(0.9, 0.9, 1)
  EXT.ship_nav.scale = Vector3(0.7, 0.7, 1)
  apply_storm_identity(storm_level)
  storm_base = 0.08 * (storm_level - 1)
  gust_scale = 1.0 - 0.1 * (storm_level - 1)
  var oil_eff = START_OIL if startoil_given else 80.0 - 4.0 * (storm_level - 1)
  if arrival_oil >= 0.0:
    oil_eff = arrival_oil
    arrival_oil = -1.0
    print("[KTL] arrival oil=", oil_eff)
  print("[KTL] storm level L=", storm_level, " oil=", oil_eff, " gustx=", snapped(gust_scale, 0.01))
  ui.stormchip.text = "STORM " + roman(storm_level)
  ui.stormchip.visible = storm_level > 1
  ST.oil = oil_eff; ST.panes = 0; ST.elapsed = 0.0; ST.lowWarned = false; ST.warnedTop = false; ST.warnedGap = false; flameLow = false; ST.beats = 0; sputter_t = 0.0; sputter_n = 0; ST.eyeSeen = false
  finale_pending = storm_level == STORM_MAX and CHAPTER == TOWERS.size() - 1 and STORM_OVERRIDE == 0 and not FAST
  ST.relightT = 0.0; ST.endT = 0.0; phase2T = 0.0; fly.clear(); storm_gives_traced = false; idle_t = 0.0; look_up = 0.0; idle_traced = false; vista_dbg_done = false
  if players.has("rain") and players["rain"] != null: players["rain"].volume_db = -13.0
  ST.gust_v = 0.0; gust_t = 6.0; gust_pending = 0.0; charge_t = 0.0; charge_move = 0.0; charge_jolted = false; squall_t = 0.0; squall_dir = 0.0; squall_mag = 0.0; gap_air = false; gap_cleared = false; gap_glow = 0.0; balcony_traced = false; wind_marks.clear()
  stick_id = -1; stick_x = 0.0; peek_id = -1  # no stale touch survives a restart
  for i in panes.size():
    panes[i].got = false
    panes[i].node.visible = true
    var hc2 = PANE_COLORS[i % PANE_COLORS.size()]
    ui.pips[i].color = Color(hc2.r, hc2.g, hc2.b, 0.22)
  for k in tower.lens_panes.size():
    tower.lens_panes[k].visible = not (k in MISSING)
    tower.lens_panes[k].material_override.emission_enabled = false
  tower.core.material_override = mat_glow(Color(0.08,0.086,0.11), 1.0)
  tower.core_glow.modulate.a = 0.0
  tower.lamp_light.light_energy = 0.0
  tower.beam_group.visible = false
  tower.beam_mat.albedo_color.a = 0.0
  ui.dim.color.a = 0.0
  ui.title.visible = false; ui.end.visible = false; ui.fail.visible = false; ui.map.visible = false; ui.cross.visible = false
  EXT.root.visible = false
  for wg in EXT.win_glows:
    wg.core.modulate.a = 0.0; wg.halo.modulate.a = 0.0; wg.traced = false
  tower_root.visible = true
  lantern.visible = true
  wenv.environment = env_tower
  if players.has("drone"): players.drone.stop()
  # first-run touch hint: the faint stick reads decorative until it is named
  var hint_was_pending = is_touch and not touch_hint_done
  if is_touch and not touch_hint_done:
    touch_hint_done = true
    toast("DRAG THE LEFT SIDE TO CLIMB")
    var stw = create_tween()
    stw.tween_property(ui.stick, "color:a", 0.42, 0.5)
    stw.tween_property(ui.stick, "color:a", 0.14, 0.5)
    stw.tween_property(ui.stick, "color:a", 0.42, 0.5)
    stw.tween_property(ui.stick, "color:a", 0.14, 0.6)
    print("[KTL] touch hint shown")
  if CHAPTER > 0 and not hint_was_pending:
    toast(tower_id().name + " - STORM " + roman(storm_level))
    print("[KTL] tower boot name=", tower_id().name, " chapter=", CHAPTER)
  elif storm_level > 1 and not hint_was_pending:
    toast("STORM " + roman(storm_level) + " - THE SEA IS HIGHER")
    print("[KTL] storm toast lvl=", storm_level)
  if daily_mode and not hint_was_pending:
    toast("TODAY'S CLIMB - THE SEA SHIFTED")
  print("[KTL] begin")
  motif_play(1)  # the keeper hums the first note as she sets out

func ignite():
  sfx("ignite", -4.0)
  buzz([20, 40, 20, 40, 60])
  loop_sfx("drone", -16.0)
  tower.core.material_override = mat_glow(Color(1.0,0.91,0.72), 2.2)
  tower.core_glow.modulate.a = 0.95
  tower.lamp_light.light_energy = 5.5
  for p in tower.lens_panes:
    p.material_override.emission_enabled = true
    p.material_override.emission = Color(1.0, 0.79, 0.48)
    p.material_override.emission_energy_multiplier = 0.9
  tower.beam_group.visible = true
  flashV = 1.0
  print("[KTL] ignite")

func start_relight():
  ST.phase = "relight"
  ST.relightT = 0.0
  toast("THE LENS IS WHOLE")
  var idx = 0
  for slot in MISSING:
    var pr = MeshInstance3D.new()
    var pm = PrismMesh.new(); pm.size = Vector3(0.5, 0.85, 0.5)
    pr.mesh = pm; pr.material_override = mat_glow(PANE_COLORS[idx % PANE_COLORS.size()].lerp(Color(1.0,0.96,0.85), 0.15), 0.8)
    pr.position = keeper.g.position + Vector3(0, 1.2, 0)
    add_child(pr)
    fly.append({mesh=pr, t0=0.55 + idx*0.5, slot=slot, pi=idx, done=false})
    idx += 1

func fail_run():
  ST.phase = "fail"
  sfx("gutter", -4.0)
  buzz([50, 80, 50])
  var tw = create_tween()
  tw.tween_property(ui.dim, "color:a", 0.92, 1.2)
  # the lamp gutters out in visible throes before the dark takes the stair
  var ltw = create_tween()
  ltw.tween_property(lantern, "light_energy", 0.3, 0.3)
  ltw.tween_property(lantern, "light_energy", 1.1, 0.07)
  ltw.tween_property(lantern, "light_energy", 0.12, 0.22)
  ltw.tween_property(lantern, "light_energy", 0.65, 0.06)
  ltw.tween_property(lantern, "light_energy", 0.0, 0.45)
  await get_tree().create_timer(1.3).timeout
  lantern.visible = false
  keeper.lglow.modulate.a = 0.0
  # the fail card owns up to how close the climb got
  var flabels = []
  _collect_labels(ui.fail, flabels)
  if flabels.size() > 1:
    flabels[1].text = "THE OIL RAN OUT ON THE STAIR - " + str(ST.panes) + " OF 5 PANES LIT"
  if storm_level > 1:
    storm_level_set(1)
    var calm_was = calm_flag_get()
    calm_flag_set(0)
    if flabels.size() > 1:
      flabels[1].text += " - THE STORM TAKES THE STREAK"
    print("[KTL] storm level reset calm_taken=", calm_was)
  if flabels.size() > 1: print("[KTL] fail card: ", flabels[1].text)
  if ST.phase == "fail": ui.fail.visible = true
  print("[KTL] fail panes=", ST.panes)

func store_get(key):
  if not OS.has_feature("web"): return ""
  var ls = JavaScriptBridge.get_interface("localStorage")
  if ls == null: return ""
  var v = ls.getItem(str(key))
  return "" if v == null else str(v)
func store_set(key, val):
  if not OS.has_feature("web"): return
  var ls = JavaScriptBridge.get_interface("localStorage")
  if ls == null: return
  ls.setItem(str(key), str(val))

func best_time():
  var v = store_get("ktl_best")
  return float(v) if v != "" else 0.0

func daily_best():
  # the daily best is keyed to the day it was run: "yyyymmdd:seconds"
  var v = store_get("ktl_daily_best")
  var parts = v.split(":")
  if parts.size() != 2 or int(parts[0]) != today_int(): return 0.0
  return float(parts[1])

func daily_best_set(t):
  if STORM_OVERRIDE > 0 or FAST:
    print("[KTL] daily best write guarded (debug)")
    return
  store_set("ktl_daily_best", str(today_int()) + ":" + str(t))
  print("[KTL] daily best set=", fmt_time(t), " day=", today_int())

func daily_log_get():
  return store_get("ktl_daily_log")
func daily_log_bank():
  if STORM_OVERRIDE > 0 or FAST: return  # debug runs never bank the habit
  if not OS.has_feature("web"): return
  var t = str(today_int())
  var days = Array(daily_log_get().split(",", false))
  if t in days: return
  days.append(t)
  while days.size() > 31: days.pop_front()
  store_set("ktl_daily_log", ",".join(days))
  print("[KTL] daily log banked day=", t, " n=", days.size())
func day_index(yint):
  var y = yint / 10000
  var m = (yint / 100) % 100
  var d = yint % 100
  if m < 1 or m > 12 or d < 1 or d > 31: return -1  # guard: a malformed day must never become a valid index
  return int(Time.get_unix_time_from_datetime_string("%04d-%02d-%02dT00:00:00" % [y, m, d]) / 86400.0)
func daily_streak():
  var raw = daily_log_get()
  if raw == "": return 0
  var idx = {}
  for ds in raw.split(",", false):
    idx[day_index(int(ds))] = true
  var a0 = day_index(today_int())
  if not idx.has(a0): a0 -= 1  # today unplayed: the streak is still alive, anchored yesterday
  var n = 0
  while idx.has(a0 - n): n += 1
  return n

func roman(n):
  return ["I", "II", "III", "IV", "V"][clampi(n, 1, 5) - 1]

func storm_level_get():
  if STORM_OVERRIDE > 0: return STORM_OVERRIDE
  var v = store_get("ktl_storm")
  return clampi(int(v) if v != "" else 1, 1, STORM_MAX)

func chapter_get():
  if CHAPTER_OVERRIDE >= 0: return clampi(CHAPTER_OVERRIDE, 0, TOWERS.size() - 1)
  var v = store_get("ktl_chapter")
  return clampi(int(v) if v != "" else 0, 0, TOWERS.size() - 1)

func storm_level_set(n):
  if STORM_OVERRIDE > 0: return  # debug runs never touch the stored streak
  store_set("ktl_storm", clampi(n, 1, STORM_MAX))

func storms_held_get():
  # the capstone tally: how many times the highest storm has been held
  var v = store_get("ktl_held")
  return maxi(0, int(v) if v != "" else 0)

func storms_held_set(n):
  if STORM_OVERRIDE > 0: return  # debug runs never touch the tally
  store_set("ktl_held", maxi(0, n))

func calm_flag_get():
  # the calm sea is EARNED: set only when the highest storm is banked,
  # cleared when a fail takes the streak back to level I
  var v = store_get("ktl_calm")
  return int(v) if v != "" else 0

func calm_flag_set(n):
  if STORM_OVERRIDE > 0: return  # debug runs never touch the calm flag
  store_set("ktl_calm", clampi(n, 0, 1))

func finale_get():
  var v = store_get("ktl_finale")
  return maxi(0, int(v) if v != "" else 0)
func finale_set(n):
  if STORM_OVERRIDE > 0 or FAST: return  # debug runs never bank the finale
  store_set("ktl_finale", clampi(n, 0, 1))

func chapter_set(n):
  # the voyage unlock: earned only in a real run - debug runs never write it,
  # and the stored voyage only moves forward (sailing back is session-only)
  if STORM_OVERRIDE > 0 or FAST:
    print("[KTL] chapter write guarded (debug)")
    return
  if not OS.has_feature("web"): return
  n = clampi(n, 0, TOWERS.size() - 1)
  if n <= chapter_get(): return
  store_set("ktl_chapter", n)
  print("[KTL] chapter set=", n)

func win_run():
  ST.phase = "won"
  if daily_mode:
    daily_log_bank()
  var prev = daily_best() if daily_mode else best_time()
  var is_best = OS.has_feature("web") and STORM_OVERRIDE == 0 and not FAST and (prev <= 0.0 or ST.elapsed < prev)
  if is_best:
    if daily_mode:
      daily_best_set(ST.elapsed)
      print("[KTL] new daily best ", fmt_time(ST.elapsed))
    else:
      store_set("ktl_best", ST.elapsed)
      print("[KTL] new best ", fmt_time(ST.elapsed))
  var next_level = mini(storm_level + 1, STORM_MAX)
  var held_now = 0
  if storm_level == STORM_MAX and STORM_OVERRIDE == 0 and not FAST:
    # the capstone: holding the highest storm banks it and the sea quiets back to I
    held_now = storms_held_get() + 1
    storms_held_set(held_now)
    calm_flag_set(1)
    next_level = 1
    print("[KTL] storm held total=", held_now, " calm earned")
  storm_level_set(next_level)
  print("[KTL] storm level next=", next_level)
  var finale_now = held_now > 0 and CHAPTER == TOWERS.size() - 1
  if finale_now:
    finale_set(1)
    print("[KTL] finale - the last light held")
  end_to_coast = held_now > 0 and (CHAPTER < TOWERS.size() - 1 or finale_now)
  ui.end_btn.text = "SEE THE LIGHTS" if finale_now else ("SEE THE COAST" if end_to_coast else "KEEP IT AGAIN")
  var sub = ui.end.find_child("", true, false)
  var labels = []
  _collect_labels(ui.end, labels)
  if labels.size() > 1:
    var climb_word = "TODAY'S CLIMB TOOK " if daily_mode else "THE CLIMB TOOK "
    if is_best:
      labels[1].text = climb_word + fmt_time(ST.elapsed) + (" - A NEW DAILY BEST" if daily_mode else " - A NEW BEST")
    elif prev > 0.0:
      labels[1].text = climb_word + fmt_time(ST.elapsed) + (" - TODAY'S BEST " if daily_mode else " - BEST ") + fmt_time(prev)
    if daily_mode:
      var stn = daily_streak()
      if stn >= 2:
        labels[1].text += " - " + str(stn) + " DAYS RUNNING"
        print("[KTL] daily win streak=", stn)
        if stn % 7 == 0:
          var wk = stn / 7
          var wword = ["A", "TWO", "THREE", "FOUR"][mini(wk, 4) - 1] if wk <= 4 else str(wk)
          labels[1].text += " - " + wword + (" WEEK" if wk == 1 else " WEEKS") + " OF LIGHT"
          print("[KTL] daily milestone weeks=", wk, " streak=", stn)
    else:
      labels[1].text = climb_word + fmt_time(ST.elapsed) + " - 5 PANES"
    if storm_level < STORM_MAX:
      labels[1].text += " - STORM " + roman(next_level) + " AWAITS"
    else:
      labels[1].text += " - THE HIGHEST STORM HELD"
      if held_now > 0:
        labels[1].text += " - THE SEA QUIETS"
        if finale_now:
          labels[1].text += " - THE LIGHTS ALL BURN"
        elif end_to_coast:
          labels[1].text += " - THE COAST WAITS"
    print("[KTL] win card: ", labels[1].text)
  # the tune extends at every win; its last note exists only at the capstone
  motif_play(4 if held_now > 0 else 3)
  ui.end.visible = true
  print("[KTL] won elapsed=", ST.elapsed, " is_best=", is_best)

func _collect_labels(n, out):
  for c in n.get_children():
    if c is Label: out.append(c)
    _collect_labels(c, out)

func fmt_time(t):
  var m = int(t) / 60
  var s = int(t) % 60
  return str(m) + ":" + ("0" if s < 10 else "") + str(s)

func auto_dir():
  if ST.phase != "play": return 0.0
  if ST.y < 0.6 and ST.th > 0.25 and floor_at(ST.th, ST.y) < 0.05: return -1.0  # fell to the entrance floor - walk back to the stair base
  var target = 20.4
  for p in panes:
    if not p.got:
      target = p.th
      break
  var d = target - ST.th
  var dir = 0.0
  if abs(d) > 0.06: dir = sign(d)
  if ST.grounded and dir > 0:
    var ahead = floor_at(ST.th + 0.35, ST.y + 0.3)
    if ST.y - ahead > 0.9: press_jump()
  return dir

var trace_t = 0.0
func clouds_step(dt):
  for i4 in EXT.clouds.size():
    var c3 = EXT.clouds[i4]
    c3.position.x += dt * (0.6 + i4 * 0.15)
    if c3.position.x > 110: c3.position.x = -110

func _process(dt):
  if PERF:
    perf_acc.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
    perf_t += dt
    if perf_t >= 5.0:
      var pa = perf_acc.duplicate()
      pa.sort()
      var p95 = pa[mini(int(pa.size() * 0.95), pa.size() - 1)]
      var pavg = 0.0
      for v in pa: pavg += v
      pavg /= max(1, pa.size())
      print("[KTL] perf window n=", pa.size(), " avg=", snapped(pavg, 0.01), " p95=", snapped(p95, 0.01), " ms")
      perf_acc.clear()
      perf_t = 0.0
  dt = min(dt, 0.05) * (3.0 if FAST else 1.0)
  if AUTO:
    trace_t += dt
    if trace_t > (0.35 if FINECAP else 2.0):
      trace_t = 0.0
      print("[KTL] trace phase=", ST.phase, " th=", snapped(ST.th,0.01), " y=", snapped(ST.y,0.01), " oil=", int(ST.oil), " panes=", ST.panes)
  var t_now = Time.get_ticks_msec() / 1000.0
  # thunder + lightning: the flash comes first, the rumble arrives late by
  # distance (near strike = short gap, louder, sharper; far = long gap, soft, low)
  # storm escalation: the higher the climb, the worse the storm. Strikes come
  # more often and the wind swell rises with altitude (still soft - sound bar).
  var storm_h = clamp(ST.y / 19.0 + storm_base, 0.0, 1.0)
  if ST.phase == "play":
    storm_h = clamp(storm_h - 0.55 * exp(-pow(ST.th - 14.5, 2.0) / 2.5), 0.0, 1.0)  # the eye of the storm
  thunder_t -= dt
  if thunder_t <= 0:
    thunder_t = randf_range(lerp(7.0, 3.2, storm_h), lerp(16.0, 7.5, storm_h)) / tower_id().spark / (0.75 + 0.13 * storm_level_get())  # c131: higher storms flash more
    flashV = 1.0
    flash2_armed = true
    var dist = randf()
    thunder_pending = 0.5 + dist * 1.7
    thunder_vol = -8.0 - dist * 6.0
    thunder_pitch = 1.05 - dist * 0.2
    shake_cur = max(shake_cur, 1.0 - dist)
    print("[KTL] lightning delay=", snapped(thunder_pending, 0.01), " next=", snapped(thunder_t, 0.01), " h=", snapped(storm_h, 0.01), " shake=", snapped(1.0 - dist, 0.01))
    if tower_id().charge > 0.0 and dist < 0.35 and ST.phase == "play":
      charge_t = 2.5; charge_move = 0.0; charge_jolted = false
      sfx("sputter", -17.0, 0.5)  # the shell crackles - brace or pay static
      print("[KTL] static charge window=2.5 dist=", snapped(dist, 0.01))
  if players.has("wind"):
    # the climb buys exposure: the wind bed lifts and thins with altitude
    var alt = clamp(ST.y / 19.0, 0.0, 1.0)
    players.wind.volume_db = -17.0 + 4.0 * storm_h + 3.0 * alt
    players.wind.pitch_scale = 1.0 + 0.08 * alt
    for mark in [5.0, 10.0, 15.0]:
      if ST.phase == "play" and ST.y > mark and not wind_marks.has(mark):
        wind_marks[mark] = true
        print("[KTL] wind alt y=", snapped(ST.y, 0.1), " db=", snapped(players.wind.volume_db, 0.1), " alt=", snapped(alt, 0.01), " pitch=", snapped(players.wind.pitch_scale, 0.01))
  if players.has("rain"):
    players.rain.volume_db = -13.0 + 2.0 * gust_vis
  # the air itself cools with altitude - ambient shifts bluer and dimmer and
  # the fog thickens as the storm builds, then eases again through the eye
  env_tower.ambient_light_color = Color(0.576, 0.643, 0.769).lerp(Color(0.40, 0.48, 0.66), storm_h)
  env_tower.ambient_light_energy = 0.75 - 0.22 * storm_h
  env_tower.fog_density = 0.018 + 0.010 * storm_h
  if storm_h > 0.75 and not ambient_hi_traced:
    ambient_hi_traced = true
    print("[KTL] ambient cold h=", snapped(storm_h, 0.01))
  elif storm_h < 0.3 and ambient_hi_traced:
    ambient_hi_traced = false
  # wind gusts push the keeper along the stair - the storm you feel, stronger
  # with altitude. Modest next to walk speed (OMEGA 1.2), so it costs footing
  # and seconds, never control.
  gust_t -= dt
  # the storm warns before it shoves: a rising whistle ~0.85s ahead of the push,
  # so a braced player can stop walking. the hit lands with the same direction.
  if gust_pending > 0.0:
    gust_pending -= dt
    if gust_pending <= 0.0 and ST.phase == "play":
      ST.gust_v = randf_range(0.25, 0.5) * (0.4 + 0.6 * storm_h) * tower_id().gust * gust_dir
      sfx("gust", -13.0 + 2.0 * storm_h, randf_range(0.9, 1.1) * (1.0 - 0.03 * (storm_level - 1)))
      gust_vis = 1.0
      print("[KTL] gust hits dir=", gust_dir, " v=", snapped(ST.gust_v, 0.01), " h=", snapped(storm_h, 0.01))
      if tower_id().squall > 0.0:
        squall_t = 1.2; squall_dir = -gust_dir; squall_mag = abs(ST.gust_v) * tower_id().squall
        sfx("gust", -19.0, 1.15)  # the answering whistle - the lull is not the all-clear
        print("[KTL] squall gust armed back-dir=", squall_dir, " mag=", snapped(squall_mag, 0.01), " lull=1.2")
  # EMBER setpiece: the squall's second act - a stronger reverse shove after the lull
  if squall_t > 0.0:
    squall_t -= dt
    if squall_t <= 0.0:
      squall_t = 0.0
      if ST.phase == "play":
        ST.gust_v = squall_mag * squall_dir
        gust_vis = 1.0
        sfx("gust", -12.0 + 2.0 * storm_h, randf_range(0.85, 1.0))
        print("[KTL] squall back-gust dir=", squall_dir, " v=", snapped(ST.gust_v, 0.01))
  if gust_t <= 0 and ST.phase == "play" and gust_pending <= 0.0:
    gust_t = randf_range(lerp(11.0, 6.0, storm_h) * gust_scale, lerp(17.0, 9.0, storm_h) * gust_scale) / tower_id().gust
    gust_dir = 1.0 if randf() < 0.5 else -1.0
    gust_pending = 0.85
    sfx("gust", -19.0, 1.3)  # the warning whistle - quieter, higher
    print("[KTL] gust warning dir=", gust_dir)
  # distant foghorn, rare and soft - the world beyond the tower
  horn_t -= dt
  if horn_t <= 0 and ST.phase in ["title", "play", "relight"]:
    horn_t = randf_range(40.0, 75.0)
    sfx("horn", -18.0, randf_range(0.94, 1.0))
    print("[KTL] horn")
  if thunder_pending > 0.0:
    thunder_pending -= dt
    if thunder_pending <= 0.0:
      sfx("thunder", thunder_vol, thunder_pitch)
      print("[KTL] thunder vol=", int(thunder_vol))
  if flash2_armed and flashV < 0.45:
    flashV = max(flashV, 0.6)  # second strobe of the same strike
    flash2_armed = false
  if flashV > 0.01: flashV *= pow(0.02, dt)
  else: flashV = 0.0
  flash_light.light_energy = flashV * 2.0
  if FLASHHOLD: flashV = 0.85
  # lightning spills through the glass: a bright veil flares over every window
  if tower.has("win_flash"):
    for fm2 in tower.win_flash:
      fm2.albedo_color.a = min(flashV, 1.0) * 0.7
  # window rain scroll
  gust_vis *= pow(0.1, dt)
  # the storm breathes through the open windows: rain and surf swell as the keeper passes
  if ST.phase == "play" and tower.has("win_pos"):
    var swell = 0.0
    for wp in tower.win_pos:
      var dth = abs(ST.th - wp[0]) * R_SHELL
      var dy = abs((ST.y + 1.2) - wp[1])
      var dd = sqrt(dth * dth + dy * dy)
      swell = max(swell, clampf(1.0 - dd / 5.0, 0.0, 1.0))
    # the balcony door opens to the storm too - rain and surf swell as you pass it
    var bdth = abs(ST.th - 7.6) * R_SHELL
    var bdd = sqrt(bdth * bdth + pow((ST.y + 1.2) - 9.1, 2.0))
    swell = max(swell, clampf(1.0 - bdd / 5.0, 0.0, 1.0))
    swell = swell * swell * 4.0
    if players.get("rain"): players["rain"].volume_db = base_rainv + swell
    if players.get("surf"): players["surf"].volume_db = base_surfv + swell * 0.7
    if abs(swell - win_swell_prev) > 0.5:
      win_swell_prev = swell
      print("[KTL] window swell +", snapped(swell, 0.1), " dB th=", snapped(ST.th, 0.1))
  if GUSTHOLD and ST.phase == "play": gust_vis = 1.0  # debug: hold the gust visuals for capture
  for m in tower.win_rain:
    m.uv1_offset.y += dt * 0.9 * (1.0 + 1.4 * gust_vis)
    m.uv1_offset.x += dt * 0.55 * gust_vis
  if tower.has("win_drips"):
    for dm in tower.win_drips:
      dm.m.uv1_offset.y += dt * 0.35 * (1.0 + 1.2 * gust_vis)
  # toast fade
  if toast_t > 0:
    toast_t -= dt
    if toast_t <= 0: ui.toast.modulate.a = 0

  if ST.phase == "title":
    if win_swell_prev != 0.0:
      win_swell_prev = 0.0
      if players.get("rain"): players["rain"].volume_db = base_rainv
      if players.get("surf"): players["surf"].volume_db = base_surfv
    title_t += dt
    if title_t - title_audio_t > 0.5:
      title_audio_t = title_t
      var lvl_now = storm_level_get()
      var calm_now = lvl_now == 1 and storms_held_get() > 0 and calm_flag_get() == 1
      if lvl_now != title_lvl or calm_now != calm_sea:
        title_lvl = lvl_now
        calm_sea = calm_now
        apply_storm_audio()
        apply_storm_identity(title_lvl, true)
        if calm_sea:
          print("[KTL] calm sea held=", storms_held_get())
        print("[KTL] title storm lvl=", title_lvl, " rainx=", snapped((0.85 + 0.15 * title_lvl) * (0.8 if calm_sea else 1.0), 0.01))
    var rainx = 0.85 + 0.15 * title_lvl
    if calm_sea:
      rainx *= 0.8
    # the held keeper's reward drifts by: the distant ship crosses the visible horizon
    if calm_sea:
      EXT.ship.visible = true
      EXT.ship_win.scale = Vector3(2.2, 2.2, 1)
      EXT.ship_nav.scale = Vector3(1.6, 1.6, 1)
      var ship_z = -340.0 if SHIPZ == 0.0 else -SHIPZ
      EXT.ship.position = Vector3(-70.0 + fmod(title_t * 0.4, 55.0), 0.12 + sin(title_t * 0.8) * 0.06, ship_z)
      if title_t - ship_trace_t > 3.0:
        ship_trace_t = title_t
        print("[KTL] calm ship at screen ", cam.unproject_position(EXT.ship.position), " z=", ship_z)
    # the storm lives behind the card: rain, flash-caught rain, surf foam, cloud drift
    EXT.rain_scroll.x += dt * 3.6 * rainx
    EXT.rain_scroll.y += dt * 26.0 * rainx
    EXT.rain_mi.position.x = -fmod(EXT.rain_scroll.x, 120.0)
    EXT.rain_mi.position.y = -fmod(EXT.rain_scroll.y, 49.0)
    EXT.rain_mat.albedo_color.a = min(1.0, 0.4 * rainx * (1.0 + 1.6 * flashV))
    for i5 in EXT.foam.size():
      var fma = EXT.foam[i5]
      fma.albedo_color.a = (0.10 + 0.07 * (0.5 + 0.5 * sin(t_now * 1.3 + i5 * 1.7))) * rainx
    clouds_step(dt)
    cam.position = Vector3(sin(t_now * 0.05) * 3.0, 4.2 + sin(t_now * 0.1) * 0.5, 28)
    cam.look_at(Vector3(8, 12, -50), Vector3.UP)
    return

  if ST.phase == "pause":
    return

  if ST.phase == "play" or ST.phase == "relight":
    var dir = 0.0
    if ST.phase == "play":
      if keys.get(KEY_A, false) or keys.get(KEY_LEFT, false): dir -= 1
      if keys.get(KEY_D, false) or keys.get(KEY_RIGHT, false): dir += 1
      if abs(stick_x) > 0.15: dir = stick_x
      if AUTO: dir = auto_dir()
    # idle: after a still stretch the keeper lifts the lamp and looks up the stair
    if ST.phase == "play" and dir == 0.0 and ST.grounded:
      idle_t += dt
    else:
      if idle_t >= 4.5: idle_traced = false
      idle_t = 0.0
    look_up = lerp(look_up, 1.0 if idle_t > 4.5 else 0.0, min(1.0, dt * 2.5))
    if look_up > 0.9 and not idle_traced:
      idle_traced = true
      print("[KTL] idle look up th=", snapped(ST.th, 0.1))
    var OMEGA = 1.2
    var gv = ST.gust_v if (ST.phase == "play" and ST.grounded) else 0.0  # wind pushes footing, never flight
    ST.th = max(0.0, ST.th + (dir * OMEGA + gv) * dt)
    ST.gust_v = move_toward(ST.gust_v, 0.0, dt * 0.9)
    if dir != 0:
      ST.faceDir = sign(dir)
      ST.walkPh += dt * 9
      ST.stepT -= dt
      if ST.grounded and ST.stepT <= 0:
        sfx("step", -14.0)
        ST.stepT = 0.30
    # BASALT setpiece: keep moving through charged air and static snaps;
    # freeze through the window - the gust-brace grammar - and it grounds out
    if charge_t > 0.0 and ST.phase == "play":
      charge_t -= dt
      if dir != 0.0: charge_move += dt
      if charge_move >= 0.5 and not charge_jolted:
        charge_jolted = true
        ST.oil = max(ST.oil - 2.0, 0.0)
        ST.gust_v = -ST.faceDir * 0.35
        sfx("clink", -12.0, 0.55)
        print("[KTL] static jolt oil=", snapped(ST.oil, 0.1), " push=", -ST.faceDir * 0.35)
      if charge_t <= 0.0:
        if not charge_jolted:
          print("[KTL] static out move=", snapped(charge_move, 0.01), " (0 = braced, <0.5 = grounded)")
        charge_t = 0.0; charge_move = 0.0; charge_jolted = false
    var fl = floor_at(ST.th, ST.y)
    if ST.grounded:
      if fl < ST.y - 0.55:
        ST.grounded = false; ST.vy = 0.0; ST.coyote = 0.10
      else:
        ST.y = fl
    if not ST.grounded:
      ST.coyote -= dt
      ST.vy -= 24.0 * dt
      ST.y += ST.vy * dt
      if ST.th > GAP[0] - 0.1 and ST.th < GAP[1] + 0.1: gap_air = true
      var fl2 = floor_at(ST.th, ST.y + 0.3)
      if ST.vy <= 0 and ST.y <= fl2:
        ST.y = fl2; ST.vy = 0.0; ST.grounded = true
        sfx("land", -10.0)
        buzz(8)
        # the made-it beat: clearing the stair gap earns a soft low note and a
        # brief lantern bloom - the scariest jump deserves a payoff
        if gap_air and ST.th > GAP[1] and not gap_cleared:
          gap_cleared = true
          gap_glow = 1.0
          sfx("chime1", -15.0, 0.75)
          buzz(20)
          print("[KTL] gap cleared th=", snapped(ST.th, 0.1))
        gap_air = false
        squashV = 0.78
        dust_t = 0.45
        print("[KTL] land squash th=", snapped(ST.th, 0.1))
        if fl2 < 0.5 and ST.th > 1.5:
          toast("THE STAIR IS BEHIND YOU")
          print("[KTL] fell th=", snapped(ST.th, 0.1))
    if jumpBuf > 0:
      jumpBuf -= dt
      if ST.grounded or ST.coyote > 0:
        ST.grounded = false; ST.coyote = 0.0; ST.vy = 8.4; jumpBuf = 0.0
        print("[KTL] JUMP fired")
        sfx("jump", -10.0)
        squashV = 1.14
    if ST.phase == "play":
      ST.elapsed += dt
      ST.oil -= dt
      groan_t -= dt
      if groan_t <= 0.0:
        groan_t = randf_range(16.0, 32.0) * (1.0 - 0.12 * (storm_level - 1))
        if storm_level >= 3:
          sfx("groan", -21.0, randf_range(0.85, 1.1) * tower_id().groan)
          print("[KTL] tower groans lvl=", storm_level, " t=", snapped(ST.elapsed, 0.1))
      if DROPTEST and not dropped and ST.elapsed > 1.0:  # debug: drop the keeper into the stair gap
        dropped = true
        ST.th = 10.15; ST.y = 12.0; ST.vy = 0.0; ST.grounded = false
      var beat_th = [6.0, 12.0, 17.0]
      var beat_msg = ["THE VILLAGE IS FAR BELOW", "THE STORM IS THICK HERE", "THE LIGHT IS NEAR"]
      if ST.beats < 3 and ST.th > beat_th[ST.beats]:
        print("[KTL] beat ", ST.beats + 1, " th=", snapped(ST.th, 0.1), " msg=", beat_msg[ST.beats])
        toast(beat_msg[ST.beats])
        ST.beats += 1
      if not ST.eyeSeen and abs(ST.th - 14.5) < 0.35:
        ST.eyeSeen = true
        toast("THE AIR GOES STILL")
        print("[KTL] eye th=", snapped(ST.th, 0.1), " h=", snapped(storm_h, 0.01))
      if ST.oil < 16 and not ST.lowWarned:
        ST.lowWarned = true
        toast("THE OIL IS LOW")
        ui.oilfill.color = Color(0.69, 0.227, 0.133)
        sfx("gutter", -15.0, 1.35)  # a quiet cough from the lamp
        print("[KTL] lowoil")
      if ST.oil < 16 and ST.oil > 0:
        sputter_t -= dt
        if sputter_t <= 0:
          sputter_t = randf_range(0.3, 0.9)
          sfx("sputter", -16.0, randf_range(0.8, 1.3))
          sputter_n += 1
          if sputter_n <= 3: print("[KTL] sputter n=", sputter_n, " oil=", snapped(ST.oil, 0.1))
      if ST.oil <= 0:
        ST.oil = 0
        fail_run()
    ui.oilfill.anchor_right = clamp(ST.oil / 80.0, 0.0, 1.0)
    var vg = clamp((20.0 - ST.oil) / 20.0, 0.0, 1.0)
    if VIGHOLD: vg = 0.82
    ui.vignette.modulate.a = vg * 0.85 * (0.9 + 0.1 * sin(t_now * 2.4)) if ST.phase == "play" else 0.0
    if vg > 0.5 and not vignette_traced:
      vignette_traced = true
      print("[KTL] vignette closing oil=", snapped(ST.oil, 0.1))
    elif vg < 0.2 and vignette_traced:
      vignette_traced = false
    ui.oilfill.modulate.a = 0.55 + 0.45 * (0.5 + 0.5 * sin(t_now * 6.0)) if ST.oil < 16.0 else 1.0
    # pane pickup
    if ST.phase == "play":
      var px = R_SHELL * cos(ST.th); var pz = R_SHELL * sin(ST.th)
      for i in panes.size():
        var p = panes[i]
        if p.got: continue
        var d2 = Vector2(px - p.node.position.x, pz - p.node.position.z).length_squared() + pow(ST.y + 1.0 - p.node.position.y, 2)
        if d2 < 1.5:
          p.got = true
          p.node.visible = false
          ST.panes += 1
          ST.oil = min(ST.oil + 5.0, 95.0)
          ui.pips[i].color = PANE_COLORS[i % PANE_COLORS.size()]
          sfx("chime" + str(ST.panes), -6.0)
          motif_play(2)  # every pane lit answers with the music-box cell
          buzz(15)
          # the earned pip answers the chime - the HUD takes the pickup
          var ptw = create_tween()
          ptw.tween_property(ui.pips[i], "modulate:a", 0.25, 0.22)
          ptw.tween_property(ui.pips[i], "modulate:a", 1.0, 0.22)
          ptw.tween_property(ui.pips[i], "modulate:a", 0.25, 0.22)
          ptw.tween_property(ui.pips[i], "modulate:a", 1.0, 0.25)
          print("[KTL] pip pulse i=", i)
          var bs = []
          for bi in 7:
            var sp = Sprite3D.new()
            sp.texture = tower.glow_tex
            var hue2 = PANE_COLORS[i % PANE_COLORS.size()]
            sp.modulate = Color(hue2.r, hue2.g, hue2.b, 0.95)
            sp.scale = Vector3(0.35, 0.35, 1) * randf_range(0.7, 1.3)
            sp.position = p.node.position + Vector3(randf_range(-0.15, 0.15), randf_range(-0.1, 0.2), randf_range(-0.15, 0.15))
            tower_root.add_child(sp)
            bs.append({n=sp, v=Vector3(randf_range(-1.6, 1.6), randf_range(1.2, 3.0), randf_range(-1.6, 1.6))})
          bursts.append({parts=bs, t=0.0})
          toast("THE LAST PANE" if ST.panes == 5 else "PANE RECOVERED - +5S OIL")
          print("[KTL] pane ", ST.panes, " chime=chime", ST.panes, " th=", snapped(ST.th,0.1), " y=", snapped(ST.y,0.1))
      for d in drops:
        if d.got: continue
        var dd = Vector2(px - d.node.position.x, pz - d.node.position.z).length_squared() + pow(ST.y + 1.0 - d.node.position.y, 2)
        if dd < 1.2:
          d.got = true
          d.node.visible = false
          ST.oil = min(ST.oil + 8.0, 95.0)
          sfx("sip", -8.0)
          toast("OIL DROP - +8S OIL")
          print("[KTL] drop +8 oil=", snapped(ST.oil, 0.1), " th=", snapped(d.th, 0.1))
      if not ST.warnedGap and ST.th > 9.55 and ST.th < GAP[0]:
        ST.warnedGap = true
        toast("A STAIR IS MISSING - JUMP")
        if is_touch:
          var jtw = create_tween()
          jtw.tween_property(ui.jumpb, "modulate:a", 0.3, 0.28)
          jtw.tween_property(ui.jumpb, "modulate:a", 1.0, 0.28)
          jtw.tween_property(ui.jumpb, "modulate:a", 0.3, 0.28)
          jtw.tween_property(ui.jumpb, "modulate:a", 1.0, 0.3)
          print("[KTL] gap nudge pulses jump button")
        print("[KTL] gap nudge th=", snapped(ST.th, 0.1))
      if ST.th >= 19.35:
        if ST.panes >= 5:
          start_relight()
        elif not ST.warnedTop:
          ST.warnedTop = true
          toast("THE LENS IS SHORT " + str(5 - ST.panes) + " PANES")
          await get_tree().create_timer(2.6).timeout
          ST.warnedTop = false
    # keeper pose
    var kg = keeper.g
    kg.position = Vector3(R_SHELL * cos(ST.th), ST.y, R_SHELL * sin(ST.th))
    # the lantern's contact shadow: grounds the keeper, and on a jump it stays
    # on the step below - separating and fading so airborne height reads
    if kshadow == null:
      kshadow = Sprite3D.new()
      kshadow.texture = tower.glow_tex
      kshadow.shaded = false
      kshadow.rotation.x = -PI / 2.0
      add_child(kshadow)
    var ksh_floor = floor_at(ST.th, ST.y + 0.3)
    ksh_h = max(0.0, ST.y - ksh_floor)
    kshadow.visible = ST.phase == "play" or ST.phase == "relight"
    kshadow.position = Vector3(R_SHELL * cos(ST.th), ksh_floor + 0.04, R_SHELL * sin(ST.th))
    kshadow.modulate = Color(0, 0, 0, 0.42 * clamp(1.0 - ksh_h / 2.6, 0.0, 1.0))
    kshadow.scale = Vector3(1, 1, 1) * (1.15 + ksh_h * 0.3)
    kg.rotation.y = -ST.th - PI/2.0 + (PI/2.0 if ST.faceDir > 0 else -PI/2.0)
    kg.rotation.x = -gust_dir * gust_vis * 0.14 * ST.faceDir  # lean into the gust
    # wind streaks stream with the gust, invisible in calm air
    for wsd in tower.wind_streaks:
      var wsn = wsd.n
      var wth = ST.th + sin(wsd.ph * 7.0) * 1.6 + t_now * (2.6 + wsd.ph * 0.35) * gust_dir * gust_vis
      wsn.position = Vector3((R_SHELL - 0.35) * cos(wth), ST.y + 0.6 + sin(wsd.ph * 3.1) * 1.3 + sin(t_now * 5.0 + wsd.ph) * 0.15, (R_SHELL - 0.35) * sin(wth))
      wsn.rotation.y = -wth - PI/2.0
      wsn.material_override.albedo_color.a = 0.52 * gust_vis * (0.55 + 0.45 * sin(t_now * 9.0 + wsd.ph * 5.0))
    # landing juice: squash on touch-down, stretch on jump, dust puff at the feet
    if LANDHOLD and ST.phase == "play": squashV = 0.78; dust_t = 0.3
    if BALCONYHOLD and ST.phase == "play": ST.th = 7.34; ST.y = 7.62  # debug: stand just before the balcony door for capture
    squashV = lerp(squashV, 1.0, min(1.0, dt * 9.0))
    kg.scale = Vector3(1.0 + (1.0 - squashV) * 0.45, squashV, 1.0 + (1.0 - squashV) * 0.45)
    if dust_sp == null:
      dust_sp = Sprite3D.new()
      dust_sp.texture = tower.glow_tex
      dust_sp.modulate = Color(0.75, 0.72, 0.68, 0.0)
      add_child(dust_sp)
    if dust_t > 0.0:
      dust_t -= dt
      dust_sp.global_position = kg.position + Vector3(0, 0.25, 0)
      var dk = 1.0 - dust_t / 0.45
      dust_sp.scale = Vector3(1, 1, 1) * (0.5 + dk * 1.6)
      dust_sp.modulate.a = 0.4 * (1.0 - dk)
    else:
      dust_sp.modulate.a = 0.0
    var wob = abs(sin(ST.walkPh)) if ST.grounded else 0.0
    kg.position.y += wob * 0.05
    var sw = sin(ST.walkPh) * 0.7 * (1.0 if dir != 0 and ST.grounded else 0.0)
    keeper.legs[0].rotation.x = sw
    keeper.legs[1].rotation.x = -sw
    keeper.armL.rotation.x = -sin(ST.walkPh) * 0.4 * (1.0 if dir != 0 else 0.0)
    keeper.lamp.position.y = 0.72 + sin(ST.walkPh * 0.5) * 0.05 + 0.17 * look_up
    keeper.head.rotation.x = -0.38 * look_up
    keeper.cap.rotation.x = -0.38 * look_up
    keeper.brim.rotation.x = -0.38 * look_up
    keeper.lamp.rotation.z = sin(ST.walkPh * 0.5 + 1.0) * 0.18 * sign(ST.faceDir) - gust_dir * gust_vis * 0.3
    var lp = keeper.lamp.global_position
    lantern.global_position = lp
    var oil_frac = clamp(ST.oil / 80.0, 0.0, 1.0)
    var flick = 1.0 + sin(t_now*13.0)*0.06 + sin(t_now*31.0)*0.04 + (sin(t_now*47.0)*0.15 if oil_frac < 0.2 else 0.0)
    lantern.light_energy = (0.9 + 1.6 * oil_frac) * flick * (1.0 - 0.3 * gust_vis) * (1.0 + 0.5 * gap_glow)
    gap_glow *= pow(0.15, dt)
    keeper.lglow.modulate.a = 0.5 + 0.4 * oil_frac * flick + 0.35 * gap_glow
    var fsc = (0.5 + 0.5 * oil_frac) * (1.0 + (flick - 1.0) * 0.7)
    keeper.flame.scale = Vector3(fsc * (1.0 + 0.55 * gust_vis), fsc * (1.0 - 0.35 * gust_vis), fsc)  # wind flattens the flame
    keeper.flame.material_override.emission = Color(1.0, 0.85, 0.63).lerp(Color(1.0, 0.42, 0.22), 1.0 - oil_frac)
    keeper.lglow.scale = Vector3(1.1, 1.1, 1) * (0.6 + 0.4 * oil_frac)
    if oil_frac < 0.2 and not flameLow and ST.phase == "play":
      flameLow = true
      print("[KTL] flame low oil=", snapped(ST.oil, 0.1), " scale=", snapped(fsc, 0.01))
    # pane bursts
    var done_b = []
    for bu in bursts:
      if BURSTHOLD: bu.t = 0.25  # debug: pin mid-burst for capture
      else: bu.t += dt
      var alive = false
      for pt in bu.parts:
        pt.n.position += pt.v * dt
        if not BURSTHOLD: pt.v.y -= 5.0 * dt
        pt.n.modulate.a = max(0.0, 0.95 * (1.0 - bu.t / 0.7))
        if pt.n.modulate.a > 0.01: alive = true
      if not alive:
        for pt in bu.parts: pt.n.queue_free()
        done_b.append(bu)
    for bu in done_b: bursts.erase(bu)
    # shards shimmer - and flare as the lantern closes in (the light answers the light)
    for i2 in tower.shards.size():
      var s2 = tower.shards[i2]
      if not s2.visible: continue
      s2.rotation.y += dt * 1.4
      s2.position.y = panes[i2].y + sin(t_now * 2.0 + i2) * 0.10
      var sdth = abs(ST.th - panes[i2].th) * R_SHELL
      var sdy = abs(ST.y + 1.0 - panes[i2].y)
      var sprox = clamp(1.0 - Vector2(sdth, sdy).length() / 3.2, 0.0, 1.0)
      s2.get_child(1).modulate.a = min(1.0, (0.65 + sin(t_now * 3.0 + i2 * 2.0) * 0.25) * (1.0 + 0.8 * sprox))
      s2.get_child(1).scale = Vector3(1.7, 1.7, 1) * (1.0 + 0.5 * sprox)
      if sprox > 0.5 and not shard_flare_traced:
        shard_flare_traced = true
        print("[KTL] shard flare pane=", i2 + 1, " prox=", snapped(sprox, 0.01))
      elif sprox < 0.2 and shard_flare_traced:
        shard_flare_traced = false
    for i3 in tower.drops.size():
      var d3 = tower.drops[i3]
      if not d3.visible: continue
      d3.position.y = drops[i3].y + sin(t_now * 2.6 + i3 * 1.7) * 0.08
      var ddth = abs(ST.th - drops[i3].th) * R_SHELL
      var ddy = abs(ST.y + 1.0 - drops[i3].y)
      var dprox = clamp(1.0 - Vector2(ddth, ddy).length() / 3.0, 0.0, 1.0)
      d3.get_child(1).modulate.a = min(1.0, (0.5 + sin(t_now * 4.2 + i3 * 2.3) * 0.25) * (1.0 + 0.9 * dprox))
      d3.get_child(1).scale = Vector3(0.9, 0.9, 1) * (1.0 + 0.6 * dprox)
      if dprox > 0.5 and not drop_flare_traced:
        drop_flare_traced = true
        print("[KTL] drop flare prox=", snapped(dprox, 0.01), " th=", snapped(ST.th, 0.1))
      elif dprox < 0.2 and drop_flare_traced:
        drop_flare_traced = false
    for sc in tower.sconces:
      var dth2 = abs(ST.th - sc.th) * R_SHELL
      var dy2 = abs(ST.y + 1.0 - sc.y)
      var prox = clamp(1.0 - Vector2(dth2, dy2).length() / 2.4, 0.0, 1.0)
      sc.glow.modulate.a = 0.06 + 0.72 * prox * (0.85 + 0.15 * sin(t_now * 11.0))
      sc.glow.scale = Vector3(0.8, 0.8, 1) * (1.0 + 0.6 * prox)
    if tower.has("win_drips"):
      for dw in tower.win_drips:
        var wdth = abs(ST.th - dw.th) * R_SHELL
        var wdy = abs(ST.y + 1.0 - dw.y)
        var wprox = clamp(1.0 - Vector2(wdth, wdy).length() / 3.4, 0.0, 1.0)
        dw.m.albedo_color.a = 0.10 + 0.55 * wprox * (0.85 + 0.15 * sin(t_now * 9.0))
    if tower.has("win_lights"):
      for wl in tower.win_lights:
        if wl.kind == "village":
          wl.m.albedo_color.a = 0.45 + 0.40 * (0.5 + 0.5 * sin(t_now * 1.7 + wl.ph))
        else:
          var bl = 0.5 + 0.5 * sin(t_now * 0.9)
          wl.m.albedo_color.a = 0.10 + 0.80 * smoothstep(0.45, 0.9, bl)
    if tower.has("spill_mat"):
      tower.spill_mat.albedo_color.a = 0.4 * (0.85 + 0.15 * sin(t_now * 0.23))
      tower.beam_mat.albedo_color.a = 0.35 * (0.75 + 0.25 * sin(t_now * 0.23 + 1.2))
    # notch
    var next = null
    for p3 in panes:
      if not p3.got: next = p3; break
    if next != null and ST.phase == "play" and cam.is_position_behind(next.node.position) == false:
      var sp = cam.unproject_position(next.node.position)
      var vs = get_viewport().get_visible_rect().size
      var off = sp.x < 30 or sp.x > vs.x - 30 or sp.y < 30 or sp.y > vs.y - 30
      if off:
        ui.notch.position = Vector2(clamp(sp.x, 30.0, vs.x - 44.0), clamp(sp.y, 30.0, vs.y - 44.0))
        ui.notch.color.a = 0.5 + sin(t_now * 4.0) * 0.3
      else:
        ui.notch.color.a = 0
    else:
      ui.notch.color.a = 0
    if VISTAHOLD and ST.phase == "play":
      if VISTAHOLD == 4: ST.th = 18.5; ST.y = floor_at(18.5, 99.0)  # frozen on the lamp-room approach (c128)
      elif VISTAHOLD == 3: ST.th = 15.0; ST.y = floor_at(15.0, 99.0)  # frozen at the th-15.0 small window (c127)
      elif VISTAHOLD == 2: ST.th = 7.6; ST.y = 7.62  # frozen at the balcony door (c125)
      else: ST.th = 6.0; ST.y = 6.2  # frozen at the gallery vista: the swing converges and holds for orientation iteration
    # camera
    var desired = ST.th - 0.5 * ST.faceDir
    var zw = 0.0
    if ST.phase == "play":
      zw = max(1.0 - clamp(abs(ST.th - 6.0) / 0.85, 0.0, 1.0), 1.0 - clamp(abs(ST.th - 7.6) / 0.85, 0.0, 1.0))
    if zw > 0.0:
      desired = ST.th - (0.5 + 0.7 * zw) * ST.faceDir  # ease wide at the gallery window
    if ST.phase == "play" and not balcony_traced and ST.th > 7.55:
      balcony_traced = true
      print("[KTL] balcony th=" + str(snapped(ST.th, 0.01)))
    desired += peek
    peek = lerp(peek, 0.0, 1.0 - pow(0.05, dt))
    if abs(peek) < 0.1: peek_traced = false
    camTh = lerp(camTh, desired, 1.0 - pow(0.001, dt))
    if VISTAHOLD: camTh = desired; camY = ST.y + 2.4  # freeze harness: snap the swing converged
    camY = lerp(camY, ST.y + 2.4, 1.0 - pow(0.001, dt))
    var at_top = ST.y > 18.2
    var vs2 = get_viewport().get_visible_rect().size
    var base_r = 0.1 if vs2.x / vs2.y < 0.9 else 0.4
    camRcur = lerp(camRcur, 4.1 if at_top else base_r, 1.0 - pow(0.002, dt))
    if ST.phase == "relight":
      var ca = ST.th + PI
      cam.position = Vector3(4.7 * cos(ca), lerp(camY, 21.7, 0.05), 4.7 * sin(ca))
      cam.look_at(Vector3(0, 20.6, 0), Vector3.UP)
    else:
      cam.position = Vector3(camRcur * cos(camTh), camY, camRcur * sin(camTh))
      var lookt = Vector3(cos(ST.th) * 5.2, ST.y + 1.35, sin(ST.th) * 5.2)
      if zw > 0.0:
        var wt6 = Vector3(6.97 * cos(6.0), floor_at(6.0, 99.0) + 2.7, 6.97 * sin(6.0))
        var wt7 = Vector3(6.97 * cos(7.6), floor_at(7.6, 99.0) + 2.7, 6.97 * sin(7.6))
        var wt = wt6.lerp(wt7, clamp((ST.th - 6.0) / 1.6, 0.0, 1.0))  # c125: the aim travels from the gallery window to the balcony door
        lookt = lookt.lerp(wt, zw * 0.85)  # the vista owns the frame at the swing peak (c122: 0.55 left it 242px off-frame right)
      cam.look_at(lookt, Vector3.UP)
      if VISTADBG and zw > 0.95 and not vista_dbg_done and tower.has("vista_node"):
        vista_dbg_done = true
        var vp = tower.vista_node.global_position
        print("[KTL] vista debug sp=", cam.unproject_position(vp), " behind=", cam.is_position_behind(vp), " camTh=", snapped(camTh, 0.01), " th=", snapped(ST.th, 0.01), " zw=", snapped(zw, 0.01))
        print("[KTL] vista dbg2 vp=", vp, " campos=", cam.global_position, " qn=", tower.vista_node.global_transform.basis.z.normalized(), " vis=", tower.vista_node.is_visible_in_tree())
    if flashV > 0.4: cam.position.y += sin(t_now * 80.0) * 0.05 * flashV
    if SHAKEHOLD: shake_cur = 0.9  # debug: pin the shake for capture
    shake_cur *= pow(0.08, dt)
    var so = 0.25 * shake_cur * shake_cur
    if SHAKEHOLD: cam.position += Vector3(0.18, -0.12, 0)
    elif so > 0.001: cam.position += Vector3((randf() - 0.5) * 2.0 * so, (randf() - 0.5) * 2.0 * so, 0.0)
    # relight cutscene
    if ST.phase == "relight":
      ST.relightT += dt
      var all_done = true
      for f in fly:
        var ft = (ST.relightT - f.t0) / 0.9
        if ft < 0:
          all_done = false
          continue
        if ft >= 1:
          if not f.done:
            f.done = true
            f.mesh.queue_free()
            sfx("clink", -10.0, 1.0 + (f.slot % 5) * 0.12)
            sfx("chime" + str(f.pi + 1), -13.0)  # the pane's own note seats it - the ladder rebuilds
            tower.lens_panes[f.slot].visible = true
          continue
        all_done = false
        var sa = f.slot / 12.0 * TAU2 + TAU2 / 24.0
        var target = Vector3(1.24 * cos(sa), 19.0 + 2.1, 1.24 * sin(sa))
        f.mesh.position = f.mesh.position.lerp(target, 1.0 - pow(0.002, dt))
        f.mesh.rotation.y += dt * 6.0
      if all_done and ST.relightT > 3.4 and tower.lamp_light.light_energy == 0.0:
        ignite()
      if tower.lamp_light.light_energy > 0.0:
        tower.beam_mat.albedo_color.a = lerp(tower.beam_mat.albedo_color.a, 0.6, dt * 3.0)
        tower.beam_group.rotation.y += dt * 0.5
        phase2T += dt
        if phase2T > 2.6:
          ST.phase = "ending"
          ST.endT = 0.0
          # bring the ship's home-crossing into the ending frame: she enters from the
          # left edge and sails the visible water, so the beam finding her (and the
          # bell, and her turn for home) plays where the keeper can see it
          EXT.ship.position = Vector3(-4, 0.1, -80)
          EXT.ship.rotation = Vector3.ZERO
          EXT.ship_win.scale = Vector3(1.7, 1.7, 1)
          EXT.ship_nav.scale = Vector3(1.3, 1.3, 1)
          # her lights answer on the water: one soft reflection glow so the
          # crossing reads on a phone screen, low and warm like the keeper's lamp
          if not EXT.ship.has_node("homeglow"):
            var hg = Sprite3D.new()
            hg.name = "homeglow"
            hg.texture = tower.glow_tex
            hg.modulate = Color(1.0, 0.76, 0.46, 0.15)
            hg.scale = Vector3(2.6, 0.9, 1)
            hg.position = Vector3(0, -0.5, 0)
            EXT.ship.add_child(hg)
          tower_root.visible = false
          lantern.visible = false
          EXT.root.visible = true
          set_ext_lit(true)
          wenv.environment = env_ext
          if finale_pending:
            # the voyage answers itself: the other two lights burn on the horizon
            for al in [[Vector3(-34.0, 7.5, -150.0), LAMP_COLS[0]], [Vector3(95.0, 9.0, -200.0), LAMP_COLS[1]]]:
              var asp = Sprite3D.new()
              asp.texture = tower.glow_tex
              asp.modulate = Color(al[1].r, al[1].g, al[1].b, 0.0)
              asp.scale = Vector3(6.0, 6.0, 1)
              asp.position = al[0]
              EXT.root.add_child(asp)
              if not EXT.has("answer_lights"): EXT.answer_lights = []
              EXT.answer_lights.append(asp)
            print("[KTL] the other lights answer - the voyage is complete")
          sfx("bell", -8.0)
          print("[KTL] ending")
    return

  if ST.phase == "ending" or ST.phase == "won":
    ST.endT += dt
    # the storm gives: over the ending the rain eases and the night lifts a shade,
    # the lamp winning against the weather. computed from base constants each frame,
    # so a fresh run (endT=0) always starts at full storm.
    var give = clamp(ST.endT / 7.0, 0.0, 1.0)
    var ease = 1.0 - 0.6 * give
    if give > 0.5 and not storm_gives_traced:
      storm_gives_traced = true
      print("[KTL] storm gives endT=", snapped(ST.endT, 0.1))
    env_ext.background_color = Color(0.039, 0.059, 0.094).lerp(Color(0.075, 0.098, 0.137), give)
    env_ext.fog_light_color = env_ext.background_color
    env_ext.ambient_light_energy = 0.5 + 0.25 * give
    if players.has("rain") and players["rain"] != null:
      players["rain"].volume_db = -13.0 - 6.0 * give
    EXT.beams.rotation.y += dt * 0.55
    EXT.road_mat.uv1_offset.y += dt * 0.4
    EXT.rain_mat.albedo_color.a = min(1.0, (0.4 * ease) * (1.0 + 1.6 * flashV))
    EXT.keeperlamp.modulate.a = 0.7 + 0.2 * sin(t_now * 11.0) + 0.08 * sin(t_now * 29.0)
    # rain rebuild (thinning as the storm gives)
    var density = 1.0 - 0.55 * give
    EXT.rain_scroll.x += dt * 3.6 * ease
    EXT.rain_scroll.y += dt * 26.0 * ease
    EXT.rain_mi.position.x = -fmod(EXT.rain_scroll.x, 120.0)
    EXT.rain_mi.position.y = -fmod(EXT.rain_scroll.y, 49.0)
    EXT.rain_mat.albedo_color.a *= density
    for i5 in EXT.foam.size():
      var fma = EXT.foam[i5]
      fma.albedo_color.a = 0.10 + 0.07 * (0.5 + 0.5 * sin(t_now * 1.3 + i5 * 1.7))
    clouds_step(dt)
    # ship
    var ba = EXT.beams.rotation.y
    var bd = Vector2(cos(ba), -sin(ba))
    var sd = Vector2(EXT.ship.position.x - 20, EXT.ship.position.z + 42)
    sd = sd.normalized() if sd.length() > 0.01 else Vector2.RIGHT
    if EXT.ship_turn == 0.0 and abs(bd.dot(sd)) > 0.994 and ST.endT > 2:
      EXT.ship_turn = 0.001
      if not EXT.belled:
        EXT.belled = true
        sfx("bell", -10.0)
        print("[KTL] bell for the ship at screen ", cam.unproject_position(EXT.ship.position), " endT=", snapped(ST.endT, 0.1))
    if EXT.ship_turn > 0:
      EXT.ship_turn = min(EXT.ship_turn + dt * 0.4, 1.6)
      EXT.ship.rotation.y = lerp(EXT.ship.rotation.y, -0.9, dt * 0.8)
    EXT.ship.position.x += dt * EXT.ship_vx * (1.0 - EXT.ship_turn * 0.3)
    EXT.ship.position.z += dt * EXT.ship_turn * 3.2
    EXT.ship.position.y = sin(t_now * 1.1) * 0.25
    EXT.ship.rotation.z = sin(t_now * 0.9) * 0.04
    if EXT.has("answer_lights"):
      for asp2 in EXT.answer_lights:
        asp2.modulate.a = min(0.5, asp2.modulate.a + dt * 0.2)
    if ST.phase == "ending" and not ship_traced and ST.endT > 4.0:
      ship_traced = true
      print("[KTL] ending ship at screen ", cam.unproject_position(EXT.ship.position), " endT=", snapped(ST.endT, 0.1))
    # the tower answers: windows kindle bottom-to-top once the beam is turning
    for wi in EXT.win_glows.size():
      var wg = EXT.win_glows[wi]
      var ka = clamp((ST.endT - (1.2 + wi * 0.7)) / 0.5, 0.0, 1.0)
      if ka > 0.0:
        var kfl = 0.88 + 0.12 * sin(t_now * 5.0 + wi * 2.1)
        wg.core.modulate.a = 0.95 * ka * kfl
        wg.halo.modulate.a = 0.38 * ka * kfl
      if ka >= 1.0 and not wg.traced:
        wg.traced = true
        print("[KTL] tower answers win=", wi + 1, " endT=", snapped(ST.endT, 0.1))
    cam.position = Vector3(sin(t_now * 0.05) * 3.0, 4.2 + sin(t_now * 0.1) * 0.5, 28)
    cam.look_at(Vector3(8, 12, -50), Vector3.UP)
    if ST.phase == "ending" and ST.endT > 6.5:
      win_run()
    return

  if ST.phase == "fail":
    return

func _notification(what):
  pass
