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
var scenario_slots: Dictionary = {}  # "A"/"B"/"C" -> saved alternative KPIs + B/C & NPV
var interventions: Array = []        # policy/infrastructure timeline markers [{day, label, cat}]
var last_sweep: Dictionary = {}      # most recent sensitivity sweep + Pareto optimal result
var traffic_period: String = "daily" # "daily" | "am_peak" | "pm_peak" | "off_peak"
var last_od: Dictionary = {}         # cached TransportAnalytics result
var last_iso: Dictionary = {}        # cached Isochrone result
var history_rows: Array = []         # detailed daily log during fast-forward / live run
var is_fast_forwarding: bool = false
var _ff_cancel: bool = false

func has_baseline() -> bool:
	return not baseline.is_empty()

func cancel_fast_forward() -> void:
	_ff_cancel = true

func record_intervention(sim: CitySimulation, label: String, cat: String = "policy") -> void:
	interventions.append({
		"day": int(sim.state.get("day", 1)),
		"label": label,
		"cat": cat
	})
	if interventions.size() > 60:
		interventions.pop_front()

static func delete_baseline() -> void:
	if FileAccess.file_exists(BASELINE_BIN):
		DirAccess.remove_absolute(BASELINE_BIN)
	SaveSystem.delete(BASELINE_SLOT)

static func snapshot_kpis(sim: CitySimulation, od: Dictionary = {}, compute_od: bool = true, period: String = "daily") -> Dictionary:
	var od_use: Dictionary = od
	if od_use.is_empty() and compute_od:
		od_use = TransportAnalytics.compute_od_and_vc(sim, -1, period)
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
	last_od = TransportAnalytics.compute_od_and_vc(sim, -1, traffic_period)
	var kpis := snapshot_kpis(sim, last_od, false, traffic_period)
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
	interventions = [{"day": int(kpis["day"]), "label": "기준선 고정 (%s)" % label, "cat": "baseline"}]
	return baseline

func restore_baseline(sim: CitySimulation, out_extra: Dictionary = {}) -> String:
	var err := _load_binary_baseline(sim, out_extra)
	if err == "" or err == "OK_TERRAIN":
		sim.set_sim_seed(int(baseline.get("seed", 42)))
		TransportAnalytics.invalidate_cache()
		last_od = TransportAnalytics.compute_od_and_vc(sim, -1, traffic_period)
		record_intervention(sim, "기준선 복원", "baseline")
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
			var row := snapshot_kpis(sim, {}, false, traffic_period)
			history_rows.append(row)
			if history_rows.size() > 120:
				history_rows.pop_front()
	sim.run_tick(0.0)
	TransportAnalytics.invalidate_cache()
	last_od = TransportAnalytics.compute_od_and_vc(sim, -1, traffic_period)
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
			var row := snapshot_kpis(sim, {}, false, traffic_period)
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
	last_od = TransportAnalytics.compute_od_and_vc(sim, -1, traffic_period)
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
	last_od = TransportAnalytics.compute_od_and_vc(sim, -1, traffic_period)
	var cur := snapshot_kpis(sim, last_od, false, traffic_period)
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
		"bottlenecks": last_od.get("bottlenecks", []),
		"intersections": last_od.get("intersections", []),
		"scenarios": compare_scenarios(sim),
		"interventions": interventions,
		"last_sweep": last_sweep
	}

# Spatial diff grid: returns {metric, cells: {Vector2i -> float (-1..+1 where +1=improved, -1=degraded)}}
func diff_grid(sim: CitySimulation, metric: String) -> Dictionary:
	if metric == "flood_risk":
		var ce := analyze_climate_energy(sim)
		return {"metric": "flood_risk", "cells": ce.get("flood_risk_cells", {})}
	if not has_baseline():
		return {"metric": metric, "cells": {}}
	var od_now := last_od if not last_od.is_empty() else TransportAnalytics.compute_od_and_vc(sim, -1, traffic_period)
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

# ---------------------------------------------------------------------------
# 1. Multi-Scenario A/B/C Parallel Comparison & Cost-Benefit (B/C, NPV)
# ---------------------------------------------------------------------------
func save_scenario_slot(sim: CitySimulation, slot_key: String, label: String = "") -> Dictionary:
	var key := slot_key.to_upper()
	if key != "A" and key != "B" and key != "C":
		key = "A"
	last_od = TransportAnalytics.compute_od_and_vc(sim, -1, traffic_period)
	var cur := snapshot_kpis(sim, last_od, false, traffic_period)
	var base_k: Dictionary = baseline.get("kpis", cur)
	var capex := maxf(100000.0, float(int(base_k.get("treasury", cur["treasury"])) - int(cur["treasury"])))
	var annual_fiscal_delta := float(int(cur["daily_net"]) - int(base_k.get("daily_net", cur["daily_net"]))) * 365.0
	var commute_saved := maxf(-20.0, float(base_k.get("avg_commute_min", cur["avg_commute_min"])) - float(cur["avg_commute_min"]))
	# Economic valuation of time saved + citizen welfare (scaled to game ₩ budget units)
	var annual_time_val := float(cur["population"]) * 0.45 * commute_saved * 18.0
	var happy_delta := float(cur["happiness"]) - float(base_k.get("happiness", cur["happiness"]))
	var annual_welfare := float(cur["population"]) * happy_delta * 2.2
	# 30-year discounted PV at 4.5% discount rate (annuity factor ~ 16.29)
	var annual_total := annual_fiscal_delta + annual_time_val + annual_welfare
	var pv_net_gain := annual_total * 16.29
	var annual_city_budget := maxf(250000.0, absf(float(base_k.get("daily_net", 10000))) * 365.0)
	var pv_cost := capex + annual_city_budget * 0.35 * 16.29
	var pv_benefit := maxf(0.0, pv_cost + pv_net_gain)
	var bc_ratio := snappedf(clampf(pv_benefit / maxf(1.0, pv_cost), 0.0, 9.99), 0.02)
	var npv := int(round(pv_net_gain - capex))
	var slot_name := label if not label.is_empty() else ("대안 %s (Day %d)" % [key, int(cur["day"])])
	var rec := {
		"slot": key, "label": slot_name, "day": int(cur["day"]),
		"kpis": cur, "capex": int(round(capex)),
		"annual_benefit": int(round(annual_total)),
		"bc_ratio": bc_ratio, "npv": npv
	}
	scenario_slots[key] = rec
	record_intervention(sim, "대안 %s 저장 (B/C %.2f)" % [key, bc_ratio], "scenario")
	return rec

func compare_scenarios(sim: CitySimulation) -> Dictionary:
	var list: Array = []
	if has_baseline():
		list.append({
			"slot": "BASE", "label": str(baseline.get("label", "기준선")),
			"kpis": baseline.get("kpis", {}), "capex": 0, "bc_ratio": 1.0, "npv": 0
		})
	for k in ["A", "B", "C"]:
		if scenario_slots.has(k):
			list.append(scenario_slots[k])
	var best_slot := ""
	var best_bc := -999.0
	for item in list:
		if str(item["slot"]) == "BASE":
			continue
		if float(item["bc_ratio"]) > best_bc:
			best_bc = float(item["bc_ratio"])
			best_slot = str(item["slot"])
	return {"slots": list, "best_slot": best_slot, "best_bc": snappedf(best_bc, 0.02) if best_slot != "" else 1.0}

# ---------------------------------------------------------------------------
# 2. Policy Sensitivity Sweep & Pareto Frontier (5-step auto fast-forward)
# ---------------------------------------------------------------------------
const SWEEP_SPECS := {
	"tax": {"label": "통합 세율", "unit": "%", "values": [6.0, 8.0, 10.0, 12.0, 14.0]},
	"transit_fare": {"label": "대중교통 요금", "unit": "%", "values": [50.0, 75.0, 100.0, 150.0, 200.0]},
	"congestion_toll": {"label": "혼잡통행료", "unit": "₩", "values": [0.0, 1000.0, 2000.0, 3500.0, 5000.0]},
	"far_cap": {"label": "지구 용적률 상한", "unit": "%", "values": [200.0, 300.0, 400.0, 600.0, 800.0]}
}

static func _apply_sweep_val(sim: CitySimulation, param: String, val: float) -> void:
	match param:
		"tax":
			var r := clampf(val / 100.0, 0.04, 0.20)
			sim.state["tax_res"] = r
			sim.state["tax_com"] = r
			sim.state["tax_ind"] = r
			sim.run_tick(0.0)
		"transit_fare":
			sim.set_transit_fare(val / 100.0)
		"congestion_toll":
			for d in sim.districts.list:
				sim.set_district_ordinance(int(d["id"]), "congestion_toll", val)
			sim.run_tick(0.0)
		"far_cap":
			for d in sim.districts.list:
				sim.set_district_ordinance(int(d["id"]), "far_cap", val)
			sim.run_tick(0.0)

static func _finalize_sweep(param: String, spec: Dictionary, rows: Array) -> Dictionary:
	# Mark Pareto-nondominated steps on (happiness ↑, daily_net ↑, max_vc ↓) and pick balanced optimal
	var h_min := INF; var h_max := -INF
	var f_min := INF; var f_max := -INF
	var v_min := INF; var v_max := -INF
	for r in rows:
		h_min = minf(h_min, float(r["happiness"])); h_max = maxf(h_max, float(r["happiness"]))
		f_min = minf(f_min, float(r["daily_net"])); f_max = maxf(f_max, float(r["daily_net"]))
		v_min = minf(v_min, float(r["max_vc"])); v_max = maxf(v_max, float(r["max_vc"]))
	var best_idx := 0
	var best_score := -999.0
	for i in range(rows.size()):
		var a: Dictionary = rows[i]
		var dominated := false
		for j in range(rows.size()):
			if i == j: continue
			var b: Dictionary = rows[j]
			if float(b["happiness"]) >= float(a["happiness"]) and float(b["daily_net"]) >= float(a["daily_net"]) and float(b["max_vc"]) <= float(a["max_vc"]):
				if float(b["happiness"]) > float(a["happiness"]) + 0.05 or float(b["daily_net"]) > float(a["daily_net"]) + 50.0 or float(b["max_vc"]) < float(a["max_vc"]) - 0.01:
					dominated = true
					break
		a["pareto"] = not dominated
		var nh := (float(a["happiness"]) - h_min) / maxf(0.1, h_max - h_min)
		var nf := (float(a["daily_net"]) - f_min) / maxf(10.0, f_max - f_min)
		var nv := 1.0 - (float(a["max_vc"]) - v_min) / maxf(0.05, v_max - v_min)
		var score := nh * 0.45 + nf * 0.35 + nv * 0.20 + (0.08 if not dominated else 0.0)
		a["score"] = snappedf(score * 100.0, 0.1)
		if score > best_score:
			best_score = score
			best_idx = i
	return {
		"ok": true, "param": param, "label": str(spec["label"]), "unit": str(spec["unit"]),
		"rows": rows, "best_idx": best_idx, "best": rows[best_idx] if not rows.is_empty() else {}
	}

func run_sensitivity_sweep(sim: CitySimulation, param: String = "tax", days: int = 20) -> Dictionary:
	if not SWEEP_SPECS.has(param):
		return {"ok": false, "error": "지원하지 않는 스윕 변수: %s" % param}
	var spec: Dictionary = SWEEP_SPECS[param]
	var vals: Array = spec["values"]
	days = clampi(days, 5, 90)
	var saved := sim.to_dict()
	var seed_orig := int(sim.state.get("sim_seed", 42))
	var rows: Array = []
	for v in vals:
		sim.load_dict(saved)
		sim.set_sim_seed(seed_orig)
		_apply_sweep_val(sim, param, float(v))
		var ticks := 1 if sim.buildings.size() > 1500 else 2
		for d in range(days):
			sim.step_macro_day(ticks, (d == days - 1))
		sim.run_tick(0.0)
		TransportAnalytics.invalidate_cache()
		var od := TransportAnalytics.compute_od_and_vc(sim, 18, traffic_period)
		var k := snapshot_kpis(sim, od, false, traffic_period)
		rows.append({
			"value": float(v), "happiness": float(k["happiness"]), "daily_net": int(k["daily_net"]),
			"population": int(k["population"]), "transit_share": float(k["transit_share"]),
			"max_vc": float(k["max_vc"]), "pir": float(k["pir"])
		})
	sim.load_dict(saved)
	sim.set_sim_seed(seed_orig)
	TransportAnalytics.invalidate_cache()
	last_od = TransportAnalytics.compute_od_and_vc(sim, -1, traffic_period)
	last_sweep = _finalize_sweep(param, spec, rows)
	return last_sweep

func run_sensitivity_sweep_async(sim: CitySimulation, param: String, tree: SceneTree, days: int = 20, progress_cb: Callable = Callable()) -> Dictionary:
	if not SWEEP_SPECS.has(param):
		return {"ok": false, "error": "지원하지 않는 스윕 변수: %s" % param}
	var spec: Dictionary = SWEEP_SPECS[param]
	var vals: Array = spec["values"]
	days = clampi(days, 5, 90)
	is_fast_forwarding = true
	_ff_cancel = false
	var saved := sim.to_dict()
	var seed_orig := int(sim.state.get("sim_seed", 42))
	var rows: Array = []
	var total_steps := vals.size() * days
	var done_steps := 0
	var frame_t0 := Time.get_ticks_msec()
	for v in vals:
		if _ff_cancel:
			break
		sim.load_dict(saved)
		sim.set_sim_seed(seed_orig)
		_apply_sweep_val(sim, param, float(v))
		var ticks := 1 if sim.buildings.size() > 1500 else 2
		for d in range(days):
			if _ff_cancel:
				break
			sim.step_macro_day(ticks, (d == days - 1))
			done_steps += 1
			if Time.get_ticks_msec() - frame_t0 >= 12:
				if progress_cb.is_valid():
					progress_cb.call(done_steps, total_steps)
				await tree.process_frame
				frame_t0 = Time.get_ticks_msec()
		if _ff_cancel:
			break
		sim.run_tick(0.0)
		TransportAnalytics.invalidate_cache()
		var od := TransportAnalytics.compute_od_and_vc(sim, 18, traffic_period)
		var k := snapshot_kpis(sim, od, false, traffic_period)
		rows.append({
			"value": float(v), "happiness": float(k["happiness"]), "daily_net": int(k["daily_net"]),
			"population": int(k["population"]), "transit_share": float(k["transit_share"]),
			"max_vc": float(k["max_vc"]), "pir": float(k["pir"])
		})
	sim.load_dict(saved)
	sim.set_sim_seed(seed_orig)
	TransportAnalytics.invalidate_cache()
	last_od = TransportAnalytics.compute_od_and_vc(sim, -1, traffic_period)
	is_fast_forwarding = false
	_ff_cancel = false
	if progress_cb.is_valid():
		progress_cb.call(total_steps, total_steps)
	if rows.is_empty():
		return {"ok": false, "canceled": true}
	last_sweep = _finalize_sweep(param, spec, rows)
	return last_sweep

# ---------------------------------------------------------------------------
# 3. Demographics (4-tier Age Pyramid), Income 3-tier & Gentrification Index
# ---------------------------------------------------------------------------
static func analyze_demographics(sim: CitySimulation) -> Dictionary:
	var pop := maxi(1, int(sim.state.get("population", 0)))
	var nc := maxf(0.0, float(sim.state.get("n_child", float(pop) * 0.16)))
	var nw := maxf(0.0, float(sim.state.get("n_work", float(pop) * 0.64)))
	var no := maxf(0.0, float(sim.state.get("n_old", float(pop) * 0.20)))
	var tot_c := maxf(1.0, nc + nw + no)
	var r_child := nc / tot_c
	var r_old := no / tot_c
	var fert := clampf(float(sim.state.get("fertility", 0.9)), 0.4, 2.2)
	var pir := clampf(float(sim.state.get("pir", 8.0)), 2.0, 35.0)
	# Split working-age into Youth (20~39) vs Middle-aged (40~64) using fertility & housing affordability
	var youth_share_of_work := clampf(0.44 + (fert - 0.9) * 0.10 - maxf(0.0, pir - 11.0) * 0.012, 0.26, 0.56)
	var r_youth := (nw / tot_c) * youth_share_of_work
	var r_mid := (nw / tot_c) * (1.0 - youth_share_of_work)

	# School seat capacity vs school-age demand & senior medical load
	var school_cap := 0
	var hosp_cap := 0
	var low_res := 0; var mid_res := 0; var high_res := 0
	var avg_price := maxf(400.0, float(sim.state.get("house_price", 1500.0)))
	var zone_acc: Dictionary = {}   # id -> {name, pop, price_sum, lv_sum, w, ph_ratio}
	var use_dist := sim.districts.list.size() >= 2
	for d in sim.districts.list:
		var did := int(d["id"])
		zone_acc[did] = {"id": did, "name": str(d["name"]), "pop": 0, "price_sum": 0.0, "lv_sum": 0.0, "w": 0.0,
			"ph": sim.districts.ordinance(did, "public_housing"), "far": sim.districts.ordinance(did, "far_cap")}

	for b in sim.buildings:
		if b["status"] != "active":
			continue
		var bt := str(b["type"])
		if bt == "school": school_cap += 1200
		elif bt == "university": school_cap += 2400
		elif bt == "clinic": hosp_cap += 1600
		elif bt == "hospital": hosp_cap += 5500
		var res_n := int(b.get("residents", 0))
		if res_n <= 0:
			continue
		var bp := float(b.get("price", avg_price))
		if bp < avg_price * 0.80: low_res += res_n
		elif bp > avg_price * 1.22: high_res += res_n
		else: mid_res += res_n
		var did := int(b.get("did", 0))
		if use_dist and zone_acc.has(did):
			var z: Dictionary = zone_acc[did]
			z["pop"] = int(z["pop"]) + res_n
			z["price_sum"] = float(z["price_sum"]) + bp * float(res_n)
			z["lv_sum"] = float(z["lv_sum"]) + sim.sample_map("lv", b["pos"]) * float(res_n)
			z["w"] = float(z["w"]) + float(res_n)

	var school_age := int(round(float(pop) * r_child * 0.85))
	var senior_pop := int(round(float(pop) * r_old))
	var school_load := snappedf(float(school_age) / float(maxi(1, school_cap)) * 100.0, 0.1) if school_cap > 0 else (150.0 if school_age > 0 else 0.0)
	var school_status := "과밀" if school_load > 105.0 else ("유휴" if school_load < 55.0 else "적정")
	var care_load := snappedf(float(senior_pop) / float(maxi(1, hosp_cap)) * 100.0, 0.1) if hosp_cap > 0 else (150.0 if senior_pop > 0 else 0.0)
	var care_status := "부족" if care_load > 105.0 else ("여유" if care_load < 60.0 else "적정")

	var tot_inc := maxi(1, low_res + mid_res + high_res)
	var low_pct := snappedf(float(low_res) / float(tot_inc) * 100.0, 0.1)
	var mid_pct := snappedf(float(mid_res) / float(tot_inc) * 100.0, 0.1)
	var high_pct := snappedf(maxf(0.0, 100.0 - low_pct - mid_pct), 0.1)

	# District gentrification / displacement index (0..100)
	var g_list: Array = []
	var max_gentri := 0.0
	for k in zone_acc.keys():
		var z: Dictionary = zone_acc[k]
		if int(z["pop"]) <= 0:
			continue
		var wt := maxf(1.0, float(z["w"]))
		var zp := float(z["price_sum"]) / wt
		var zlv := float(z["lv_sum"]) / wt
		var ph := float(z["ph"])
		var prem := zp / avg_price
		var risk := clampf((prem - 0.85) * 58.0 + maxf(0.0, pir - 9.0) * 3.8 + maxf(0.0, zlv - 40.0) * 0.45 - ph * 55.0, 0.0, 100.0)
		var lvl := "위험" if risk >= 65.0 else ("주의" if risk >= 40.0 else "안정")
		if risk > max_gentri:
			max_gentri = risk
		g_list.append({
			"id": int(z["id"]), "name": str(z["name"]), "pop": int(z["pop"]),
			"avg_price": int(round(zp)), "public_housing_pct": int(round(ph * 100.0)),
			"risk": snappedf(risk, 0.1), "level": lvl
		})
	g_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["risk"]) > float(b["risk"]))
	# Fallback citywide gentrification score if no districts exist
	var city_gentri := max_gentri if not g_list.is_empty() else clampf(maxf(0.0, pir - 8.5) * 6.8 + maxf(0.0, float(sim.state.get("avg_land_value", 30.0)) - 38.0) * 0.55, 0.0, 100.0)

	return {
		"pyramid": [
			{"label": "유소년 (0~19)", "pct": snappedf(r_child * 100.0, 0.1), "count": int(round(float(pop) * r_child))},
			{"label": "청년 (20~39)", "pct": snappedf(r_youth * 100.0, 0.1), "count": int(round(float(pop) * r_youth))},
			{"label": "중장년 (40~64)", "pct": snappedf(r_mid * 100.0, 0.1), "count": int(round(float(pop) * r_mid))},
			{"label": "고령층 (65+)", "pct": snappedf(r_old * 100.0, 0.1), "count": senior_pop}
		],
		"income": {"low_pct": low_pct, "mid_pct": mid_pct, "high_pct": high_pct},
		"school_load_pct": school_load, "school_status": school_status, "school_cap": school_cap,
		"care_load_pct": care_load, "care_status": care_status, "hosp_cap": hosp_cap,
		"gentrification_index": snappedf(city_gentri, 0.1),
		"gentrification_zones": g_list
	}

# ---------------------------------------------------------------------------
# 4. Carbon / Net-Zero, 24h Energy Duck Curve & Impervious Pluvial Flood Risk
# ---------------------------------------------------------------------------
static func analyze_climate_energy(sim: CitySimulation) -> Dictionary:
	var pop := maxi(1, int(sim.state.get("population", 0)))
	var coal_mw := 0.0; var gas_mw := 0.0; var grid_mw := 0.0; var wind_mw := 0.0; var solar_mw := 0.0; var waste_mw := 0.0
	var bld_footprint := 0.0
	var green_area := 0.0
	var pump_cap := 0.0
	var sub_count := 0
	var res := CitySimulation.MAP_RES
	var cell_imp: Dictionary = {}    # Vector2i -> impervious score
	var cell_elev: Dictionary = {}   # Vector2i -> lowest building elevation

	for b in sim.buildings:
		if b["status"] != "active":
			continue
		var bt := str(b["type"])
		var sp: Dictionary = CitySimulation.BUILDING_SPECS[bt]
		var pw := float(sp.get("pow", 0.0))
		if bt == "coal_plant": coal_mw += pw
		elif bt == "gas_plant": gas_mw += pw
		elif bt == "wind" or bt == "wind_turbine": wind_mw += pw
		elif bt == "solar" or bt == "solar_plant": solar_mw += pw
		elif bt == "incinerator": waste_mw += maxf(0.0, pw)
		elif bt == "substation":
			sub_count += 1
			grid_mw += pw
		elif bt == "pump_station": pump_cap += 1.0
		var area := float(sp.get("w", 14.0)) * float(sp.get("d", 14.0))
		var p: Vector3 = b["pos"]
		var gx := clampi(int(p.x / CitySimulation.MAP_CELL), 0, res - 1)
		var gz := clampi(int(p.z / CitySimulation.MAP_CELL), 0, res - 1)
		var g := Vector2i(gx, gz)
		if CitySimulation.cat_of(bt) == "park":
			green_area += area * 3.5
			cell_imp[g] = float(cell_imp.get(g, 0.0)) - 0.35
		else:
			bld_footprint += area
			# Parcel setback & landscaping contributes ~25% permeable open ground around buildings
			green_area += area * 0.28
			cell_imp[g] = float(cell_imp.get(g, 0.0)) + clampf(area / 900.0, 0.08, 0.65)
			var h_above := p.y - TerrainField.WATER_LEVEL
			if not cell_elev.has(g) or h_above < float(cell_elev[g]):
				cell_elev[g] = h_above

	var road_area := 0.0
	for sid_v in sim.roads.segments.keys():
		var seg: Dictionary = sim.roads.segments[int(sid_v)]
		var w := RoadNetwork.half_total_width(int(seg["type"])) * 2.0
		road_area += float(seg["length"]) * w
		var mid: Vector3 = sim.roads.sample_pos(seg, 0.5)
		var g := Vector2i(clampi(int(mid.x / CitySimulation.MAP_CELL), 0, res - 1), clampi(int(mid.z / CitySimulation.MAP_CELL), 0, res - 1))
		cell_imp[g] = float(cell_imp.get(g, 0.0)) + 0.14

	var tree_green := float(sim.planted_trees.size()) * 110.0 + float(sim.districts.list.size()) * 6000.0
	var quay_protect := float(sim.quays.size()) * 0.12
	var total_urban_area := maxf(10000.0, bld_footprint + road_area + green_area + tree_green)
	var impervious_pct := snappedf(clampf((bld_footprint + road_area) / total_urban_area * 100.0, 12.0, 92.0), 0.1)

	# Local pluvial flood risk cells (-1.0 = severe red risk, +0.4 = safe permeable green)
	var flood_cells: Dictionary = {}
	var high_risk_cells := 0
	var drain_relief := minf(0.45, pump_cap * 0.10 + quay_protect)
	for g in cell_imp.keys():
		var imp := clampf(float(cell_imp[g]), -0.4, 1.4)
		var elev := float(cell_elev.get(g, 12.0))
		var low_factor := clampf((9.5 - elev) / 8.5, 0.0, 1.0)
		var risk := clampf(imp * 0.58 + low_factor * 0.68 - drain_relief, -0.3, 1.0)
		if risk > 0.25:
			flood_cells[g] = -clampf(risk, 0.25, 1.0)
			if risk >= 0.62:
				high_risk_cells += 1
		elif imp < 0.0:
			flood_cells[g] = 0.45

	# Sectoral annual CO2 emissions (tCO2/yr)
	var tot_gen := maxf(1.0, coal_mw + gas_mw + grid_mw + wind_mw + solar_mw + waste_mw)
	# National grid substation carries ~35% clean mix (nuclear + renewables); wind/solar are 100% clean
	var renewable_pct := snappedf((wind_mw + solar_mw + grid_mw * 0.35) / tot_gen * 100.0, 0.1)
	var power_co2 := coal_mw * 340.0 + gas_mw * 155.0 + grid_mw * 110.0 + waste_mw * 120.0 + wind_mw * 2.0 + solar_mw * 5.0
	var tr_share := clampf(float(sim.state.get("transit_share", 0.2)), 0.0, 0.85)
	var ev_bonus := 0.72 if sim.policy("ev_subsidy") else 1.0
	var transport_co2 := float(pop) * (1.0 - tr_share * 0.72) * 1.45 * ev_bonus
	var bld_eff := 0.82 if sim.policy("green_roof") else 1.0
	var building_co2 := (float(pop) * 1.15 + float(sim.state.get("total_jobs", 0)) * 0.85) * bld_eff
	var total_co2 := power_co2 + transport_co2 + building_co2
	var per_cap := total_co2 / float(pop)
	var nz_score := clampf(100.0 - per_cap * 10.5 + renewable_pct * 0.28 - maxf(0.0, impervious_pct - 60.0) * 0.25, 0.0, 100.0)
	var c_grade := "A+" if nz_score >= 88.0 else ("A" if nz_score >= 76.0 else ("B" if nz_score >= 62.0 else ("C" if nz_score >= 46.0 else ("D" if nz_score >= 30.0 else "F"))))

	# 24-Hour Energy Duck Curve (Demand vs Solar/Wind/Base -> Net Load & Evening Ramp)
	var base_use := maxf(10.0, float(sim.state.get("power_use", 100.0)))
	var hw_mul := 1.28 if int(sim.state.get("heatwave_days", 0)) > 0 else 1.0
	var hourly: Array = []
	var peak_net := 0.0; var min_net := INF; var h16_net := 0.0; var h20_net := 0.0
	for h in range(24):
		var diurnal := 0.68 + 0.24 * exp(-pow((float(h) - 10.5) / 3.5, 2.0)) + 0.34 * exp(-pow((float(h) - 19.5) / 2.8, 2.0))
		var dem := base_use * diurnal * hw_mul
		var sun := maxf(0.0, sin((float(h) - 6.0) / 12.0 * PI)) if (h >= 6 and h <= 18) else 0.0
		var sol_h := solar_mw * sun * 1.45
		var wnd_h := wind_mw * (0.85 + 0.25 * cos(float(h) / 24.0 * TAU))
		var net_l := maxf(0.0, dem - sol_h - wnd_h)
		if net_l > peak_net: peak_net = net_l
		if net_l < min_net: min_net = net_l
		if h == 16: h16_net = net_l
		if h == 20: h20_net = net_l
		hourly.append({"hour": h, "demand": snappedf(dem, 0.1), "solar": snappedf(sol_h, 0.1), "net": snappedf(net_l, 0.1)})
	var duck_ramp := maxf(0.0, h20_net - h16_net)
	var dispatchable := coal_mw + gas_mw + grid_mw + waste_mw
	var ess_needed := maxf(0.0, peak_net - dispatchable)
	var pow_prod := maxf(1.0, float(sim.state.get("power_prod", 1.0)))
	var load_ratio := base_use * hw_mul / pow_prod
	var cascade_risk := snappedf(clampf((load_ratio - 0.78) * 210.0 + (25.0 if int(sim.state.get("outage_days", 0)) > 0 else 0.0) - float(sub_count) * 2.5, 0.0, 100.0), 0.1)

	return {
		"power_co2": int(round(power_co2)),
		"transport_co2": int(round(transport_co2)),
		"building_co2": int(round(building_co2)),
		"total_co2_t": int(round(total_co2)),
		"per_capita_t": snappedf(per_cap, 0.2),
		"renewable_pct": renewable_pct,
		"net_zero_score": snappedf(nz_score, 0.1),
		"carbon_grade": c_grade,
		"impervious_pct": impervious_pct,
		"high_risk_flood_cells": high_risk_cells,
		"flood_risk_cells": flood_cells,
		"hourly": hourly,
		"peak_net_mw": snappedf(peak_net, 0.1),
		"min_net_mw": snappedf(min_net, 0.1),
		"duck_ramp_mw": snappedf(duck_ramp, 0.1),
		"ess_needed_mw": snappedf(ess_needed, 0.1),
		"cascading_outage_risk_pct": cascade_risk
	}

# ---------------------------------------------------------------------------
# 5. AI Urban Planner City Audit (Top 5 Structural Bottlenecks & 1-Click Fix)
# ---------------------------------------------------------------------------
static func audit_city(sim: CitySimulation, od: Dictionary = {}) -> Array:
	var od_use := od if not od.is_empty() else TransportAnalytics.compute_od_and_vc(sim, 18, "daily")
	var sum: Dictionary = od_use.get("summary", {})
	var demo := analyze_demographics(sim)
	var clim := analyze_climate_energy(sim)
	var items: Array = []

	var max_vc := float(sum.get("max_vc", 0.0))
	var avg_del := float(sum.get("avg_junction_delay_sec", 0.0))
	if not bool(sim.state.get("signal_opt", false)) and (max_vc >= 0.75 or avg_del >= 22.0 or float(sim.state.get("traffic_flow", 1.0)) < 0.85):
		items.append({
			"domain": "교통", "severity": 92 if max_vc >= 1.0 else 74,
			"title": "스마트 신호 최적화(ITS) 도입",
			"diagnosis": "최대 V/C %.2f · 평균 교차로 지체 %.1f초 (최악 LOS %s)" % [max_vc, avg_del, str(sum.get("worst_los", "A"))],
			"cost_text": "정책 적용 (초기비 ₩0)", "expected_impact": "교차로 지체 -24% · 도로 용량 +12%",
			"action_id": "enable_signal_opt"
		})
	var tr_sh := (float(sum.get("bus_share", 0.0)) + float(sum.get("metro_share", 0.0))) * 100.0
	if (not bool(sim.state.get("bus_priority", false)) or float(sim.state.get("transit_fare", 1.0)) > 0.85) and tr_sh < 38.0:
		items.append({
			"domain": "대중교통", "severity": 80 if tr_sh < 20.0 else 64,
			"title": "버스 우선신호 + 요금 20% 인하 패키지",
			"diagnosis": "현재 대중교통 분담률 %.1f%% — 승용차 의존도가 높습니다." % tr_sh,
			"cost_text": "요금 80% 조정", "expected_impact": "대중교통 분담률 +6~11%p · 탄소/혼잡 저감",
			"action_id": "enable_bus_priority_fare"
		})
	var gentri := float(demo.get("gentrification_index", 0.0))
	var pir := float(sim.state.get("pir", 8.0))
	if gentri >= 35.0 or pir >= 10.5:
		items.append({
			"domain": "주거·형평", "severity": 88 if (gentri >= 60.0 or pir >= 13.0) else 68,
			"title": "고부담 지구 공공임대 25% 확대 조례",
			"diagnosis": "주거부담 PIR %.1f배 · 젠트리피케이션 지수 %.0f/100" % [pir, gentri],
			"cost_text": "지구 조례 개정", "expected_impact": "집값 상승 압력 완화 · 젠트리피케이션 -14p",
			"action_id": "expand_public_housing"
		})
	if max_vc >= 0.90 and not sim.districts.list.is_empty():
		items.append({
			"domain": "교통수요", "severity": 76,
			"title": "도심 혼잡통행료(₩2,000) 시범 도입",
			"diagnosis": "핵심 간선도로 포화(V/C %.2f) — 수요 관리 필요" % max_vc,
			"cost_text": "통행료 세수 증가", "expected_impact": "승용차 유입 억제 · 통행료 수입 및 대중교통 전환",
			"action_id": "enable_congestion_toll"
		})
	var nz := float(clim.get("net_zero_score", 70.0))
	if nz < 72.0 or float(clim.get("impervious_pct", 40.0)) > 65.0:
		items.append({
			"domain": "탄소·기후", "severity": 82 if nz < 50.0 else 60,
			"title": "탄소중립 패키지 (친환경차 보조 + 녹색지붕)",
			"diagnosis": "탄소 등급 %s (%.0f점) · 불투수율 %.1f%% · 1인당 %.1ftCO₂" % [str(clim["carbon_grade"]), nz, float(clim["impervious_pct"]), float(clim["per_capita_t"])],
			"cost_text": "환경 정책 가동", "expected_impact": "교통·건물 배출 -20% · 열섬/침수 완화",
			"action_id": "green_netzero_package"
		})
	var net_d := int(sim.state.get("daily_net", 0))
	var tax_avg := (float(sim.state.get("tax_res", 0.09)) + float(sim.state.get("tax_com", 0.09))) * 50.0
	if net_d < 0 or tax_avg > 11.5:
		items.append({
			"domain": "재정", "severity": 95 if net_d < 0 else 66,
			"title": "균형 세율(9.5%) 리밸런싱",
			"diagnosis": "일일 수지 ₩%d · 평균 세율 %.1f%%" % [net_d, tax_avg],
			"cost_text": "세율 조정", "expected_impact": "세수 안정화 및 시민 행복도 회복",
			"action_id": "balance_tax_rate"
		})
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["severity"]) > int(b["severity"]))
	if items.size() > 5:
		items.resize(5)
	return items

func apply_audit_action(sim: CitySimulation, action_id: String) -> Dictionary:
	var msg := ""
	match action_id:
		"enable_signal_opt":
			sim.set_traffic_control("signal_opt", true)
			msg = "스마트 신호 최적화(ITS) 가동 완료"
		"enable_bus_priority_fare":
			sim.set_traffic_control("bus_priority", true)
			sim.set_transit_fare(0.8)
			msg = "버스 우선신호 가동 + 대중교통 요금 80% 인하 적용"
		"expand_public_housing":
			var cnt := 0
			for d in sim.districts.list:
				var did := int(d["id"])
				if sim.districts.ordinance(did, "public_housing") < 0.25:
					sim.set_district_ordinance(did, "public_housing", 0.25)
					cnt += 1
			if cnt == 0:
				sim.set_policy("housing_sub", true)
			msg = "공공임대 비율 25%% 확대 조례 적용 (%d개 지구)" % cnt if cnt > 0 else "주거안정 보조금 정책 활성화"
		"enable_congestion_toll":
			var cnt := 0
			for d in sim.districts.list:
				sim.set_district_ordinance(int(d["id"]), "congestion_toll", 2000.0)
				cnt += 1
			msg = "혼잡통행료 ₩2,000 도입 (%d개 지구)" % cnt
		"green_netzero_package":
			sim.set_policy("ev_subsidy", true)
			sim.set_policy("green_roof", true)
			sim.set_policy("dust", true)
			msg = "탄소중립 패키지(친환경차·녹색지붕·미세먼지 저감) 활성화"
		"balance_tax_rate":
			sim.state["tax_res"] = 0.095
			sim.state["tax_com"] = 0.095
			sim.state["tax_ind"] = 0.095
			msg = "주거·상업·공업 세율 9.5%% 균형 조정 완료"
		_:
			return {"ok": false, "error": "알 수 없는 처방 ID: %s" % action_id}
	sim.run_tick(0.0)
	TransportAnalytics.invalidate_cache()
	last_od = TransportAnalytics.compute_od_and_vc(sim, -1, traffic_period)
	record_intervention(sim, msg, "audit")
	sim.push_news("[AI 도시 진단 처방] " + msg, Vector3(TerrainField.WORLD_CENTER, 24.0, TerrainField.WORLD_CENTER), -1, "info")
	return {"ok": true, "action_id": action_id, "message": msg}

# ---------------------------------------------------------------------------
# 6. In-App GeoJSON Importer (Roads LineString + Districts Point)
# ---------------------------------------------------------------------------
static func import_geojson_roads(sim: CitySimulation, abs_path: String) -> Dictionary:
	if abs_path.is_empty() or not FileAccess.file_exists(abs_path):
		return {"ok": false, "error": "GeoJSON 파일을 찾을 수 없습니다: %s" % abs_path}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(abs_path))
	if not (parsed is Dictionary) or not (parsed.get("features", []) is Array):
		return {"ok": false, "error": "유효한 GeoJSON FeatureCollection 형식이 아닙니다"}
	var feats: Array = parsed["features"]
	var min_x := INF; var max_x := -INF; var min_y := INF; var max_y := -INF
	var sx := 0.0; var sy := 0.0; var pt_n := 0
	var all_in_lonlat := true
	for f in feats:
		if not (f is Dictionary): continue
		var geom: Dictionary = f.get("geometry", {})
		if str(geom.get("type", "")) == "LineString":
			for c in geom.get("coordinates", []):
				if c is Array and c.size() >= 2:
					var x := float(c[0]); var y := float(c[1])
					if absf(x) > 180.0 or absf(y) > 90.0:
						all_in_lonlat = false
					min_x = minf(min_x, x); max_x = maxf(max_x, x)
					min_y = minf(min_y, y); max_y = maxf(max_y, y)
					sx += x; sy += y; pt_n += 1
	var c0_lon := sx / float(maxi(1, pt_n))
	var c0_lat := sy / float(maxi(1, pt_n))
	var span_x := (max_x - min_x) if pt_n > 0 else 0.0
	var span_y := (max_y - min_y) if pt_n > 0 else 0.0
	# WGS84 lon/lat has small degree span (< 1.5 deg) & geographic magnitude; local meters span tens/hundreds of metres
	var is_wgs84 := pt_n > 0 and all_in_lonlat and span_x < 1.5 and span_y < 1.5 and (absf(c0_lon) > 1.0 or absf(c0_lat) > 1.0)
	var cos_lat := cos(deg_to_rad(c0_lat)) if is_wgs84 else 1.0

	var roads_added := 0
	var dist_added := 0
	var saved_money := int(sim.state.get("treasury", 0))
	var saved_unlock := bool(sim.state.get("unlock_all", false))
	sim.state["treasury"] = maxi(saved_money, 5000000)
	sim.state["unlock_all"] = true
	for f in feats:
		if not (f is Dictionary): continue
		var geom: Dictionary = f.get("geometry", {})
		var props: Dictionary = f.get("properties", {})
		var gtype := str(geom.get("type", ""))
		if gtype == "LineString" and roads_added < 400:
			var coords: Array = geom.get("coordinates", [])
			var rt: int = clampi(int(props.get("type", RoadNetwork.RoadType.TWO_LANE)), 0, RoadNetwork.ROAD_SPECS.size() - 1)
			for i in range(coords.size() - 1):
				var a: Array = coords[i]; var b: Array = coords[i + 1]
				if a.size() < 2 or b.size() < 2: continue
				var ax: float; var az: float; var bx: float; var bz: float
				if is_wgs84:
					ax = TerrainField.WORLD_CENTER + (float(a[0]) - c0_lon) * 111320.0 * cos_lat
					az = TerrainField.WORLD_CENTER - (float(a[1]) - c0_lat) * 110540.0
					bx = TerrainField.WORLD_CENTER + (float(b[0]) - c0_lon) * 111320.0 * cos_lat
					bz = TerrainField.WORLD_CENTER - (float(b[1]) - c0_lat) * 110540.0
				else:
					ax = TerrainField.WORLD_CENTER + float(a[0])
					az = TerrainField.WORLD_CENTER - float(a[1])
					bx = TerrainField.WORLD_CENTER + float(b[0])
					bz = TerrainField.WORLD_CENTER - float(b[1])
				ax = clampf(ax, 240.0, TerrainField.WORLD_SIZE - 240.0)
				az = clampf(az, 240.0, TerrainField.WORLD_SIZE - 240.0)
				bx = clampf(bx, 240.0, TerrainField.WORLD_SIZE - 240.0)
				bz = clampf(bz, 240.0, TerrainField.WORLD_SIZE - 240.0)
				if Vector2(ax - bx, az - bz).length() < 8.0: continue
				sim.owned_tiles[Vector2i(int(ax / CitySimulation.TILE), int(az / CitySimulation.TILE))] = true
				sim.owned_tiles[Vector2i(int(bx / CitySimulation.TILE), int(bz / CitySimulation.TILE))] = true
				var res_r := sim.build_road(Vector3(ax, TerrainField.sample_height(ax, az), az), Vector3(bx, TerrainField.sample_height(bx, bz), bz), rt)
				if not res_r.is_empty():
					roads_added += 1
		elif gtype == "Point" and str(props.get("kind", "")) == "district":
			var c: Array = geom.get("coordinates", [])
			if c.size() >= 2:
				var wx := clampf(TerrainField.WORLD_CENTER + ((float(c[0]) - c0_lon) * 111320.0 * cos_lat if is_wgs84 else float(c[0])), 240.0, TerrainField.WORLD_SIZE - 240.0)
				var wz := clampf(TerrainField.WORLD_CENTER - ((float(c[1]) - c0_lat) * 110540.0 if is_wgs84 else float(c[1])), 240.0, TerrainField.WORLD_SIZE - 240.0)
				var did := sim.districts.create(str(props.get("name", "지구 %d" % (dist_added + 1))))
				sim.paint_district(Vector3(wx, 24.0, wz), 240.0, did)
				dist_added += 1
	sim.state["treasury"] = saved_money
	sim.state["unlock_all"] = saved_unlock
	sim.run_tick(0.0)
	TransportAnalytics.invalidate_cache()
	return {"ok": true, "roads_added": roads_added, "districts_added": dist_added, "wgs84": is_wgs84}

# ---------------------------------------------------------------------------
# Executive HTML Report with SVG Time-Series + Intervention Markers
# ---------------------------------------------------------------------------
func _build_timeline_svg(sim: CitySimulation) -> String:
	var rows := history_rows.duplicate()
	var cur := snapshot_kpis(sim, last_od, false, traffic_period)
	if rows.is_empty() or int(rows[-1].get("day", -1)) != int(cur["day"]):
		rows.append(cur)
	if rows.size() < 2:
		return "<p style='color:#94a3b8'>고속 시뮬레이션을 실행하면 정책 개입 타임라인 차트가 자동으로 생성됩니다.</p>"
	var d_min := float(rows[0].get("day", 1))
	var d_max := maxf(d_min + 1.0, float(rows[-1].get("day", d_min + 1.0)))
	var w := 820.0; var h := 190.0; var pad_l := 44.0; var pad_r := 18.0; var pad_t := 18.0; var pad_b := 28.0
	var pw := w - pad_l - pad_r; var ph := h - pad_t - pad_b
	var pts_happy: PackedStringArray = []
	var pts_flow: PackedStringArray = []
	for r in rows:
		var x := pad_l + (float(r["day"]) - d_min) / (d_max - d_min) * pw
		var yh := pad_t + (1.0 - clampf(float(r.get("happiness", 50.0)) / 100.0, 0.0, 1.0)) * ph
		var yf := pad_t + (1.0 - clampf(float(r.get("traffic_flow", 80.0)) / 100.0, 0.0, 1.0)) * ph
		pts_happy.append("%.1f,%.1f" % [x, yh])
		pts_flow.append("%.1f,%.1f" % [x, yf])
	var markers := ""
	for iv in interventions:
		var iday := float(iv.get("day", d_min))
		if iday < d_min or iday > d_max:
			continue
		var mx := pad_l + (iday - d_min) / (d_max - d_min) * pw
		markers += "<line x1='%.1f' y1='%.1f' x2='%.1f' y2='%.1f' stroke='#fbbf24' stroke-dasharray='4,3' stroke-width='1.5'/>" % [mx, pad_t, mx, pad_t + ph]
		markers += "<text x='%.1f' y='%.1f' fill='#fde68a' font-size='10'>D%d %s</text>" % [mx + 3.0, pad_t + 12.0, int(iday), str(iv.get("label", "")).left(14)]
	return "<svg viewBox='0 0 820 190' style='width:100%;height:auto;background:#0b1320;border-radius:8px;border:1px solid #1e293b'>" \
		+ "<line x1='44' y1='162' x2='802' y2='162' stroke='#334155'/>" \
		+ ("<polyline fill='none' stroke='#34d399' stroke-width='2.4' points='%s'/>" % " ".join(pts_happy)) \
		+ ("<polyline fill='none' stroke='#38bdf8' stroke-width='2.2' points='%s'/>" % " ".join(pts_flow)) \
		+ markers \
		+ "<text x='50' y='182' fill='#34d399' font-size='11'>■ 시민 행복도(%)</text>" \
		+ "<text x='185' y='182' fill='#38bdf8' font-size='11'>■ 교통 원활도(%)</text>" \
		+ "<text x='320' y='182' fill='#fde68a' font-size='11'>┆ 정책 개입 마커</text></svg>"

func export_html_report(sim: CitySimulation, abs_path: String = "") -> Dictionary:
	var path := abs_path
	if path.is_empty():
		path = SaveSystem.backup_dir().path_join("sim_report_%s.html" % _stamp())
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var cmp := compare_with_baseline(sim)
	var res := resilience_report(sim)
	var demo := analyze_demographics(sim)
	var clim := analyze_climate_energy(sim)
	var audit := audit_city(sim, last_od)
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
	var sc_html := ""
	var sc_cmp: Dictionary = cmp.get("scenarios", {})
	for sl in sc_cmp.get("slots", []):
		var sk: Dictionary = sl.get("kpis", {})
		sc_html += "<tr><td><b>%s</b> %s</td><td>%s명</td><td>%.1f%%</td><td>₩%s</td><td>%.2f</td><td>₩%s</td></tr>\n" % [
			str(sl["slot"]), str(sl["label"]), str(sk.get("population", 0)), float(sk.get("happiness", 0.0)),
			str(sk.get("daily_net", 0)), float(sl.get("bc_ratio", 1.0)), str(sl.get("npv", 0))
		]
	if sc_html.is_empty():
		sc_html = "<tr><td colspan='6'>저장된 대안(A/B/C) 없음</td></tr>"
	var bn_html := ""
	for bn in cmp["bottlenecks"]:
		bn_html += "<li><b>%s</b> — V/C %.2f (교통량 %d / 용량 %d%s)</li>\n" % [
			str(bn["name"]), float(bn["vc"]), int(bn["volume"]), int(bn["capacity"]),
			" · 통제중" if bool(bn.get("closed", false)) else ""
		]
	if bn_html.is_empty():
		bn_html = "<li>혼잡 병목 구간 없음</li>"
	var audit_html := ""
	for a in audit:
		audit_html += "<li><b>[%s] %s</b> — %s → <i>%s</i></li>\n" % [str(a["domain"]), str(a["title"]), str(a["diagnosis"]), str(a["expected_impact"])]
	if audit_html.is_empty():
		audit_html = "<li>주요 구조적 병목 없음 (양호)</li>"
	var svg_chart := _build_timeline_svg(sim)
	var html := """<!doctype html>
<html lang="ko"><head><meta charset="utf-8"><title>Metroville 3D 도시 시뮬레이션 리포트</title>
<style>body{font-family:system-ui,-apple-system,sans-serif;background:#0b111a;color:#e2e8f0;max-width:960px;margin:28px auto;padding:0 20px;line-height:1.5}
h1,h2{color:#7dd3fc}table{width:100%%;border-collapse:collapse;margin:12px 0 24px;background:#111a28;border-radius:8px;overflow:hidden}
th,td{padding:10px 12px;border-bottom:1px solid #1e293b;text-align:left}th{background:#162235;color:#bae6fd}
.card{background:#111a28;border:1px solid #1e293b;border-radius:10px;padding:16px;margin:14px 0}</style></head>
<body><h1>Metroville 3D — 도시 시뮬레이션 정책 분석 리포트</h1>
<p>도시: <b>%s</b> · 기준선 Day %d → 현재 Day %d · 복원력 <b>%s (%.1f점)</b> · 탄소중립 <b>%s (%.1f점)</b></p>
<div class="card"><h2>1. 정책 개입 타임라인 (시계열 추이)</h2>%s</div>
<div class="card"><h2>2. What-If 기준선 대비 지표 변화 (A/B 비교)</h2>
<table><thead><tr><th>지표</th><th>기준선</th><th>현재</th><th>변화량 (Δ)</th></tr></thead><tbody>%s</tbody></table></div>
<div class="card"><h2>3. 다중 대안(A/B/C) 비용편익(B/C · NPV) 비교</h2>
<table><thead><tr><th>대안</th><th>인구</th><th>행복도</th><th>일일 수지</th><th>B/C 비율</th><th>30년 NPV</th></tr></thead><tbody>%s</tbody></table></div>
<div class="card"><h2>4. 인구·젠트리피케이션 · 탄소중립 요약</h2>
<p>학교 부하: <b>%.1f%% (%s)</b> · 의료 부하: <b>%.1f%% (%s)</b> · 젠트리피케이션 지수: <b>%.1f/100</b></p>
<p>연간 배출량: <b>%d tCO₂</b> (1인당 %.1ft · 재생/무탄소 %.1f%%) · 불투수율: <b>%.1f%%</b> · 저녁 피크 램프: <b>%.1f MW</b></p></div>
<div class="card"><h2>5. AI 도시 진단 상위 처방전 & 도로 병목 Top 10</h2>
<ul>%s</ul><ol>%s</ol></div>
</body></html>""" % [
		str(sim.state.get("city_name", "")), int(cmp["day_before"]), int(cmp["day_after"]),
		str(res["grade"]), float(res["score"]), str(clim["carbon_grade"]), float(clim["net_zero_score"]),
		svg_chart, rows_html, sc_html,
		float(demo["school_load_pct"]), str(demo["school_status"]), float(demo["care_load_pct"]), str(demo["care_status"]), float(demo["gentrification_index"]),
		int(clim["total_co2_t"]), float(clim["per_capita_t"]), float(clim["renewable_pct"]), float(clim["impervious_pct"]), float(clim["duck_ramp_mw"]),
		audit_html, bn_html
	]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "HTML 리포트 저장 실패: %s" % error_string(FileAccess.get_open_error())}
	f.store_string(html)
	f.close()
	return {"ok": true, "path": path}
