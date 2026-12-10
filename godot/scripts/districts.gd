class_name Districts
extends RefCounted

# Named neighbourhoods (동) painted on a 32 m grid. Each district carries its own policies and an optional
# industry specialisation; the simulation looks buildings up by position.

const CELL := 32.0
const NAMES := ["한빛동", "솔내동", "가온동", "누리동", "새말동", "다솜동", "미르동", "하늘동", "별빛동", "라온동",
	"푸른동", "햇살동", "청운동", "은하동", "단비동", "새솔동", "물빛동", "나래동", "보람동", "아름동", "도담동", "한울동"]
const COLORS := [Color(0.95, 0.45, 0.35), Color(0.35, 0.65, 0.95), Color(0.55, 0.85, 0.40), Color(0.95, 0.75, 0.30),
	Color(0.75, 0.50, 0.95), Color(0.30, 0.85, 0.80), Color(0.95, 0.50, 0.75), Color(0.70, 0.70, 0.35)]

# District policies (지구 정책): daily cost per 1,000 residents/workers in the district (minimum ₩20)
const POLICIES := {
	"noise": {"name": "야간 소음 규제", "desc": "주거 행복도 +5% · 상가 행복도 -4%", "cost": 4},
	"height": {"name": "고도 제한 (경관지구)", "desc": "건물 최고 2단계 · 주거 행복도 +3%", "cost": 0},
	"rent": {"name": "청년 임대료 지원", "desc": "주거 행복도 +6% · 주거비 부담 완화", "cost": 10},
	"walk": {"name": "보행자 우선 거리", "desc": "행복도 +4% · 상업 매출 +10% · 공장 오염 -20%", "cost": 8},
	"heritage": {"name": "역사문화지구", "desc": "주택·상가를 한옥으로 · 고층화 제한(2단계) · 관광 수입 · 행복도 +3%", "cost": 3},
	"green_ind": {"name": "친환경 산업 인증", "desc": "공장 오염 -50% · 산업 세수 -10%", "cost": 9}
}
# Industry specialisation of a district's 준공업 land
const SPECS := {
	"": {"name": "일반 산업", "desc": "기본 공장·창고"},
	"agri": {"name": "스마트팜 단지", "desc": "오염 -85% · 일자리 -40% · 상품 -30% · 세수 -20%", "poll": 0.15, "jobs": 0.6, "goods": 0.7, "tax": 0.8},
	"logistics": {"name": "물류 단지", "desc": "상품 +60% · 오염 -30% · 화물차 증가", "poll": 0.7, "jobs": 1.0, "goods": 1.6, "tax": 1.0},
	"hightech": {"name": "첨단산업 단지", "desc": "오염 -90% · 세수 +80% · 상품 -50% · 고학력 인력 필요", "poll": 0.1, "jobs": 1.2, "goods": 0.5, "tax": 1.8}
}

# Continuous urban planning ordinances per district (도시계획 조례 파라미터)
const DEFAULT_ORDINANCES := {
	"far_cap": 5.0,          # 용적률 상한 (1.0=100% .. 8.0=800%, 기본 5.0)
	"height_cap": 0.0,       # 고도 제한 m (0 = 무제한, 15..120m)
	"congestion_toll": 0,    # 혼잡통행료 ₩ (0..5000)
	"redev_age": 30,         # 재건축 가능 연한 (20..40년)
	"public_housing": 0.0,   # 공공임대 비율 (0.0..0.5)
	"price_mult": 1.0        # 공공데이터 보정용 지가/집값 계수 (0.4..2.5)
}

var cells: Dictionary = {}      # Vector2i -> district id
var list: Array = []            # [{id, name, color_idx, policies: {}, spec: "", ordinances: {}}]
var next_id: int = 1
var version: int = 0            # bumps on every change (renderer refresh)

static func key(pos: Vector3) -> Vector2i:
	return Vector2i(int(floor(pos.x / CELL)), int(floor(pos.z / CELL)))

func clear() -> void:
	cells.clear()
	list.clear()
	next_id = 1
	version += 1

func at(pos: Vector3) -> int:
	return int(cells.get(key(pos), 0))

func get_d(id: int) -> Dictionary:
	for d in list:
		if int(d["id"]) == id:
			return d
	return {}

func find_by_name(nm: String) -> Dictionary:
	for d in list:
		if str(d["name"]) == nm:
			return d
	return {}

func create(name: String = "") -> int:
	var used: Dictionary = {}
	for d in list:
		used[d["name"]] = true
	if name == "" or used.has(name):
		name = ""
		for n in NAMES:
			if not used.has(n):
				name = n
				break
		if name == "":
			name = "%d동" % next_id
	var id := next_id
	next_id += 1
	list.append({
		"id": id, "name": name, "color_idx": (id - 1) % COLORS.size(),
		"policies": {}, "spec": "", "ordinances": DEFAULT_ORDINANCES.duplicate()
	})
	version += 1
	return id

# Paints (id > 0) or erases (id == 0) the cells in a disc; returns how many cells changed
func paint(center: Vector3, radius: float, id: int) -> int:
	var n := 0
	var r := int(ceil(radius / CELL))
	var c := key(center)
	for dx in range(-r, r + 1):
		for dz in range(-r, r + 1):
			var k := Vector2i(c.x + dx, c.y + dz)
			var cp := Vector3((float(k.x) + 0.5) * CELL, 0.0, (float(k.y) + 0.5) * CELL)
			if Vector2(cp.x - center.x, cp.z - center.z).length() > radius + CELL * 0.35:
				continue
			if id > 0:
				if int(cells.get(k, 0)) != id:
					cells[k] = id
					n += 1
			elif cells.has(k):
				cells.erase(k)
				n += 1
	if n > 0:
		_drop_empty()
		version += 1
	return n

func _drop_empty() -> void:
	var alive: Dictionary = {}
	for v in cells.values():
		alive[int(v)] = true
	list = list.filter(func(d): return alive.has(int(d["id"])))

func cell_count(id: int) -> int:
	var n := 0
	for v in cells.values():
		if int(v) == id:
			n += 1
	return n

# Label anchor: average of the district's cells
func centroid(id: int) -> Vector3:
	var s := Vector2.ZERO
	var n := 0
	for k in cells.keys():
		if int(cells[k]) == id:
			s += Vector2((float(k.x) + 0.5) * CELL, (float(k.y) + 0.5) * CELL)
			n += 1
	if n == 0:
		return Vector3.ZERO
	s /= float(n)
	return Vector3(s.x, 0.0, s.y)

func policy_on(id: int, p: String) -> bool:
	var d := get_d(id)
	return not d.is_empty() and (d["policies"] as Dictionary).has(p)

func spec_of(id: int) -> String:
	var d := get_d(id)
	return str(d.get("spec", "")) if not d.is_empty() else ""

func ordinance(id: int, k: String) -> float:
	var d := get_d(id)
	if d.is_empty():
		return float(DEFAULT_ORDINANCES.get(k, 0.0))
	var ord: Dictionary = d.get("ordinances", {})
	return float(ord.get(k, DEFAULT_ORDINANCES.get(k, 0.0)))

func set_ordinance(id: int, k: String, val: float) -> bool:
	var d := get_d(id)
	if d.is_empty() or not DEFAULT_ORDINANCES.has(k):
		return false
	if not d.has("ordinances"):
		d["ordinances"] = DEFAULT_ORDINANCES.duplicate()
	var ord: Dictionary = d["ordinances"]
	match k:
		"far_cap": ord[k] = clampf(val, 1.0, 8.0)
		"height_cap": ord[k] = 0.0 if val < 10.0 else clampf(val, 15.0, 120.0)
		"congestion_toll": ord[k] = clampi(int(round(val)), 0, 5000)
		"redev_age": ord[k] = clampi(int(round(val)), 20, 40)
		"public_housing": ord[k] = clampf(val, 0.0, 0.5)
		"price_mult": ord[k] = clampf(val, 0.4, 2.5)
	version += 1
	return true

func to_dict() -> Dictionary:
	var cl: Array = []
	for k in cells.keys():
		cl.append([k.x, k.y, cells[k]])
	var dl: Array = []
	for d in list:
		dl.append({
			"id": d["id"], "name": d["name"], "color_idx": d["color_idx"],
			"policies": (d["policies"] as Dictionary).keys(), "spec": d["spec"],
			"ordinances": d.get("ordinances", DEFAULT_ORDINANCES.duplicate())
		})
	return {"next_id": next_id, "cells": cl, "list": dl}

func from_dict(d: Dictionary) -> void:
	clear()
	next_id = int(d.get("next_id", 1))
	for c in d.get("cells", []):
		cells[Vector2i(int(c[0]), int(c[1]))] = int(c[2])
	for e in d.get("list", []):
		var pol := {}
		for p in e.get("policies", []):
			pol[str(p)] = true
		var ord := DEFAULT_ORDINANCES.duplicate()
		if e.get("ordinances", null) is Dictionary:
			for ok in (e["ordinances"] as Dictionary).keys():
				if ord.has(ok):
					ord[ok] = e["ordinances"][ok]
		list.append({
			"id": int(e["id"]), "name": str(e["name"]), "color_idx": int(e.get("color_idx", 0)),
			"policies": pol, "spec": str(e.get("spec", "")), "ordinances": ord
		})
	version += 1
