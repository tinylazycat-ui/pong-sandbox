extends Node2D
## Single-player vertical Pong: player at the bottom, CPU at the top.
## Speeds and bounce rules match ../retro_single_player_pong.html, with the
## field rotated 90 degrees.

const FIELD := Vector2(600, 800)
const WINNING_SCORE := 5

const PLAYER_SPEED := 480.0
const CPU_SPEED := 330.0 # Slower than the player, so angled shots can beat it.
const CPU_DEADZONE := 10.0

const BALL_BASE_SPEED := 340.0
const BALL_MAX_SPEED := 820.0
const BALL_SPEED_INCREMENT := 30.0
const MAX_SERVE_ANGLE := 0.6 # Radians, about 34 degrees.
const MAX_BOUNCE_ANGLE := PI / 3.2 # About 56 degrees.

var playing := false
var player_score := 0
var cpu_score := 0
var ball_speed := BALL_BASE_SPEED
var ball_velocity := Vector2.ZERO

@onready var player: ColorRect = $Player
@onready var cpu: ColorRect = $Cpu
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


func _input(event: InputEvent) -> void:
	# Space is reserved for the future missile action. Swallow it here so it
	# can't press the focused START / PLAY AGAIN button.
	if event is InputEventKey and event.keycode == KEY_SPACE:
		get_viewport().set_input_as_handled()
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
	check_score()


func start_game() -> void:
	player_score = 0
	cpu_score = 0
	update_score_labels()
	move_paddle_to(player, (FIELD.x - player.size.x) / 2)
	move_paddle_to(cpu, (FIELD.x - cpu.size.x) / 2)
	reset_ball(-1.0 if randf() < 0.5 else 1.0)
	overlay.hide()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	playing = true


func end_game() -> void:
	playing = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	title.text = "YOU WIN!" if player_score > cpu_score else "CPU WINS"
	message.text = "FINAL SCORE: %d - %d" % [player_score, cpu_score]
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
func move_cpu(delta: float) -> void:
	var target := FIELD.x / 2
	if ball_velocity.y < 0:
		target = ball.position.x + ball.size.x / 2
	var offset := target - (cpu.position.x + cpu.size.x / 2)
	if absf(offset) > CPU_DEADZONE:
		var step := CPU_SPEED * delta
		move_paddle_to(cpu, cpu.position.x + clampf(offset, -step, step))


func move_ball(delta: float) -> void:
	ball.position += ball_velocity * delta

	var max_x := FIELD.x - ball.size.x
	if ball.position.x <= 0:
		ball.position.x = 0
		ball_velocity.x = absf(ball_velocity.x)
	elif ball.position.x >= max_x:
		ball.position.x = max_x
		ball_velocity.x = -absf(ball_velocity.x)

	# Only test the paddle the ball is heading toward, so it can't stick.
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
		end_game()


func update_score_labels() -> void:
	player_score_label.text = str(player_score)
	cpu_score_label.text = str(cpu_score)
