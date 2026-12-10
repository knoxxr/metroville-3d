class_name SimLab
extends RefCounted

# City Simulator Laboratory:
#   - Baseline snapshot & 1-click revert (What-If policy branching)
#   - Deterministic fast-forward simulation (N days)
#   - Quantitative A/B KPI comparison & spatial Diff heatmap data
#   - Explainable metric decomposition (House Price, Happiness, Traffic, Resilience)
#   - Resilience Shock Injector (100-yr rain, heatwave/UHI, road closure, power outage, aging)
#   - Public-data Calibration (JSON / CSV)
#   - Report Exporter (CSV time-series, GeoJSON spatial data, HTML executive report)

const BASELINE_SLOT := "_simlab_baseline"
const BASELINE_BIN := "user://saves/_simlab_baseline.mvbin"

var baseline: Dictionary = {}        # captured baseline KPIs + sparse spatial maps
var last_od: Dictionary = {}         # cached TransportAnalytics result
var last_iso: Dictionary = {}        # cached Isochrone result
var history_rows: Array = []         # detailed daily log during fast-forward / live run
var is_fast_forwarding: bool = false
var _ff_cancel: bool = false

func has_baseline() -> bool:
	return not baseline.is_empty()

func cancel_fast_forward() -> void:
	_ff_cancel = true

static func delete_baseline() -> void:
	if FileAccess.file_exists(BASELINE_BIN):
		DirAccess.remove_absolute(BASELINE_BIN)
	SaveSystem.delete(BASELINE_SLOT)

static func snapshot_kpis(sim: CitySimulation, od: Dictionary = {}, compute_od: bool = true) -> Dictionary:
	var od_use: Dictionary = od
	if od_use.is_empty() and compute_od:
		od_use = TransportAnalytics.compute_od_and_vc(sim)
	var sum: Dictionary = od_use.get("summary", {})
	var coh := maxf(1.0, float(sim.state.get("n_child", 0.0)) + float(sim.state.get("n_work", 0.0)) + float(sim.state.get("n_old", 0.0)))
	return {
		"day": int(sim.state.get("day", 1)),
		"city": str(sim.state.get("city_name", "")),
		"population": int(sim.state.get("population", 0)),
		"total_jobs": int(sim.state.get("total_jobs", 0)),
		"unemployment": snappedf(float(sim.state.get("unemployment", 0.0)) * 100.0, 0.1),
		"daily_net": int(sim.state.get("daily_net", 0)),
		"treasury": int(sim.state.get("treasury", 0)),
		"happiness": snappedf(float(sim.state.get("happiness", 0.0)) * 100.0, 0.1),
		"traffic_flow": snappedf(float(sim.state.get("traffic_flow", 1.0)) * 100.0, 0.1),
		"avg_commute_min": float(sum.get("avg_commute_min", 0.0)),
		"transit_share": snappedf((float(sum.get("bus_share", 0.0)) + float(sum.get("metro_share", 0.0))) * 100.0, 0.1),
		"max_vc": float(sum.get("max_vc", 0.0)),
		"congested_links": int(sum.get("congested_links", 0)),
		"house_price": int(round(float(sim.state.get("house_price", 0.0)))),
		"pir": snappedf(float(sim.state.get("pir", 0.0)), 0.1),
		"pm25": snappedf(float(sim.state.get("pm25", 0.0)), 0.1),
		"uhi_delta": snappedf(float(sim.state.get("uhi_delta", 0.0)), 0.1),
		"old_ratio": snappedf(float(sim.state.get("n_old", 0.0)) / coh * 100.0, 0.1),
		"resilience_score": snappedf(float(sim.state.get("resilience_score", 100.0)), 0.1),
		"power_margin": snappedf((float(sim.state.get("power_prod", 0.0)) / maxf(1.0, float(sim.state.get("power_use", 1.0))) - 1.0) * 100.0, 0.1)
	}

static func _capture_spatial(sim: CitySimulation, od: Dictionary) -> Dictionary:
	var lv_cells: Dictionary = {}
	var poll_cells: Dictionary = {}
	var price_cells: Dictionary = {}
	var res := CitySimulation.MAP_RES
	for b in sim.buildings:
		if b["status"] != "active":
			continue
		var p: Vector3 = b["pos"]
		var gx := clampi(int(p.x / CitySimulation.MAP_CELL), 0, res - 1)
		var gz := clampi(int(p.z / CitySimulation.MAP_CELL), 0, res - 1)
		var g := Vector2i(gx, gz)
		if not lv_cells.has(g):
			lv_cells[g] = sim.map_at("lv", gz * res + gx)
			poll_cells[g] = sim.map_at("poll", gz * res + gx)
		if b.has("price") and float(b["price"]) > 0.0:
			price_cells[g] = maxf(float(price_cells.get(g, 0.0)), float(b["price"]))
	var vc_cells: Dictionary = {}
	var seg_vc: Dictionary = od.get("seg_vc", {})
	for sid_v in seg_vc.keys():
		var sid: int = int(sid_v)
		if not sim.roads.segments.has(sid):
			continue
		var mid: Vector3 = sim.roads.sample_pos(sim.roads.segments[sid], 0.5)
		var g := Vector2i(clampi(int(mid.x / CitySimulation.MAP_CELL), 0, res - 1), clampi(int(mid.z / CitySimulation.MAP_CELL), 0, res - 1))
		vc_cells[g] = maxf(float(vc_cells.get(g, 0.0)), float(seg_vc[sid_v]))
	return {"lv": lv_cells, "poll": poll_cells, "price": price_cells, "traffic": vc_cells}

# Low-RAM binary gzip snapshot (avoids 100MB+ JSON string spikes on mobile mega-cities like Seoul/NY)
static func _save_binary_baseline(sim: CitySimulation, extra: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(BASELINE_BIN.get_base_dir())
	var f := FileAccess.open_compressed(BASELINE_BIN, FileAccess.WRITE, FileAccess.COMPRESSION_GZIP)
	if f == null:
		return SaveSystem.save(sim, BASELINE_SLOT, extra)
	var payload := {
		"map": TerrainField.map_id,
		"sim": sim.to_dict(),
		"extra": extra
	}
	f.store_var(payload, false)
	f.close()
	return ""

static func _load_binary_baseline(sim: CitySimulation, out_extra: Dictionary) -> String:
	if FileAccess.file_exists(BASELINE_BIN):
		var f := FileAccess.open_compressed(BASELINE_BIN, FileAccess.READ, FileAccess.COMPRESSION_GZIP)
		if f != null:
			var d = f.get_var(false)
			f.close()
			if d is Dictionary and d.has("sim"):
				if str(d.get("map", TerrainField.map_id)) != TerrainField.map_id:
					return "다른 지도의 기준선입니다 — 현재 도시에서 기준선을 다시 고정하세요"
				sim.load_dict(d["sim"])
				out_extra.merge(d.get("extra", {}), true)
				return ""
	if FileAccess.file_exists(SaveSystem.path_for(BASELINE_SLOT)):
		return SaveSystem.load_into(sim, BASELINE_SLOT, out_extra)
	return "저장된 기준선(Baseline) 스냅샷이 없습니다"

func capture_baseline(sim: CitySimulation, label: String = "기준선", extra: Dictionary = {}) -> Dictionary:
	last_od = TransportAnalytics.compute_od_and_vc(sim)
	var kpis := snapshot_kpis(sim, last_od, false)
	var spatial := _capture_spatial(sim, last_od)
	_save_binary_baseline(sim, extra)
	baseline = {
		"label": label,
		"captured_at": int(Time.get_unix_time_from_system()),
		"seed": int(sim.state.get("sim_seed", 42)),
		"kpis": kpis,
		"spatial": spatial
	}
	history_rows = [kpis]
	return baseline

func restore_baseline(sim: CitySimulation, out_extra: Dictionary = {}) -> String:
	var err := _load_binary_baseline(sim, out_extra)
	if err == "" or err == "OK_TERRAIN":
		sim.set_sim_seed(int(baseline.get("seed", 42)))
		TransportAnalytics.invalidate_cache()
		last_od = TransportAnalytics.compute_od_and_vc(sim)
	return err

# Synchronous macro-only fast-forward (used by headless tests & MCP tools)
func fast_forward(sim: CitySimulation, days: int, det_seed: int = -1) -> Dictionary:
	days = clampi(days, 1, 730)
	if det_seed >= 0:
		sim.set_sim_seed(det_seed)
	var ticks_per_day := 1 if sim.buildings.size() > 2500 else 2
	var map_every := 10 if sim.buildings.size() > 2500 else 5
	var sample_every := maxi(1, days / 24)
	for d in range(days):
		var do_maps := ((d + 1) % map_every == 0) or (d == days - 1)
		sim.step_macro_day(ticks_per_day, do_maps)
		if (d + 1) % sample_every == 0 or d == days - 1:
			var row := snapshot_kpis(sim, {}, false)
			history_rows.append(row)
			if history_rows.size() > 120:
				history_rows.pop_front()
	sim.run_tick(0.0)
	TransportAnalytics.invalidate_cache()
	last_od = TransportAnalytics.compute_od_and_vc(sim)
	return compare_with_baseline(sim)

# ANR-free frame-budgeted async fast-forward for mobile & desktop UI:
# yields via process_frame whenever elapsed frame time exceeds budget_ms (10ms mobile / 16ms desktop).
func fast_forward_async(sim: CitySimulation, days: int, tree: SceneTree, det_seed: int = -1, progress_cb: Callable = Callable(), budget_ms: int = 12) -> Dictionary:
	days = clampi(days, 1, 730)
	is_fast_forwarding = true
	_ff_cancel = false
	if det_seed >= 0:
		sim.set_sim_seed(det_seed)
	var ticks_per_day := 1 if sim.buildings.size() > 2000 else 2
	var map_every := 12 if sim.buildings.size() > 2000 else 6
	var sample_every := maxi(1, days / 24)
	var frame_t0 := Time.get_ticks_msec()
	var done := 0
	for d in range(days):
		if _ff_cancel:
			break
		var do_maps := ((d + 1) % map_every == 0) or (d == days - 1)
		sim.step_macro_day(ticks_per_day, do_maps)
		done = d + 1
		if done % sample_every == 0 or d == days - 1:
			var row := snapshot_kpis(sim, {}, false)
			history_rows.append(row)
			if history_rows.size() > 120:
				history_rows.pop_front()
		if Time.get_ticks_msec() - frame_t0 >= budget_ms:
			if progress_cb.is_valid():
				progress_cb.call(done, days)
			await tree.process_frame
			frame_t0 = Time.get_ticks_msec()
	sim.run_tick(0.0)
	TransportAnalytics.invalidate_cache()
	last_od = TransportAnalytics.compute_od_and_vc(sim)
	is_fast_forwarding = false
	var was_canceled := _ff_cancel
	_ff_cancel = false
	if progress_cb.is_valid():
		progress_cb.call(done, days)
	var cmp := compare_with_baseline(sim)
	cmp["days_done"] = done
	cmp["canceled"] = was_canceled
	return cmp

# Metric definitions: [key, label, unit, higher_is_better]
const COMPARE_SPECS := [
	["population", "인구", "명", 1],
	["total_jobs", "일자리", "개", 1],
	["unemployment", "실업률", "%", -1],
	["daily_net", "일일 재정수지", "₩", 1],
	["happiness", "시민 행복도", "%", 1],
	["traffic_flow", "교통 원활도", "%", 1],
	["avg_commute_min", "평균 통근시간", "분", -1],
	["transit_share", "대중교통 분담률", "%", 1],
	["max_vc", "최대 혼잡도 (V/C)", "", -1],
	["house_price", "평균 집값(평당)", "만", 0],
	["pir", "주거부담 (PIR)", "배", -1],
	["pm25", "초미세먼지 (PM2.5)", "㎍", -1],
	["uhi_delta", "열섬 온도차 (UHI)", "°C", -1],
	["resilience_score", "도시 복원력 점수", "점", 1]
]

func compare_with_baseline(sim: CitySimulation) -> Dictionary:
	last_od = TransportAnalytics.compute_od_and_vc(sim, 36)
	var cur := snapshot_kpis(sim, last_od)
	var base_kpis: Dictionary = baseline.get("kpis", cur)
	var rows: Array = []
	for sp in COMPARE_SPECS:
		var k: String = sp[0]
		var bv: float = float(base_kpis.get(k, 0.0))
		var cv: float = float(cur.get(k, 0.0))
		var dv: float = cv - bv
		var pct: float = (dv / absf(bv) * 100.0) if absf(bv) > 0.001 else 0.0
		var dir: int = int(sp[3])
		var status := "neutral"
		if absf(dv) > 0.05 and dir != 0:
			status = "good" if (dv * float(dir) > 0.0) else "bad"
		rows.append({
			"key": k, "label": str(sp[1]), "unit": str(sp[2]),
			"before": bv, "after": cv, "delta": snappedf(dv, 0.1),
			"pct": snappedf(pct, 0.1), "status": status
		})
	return {
		"has_baseline": has_baseline(),
		"baseline_label": str(baseline.get("label", "현재 시점")),
		"day_before": int(base_kpis.get("day", cur["day"])),
		"day_after": int(cur["day"]),
		"current": cur,
		"baseline": base_kpis,
		"rows": rows,
		"od_summary": last_od.get("summary", {}),
		"bottlenecks": last_od.get("bottlenecks", [])
	}

# Spatial diff grid: returns {metric, cells: {Vector2i -> float (-1..+1 where +1=improved, -1=degraded)}}
func diff_grid(sim: CitySimulation, metric: String) -> Dictionary:
	if not has_baseline():
		return {"metric": metric, "cells": {}}
	var od_now := last_od if not last_od.is_empty() else TransportAnalytics.compute_od_and_vc(sim, 36)
	var cur_sp := _capture_spatial(sim, od_now)
	var base_sp: Dictionary = baseline.get("spatial", {})
	var cur_m: Dictionary = cur_sp.get(metric, {})
	var base_m: Dictionary = base_sp.get(metric, {})
	var out: Dictionary = {}
	var scale := 1.0
	var sign_dir := 1.0
	match metric:
		"lv": scale = 18.0; sign_dir = 1.0
		"poll": scale = 0.25; sign_dir = -1.0
		"price": scale = 280.0; sign_dir = -1.0   # lower price pressure = green affordability gain
		"traffic": scale = 0.35; sign_dir = -1.0  # lower V/C = green congestion relief
	var keys := {}
	for g in cur_m.keys(): keys[g] = true
	for g in base_m.keys(): keys[g] = true
	for g in keys.keys():
		var dv: float = (float(cur_m.get(g, 0.0)) - float(base_m.get(g, 0.0))) * sign_dir
		var norm := clampf(dv / scale, -1.0, 1.0)
		if absf(norm) > 0.04:
			out[g] = norm
	return {"metric": metric, "cells": out}

# ---------------------------------------------------------------------------
# Explainable Simulation: factor breakdown for key urban metrics
# ---------------------------------------------------------------------------
static func explain_metrics(sim: CitySimulation) -> Dictionary:
	var lv: float = float(sim.state.get("avg_land_value", 30.0))
	var sq: float = float(sim.state.get("school_avg", 0.3))
	var tr: float = float(sim.state.get("transit_share", 0.0))
	var mkt: float = float(sim.state.get("market", 1.0))
	var ph_avg := 0.0
	if not sim.districts.list.is_empty():
		for d in sim.districts.list:
			ph_avg += sim.districts.ordinance(int(d["id"]), "public_housing")
		ph_avg /= float(sim.districts.list.size())

	var price_factors := [
		{"label": "평균 지가 수준", "val": snappedf((lv - 35.0) * 1.4, 0.1), "text": "지가 %.0f" % lv},
		{"label": "학군 · 교육 인프라", "val": snappedf(sq * 45.0, 0.1), "text": "학군 %.0f%%" % (sq * 100.0)},
		{"label": "역세권 · 대중교통 접근성", "val": snappedf(tr * 32.0, 0.1), "text": "분담률 %.0f%%" % (tr * 100.0)},
		{"label": "거시 부동산 경기", "val": snappedf((mkt - 1.0) * 100.0, 0.1), "text": "경기지수 %.2f" % mkt},
		{"label": "공공임대 조례 완화", "val": snappedf(-ph_avg * 44.0, 0.1), "text": "공공임대 %.0f%%" % (ph_avg * 100.0)}
	]

	var tax_avg := (float(sim.state.get("tax_res", 0.09)) + float(sim.state.get("tax_com", 0.09))) * 50.0
	var pm: float = float(sim.state.get("pm25", 22.0))
	var unemp: float = float(sim.state.get("unemployment", 0.0)) * 100.0
	var pir: float = float(sim.state.get("pir", 8.0))
	var happy_factors := [
		{"label": "세율 부담 (평균 %.1f%%)" % tax_avg, "val": snappedf((9.5 - tax_avg) * 3.5, 0.1), "text": "기준 9.5%% 대비"},
		{"label": "고용 · 실업률 (%.1f%%)" % unemp, "val": snappedf(maxf(0.0, unemp - 5.0) * -1.8, 0.1), "text": "5%% 초과 시 감점"},
		{"label": "주거비 부담 (PIR %.1f)" % pir, "val": snappedf(maxf(0.0, pir - 11.0) * -1.6, 0.1), "text": "11배 초과 시 감점"},
		{"label": "대기질 (PM2.5 %.0f㎍)" % pm, "val": snappedf(clampf((30.0 - pm) * 0.25, -12.0, 6.0), 0.1), "text": "35㎍ 초과 나쁨"},
		{"label": "도시열섬 (UHI +%.1f°C)" % float(sim.state.get("uhi_delta", 1.0)), "val": snappedf(-maxf(0.0, float(sim.state.get("uhi_delta", 1.0)) - 2.0) * 3.0, 0.1), "text": "녹지·공원 확충 시 완화"}
	]

	var pow_r := float(sim.state.get("power_prod", 0.0)) / maxf(1.0, float(sim.state.get("power_use", 1.0)))
	var wat_r := float(sim.state.get("water_prod", 0.0)) / maxf(1.0, float(sim.state.get("water_use", 1.0)))
	var res_factors := [
		{"label": "전력 예비율", "val": snappedf((pow_r - 1.0) * 100.0, 0.1), "text": "%.0f / %.0f MW" % [float(sim.state.get("power_prod", 0.0)), float(sim.state.get("power_use", 0.0))]},
		{"label": "상수도 예비율", "val": snappedf((wat_r - 1.0) * 100.0, 0.1), "text": "%.0f / %.0f" % [float(sim.state.get("water_prod", 0.0)), float(sim.state.get("water_use", 0.0))]},
		{"label": "침수 피해 건물", "val": float(-int(sim.state.get("flood_hits", 0)) * 6), "text": "%d동 침수" % int(sim.state.get("flood_hits", 0))},
		{"label": "열섬 완화 (녹지)", "val": snappedf((3.0 - float(sim.state.get("uhi_delta", 1.0))) * 6.0, 0.1), "text": "+%.1f°C" % float(sim.state.get("uhi_delta", 1.0))},
		{"label": "교통 원활도", "val": snappedf((float(sim.state.get("traffic_flow", 1.0)) - 0.7) * 40.0, 0.1), "text": "%.0f%%" % (float(sim.state.get("traffic_flow", 1.0)) * 100.0)}
	]

	return {
		"house_price": {"value": int(round(float(sim.state.get("house_price", 0.0)))), "factors": price_factors},
		"happiness": {"value": snappedf(float(sim.state.get("happiness", 0.0)) * 100.0, 0.1), "factors": happy_factors},
		"resilience": {"value": snappedf(float(sim.state.get("resilience_score", 100.0)), 0.1), "factors": res_factors}
	}

# ---------------------------------------------------------------------------
# Resilience Shock Injector (Stress Testing)
# ---------------------------------------------------------------------------
func inject_shock(sim: CitySimulation, kind: String, duration_days: int = 14) -> Dictionary:
	var msg := ""
	var focus_pos := Vector3(TerrainField.WORLD_CENTER, 24.0, TerrainField.WORLD_CENTER)
	match kind:
		"extreme_rain":
			sim.trigger_flood(3.4)
			sim.run_tick(0.0)
			msg = "100년 빈도 극한 폭우(+3.4m 수위 상승) 주입 — 침수 건물 %d동" % int(sim.state.get("flood_hits", 0))
		"heatwave":
			sim.state["heatwave_days"] = maxi(3, duration_days)
			sim.run_tick(0.0)
			msg = "폭염·도시열섬 경보 %d일 주입 (UHI +%.1f°C · 냉방 전력 피크 증가)" % [int(sim.state["heatwave_days"]), float(sim.state.get("uhi_delta", 0.0))]
		"road_closure":
			# Pick the highest-V/C bottleneck segment (or busiest segment) and close it
			last_od = TransportAnalytics.compute_od_and_vc(sim, 36)
			var bns: Array = last_od.get("bottlenecks", [])
			var target_sid := -1
			var target_name := ""
			for bn in bns:
				if not bool(bn.get("closed", false)):
					target_sid = int(bn["sid"])
					target_name = str(bn["name"])
					focus_pos = bn["pos"]
					break
			if target_sid < 0 and not sim.roads.segments.is_empty():
				target_sid = int(sim.roads.segments.keys()[0])
				target_name = "도로 #%d" % target_sid
				focus_pos = sim.roads.sample_pos(sim.roads.segments[target_sid], 0.5)
			if target_sid >= 0:
				var prev: int = int(sim.state.get("closed_road_sid", -1))
				if prev >= 0:
					sim.roads.set_segment_closed(prev, false)
				sim.roads.set_segment_closed(target_sid, true)
				sim.state["closed_road_sid"] = target_sid
				sim.state["closed_road_days"] = maxi(3, duration_days)
				sim.roads_changed.emit()
				last_od = TransportAnalytics.compute_od_and_vc(sim, 36)
				msg = "핵심 간선도로 '%s' %d일간 전면 통제 — 우회 교통량 재배정 완료" % [target_name, int(sim.state["closed_road_days"])]
			else:
				return {"ok": false, "error": "통제할 도로가 없습니다"}
		"power_outage":
			var best_b: Dictionary = {}
			var best_mw := 0.0
			for b in sim.buildings:
				if b["status"] != "active":
					continue
				var pw: float = float(CitySimulation.BUILDING_SPECS[b["type"]].get("pow", 0.0))
				if pw > best_mw:
					best_mw = pw
					best_b = b
			if best_b.is_empty():
				return {"ok": false, "error": "가동 중인 발전소가 없습니다"}
			sim.state["outage_bid"] = int(best_b["id"])
			sim.state["outage_days"] = maxi(3, duration_days)
			focus_pos = best_b["pos"]
			sim.run_tick(0.0)
			msg = "주력 발전소 '%s'(%.0f MW) %d일간 가동 중단 — 전력 예비율 %.1f%%" % [
				str(CitySimulation.BUILDING_SPECS[best_b["type"]]["name"]), best_mw, int(sim.state["outage_days"]),
				(float(sim.state.get("power_prod", 0.0)) / maxf(1.0, float(sim.state.get("power_use", 1.0))) - 1.0) * 100.0
			]
		"aging_shock":
			sim.state["aging_shock_days"] = maxi(30, duration_days)
			sim.state["fertility"] = 0.52
			sim.run_tick(0.0)
			msg = "초저출산(0.52명)·급속 고령화 충격 %d일 주입" % int(sim.state["aging_shock_days"])
		_:
			return {"ok": false, "error": "알 수 없는 충격 시나리오: %s" % kind}
	sim.push_news("[스트레스 테스트] " + msg, focus_pos, -1, "warn")
	return {"ok": true, "kind": kind, "message": msg, "focus": focus_pos, "report": resilience_report(sim)}

func clear_shocks(sim: CitySimulation) -> void:
	var sid: int = int(sim.state.get("closed_road_sid", -1))
	if sid >= 0:
		sim.roads.set_segment_closed(sid, false)
		sim.roads_changed.emit()
	sim.state["closed_road_sid"] = -1
	sim.state["closed_road_days"] = 0
	sim.state["outage_bid"] = -1
	sim.state["outage_days"] = 0
	sim.state["heatwave_days"] = 0
	sim.state["aging_shock_days"] = 0
	if str(sim.state.get("flood_phase", "")) != "":
		sim._end_flood()
	sim.run_tick(0.0)

static func resilience_report(sim: CitySimulation) -> Dictionary:
	var active: Array[String] = []
	if str(sim.state.get("flood_phase", "")) != "":
		active.append("집중호우/침수 (%d동)" % int(sim.state.get("flood_hits", 0)))
	if int(sim.state.get("heatwave_days", 0)) > 0:
		active.append("폭염·열섬 (%d일 남음)" % int(sim.state.get("heatwave_days", 0)))
	if int(sim.state.get("outage_days", 0)) > 0:
		active.append("발전소 고장 (%d일 남음)" % int(sim.state.get("outage_days", 0)))
	if int(sim.state.get("closed_road_days", 0)) > 0:
		active.append("간선도로 통제 (%d일 남음)" % int(sim.state.get("closed_road_days", 0)))
	if int(sim.state.get("aging_shock_days", 0)) > 0:
		active.append("초저출산 충격 (%d일 남음)" % int(sim.state.get("aging_shock_days", 0)))
	var score: float = float(sim.state.get("resilience_score", 100.0))
	var grade := "A" if score >= 85.0 else ("B" if score >= 70.0 else ("C" if score >= 55.0 else "D"))
	var pow_ok := float(sim.state.get("power_prod", 0.0)) >= float(sim.state.get("power_use", 0.0))
	var wat_ok := float(sim.state.get("water_prod", 0.0)) >= float(sim.state.get("water_use", 0.0))
	return {
		"score": score,
		"grade": grade,
		"active_shocks": active,
		"power_ok": pow_ok,
		"water_ok": wat_ok,
		"flood_hits": int(sim.state.get("flood_hits", 0)),
		"uhi_delta": float(sim.state.get("uhi_delta", 0.0)),
		"traffic_flow": snappedf(float(sim.state.get("traffic_flow", 1.0)) * 100.0, 0.1)
	}

# ---------------------------------------------------------------------------
# Public-Data Calibration (JSON Dictionary or CSV text)
# ---------------------------------------------------------------------------
static func apply_calibration(sim: CitySimulation, cfg: Dictionary) -> Dictionary:
	var updated_city := 0
	var updated_districts := 0
	if cfg.has("fertility"):
		sim.state["fertility"] = clampf(float(cfg["fertility"]), 0.4, 2.2)
		updated_city += 1
	if cfg.has("market"):
		sim.state["market"] = clampf(float(cfg["market"]), 0.5, 2.0)
		updated_city += 1
	if cfg.has("pm25"):
		sim.state["pm25"] = clampf(float(cfg["pm25"]), 5.0, 150.0)
		updated_city += 1
	if cfg.has("transit_fare"):
		sim.state["transit_fare"] = clampf(float(cfg["transit_fare"]), 0.5, 2.0)
		updated_city += 1
	var drows: Array = cfg.get("districts", [])
	for row in drows:
		if not (row is Dictionary):
			continue
		var r: Dictionary = row
		var dname := str(r.get("name", r.get("district", ""))).strip_edges()
		if dname.is_empty():
			continue
		var d := sim.districts.find_by_name(dname)
		if d.is_empty():
			continue
		var did: int = int(d["id"])
		var changed := false
		for ok in ["far_cap", "height_cap", "congestion_toll", "redev_age", "public_housing", "price_mult"]:
			if r.has(ok):
				sim.set_district_ordinance(did, ok, float(r[ok]))
				changed = true
		if changed:
			updated_districts += 1
	sim.run_tick(0.0)
	return {"ok": true, "updated_city_params": updated_city, "updated_districts": updated_districts}

static func apply_calibration_csv(sim: CitySimulation, csv_text: String) -> Dictionary:
	var lines := csv_text.strip_edges().split("\n")
	if lines.size() < 2:
		return {"ok": false, "error": "CSV 헤더와 데이터 행이 필요합니다 (예: district,price_mult,far_cap)"}
	var headers := lines[0].strip_edges().split(",")
	var drows: Array = []
	for i in range(1, lines.size()):
		var ln := lines[i].strip_edges()
		if ln.is_empty():
			continue
		var cols := ln.split(",")
		var rec := {}
		for ci in range(mini(headers.size(), cols.size())):
			var hk := headers[ci].strip_edges()
			var hv := cols[ci].strip_edges()
			if hk == "district" or hk == "name":
				rec["name"] = hv
			elif hv.is_valid_float():
				rec[hk] = float(hv)
		if rec.has("name"):
			drows.append(rec)
	return apply_calibration(sim, {"districts": drows})

# ---------------------------------------------------------------------------
# Report Exporters: CSV (time-series), GeoJSON (spatial), HTML (executive A/B)
# ---------------------------------------------------------------------------
static func _stamp() -> String:
	var dt := Time.get_datetime_dict_from_unix_time(int(Time.get_unix_time_from_system()) + 9 * 3600)
	return "%04d%02d%02d_%02d%02d%02d" % [int(dt["year"]), int(dt["month"]), int(dt["day"]), int(dt["hour"]), int(dt["minute"]), int(dt["second"])]

func export_csv(sim: CitySimulation, abs_path: String = "") -> Dictionary:
	var path := abs_path
	if path.is_empty():
		path = SaveSystem.backup_dir().path_join("sim_timeseries_%s.csv" % _stamp())
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var rows := history_rows.duplicate()
	var cur := snapshot_kpis(sim, last_od)
	if rows.is_empty() or int(rows[-1].get("day", -1)) != int(cur["day"]):
		rows.append(cur)
	var cols := ["day", "population", "total_jobs", "unemployment", "daily_net", "treasury", "happiness",
		"traffic_flow", "avg_commute_min", "transit_share", "max_vc", "house_price", "pir", "pm25", "uhi_delta", "old_ratio", "resilience_score"]
	var lines: PackedStringArray = [",".join(cols)]
	for r in rows:
		var vals: PackedStringArray = []
		for c in cols:
			vals.append(str(r.get(c, "")))
		lines.append(",".join(vals))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "CSV 저장 실패: %s" % error_string(FileAccess.get_open_error())}
	f.store_string("\n".join(lines) + "\n")
	f.close()
	return {"ok": true, "path": path, "rows": rows.size()}

func export_geojson(sim: CitySimulation, abs_path: String = "") -> Dictionary:
	var path := abs_path
	if path.is_empty():
		path = SaveSystem.backup_dir().path_join("sim_spatial_%s.geojson" % _stamp())
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var od := last_od if not last_od.is_empty() else TransportAnalytics.compute_od_and_vc(sim, 36)
	var seg_vc: Dictionary = od.get("seg_vc", {})
	var features: Array = []
	for sid_v in sim.roads.segments.keys():
		var sid: int = int(sid_v)
		var seg: Dictionary = sim.roads.segments[sid]
		var p0: Vector3 = sim.roads.sample_pos(seg, 0.0)
		var p1: Vector3 = sim.roads.sample_pos(seg, 1.0)
		features.append({
			"type": "Feature",
			"geometry": {"type": "LineString", "coordinates": [
				[snappedf(p0.x - TerrainField.WORLD_CENTER, 0.1), snappedf(TerrainField.WORLD_CENTER - p0.z, 0.1)],
				[snappedf(p1.x - TerrainField.WORLD_CENTER, 0.1), snappedf(TerrainField.WORLD_CENTER - p1.z, 0.1)]
			]},
			"properties": {
				"kind": "road", "id": sid, "type": int(seg["type"]),
				"length_m": snappedf(float(seg["length"]), 0.1),
				"vc_ratio": snappedf(float(seg_vc.get(sid, 0.0)), 0.02),
				"congestion": snappedf(float(seg.get("congestion", 0.0)), 0.02),
				"closed": bool(seg.get("closed", false))
			}
		})
	for d in sim.districts.list:
		var did: int = int(d["id"])
		var c := sim.districts.centroid(did)
		var ds: Dictionary = sim.district_stats.get(did, {})
		features.append({
			"type": "Feature",
			"geometry": {"type": "Point", "coordinates": [
				snappedf(c.x - TerrainField.WORLD_CENTER, 0.1), snappedf(TerrainField.WORLD_CENTER - c.z, 0.1)
			]},
			"properties": {
				"kind": "district", "id": did, "name": str(d["name"]),
				"population": int(ds.get("pop", 0)), "jobs": int(ds.get("jobs", 0)),
				"ordinances": d.get("ordinances", {})
			}
		})
	var gj := {"type": "FeatureCollection", "name": str(sim.state.get("city_name", "Metroville")), "features": features}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "GeoJSON 저장 실패: %s" % error_string(FileAccess.get_open_error())}
	f.store_string(JSON.stringify(gj, "  "))
	f.close()
	return {"ok": true, "path": path, "features": features.size()}

func export_html_report(sim: CitySimulation, abs_path: String = "") -> Dictionary:
	var path := abs_path
	if path.is_empty():
		path = SaveSystem.backup_dir().path_join("sim_report_%s.html" % _stamp())
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var cmp := compare_with_baseline(sim)
	var res := resilience_report(sim)
	var rows_html := ""
	for r in cmp["rows"]:
		var col := "#94a3b8"
		if str(r["status"]) == "good": col = "#34d399"
		elif str(r["status"]) == "bad": col = "#f87171"
		var dsign := "+" if float(r["delta"]) > 0.0 else ""
		rows_html += "<tr><td>%s</td><td>%s%s</td><td>%s%s</td><td style='color:%s;font-weight:700'>%s%s (%s%.1f%%)</td></tr>\n" % [
			str(r["label"]), str(r["before"]), str(r["unit"]), str(r["after"]), str(r["unit"]),
			col, dsign, str(r["delta"]), dsign, float(r["pct"])
		]
	var bn_html := ""
	for bn in cmp["bottlenecks"]:
		bn_html += "<li><b>%s</b> — V/C %.2f (교통량 %d / 용량 %d%s)</li>\n" % [
			str(bn["name"]), float(bn["vc"]), int(bn["volume"]), int(bn["capacity"]),
			" · 통제중" if bool(bn.get("closed", false)) else ""
		]
	if bn_html.is_empty():
		bn_html = "<li>혼잡 병목 구간 없음</li>"
	var html := """<!doctype html>
<html lang="ko"><head><meta charset="utf-8"><title>Metroville 3D 도시 시뮬레이션 리포트</title>
<style>body{font-family:system-ui,-apple-system,sans-serif;background:#0b111a;color:#e2e8f0;max-width:920px;margin:28px auto;padding:0 20px;line-height:1.5}
h1,h2{color:#7dd3fc}table{width:100%%;border-collapse:collapse;margin:12px 0 24px;background:#111a28;border-radius:8px;overflow:hidden}
th,td{padding:10px 12px;border-bottom:1px solid #1e293b;text-align:left}th{background:#162235;color:#bae6fd}
.card{background:#111a28;border:1px solid #1e293b;border-radius:10px;padding:16px;margin:14px 0}</style></head>
<body><h1>Metroville 3D — 도시 시뮬레이션 분석 리포트</h1>
<p>도시: <b>%s</b> · 기준선 Day %d → 현재 Day %d · 복원력 등급 <b>%s (%.1f점)</b></p>
<div class="card"><h2>1. What-If 기준선 대비 지표 변화 (A/B 비교)</h2>
<table><thead><tr><th>지표</th><th>기준선</th><th>현재</th><th>변화량 (Δ)</th></tr></thead><tbody>%s</tbody></table></div>
<div class="card"><h2>2. 도로 혼잡 병목 Top 10 (BPR V/C)</h2><ol>%s</ol></div>
<div class="card"><h2>3. 도시 복원력 및 활성 충격</h2><p>활성 충격: %s</p></div>
</body></html>""" % [
		str(sim.state.get("city_name", "")), int(cmp["day_before"]), int(cmp["day_after"]),
		str(res["grade"]), float(res["score"]), rows_html, bn_html,
		", ".join(res["active_shocks"]) if not (res["active_shocks"] as Array).is_empty() else "없음 (정상 운영)"
	]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "HTML 리포트 저장 실패: %s" % error_string(FileAccess.get_open_error())}
	f.store_string(html)
	f.close()
	return {"ok": true, "path": path}
