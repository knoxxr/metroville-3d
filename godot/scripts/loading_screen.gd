class_name LoadingScreen
extends CanvasLayer

# Full-screen splash / loading overlay. Shown at startup right after the engine's boot splash (same artwork,
# so the hand-off is seamless) and again while a large city is rebuilt (load, demo, scenario).

const TIPS := [
	"도로를 먼저 깔고 양옆 격자에 용도지역을 칠하면 건물이 자라납니다.",
	"지하철역 반경 500 m는 역세권 — 용적률 보너스와 집값 상승 효과가 있습니다.",
	"PgUp/PgDn으로 고가·지하 도로를 만들 수 있습니다. 산은 터널로 통과하세요.",
	"세율이 12%를 넘으면 수요와 행복도가 급격히 떨어집니다.",
	"쓰레기 매립장·소각장은 주거지와 멀리 — 기피시설은 주변 지가를 낮춥니다.",
	"장마철에는 강변 저지대가 침수됩니다. 빗물펌프장으로 대비하세요.",
	"좋은 학교가 있는 동네는 학군 프리미엄으로 집값이 오릅니다.",
	"오래된 주거지는 재개발로 고층 아파트 단지로 바꿀 수 있습니다.",
	"정보 뷰(I)에서 교통·지가·미세먼지·학군을 한눈에 확인하세요.",
	"F5로 빠른 저장, 메뉴에서 시나리오에 도전할 수 있습니다.",
]

var _root: Control
var _bar_fill: ColorRect
var _bar_bg: ColorRect
var _status: Label
var _pct: Label
var _tip: Label
var _progress: float = 0.0
var _shown: float = 0.0
var _tip_t: float = 0.0
var _tip_i: int = 0
var _closing: bool = false

func _init() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS

func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP   # swallow clicks while loading
	add_child(_root)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Malgun Gothic", "Noto Sans CJK KR", "Noto Sans KR", "SamsungOne", "NanumGothic", "Apple SD Gothic Neo", "Segoe UI", "Roboto", "sans-serif"])
	var theme := Theme.new()
	theme.default_font = font
	_root.theme = theme

	var bg := ColorRect.new()
	bg.color = Color(0.0196, 0.0314, 0.0627)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)
	var tex: Texture2D = load("res://assets/splash.png") if ResourceLoader.exists("res://assets/splash.png") else null
	if tex != null:
		var img := TextureRect.new()
		img.texture = tex
		img.set_anchors_preset(Control.PRESET_FULL_RECT)
		img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(img)

	# subtitle under the title painted into the artwork (title sits at ~16–30 % of the height)
	var sub := _label("한국형 도시 건설 시뮬레이션", 22, Color(0.86, 0.91, 1.0, 0.95))
	sub.anchor_left = 0.0; sub.anchor_right = 1.0
	sub.anchor_top = 0.352; sub.anchor_bottom = 0.352
	sub.offset_top = 0; sub.offset_bottom = 34
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(sub)

	# progress bar block at the bottom
	var box := Control.new()
	box.anchor_left = 0.2; box.anchor_right = 0.8
	box.anchor_top = 1.0; box.anchor_bottom = 1.0
	box.offset_top = -112; box.offset_bottom = -30
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(box)
	_status = _label("", 15, Color(0.92, 0.95, 1.0))
	_status.position = Vector2(0, 0)
	_status.anchor_right = 1.0
	box.add_child(_status)
	_pct = _label("0%", 15, Color(0.47, 0.78, 1.0))
	_pct.anchor_left = 1.0; _pct.anchor_right = 1.0
	_pct.offset_left = -80; _pct.offset_right = 0
	_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_pct)
	_bar_bg = ColorRect.new()
	_bar_bg.color = Color(1, 1, 1, 0.12)
	_bar_bg.anchor_right = 1.0
	_bar_bg.offset_top = 28; _bar_bg.offset_bottom = 33
	_bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_bar_bg)
	_bar_fill = ColorRect.new()
	_bar_fill.color = Color(0.47, 0.78, 1.0)
	_bar_fill.offset_top = 28; _bar_fill.offset_bottom = 33
	_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_bar_fill)
	_tip = _label("", 14, Color(0.70, 0.76, 0.86))
	_tip.anchor_right = 1.0
	_tip.offset_top = 46; _tip.offset_bottom = 70
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_tip)
	var ver := _label(GameVersion.display(), 12, Color(0.6, 0.66, 0.76, 0.8))
	ver.anchor_left = 1.0; ver.anchor_right = 1.0; ver.anchor_top = 1.0; ver.anchor_bottom = 1.0
	ver.offset_left = -220; ver.offset_right = -14; ver.offset_top = -24; ver.offset_bottom = -6
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(ver)
	_tip_i = randi() % TIPS.size()
	_tip.text = "TIP  " + TIPS[_tip_i]
	_layout_bar()

func _label(t: String, size_px: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# p in 0..1; the bar animates towards it so short stages still read smoothly
func set_progress(p: float, text: String = "") -> void:
	_progress = clampf(maxf(p, _progress), 0.0, 1.0)
	if text != "" and _status != null:
		_status.text = text

func reset(text: String) -> void:
	_progress = 0.0
	_shown = 0.0
	_closing = false
	if _root != null:
		_root.modulate.a = 1.0
	visible = true
	set_progress(0.0, text)

func _layout_bar() -> void:
	if _bar_bg == null:
		return
	_bar_fill.size.x = _bar_bg.size.x * _shown
	_pct.text = "%d%%" % int(round(_shown * 100.0))

func _process(delta: float) -> void:
	_shown = move_toward(_shown, _progress, maxf(delta * 1.6, (_progress - _shown) * minf(delta * 10.0, 1.0)))
	_layout_bar()
	_tip_t += delta
	if _tip_t > 6.0:
		_tip_t = 0.0
		_tip_i = (_tip_i + 1) % TIPS.size()
		_tip.text = "TIP  " + TIPS[_tip_i]

# Fade out, then hide (kept around for later loads)
func finish() -> void:
	if _closing:
		return
	_closing = true
	set_progress(1.0)
	_shown = 1.0
	_layout_bar()
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 0.0, 0.45).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func(): visible = false; _closing = false)
