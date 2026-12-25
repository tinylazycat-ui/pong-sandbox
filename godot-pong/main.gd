extends Node2D
## Vertical Pong: player at the bottom, opponent at the top. The opponent is the
## CPU, or a second player online (see network.gd).
## Speeds and bounce rules match ../retro_single_player_pong.html, with the
## field rotated 90 degrees. Each side also has a brick wall behind its paddle
## (see brick_wall.gd) and two paddle-mounted missile launchers. A match is won
## by reaching WINNING_SCORE or by destroying the opponent's whole wall.
##
## Online, the host runs the same simulation as single player, with the client's
## input moving the top ("cpu") paddle. The client simulates nothing: it draws the
## host's snapshots flipped top to bottom, so it also plays from the bottom.

const BrickWall := preload("res://brick_wall.gd")
const Network := preload("res://network.gd")

enum Mode { SINGLE, HOST, CLIENT }

const FIELD := Vector2(600, 800)
const WINNING_SCORE := 5

const PLAYER_SPEED := 480.0
const CPU_SPEED := 330.0 # Slower than the player, so angled shots can beat it.
const CPU_DEADZONE := 10.0
const CPU_MISSILE_SIGHT := 300.0 # How close a missile gets before the CPU reacts.

const BALL_BASE_SPEED := 340.0
const BALL_MAX_SPEED := 820.0
const BALL_SPEED_INCREMENT := 30.0
const MAX_SERVE_ANGLE := 0.6 # Radians, about 34 degrees.
const MAX_BOUNCE_ANGLE := PI / 3.2 # About 56 degrees.

const MISSILE_SIZE := Vector2(6, 14)
const MISSILE_SPEED := 420.0
const MISSILE_INTERCEPT_MARGIN := 8.0 # Extra reach when shooting down a missile.
const PLAYER_RELOAD := 1.5 # Seconds between shots.
const CPU_RELOAD_MIN := 2.5 # Slower than the player, and never aimed.
const CPU_RELOAD_MAX := 4.0
# Colors belong to a player, not to a side of the screen: see apply_colors().
const PLAYER_1_COLOR := Color(0.3, 0.75, 1) # Host, or the human in single player.
const PLAYER_2_COLOR := Color(1, 0.4, 0.35) # Client, or the CPU.
const RELOADING_TINT := Color(0.35, 0.35, 0.35)

var mode := Mode.SINGLE
var playing := false
var player_score := 0
var cpu_score := 0
var ball_speed := BALL_BASE_SPEED
var ball_velocity := Vector2.ZERO
var player_missiles: Array[Rect2] = []
var cpu_missiles: Array[Rect2] = []
var player_reload := 0.0 # Seconds until the player can fire again.
var cpu_reload := 0.0
var fire_requested := false # Client only: Space was pressed since the last send.
var menu_message := ""

@onready var player: ColorRect = $Player
@onready var cpu: ColorRect = $Cpu
@onready var player_launchers: Array[ColorRect] = [$Player/LeftLauncher, $Player/RightLauncher]
@onready var cpu_launchers: Array[ColorRect] = [$Cpu/LeftLauncher, $Cpu/RightLauncher]
@onready var player_wall: BrickWall = $PlayerWall
@onready var cpu_wall: BrickWall = $CpuWall
@onready var ball: ColorRect = $Ball
@onready var player_score_label: Label = $PlayerScore
@onready var cpu_score_label: Label = $CpuScore
@onready var overlay: ColorRect = $Overlay
@onready var title: Label = $Overlay/Title
@onready var message: Label = $Overlay/Message
@onready var start_button: Button = $Overlay/StartButton
@onready var menu_button: Button = $Overlay/MenuButton
@onready var online_panel: Control = $Overlay/Online
@onready var address_field: LineEdit = $Overlay/Online/Address
@onready var port_field: LineEdit = $Overlay/Online/Port
@onready var host_button: Button = $Overlay/Online/HostButton
@onready var join_button: Button = $Overlay/Online/JoinButton
@onready var status: Label = $Overlay/Status
@onready var network: Network = $Network


func _ready() -> void:
	start_button.pressed.connect(start_game)
	menu_button.pressed.connect(leave_to_menu)
	host_button.pressed.connect(host_online)
	join_button.pressed.connect(join_online)
	network.opponent_joined.connect(start_game)
	network.session_lost.connect(show_menu)
	network.match_started.connect(begin_play)
	network.match_ended.connect(_on_match_ended)
	network.state_received.connect(_on_state_received)
	address_field.text = Network.DEFAULT_ADDRESS
	port_field.text = str(Network.DEFAULT_PORT)
	menu_message = message.text
	show_menu()


func _draw() -> void:
	draw_dashed_line(Vector2(12, FIELD.y / 2), Vector2(FIELD.x - 12, FIELD.y / 2), Color.WHITE, 4.0, 16.0)
	for missile in player_missiles:
		draw_rect(missile, player.color)
	for missile in cpu_missiles:
		draw_rect(missile, cpu.color)


func _input(event: InputEvent) -> void:
	# Space only fires missiles. Swallow it here so it can't press the focused
	# START / PLAY AGAIN button. Key repeat is allowed: holding Space keeps firing.
	if event is InputEventKey and event.keycode == KEY_SPACE:
		get_viewport().set_input_as_handled()
		if playing and event.pressed:
			if mode == Mode.CLIENT:
				fire_requested = true
			else:
				fire_player_missiles()
		return
	if mode != Mode.SINGLE and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		leave_to_menu()
		return
	if not playing:
		return
	if event is InputEventMouseMotion:
		# Online is keyboard only: the mouse has no speed limit.
		if mode == Mode.SINGLE:
			move_paddle_to(player, event.position.x - player.size.x / 2)
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_R:
		start_game()


func _physics_process(delta: float) -> void:
	if not playing:
		return
	if mode == Mode.CLIENT:
		network.send_input(get_move_direction(), fire_requested)
		fire_requested = false
		return
	move_player(delta)
	if mode == Mode.HOST:
		move_client(delta)
	else:
		move_cpu(delta)
	move_ball(delta)
	update_launchers(delta)
	move_missiles(delta)
	if not check_walls():
		check_score()
	if mode == Mode.HOST and playing:
		send_state()


## Shows the title screen. `reason` explains why an online session ended.
func show_menu(reason := "") -> void:
	mode = Mode.SINGLE
	playing = false
	apply_colors()
	clear_missiles()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	title.text = "PONG"
	message.text = menu_message
	start_button.text = "SINGLE PLAYER"
	status.text = reason
	start_button.show()
	online_panel.show()
	menu_button.hide()
	overlay.show()
	start_button.grab_focus() # Lets Enter start the game.


## The bottom of the screen is player 1, except on the client's flipped view.
func apply_colors() -> void:
	var bottom := PLAYER_2_COLOR if mode == Mode.CLIENT else PLAYER_1_COLOR
	var top := PLAYER_1_COLOR if mode == Mode.CLIENT else PLAYER_2_COLOR
	color_side(bottom, player, player_launchers, player_wall, player_score_label)
	color_side(top, cpu, cpu_launchers, cpu_wall, cpu_score_label)


func color_side(color: Color, paddle: ColorRect, launchers: Array[ColorRect], wall: BrickWall, score_label: Label) -> void:
	paddle.color = color
	wall.color = color
	score_label.modulate = color
	for launcher in launchers:
		launcher.color = color.lightened(0.6) # Stands out from the paddle bar.


func leave_to_menu() -> void:
	network.close()
	show_menu()


func show_waiting(text: String) -> void:
	title.text = "ONLINE"
	message.text = text
	status.text = ""
	start_button.hide()
	online_panel.hide()
	menu_button.text = "CANCEL"
	menu_button.show()
	menu_button.grab_focus()


func host_online() -> void:
	if not check_address():
		return
	if network.host(address_field.text, int(port_field.text)) != OK:
		status.text = "CAN'T HOST ON THAT IP AND PORT"
		return
	mode = Mode.HOST
	show_waiting("WAITING FOR A PLAYER TO JOIN\n%s  PORT %s" % [address_field.text, port_field.text])


func join_online() -> void:
	if not check_address():
		return
	if network.join(address_field.text, int(port_field.text)) != OK:
		status.text = "CAN'T CONNECT TO THAT IP AND PORT"
		return
	mode = Mode.CLIENT
	show_waiting("CONNECTING TO\n%s  PORT %s" % [address_field.text, port_field.text])


func check_address() -> bool:
	address_field.text = address_field.text.strip_edges()
	port_field.text = port_field.text.strip_edges()
	var port := int(port_field.text) if port_field.text.is_valid_int() else 0
	if not address_field.text.is_valid_ip_address():
		status.text = "ENTER A VALID IP ADDRESS"
	elif port < 1024 or port > 65535:
		status.text = "ENTER A PORT FROM 1024 TO 65535"
	else:
		return true
	return false


## Resets everything and starts a match. Online, only the host can do this.
func start_game() -> void:
	if mode == Mode.CLIENT:
		return
	player_score = 0
	cpu_score = 0
	update_score_labels()
	move_paddle_to(player, (FIELD.x - player.size.x) / 2)
	move_paddle_to(cpu, (FIELD.x - cpu.size.x) / 2)
	player_wall.reset()
	cpu_wall.reset()
	clear_missiles()
	player_reload = 0.0
	cpu_reload = randf_range(CPU_RELOAD_MIN, CPU_RELOAD_MAX)
	if mode == Mode.HOST:
		cpu_reload = 0.0
		network.clear_client_input()
		network.send_match_started()
	reset_ball(-1.0 if randf() < 0.5 else 1.0)
	begin_play()


func begin_play() -> void:
	apply_colors()
	fire_requested = false
	overlay.hide()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	playing = true


func end_game(player_won: bool, by_wall: bool) -> void:
	if mode == Mode.HOST:
		network.send_match_ended(player_won, by_wall, player_score, cpu_score, player_wall.to_mask(), cpu_wall.to_mask())
	playing = false
	clear_missiles()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var opponent := "CPU" if mode == Mode.SINGLE else "OPPONENT"
	title.text = "YOU WIN!" if player_won else opponent + " WINS"
	message.text = "FINAL SCORE: %d - %d" % [player_score, cpu_score]
	if by_wall:
		var loser := opponent + " WALL DESTROYED" if player_won else "YOUR WALL WAS DESTROYED"
		message.text = loser + "\n" + message.text
	start_button.text = "PLAY AGAIN"
	start_button.visible = mode != Mode.CLIENT
	status.text = "WAITING FOR THE HOST TO PLAY AGAIN" if mode == Mode.CLIENT else ""
	online_panel.hide()
	menu_button.text = "MENU"
	menu_button.show()
	overlay.show()
	if mode == Mode.CLIENT:
		menu_button.grab_focus()
	else:
		start_button.grab_focus()


## Centers the ball and serves it up (-1) or down (1).
func reset_ball(direction: float) -> void:
	ball.position = (FIELD - ball.size) / 2
	ball_speed = BALL_BASE_SPEED
	launch_ball(randf_range(-MAX_SERVE_ANGLE, MAX_SERVE_ANGLE), direction)


func launch_ball(angle: float, direction: float) -> void:
	ball_velocity = Vector2(sin(angle), cos(angle) * direction) * ball_speed


func move_paddle_to(paddle: ColorRect, x: float) -> void:
	paddle.position.x = clampf(x, 0.0, FIELD.x - paddle.size.x)


func get_move_direction() -> float:
	var direction := 0.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		direction -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		direction += 1.0
	return direction


func move_player(delta: float) -> void:
	move_paddle_to(player, player.position.x + get_move_direction() * PLAYER_SPEED * delta)


## Host only: moves the client's paddle, at the same speed as the host's.
func move_client(delta: float) -> void:
	move_paddle_to(cpu, cpu.position.x + network.client_move * PLAYER_SPEED * delta)


## Follows the ball when it approaches, otherwise drifts back to the middle.
## If a missile will arrive before the ball, blocking it comes first.
func move_cpu(delta: float) -> void:
	var target := FIELD.x / 2
	var ball_time := INF
	var ball_distance := ball.position.y - cpu.get_rect().end.y
	if ball_velocity.y < 0:
		target = ball.position.x + ball.size.x / 2
		if ball_distance >= 0:
			ball_time = ball_distance / -ball_velocity.y

	var missile_x := find_missile_to_block(ball_time)
	if missile_x >= 0:
		# Stay as close to the ball as possible while still covering the missile.
		var reach := cpu.size.x / 2 - CPU_DEADZONE
		target = clampf(target, missile_x - reach, missile_x + reach)

	var offset := target - (cpu.position.x + cpu.size.x / 2)
	if absf(offset) > CPU_DEADZONE:
		var step := CPU_SPEED * delta
		move_paddle_to(cpu, cpu.position.x + clampf(offset, -step, step))


## Returns the center x of the first player missile that will reach the CPU
## paddle's line within `time_limit` seconds, or -1 if there is none. Ignores
## missiles the CPU hasn't noticed yet or can't get to in time. When a pair
## arrives together it picks the nearer one, so the other can get through.
func find_missile_to_block(time_limit: float) -> float:
	var cpu_rect := cpu.get_rect()
	var best_x := -1.0
	var best_time := time_limit
	var best_travel := INF
	for missile in player_missiles:
		var distance := missile.position.y - cpu_rect.end.y
		if distance < 0 or distance > CPU_MISSILE_SIGHT:
			continue
		var time := distance / MISSILE_SPEED
		var x := missile.get_center().x
		var travel := maxf(absf(x - cpu_rect.get_center().x) - cpu_rect.size.x / 2, 0.0)
		if travel > CPU_SPEED * time:
			continue
		if time < best_time or (time == best_time and travel < best_travel):
			best_x = x
			best_time = time
			best_travel = travel
	return best_x


func move_ball(delta: float) -> void:
	var from := ball.position
	ball.position += ball_velocity * delta

	var max_x := FIELD.x - ball.size.x
	if ball.position.x <= 0:
		ball.position.x = 0
		ball_velocity.x = absf(ball_velocity.x)
	elif ball.position.x >= max_x:
		ball.position.x = max_x
		ball_velocity.x = -absf(ball_velocity.x)

	for wall: BrickWall in [player_wall, cpu_wall]:
		var normal := wall.hit_by_ball(ball, from)
		if normal != Vector2.ZERO:
			ball_velocity = ball_velocity.bounce(normal)

	# Only test the paddle the ball is heading toward, so it can't stick. A ball
	# coming back off a wall passes through that side's own paddle.
	if ball_velocity.y > 0 and ball.get_rect().intersects(player.get_rect()):
		ball.position.y = player.position.y - ball.size.y
		bounce_off(player, -1.0)
	elif ball_velocity.y < 0 and ball.get_rect().intersects(cpu.get_rect()):
		ball.position.y = cpu.position.y + cpu.size.y
		bounce_off(cpu, 1.0)


## Speeds the ball up and angles it by how far from the paddle's center it hit.
func bounce_off(paddle: ColorRect, direction: float) -> void:
	var half_width := paddle.size.x / 2
	var ball_center := ball.position.x + ball.size.x / 2
	var hit := clampf((ball_center - paddle.position.x - half_width) / half_width, -1.0, 1.0)
	ball_speed = minf(ball_speed + BALL_SPEED_INCREMENT, BALL_MAX_SPEED)
	launch_ball(hit * MAX_BOUNCE_ANGLE, direction)


func update_launchers(delta: float) -> void:
	player_reload = maxf(player_reload - delta, 0.0)
	cpu_reload = maxf(cpu_reload - delta, 0.0)
	# The client's request is dropped, not queued, if it's still reloading.
	var cpu_fires := network.take_client_fire() if mode == Mode.HOST else true
	if cpu_fires and cpu_reload <= 0:
		cpu_reload = PLAYER_RELOAD if mode == Mode.HOST else randf_range(CPU_RELOAD_MIN, CPU_RELOAD_MAX)
		fire(cpu_launchers, cpu_missiles, cpu.position.y + cpu.size.y)
	tint_player_launchers(player_reload > 0)


func tint_player_launchers(reloading: bool) -> void:
	for launcher in player_launchers:
		launcher.modulate = RELOADING_TINT if reloading else Color.WHITE


func fire_player_missiles() -> void:
	if player_reload > 0:
		return
	player_reload = PLAYER_RELOAD
	fire(player_launchers, player_missiles, player.position.y - MISSILE_SIZE.y)


## Launches one missile from each launcher, with its top edge at `y`.
func fire(launchers: Array[ColorRect], missiles: Array[Rect2], y: float) -> void:
	for launcher in launchers:
		var x := launcher.global_position.x + (launcher.size.x - MISSILE_SIZE.x) / 2
		missiles.append(Rect2(Vector2(x, y), MISSILE_SIZE))


func move_missiles(delta: float) -> void:
	var step := MISSILE_SPEED * delta
	for i in player_missiles.size():
		player_missiles[i].position.y -= step
	for i in cpu_missiles.size():
		cpu_missiles[i].position.y += step
	intercept_missiles()
	remove_spent_missiles(player_missiles, cpu, cpu_wall)
	remove_spent_missiles(cpu_missiles, player, player_wall)
	queue_redraw()


## Opposing missiles that meet destroy each other.
func intercept_missiles() -> void:
	for i in range(player_missiles.size() - 1, -1, -1):
		var reach := player_missiles[i].grow_individual(MISSILE_INTERCEPT_MARGIN, 0, MISSILE_INTERCEPT_MARGIN, 0)
		for j in cpu_missiles.size():
			if reach.intersects(cpu_missiles[j]):
				player_missiles.remove_at(i)
				cpu_missiles.remove_at(j)
				break


## Removes missiles that were blocked by the paddle, hit a brick or left the field.
func remove_spent_missiles(missiles: Array[Rect2], paddle: ColorRect, wall: BrickWall) -> void:
	var field := Rect2(Vector2.ZERO, FIELD)
	for i in range(missiles.size() - 1, -1, -1):
		var missile := missiles[i]
		if missile.intersects(paddle.get_rect()) or wall.hit_by_missile(missile) or not field.intersects(missile):
			missiles.remove_at(i)


func clear_missiles() -> void:
	player_missiles.clear()
	cpu_missiles.clear()
	queue_redraw()


## Ends the match if a wall has no bricks left. Returns true if it did.
## If both walls fall in the same instant, the player (or host) gets the win.
func check_walls() -> bool:
	if cpu_wall.bricks.is_empty():
		end_game(true, true)
	elif player_wall.bricks.is_empty():
		end_game(false, true)
	else:
		return false
	return true


func check_score() -> void:
	var serve_direction := 0.0
	if ball.position.y > FIELD.y:
		cpu_score += 1
		serve_direction = -1.0
	elif ball.position.y + ball.size.y < 0:
		player_score += 1
		serve_direction = 1.0
	else:
		return

	update_score_labels()
	reset_ball(serve_direction)
	if maxi(player_score, cpu_score) >= WINNING_SCORE:
		end_game(player_score > cpu_score, false)


func update_score_labels() -> void:
	player_score_label.text = str(player_score)
	cpu_score_label.text = str(cpu_score)


## Host only: sends the client everything it needs to draw this tick.
func send_state() -> void:
	network.send_state(ball.position, player.position.x, cpu.position.x, get_missile_positions(player_missiles), get_missile_positions(cpu_missiles), player_wall.to_mask(), cpu_wall.to_mask(), player_score, cpu_score, cpu_reload > 0)


func get_missile_positions(missiles: Array[Rect2]) -> PackedVector2Array:
	var positions := PackedVector2Array()
	for missile in missiles:
		positions.append(missile.position)
	return positions


## Client only: shows the host's snapshot, flipped so the client is at the bottom.
func _on_state_received(ball_position: Vector2, host_x: float, client_x: float, host_missiles: PackedVector2Array, client_missiles: PackedVector2Array, host_bricks: int, client_bricks: int, host_score: int, client_score: int, client_reloading: bool) -> void:
	if not playing:
		return
	ball.position = flip(ball_position, ball.size.y)
	move_paddle_to(player, client_x)
	move_paddle_to(cpu, host_x)
	player_missiles = get_flipped_missiles(client_missiles)
	cpu_missiles = get_flipped_missiles(host_missiles)
	tint_player_launchers(client_reloading)
	show_walls_and_scores(host_score, client_score, host_bricks, client_bricks)
	queue_redraw()


## Client only.
func _on_match_ended(host_won: bool, by_wall: bool, host_score: int, client_score: int, host_bricks: int, client_bricks: int) -> void:
	show_walls_and_scores(host_score, client_score, host_bricks, client_bricks)
	end_game(not host_won, by_wall)


func show_walls_and_scores(host_score: int, client_score: int, host_bricks: int, client_bricks: int) -> void:
	player_score = client_score
	cpu_score = host_score
	update_score_labels()
	player_wall.set_from_flipped_mask(client_bricks)
	cpu_wall.set_from_flipped_mask(host_bricks)


func flip(top_left: Vector2, height: float) -> Vector2:
	return Vector2(top_left.x, FIELD.y - top_left.y - height)


func get_flipped_missiles(positions: PackedVector2Array) -> Array[Rect2]:
	var missiles: Array[Rect2] = []
	for missile in positions:
		missiles.append(Rect2(flip(missile, MISSILE_SIZE.y), MISSILE_SIZE))
	return missiles
