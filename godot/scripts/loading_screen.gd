class_name LoadingScreen
extends CanvasLayer

# Full-screen splash / loading overlay. Shown at startup right after the engine's boot splash (same artwork,
# so the hand-off is seamless) and again while a large city is rebuilt (load, demo, scenario).

const TIPS := [
	"도로를 먼저 깔고 양옆 격자에 용도지역을 칠하면 건물이 자라납니다.",
	"지하철역 반경 500 m는 역세권 — 용적률 보너스와 집값 상승 효과가 있습니다.",
	"도시 시뮬레이터(F6)에서 What-If 비교·OD 통행 흐름·등시선 접근성을 분석하세요.",
	"모바일·대규모 도시에서는 2D GIS 모드로 빠르게 수백만 인구를 시뮬레이션할 수 있습니다.",
	"지형·조경 도구로 강변 호안(제방)을 쌓고 벚꽃·소나무 숲을 가꿔보세요.",
	"메뉴 → 백업/복원에서 세이브 파일이나 백업 코드로 도시를 안전하게 보관하세요.",
	"PgUp/PgDn으로 고가·지하 도로를 만들 수 있습니다. 산은 터널로 통과하세요.",
	"장마철에는 강변 저지대가 침수됩니다. 빗물펌프장과 호안으로 대비하세요.",
	"정보 뷰(I)에서 교통·지가·미세먼지·학군·상하수도를 한눈에 확인하세요.",
	"F5로 빠른 저장, 메뉴에서 실제 도시(서울·부산 등)나 시나리오에 도전하세요.",
]

var _root: Control
var _bar_fill: Panel
var _bar_bg: Panel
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
	bg.color = Color(0.0196, 0.0392, 0.0863)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)
	var tex: Texture2D = load("res://assets/splash.png") if ResourceLoader.exists("res://assets/splash.png") else null
	if tex != null:
		var img := TextureRect.new()
		img.texture = tex
		img.set_anchors_preset(Control.PRESET_FULL_RECT)
		img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		# Cover full viewport cleanly across 16:9, 20:9 mobile, and ultrawide screens (no black bars)
		img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(img)

	# Sleek dark glassmorphic progress card anchored near the bottom
	var card := PanelContainer.new()
	card.anchor_left = 0.19; card.anchor_right = 0.81
	card.anchor_top = 1.0; card.anchor_bottom = 1.0
	card.offset_top = -126; card.offset_bottom = -28
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card_sb := StyleBoxFlat.new()
	card_sb.bg_color = Color(0.028, 0.055, 0.118, 0.68)
	card_sb.border_color = Color(0.55, 0.80, 1.0, 0.18)
	card_sb.set_border_width_all(1)
	card_sb.set_corner_radius_all(14)
	card_sb.content_margin_left = 22
	card_sb.content_margin_right = 22
	card_sb.content_margin_top = 14
	card_sb.content_margin_bottom = 14
	card_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	card_sb.shadow_size = 16
	card_sb.shadow_offset = Vector2(0, 6)
	card.add_theme_stylebox_override("panel", card_sb)
	_root.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 9)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(vbox)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(top_row)
	_status = _label("", 14, Color(0.94, 0.97, 1.0, 0.96))
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(_status)
	_pct = _label("0%", 14, Color(0.49, 0.83, 0.99, 1.0))
	_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top_row.add_child(_pct)

	# Rounded progress track + glowing cyan fill
	var bar_wrap := Control.new()
	bar_wrap.custom_minimum_size = Vector2(0, 8)
	bar_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(bar_wrap)

	_bar_bg = Panel.new()
	_bar_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(1.0, 1.0, 1.0, 0.12)
	bg_sb.set_corner_radius_all(4)
	_bar_bg.add_theme_stylebox_override("panel", bg_sb)
	bar_wrap.add_child(_bar_bg)

	_bar_fill = Panel.new()
	_bar_fill.anchor_left = 0.0; _bar_fill.anchor_right = 0.0
	_bar_fill.anchor_top = 0.0; _bar_fill.anchor_bottom = 1.0
	_bar_fill.offset_left = 0; _bar_fill.offset_right = 0
	_bar_fill.offset_top = 0; _bar_fill.offset_bottom = 0
	_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = Color(0.24, 0.74, 0.98, 1.0)
	fill_sb.border_color = Color(0.68, 0.91, 1.0, 0.65)
	fill_sb.border_width_top = 1
	fill_sb.set_corner_radius_all(4)
	fill_sb.shadow_color = Color(0.22, 0.74, 0.97, 0.40)
	fill_sb.shadow_size = 8
	_bar_fill.add_theme_stylebox_override("panel", fill_sb)
	bar_wrap.add_child(_bar_fill)

	var tip_row := HBoxContainer.new()
	tip_row.alignment = BoxContainer.ALIGNMENT_CENTER
	tip_row.add_theme_constant_override("separation", 8)
	tip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(tip_row)

	var badge := Label.new()
	badge.text = "TIP"
	badge.add_theme_font_size_override("font_size", 11)
	badge.add_theme_color_override("font_color", Color(0.49, 0.85, 1.0, 1.0))
	var badge_sb := StyleBoxFlat.new()
	badge_sb.bg_color = Color(0.22, 0.68, 0.95, 0.18)
	badge_sb.border_color = Color(0.38, 0.78, 0.98, 0.42)
	badge_sb.set_border_width_all(1)
	badge_sb.set_corner_radius_all(5)
	badge_sb.content_margin_left = 7; badge_sb.content_margin_right = 7
	badge_sb.content_margin_top = 1; badge_sb.content_margin_bottom = 2
	badge.add_theme_stylebox_override("normal", badge_sb)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_row.add_child(badge)

	_tip = _label("", 13, Color(0.76, 0.83, 0.93, 0.92))
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip_row.add_child(_tip)

	var ver := _label(GameVersion.display(), 12, Color(0.70, 0.78, 0.88, 0.72))
	ver.anchor_left = 1.0; ver.anchor_right = 1.0; ver.anchor_top = 1.0; ver.anchor_bottom = 1.0
	ver.offset_left = -220; ver.offset_right = -18; ver.offset_top = -24; ver.offset_bottom = -6
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(ver)
	_tip_i = randi() % TIPS.size()
	_tip.text = TIPS[_tip_i]
	_layout_bar()

func _label(t: String, size_px: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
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
	if _bar_fill == null:
		return
	_bar_fill.anchor_right = clampf(_shown, 0.0, 1.0)
	_bar_fill.visible = _shown > 0.002
	_pct.text = "%d%%" % int(round(_shown * 100.0))

func _process(delta: float) -> void:
	_shown = move_toward(_shown, _progress, maxf(delta * 1.6, (_progress - _shown) * minf(delta * 10.0, 1.0)))
	_layout_bar()
	_tip_t += delta
	if _tip_t > 6.0:
		_tip_t = 0.0
		_tip_i = (_tip_i + 1) % TIPS.size()
		_tip.text = TIPS[_tip_i]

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
