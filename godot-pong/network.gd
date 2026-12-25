extends Node
## Two-player networking over ENet. The host is peer 1 and the only authority:
## the client sends input intents through submit_input() and nothing else, and
## the host sends results back through the @rpc("authority") functions.
## Every value that arrives is typed, and checked before main.gd sees it.

const BrickWall := preload("res://brick_wall.gd")

const DEFAULT_ADDRESS := "127.0.0.1"
const DEFAULT_PORT := 24565
const MAX_CLIENTS := 1
const HOST_ID := 1
const CONNECT_TIMEOUT := 8.0 # Seconds.
const INPUT_TIMEOUT := 0.25 # The client's paddle stops if its input goes quiet.
const MAX_MISSILES := 16 # Far more than one side can have in flight.

signal opponent_joined ## Host only.
signal session_lost(reason: String)
signal match_started ## Client only, like the signals below.
signal match_ended(host_won: bool, by_wall: bool, host_score: int, client_score: int, host_bricks: int, client_bricks: int)
signal state_received(ball_position: Vector2, host_x: float, client_x: float, host_missiles: PackedVector2Array, client_missiles: PackedVector2Array, host_bricks: int, client_bricks: int, host_score: int, client_score: int, client_reloading: bool)

var client_id := 0 # Host only: the one peer whose input is accepted. 0 if none.
var client_move := 0.0 # Host only: the client's latest validated direction.
var client_fire := false
var input_age := 0.0
var connecting_time := 0.0
var connecting := false


func _ready() -> void:
	var api := multiplayer as SceneMultiplayer
	api.allow_object_decoding = false
	api.server_relay = false
	api.peer_connected.connect(_on_peer_connected)
	api.peer_disconnected.connect(_on_peer_disconnected)
	api.connected_to_server.connect(_on_connected_to_server)
	api.connection_failed.connect(_on_session_lost.bind("COULD NOT CONNECT"))
	api.server_disconnected.connect(_on_session_lost.bind("HOST DISCONNECTED"))


func _physics_process(delta: float) -> void:
	input_age += delta
	if input_age > INPUT_TIMEOUT:
		client_move = 0.0
	if connecting:
		connecting_time += delta
		if connecting_time > CONNECT_TIMEOUT:
			_on_session_lost("COULD NOT CONNECT")


## Listens on `address` only, so 127.0.0.1 is unreachable from other machines.
func host(address: String, port: int) -> Error:
	close()
	var peer := ENetMultiplayerPeer.new()
	peer.set_bind_ip(address)
	var error := peer.create_server(port, MAX_CLIENTS)
	if error == OK:
		multiplayer.multiplayer_peer = peer
	return error


func join(address: String, port: int) -> Error:
	close()
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port)
	if error == OK:
		multiplayer.multiplayer_peer = peer
		connecting = true
		connecting_time = 0.0
	return error


## Ends the session, if any, and frees the port. Safe to call at any time.
func close() -> void:
	client_id = 0
	connecting = false
	clear_client_input()
	var peer := multiplayer.multiplayer_peer
	if peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		peer.close()


func clear_client_input() -> void:
	client_move = 0.0
	client_fire = false


## Returns whether the client asked to fire since the last call.
func take_client_fire() -> bool:
	var fire := client_fire
	client_fire = false
	return fire


# Client to host. This is the only function a client may call.

func send_input(move_dir: float, fire_pressed: bool) -> void:
	submit_input.rpc_id(HOST_ID, move_dir, fire_pressed)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func submit_input(move_dir: float, fire_pressed: bool) -> void:
	if not multiplayer.is_server():
		return
	if client_id == 0 or multiplayer.get_remote_sender_id() != client_id:
		return
	if not is_finite(move_dir):
		return
	client_move = clampf(move_dir, -1.0, 1.0)
	client_fire = client_fire or fire_pressed # main.gd enforces the reload time.
	input_age = 0.0


# Host to client. Godot rejects these unless they come from the authority, peer 1.

func send_match_started() -> void:
	if client_id != 0:
		receive_match_started.rpc_id(client_id)


func send_match_ended(host_won: bool, by_wall: bool, host_score: int, client_score: int, host_bricks: int, client_bricks: int) -> void:
	if client_id != 0:
		receive_match_ended.rpc_id(client_id, host_won, by_wall, host_score, client_score, host_bricks, client_bricks)


func send_state(ball_position: Vector2, host_x: float, client_x: float, host_missiles: PackedVector2Array, client_missiles: PackedVector2Array, host_bricks: int, client_bricks: int, host_score: int, client_score: int, client_reloading: bool) -> void:
	if client_id != 0:
		receive_state.rpc_id(client_id, ball_position, host_x, client_x, host_missiles, client_missiles, host_bricks, client_bricks, host_score, client_score, client_reloading)


@rpc("authority", "call_remote", "reliable")
func receive_match_started() -> void:
	match_started.emit()


@rpc("authority", "call_remote", "reliable")
func receive_match_ended(host_won: bool, by_wall: bool, host_score: int, client_score: int, host_bricks: int, client_bricks: int) -> void:
	if BrickWall.is_valid_mask(host_bricks) and BrickWall.is_valid_mask(client_bricks):
		match_ended.emit(host_won, by_wall, host_score, client_score, host_bricks, client_bricks)


## A full snapshot every tick, so a lost packet is repaired by the next one.
@rpc("authority", "call_remote", "unreliable_ordered")
func receive_state(ball_position: Vector2, host_x: float, client_x: float, host_missiles: PackedVector2Array, client_missiles: PackedVector2Array, host_bricks: int, client_bricks: int, host_score: int, client_score: int, client_reloading: bool) -> void:
	if not (ball_position.is_finite() and is_finite(host_x) and is_finite(client_x)):
		return
	if not (are_valid_missiles(host_missiles) and are_valid_missiles(client_missiles)):
		return
	if not (BrickWall.is_valid_mask(host_bricks) and BrickWall.is_valid_mask(client_bricks)):
		return
	state_received.emit(ball_position, host_x, client_x, host_missiles, client_missiles, host_bricks, client_bricks, host_score, client_score, client_reloading)


func are_valid_missiles(missiles: PackedVector2Array) -> bool:
	if missiles.size() > MAX_MISSILES:
		return false
	for missile in missiles:
		if not missile.is_finite():
			return false
	return true


func _on_peer_connected(id: int) -> void:
	set_peer_timeout(id)
	if not multiplayer.is_server():
		return
	if client_id != 0:
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	client_id = id
	clear_client_input()
	opponent_joined.emit()


func _on_peer_disconnected(id: int) -> void:
	if multiplayer.is_server() and id == client_id:
		_on_session_lost("OPPONENT DISCONNECTED")


func _on_connected_to_server() -> void:
	connecting = false


func _on_session_lost(reason: String) -> void:
	client_id = 0
	connecting = false
	close.call_deferred() # The peer can't be closed from inside its own callback.
	session_lost.emit(reason)


## Notices a crashed or unplugged peer in 3 to 6 seconds instead of up to 30.
func set_peer_timeout(id: int) -> void:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	peer.get_peer(id).set_timeout(32, 3000, 6000)
