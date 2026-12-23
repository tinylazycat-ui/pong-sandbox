extends Node2D
## Single-player Pong. Field size, speeds and bounce rules match
## ../retro_single_player_pong.html.

const FIELD := Vector2(800, 600)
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
	start_button.grab_focus() # Lets Enter or Space start the game.


func _draw() -> void:
	draw_dashed_line(Vector2(FIELD.x / 2, 12), Vector2(FIELD.x / 2, FIELD.y - 12), Color.WHITE, 4.0, 16.0)


func _input(event: InputEvent) -> void:
	if not playing:
		return
	if event is InputEventMouseMotion:
		move_paddle_to(player, event.position.y - player.size.y / 2)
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
	move_paddle_to(player, (FIELD.y - player.size.y) / 2)
	move_paddle_to(cpu, (FIELD.y - cpu.size.y) / 2)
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


## Centers the ball and serves it left (-1) or right (1).
func reset_ball(direction: float) -> void:
	ball.position = (FIELD - ball.size) / 2
	ball_speed = BALL_BASE_SPEED
	launch_ball(randf_range(-MAX_SERVE_ANGLE, MAX_SERVE_ANGLE), direction)


func launch_ball(angle: float, direction: float) -> void:
	ball_velocity = Vector2(cos(angle) * direction, sin(angle)) * ball_speed


func move_paddle_to(paddle: ColorRect, y: float) -> void:
	paddle.position.y = clampf(y, 0.0, FIELD.y - paddle.size.y)


func move_player(delta: float) -> void:
	var direction := 0.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		direction -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		direction += 1.0
	move_paddle_to(player, player.position.y + direction * PLAYER_SPEED * delta)


## Follows the ball when it approaches, otherwise drifts back to the middle.
func move_cpu(delta: float) -> void:
	var target := FIELD.y / 2
	if ball_velocity.x > 0:
		target = ball.position.y + ball.size.y / 2
	var offset := target - (cpu.position.y + cpu.size.y / 2)
	if absf(offset) > CPU_DEADZONE:
		var step := CPU_SPEED * delta
		move_paddle_to(cpu, cpu.position.y + clampf(offset, -step, step))


func move_ball(delta: float) -> void:
	ball.position += ball_velocity * delta

	var max_y := FIELD.y - ball.size.y
	if ball.position.y <= 0:
		ball.position.y = 0
		ball_velocity.y = absf(ball_velocity.y)
	elif ball.position.y >= max_y:
		ball.position.y = max_y
		ball_velocity.y = -absf(ball_velocity.y)

	# Only test the paddle the ball is heading toward, so it can't stick.
	if ball_velocity.x < 0 and ball.get_rect().intersects(player.get_rect()):
		ball.position.x = player.position.x + player.size.x
		bounce_off(player, 1.0)
	elif ball_velocity.x > 0 and ball.get_rect().intersects(cpu.get_rect()):
		ball.position.x = cpu.position.x - ball.size.x
		bounce_off(cpu, -1.0)


## Speeds the ball up and angles it by how far from the paddle's center it hit.
func bounce_off(paddle: ColorRect, direction: float) -> void:
	var half_height := paddle.size.y / 2
	var ball_center := ball.position.y + ball.size.y / 2
	var hit := clampf((ball_center - paddle.position.y - half_height) / half_height, -1.0, 1.0)
	ball_speed = minf(ball_speed + BALL_SPEED_INCREMENT, BALL_MAX_SPEED)
	launch_ball(hit * MAX_BOUNCE_ANGLE, direction)


func check_score() -> void:
	var serve_direction := 0.0
	if ball.position.x + ball.size.x < 0:
		cpu_score += 1
		serve_direction = 1.0
	elif ball.position.x > FIELD.x:
		player_score += 1
		serve_direction = -1.0
	else:
		return

	update_score_labels()
	reset_ball(serve_direction)
	if maxi(player_score, cpu_score) >= WINNING_SCORE:
		end_game()


func update_score_labels() -> void:
	player_score_label.text = str(player_score)
	cpu_score_label.text = str(cpu_score)
