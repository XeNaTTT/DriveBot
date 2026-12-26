class_name ARAudioSFX
extends Node

## Pooled lightweight audio player for Room Rallye cues (safe no-op if .wav files are absent).

const POOL_SIZE := 4

var _players: Array[AudioStreamPlayer] = []
var _next_idx: int = 0
var _siren_player: AudioStreamPlayer = null
var _stream_cache: Dictionary = {}

func _ready() -> void:
	for i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.name = "CuePlayer_%d" % i
		add_child(p)
		_players.append(p)

	_siren_player = AudioStreamPlayer.new()
	_siren_player.name = "SirenLoopPlayer"
	_siren_player.volume_db = -10.0
	add_child(_siren_player)

func _load_cue(cue_name: String) -> AudioStream:
	if _stream_cache.has(cue_name):
		return _stream_cache[cue_name] as AudioStream
	var path := "res://assets/audio/%s.wav" % cue_name
	if not ResourceLoader.exists(path):
		return null
	var stream := load(path) as AudioStream
	if stream != null:
		_stream_cache[cue_name] = stream
	return stream

func play_cue(cue_name: String, volume_db: float = -4.0) -> void:
	var stream := _load_cue(cue_name)
	if stream == null or _players.is_empty():
		return
	var p := _players[_next_idx]
	_next_idx = (_next_idx + 1) % _players.size()
	p.stream = stream
	p.volume_db = volume_db
	p.play()

func set_siren_active(active: bool) -> void:
	if _siren_player == null:
		return
	if active:
		var stream := _load_cue("siren")
		if stream == null:
			return
		if stream is AudioStreamWAV:
			var wav := stream as AudioStreamWAV
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		if not _siren_player.playing:
			_siren_player.stream = stream
			_siren_player.play()
	else:
		if _siren_player.playing:
			_siren_player.stop()
