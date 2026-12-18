class_name NetSession
extends Node
## Transport only: ENet host/join/disconnect for 2-player LAN co-op.
## Gameplay replication lives in NetSync; this node knows nothing about the game.

signal session_started(is_host_session: bool)
signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)
signal connection_failed(reason: String)
signal session_ended

const DEFAULT_PORT := 7777
const MAX_CLIENTS := 1

var _peer: ENetMultiplayerPeer = null
var _host: bool = false
var _active: bool = false
var local_site_id: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func is_active() -> bool:
	return _active


func is_host() -> bool:
	return _host and _active


func my_peer_id() -> int:
	if not _active:
		return 0
	return multiplayer.get_unique_id()


func host_game(port: int = DEFAULT_PORT, site_id: int = 0) -> bool:
	stop_session()
	local_site_id = clampi(site_id, 0, 5)
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		connection_failed.emit("میزبان نتوانست درگاه %d را باز کند" % port)
		local_site_id = 0
		return false
	_peer = peer
	multiplayer.multiplayer_peer = peer
	_host = true
	_active = true
	_connect_signals()
	session_started.emit(true)
	return true


func join_game(address: String, port: int = DEFAULT_PORT, site_id: int = 0) -> bool:
	stop_session()
	local_site_id = clampi(site_id, 0, 5)
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		connection_failed.emit("اتصال به %s:%d ناموفق بود" % [address, port])
		local_site_id = 0
		return false
	_peer = peer
	multiplayer.multiplayer_peer = peer
	_host = false
	_active = true
	_connect_signals()
	return true


func stop_session() -> void:
	if not _active:
		return
	_active = false
	_host = false
	multiplayer.multiplayer_peer = null
	if _peer != null:
		_peer.close()
		_peer = null
	session_ended.emit()
	local_site_id = 0


func _connect_signals() -> void:
	var mp := multiplayer
	if not mp.peer_connected.is_connected(_on_peer_connected):
		mp.peer_connected.connect(_on_peer_connected)
	if not mp.peer_disconnected.is_connected(_on_peer_disconnected):
		mp.peer_disconnected.connect(_on_peer_disconnected)
	if not mp.connected_to_server.is_connected(_on_connected_to_server):
		mp.connected_to_server.connect(_on_connected_to_server)
	if not mp.connection_failed.is_connected(_on_connection_failed):
		mp.connection_failed.connect(_on_connection_failed)
	if not mp.server_disconnected.is_connected(_on_server_disconnected):
		mp.server_disconnected.connect(_on_server_disconnected)


func _on_peer_connected(peer_id: int) -> void:
	peer_joined.emit(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	peer_left.emit(peer_id)


func _on_connected_to_server() -> void:
	session_started.emit(false)


func _on_connection_failed() -> void:
	stop_session()
	connection_failed.emit("اتصال به میزبان رد شد — نشانی و درگاه را بررسی کنید")


func _on_server_disconnected() -> void:
	var was_active := _active
	stop_session()
	if was_active:
		connection_failed.emit("اتصال به میزبان قطع شد")
