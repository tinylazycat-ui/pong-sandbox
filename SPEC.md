# SPEC.md — v1.3 Godot Pong (Single-Player and 2-Player Online)

## Goal

A vertical Pong game for PC, built in Godot 4.8 with GDScript in `godot-pong/`. It began as a rebuild of `retro_single_player_pong.html`, which stays as a read-only reference for speeds and bounce rules.

## Layout and Controls

- The field is 600x800, rotated 90 degrees from the original. You play at the bottom and your opponent at the top.
- Move: A/D or Left/Right. The mouse also works in single player, but not online.
- Fire: Space. Holding it fires again after each reload.
- Start: Enter, or click a menu button. Space never presses a menu button.
- Restart: R during a match, or PLAY AGAIN afterwards. Online, only the host can restart.
- Esc leaves an online session.

## Winning

- The first to 5 points wins.
- A player whose wall reaches 0 bricks loses immediately, whatever the score. If both walls fall in the same instant, Player 1 wins.
- The end screen shows who won, and says so if a wall was destroyed.

## Brick Walls

- Each side has a wall of 3 layers with 12 bricks each behind its paddle.
- The ball destroys only the one brick it hits, and bounces off.
- A missile destroys the brick it hits plus the bricks directly left, right, above and below it.
- Damage lasts between points. Both walls are rebuilt when a match starts or restarts.
- A ball returning off a wall passes through that side's own paddle, so it can't get trapped.

## Missiles

- Each paddle has a left and a right launcher, which fire together as a pair.
- Reload time is 1.5 seconds for a human, and a random 2.5 to 4 seconds for the AI.
- Paddles block incoming missiles, and opposing missiles destroy each other when they meet.
- Missiles pass through the ball and never score.

## AI (Single Player)

- It moves more slowly than the player, and fires without aiming.
- It goes for whichever arrives first, the ball or a missile, and stays as close to the ball as it can while blocking a missile.
- It ignores missiles that are more than 300 pixels away or that it can't reach in time, so it stays beatable.

## Colors

- Player 1 (host, or the human in single player) is cyan/blue. Player 2 (client, or the AI) is coral.
- The color covers the paddle, launchers, missiles, wall and score.
- Colors follow the player. The client sees their own coral side at the bottom and the blue host at the top.

## Online Play

- The menu offers SINGLE PLAYER, HOST ONLINE and JOIN ONLINE, with editable IP and port fields. The defaults are `127.0.0.1` and 24565.
- To play between machines, both players enter the host's Tailscale IP.
- The host runs the whole match, and one client can join. The match starts when the client connects.
- The client sends only its move direction and fire button. The host sends back a snapshot every physics tick, which the client draws flipped top to bottom.
- If either player leaves or loses connection, the other returns to the menu with a message.
- The security rules in AGENTS.md are part of this spec.

## Out of Scope / Do Not Touch

- `retro_single_player_pong.html`
- More than 2 players, local 2-player on one screen, matchmaking, accounts, and third-party plugins

## Acceptance Criteria

- The main scene runs in Godot 4.8 without script errors, and everything above works in single player.
- Two instances can host, join, play, restart and disconnect cleanly on `127.0.0.1`.
- Invalid client input, forged host messages and a second client are all rejected.
- `git status` shows no changes to `retro_single_player_pong.html`.
