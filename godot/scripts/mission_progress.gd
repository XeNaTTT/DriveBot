extends RefCounted

const PATH := "user://campaign-v1.json"
var data := {"version":1,"stars":{},"records":{},"resume":{}}
var native := false
var path := PATH

func load_data() -> void:
	var saved
	if OS.has_feature("web"):
		var raw = JavaScriptBridge.get_interface("window").rallyCampaign
		if raw is String:
			native=true
			saved=JSON.parse_string(raw)
	if not native: saved=preload("res://scripts/state.gd").read(path)
	if not saved is Dictionary or saved.get("version")!=1: return
	if not saved.get("stars") is Dictionary or not saved.get("records") is Dictionary: return
	for i in 6:
		var stars=saved.stars.get(str(i))
		if not (stars is int or stars is float) or stars<1 or stars>3 or stars!=floor(stars): break
		data.stars[str(i)]=int(stars)
	for key in saved.records:
		var value=saved.records[key]
		if (value is float or value is int) and is_finite(value) and value>=0:
			data.records[key]=value
	var resume=saved.get("resume")
	if not resume is Dictionary or resume.is_empty(): return
	for key in ["id","index","seed","fraction","tier"]:
		var number=resume.get(key)
		if not (number is int or number is float) or not is_finite(number): return
	for key in ["reverse","clean","precise","hint"]:
		if not resume.get(key) is bool: return
	if resume.id>=0 and resume.id<6 and resume.id<=data.stars.size(): data.resume=resume

func save() -> void:
	var raw := JSON.stringify(data)
	if native:
		JavaScriptBridge.get_interface("window").rallyCampaign=raw
		JavaScriptBridge.get_interface("window").webkit.messageHandlers.rally.postMessage("campaign:"+raw)
		return
	var f := FileAccess.open(path+".tmp",FileAccess.WRITE)
	if not f:
		push_warning("Kampagne konnte nicht gespeichert werden")
		return
	f.store_string(raw)
	f.close()
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(path+".tmp"),ProjectSettings.globalize_path(path))!=OK:
		push_warning("Kampagne konnte nicht ersetzt werden")
