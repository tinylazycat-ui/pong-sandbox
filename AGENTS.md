# AGENTS.md — pong-sandbox

## Repo Info

* Engine: Godot 4.8 (stable, GDScript). Do not use Godot 3 syntax or inherit inner classes from the same script.
* Local path: `C:\Users\tinyl\Projects\pong-sandbox`
* Remote: https://github.com/tinylazycat-ui/pong-sandbox
* Current milestone: v1.3 — vertical Pong with brick walls, missiles, and single-player or 2-player online modes. SPEC.md describes the behavior.

## Code Map (`godot-pong/`)

* `main.gd`: simulation, input, AI, menus, colors, and the client's flipped view.
* `network.gd`: ENet session, every RPC, and all validation of network data.
* `brick_wall.gd`: one destructible wall, used by both sides.
* `main.tscn`: the only scene.
* Commit each `.gd.uid` file together with its script.

## Rules / Do Not Touch

* Leave `retro_single_player_pong.html` untouched as a read-only reference.
* Keep the Godot project inside `godot-pong/`.
* Keep changes small and scoped to the requested task.
* Do not run `git commit` or `git push` unless the user asks.
* Colors belong to the player, not the side of the screen: Player 1 (host, or the human in single player) is cyan/blue, and Player 2 (client, or the AI) is coral. Change them only through the constants in `main.gd`.

## Multiplayer & Connection Security Rules (mandatory)

These apply to every change. Do not relax one without the user's explicit approval.

Authority

* The host (peer 1) runs all simulation: ball, paddles, missiles and reloads, bricks, collisions, scoring, wall-loss, and match start and reset.
* The client sends input intents only, through the single `@rpc("any_peer")` function `submit_input(move_dir: float, fire_pressed: bool)`. Do not add another `any_peer` RPC.
* Never let a client send positions, scores, brick changes, or match starts, ends or resets.
* All host-to-client RPCs use `@rpc("authority")`.

Validation

* On the host, drop input unless the sender is the expected client peer ID. Reject NaN and infinity, and clamp `move_dir` to [-1.0, 1.0].
* Enforce the paddle speed and missile reload time on the host. Never trust the client's timing.
* Give every RPC parameter a concrete type. On the client, check that received values are finite and in range before using them.
* Keep `allow_object_decoding` and `server_relay` off. Never deserialize unvalidated Variants or Objects.
* No third-party plugins and no dynamic code execution (`Expression`, scripts built at runtime, or anything loaded from a peer).

Connections

* Use `ENetMultiplayerPeer` with `max_clients = 1`.
* Bind to `127.0.0.1` by default. Listen on another address only when the user enters it, such as the host's Tailscale IP. Never default to all interfaces (`*` or `0.0.0.0`).
* The game has no password and does not encrypt its own traffic. Use Tailscale for play between machines, and never forward the port to the internet.
* Do not commit real Tailscale IPs, keys or other credentials.
* On disconnect, timeout or cancel: end the match, close the ENet peer, and return to the menu.

## Environment & Workflow

* OS: Windows (PowerShell)
* Engine: Godot (standalone executable, GDScript)
* Planning hub: Notion (high-level notes); repo Markdown (agent source of truth)

## Verification

* Run `git status` and confirm `retro_single_player_pong.html` is unmodified.
* Single player: launch the main scene and verify movement, ball bounce, paired missiles, brick damage, scoring, wall-loss, and R / PLAY AGAIN.
* Online: run two instances (Debug > Customize Run Instances), host in one and join in the other on `127.0.0.1`. Check movement and firing from both sides, colors on both screens, that only the host can restart, and that closing either instance returns the other to the menu.
* After any change to `network.gd`, also check that invalid input, forged host messages and a second client are rejected.
