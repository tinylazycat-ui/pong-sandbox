extends Node2D
## A destructible wall: a grid of bricks that spans the field.
## Rects passed in and out use the parent's (field) coordinates.

const COLUMNS := 12
const ROWS := 3
const BRICK_SIZE := Vector2(50, 16)
const NEIGHBORS: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

@export var color := Color.WHITE:
	set(value):
		color = value
		queue_redraw()

var bricks: Dictionary[Vector2i, bool] = {} # Standing bricks, keyed by (column, row).


func _ready() -> void:
	reset()


func _draw() -> void:
	# Drawn slightly smaller than the cell. Collisions use the whole cell, so
	# the ball can't snag on the gaps.
	for cell in bricks:
		draw_rect(Rect2(Vector2(cell) * BRICK_SIZE, BRICK_SIZE).grow(-1), color)


func reset() -> void:
	for row in ROWS:
		for column in COLUMNS:
			bricks[Vector2i(column, row)] = true
	queue_redraw()


## The standing bricks as a bit mask, for sending over the network.
func to_mask() -> int:
	var mask := 0
	for cell in bricks:
		mask |= 1 << (cell.y * COLUMNS + cell.x)
	return mask


## Replaces the bricks with those in `mask`, flipped top to bottom.
func set_from_flipped_mask(mask: int) -> void:
	bricks.clear()
	for row in ROWS:
		for column in COLUMNS:
			if mask & (1 << (row * COLUMNS + column)):
				bricks[Vector2i(column, ROWS - 1 - row)] = true
	queue_redraw()


static func is_valid_mask(mask: int) -> bool:
	return mask >= 0 and mask < 1 << (ROWS * COLUMNS)


func brick_rect(cell: Vector2i) -> Rect2:
	return Rect2(position + Vector2(cell) * BRICK_SIZE, BRICK_SIZE)


## Destroys the first brick the ball touched on its way from `from`, and moves
## the ball back to the point of contact. Returns the normal of the side it hit,
## or Vector2.ZERO if it missed.
func hit_by_ball(ball: ColorRect, from: Vector2) -> Vector2:
	var ball_rect := ball.get_rect()
	var motion := ball_rect.position - from
	var hit_cell := Vector2i.ZERO
	var hit_time := INF
	var hit_overlap := 0.0
	var normal := Vector2.ZERO
	for cell in bricks:
		var rect := brick_rect(cell)
		if not ball_rect.intersects(rect):
			continue
		var time_x := entry_time(from.x, motion.x, ball_rect.size.x, rect.position.x, rect.end.x)
		var time_y := entry_time(from.y, motion.y, ball_rect.size.y, rect.position.y, rect.end.y)
		var time := maxf(time_x, time_y)
		var overlap := ball_rect.intersection(rect).get_area()
		# Two bricks touched at the same moment: take the one hit more squarely.
		if time < hit_time or (time == hit_time and overlap > hit_overlap):
			hit_cell = cell
			hit_time = time
			hit_overlap = overlap
			normal = Vector2(-signf(motion.x), 0) if time_x > time_y else Vector2(0, -signf(motion.y))
	if normal == Vector2.ZERO:
		return normal

	# Set the contact axis from the brick's edge, so no rounding overlap remains.
	var brick := brick_rect(hit_cell)
	ball.position = from + motion * clampf(hit_time, 0.0, 1.0)
	if normal.x != 0:
		ball.position.x = brick.end.x if normal.x > 0 else brick.position.x - ball_rect.size.x
	else:
		ball.position.y = brick.end.y if normal.y > 0 else brick.position.y - ball_rect.size.y
	bricks.erase(hit_cell)
	queue_redraw()
	return normal


## When, as a fraction of `motion`, a span starts to overlap the span low..high.
func entry_time(from: float, motion: float, size: float, low: float, high: float) -> float:
	if motion > 0:
		return (low - from - size) / motion
	if motion < 0:
		return (high - from) / motion
	return -INF


## Destroys the brick the missile hit and its left, right, up and down neighbors.
## Returns false if the missile isn't touching a brick.
func hit_by_missile(missile: Rect2) -> bool:
	var hit_cell := Vector2i.ZERO
	var hit_overlap := 0.0
	for cell in bricks:
		var overlap := missile.intersection(brick_rect(cell)).get_area()
		if overlap > hit_overlap:
			hit_cell = cell
			hit_overlap = overlap
	if hit_overlap == 0.0:
		return false
	bricks.erase(hit_cell)
	for offset in NEIGHBORS:
		bricks.erase(hit_cell + offset)
	queue_redraw()
	return true
