extends Node2D
## Single-player vertical Pong: player at the bottom, CPU at the top.
## Speeds and bounce rules match ../retro_single_player_pong.html, with the
## field rotated 90 degrees. Each side also has a brick wall behind its paddle
## (see brick_wall.gd) and two paddle-mounted missile launchers. A match is won
## by reaching WINNING_SCORE or by destroying the opponent's whole wall.

const BrickWall := preload("res://brick_wall.gd")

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
const RELOADING_TINT := Color(0.35, 0.35, 0.35)

var playing := false
var player_score := 0
var cpu_score := 0
var ball_speed := BALL_BASE_SPEED
var ball_velocity := Vector2.ZERO
var player_missiles: Array[Rect2] = []
var cpu_missiles: Array[Rect2] = []
var player_reload := 0.0 # Seconds until the player can fire again.
var cpu_reload := 0.0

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


func _ready() -> void:
	start_button.pressed.connect(start_game)
	start_button.grab_focus() # Lets Enter start the game.


func _draw() -> void:
	draw_dashed_line(Vector2(12, FIELD.y / 2), Vector2(FIELD.x - 12, FIELD.y / 2), Color.WHITE, 4.0, 16.0)
	for missile in player_missiles:
		draw_rect(missile, player_launchers[0].color)
	for missile in cpu_missiles:
		draw_rect(missile, cpu_launchers[0].color)


func _input(event: InputEvent) -> void:
	# Space only fires missiles. Swallow it here so it can't press the focused
	# START / PLAY AGAIN button. Key repeat is allowed: holding Space keeps firing.
	if event is InputEventKey and event.keycode == KEY_SPACE:
		get_viewport().set_input_as_handled()
		if playing and event.pressed:
			fire_player_missiles()
		return
	if not playing:
		return
	if event is InputEventMouseMotion:
		move_paddle_to(player, event.position.x - player.size.x / 2)
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_R:
		start_game()


func _physics_process(delta: float) -> void:
	if not playing:
		return
	move_player(delta)
	move_cpu(delta)
	move_ball(delta)
	update_launchers(delta)
	move_missiles(delta)
	if not check_walls():
		check_score()


func start_game() -> void:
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
	reset_ball(-1.0 if randf() < 0.5 else 1.0)
	overlay.hide()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	playing = true


## `reason` is an optional line shown above the final score.
func end_game(player_won: bool, reason := "") -> void:
	playing = false
	clear_missiles()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	title.text = "YOU WIN!" if player_won else "CPU WINS"
	message.text = "FINAL SCORE: %d - %d" % [player_score, cpu_score]
	if reason != "":
		message.text = reason + "\n" + message.text
	start_button.text = "PLAY AGAIN"
	overlay.show()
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


func move_player(delta: float) -> void:
	var direction := 0.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		direction -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		direction += 1.0
	move_paddle_to(player, player.position.x + direction * PLAYER_SPEED * delta)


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
	cpu_reload -= delta
	if cpu_reload <= 0:
		cpu_reload = randf_range(CPU_RELOAD_MIN, CPU_RELOAD_MAX)
		fire(cpu_launchers, cpu_missiles, cpu.position.y + cpu.size.y)
	for launcher in player_launchers:
		launcher.modulate = RELOADING_TINT if player_reload > 0 else Color.WHITE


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
## If both walls fall in the same instant, the player gets the win.
func check_walls() -> bool:
	if cpu_wall.bricks.is_empty():
		end_game(true, "CPU WALL DESTROYED")
	elif player_wall.bricks.is_empty():
		end_game(false, "YOUR WALL WAS DESTROYED")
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
		end_game(player_score > cpu_score)


func update_score_labels() -> void:
	player_score_label.text = str(player_score)
	cpu_score_label.text = str(cpu_score)
