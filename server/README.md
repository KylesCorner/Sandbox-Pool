# Sandbox Pool — server setup (existing project)

This folder is an **add-on**, not a replacement Godot project. Copy `server/` into the root of your existing `Sandbox-Pool` checkout. No changes to GitHub are required.

## What the current repository supports

The existing `PoolNetwork` autoload (`network/pool_network.gd`) is a Godot `WebSocketMultiplayerPeer` lobby server. The current `ui/main.gd` already recognizes `--server` and starts a listener on **127.0.0.1:7000**. It supports:

- Creating public/unlisted rooms (codes)
- Joining/leaving rooms
- A 4-player room capacity, up to 32 rooms
- Automatic owner reassignment and room deletion

**Not implemented yet:** network-spawned player scenes, one authoritative physics table per room, moving/grabbing objects over the network, snapshots, reset-table RPCs, and WebXR. The current object scenes are visual `Node3D` objects, not ready-made physics bodies. This starter should not be presented as fully playable multiplayer.

## 1. Local test (Linux)

Install a matching Godot 4 editor/runtime. From the existing project root:

```bash
chmod +x server/run_server.sh
./server/run_server.sh
```

The console should say `Pool server listening on 127.0.0.1:7000`.

Open the project in a *second* Godot instance and run the game. Its default address is `ws://127.0.0.1:7000`. Click **Connect**, then **Create room**. Start another game instance, connect, and join the room by code. This validates lobby networking only.

If `godot` is named `godot4` on your system:

```bash
GODOT_BIN=godot4 ./server/run_server.sh
```

## 2. Public deployment

The existing server binds to loopback intentionally. Keep it this way and put **Caddy** on the same VPS in front of it. Replace `pool.example.com` in `server/Caddyfile.example` with a hostname you control, then configure Caddy. The HTTPS/WSS reverse proxy reaches `127.0.0.1:7000` locally.

Allow incoming TCP 80 and 443. Do **not** publicly expose TCP 7000 when using this reverse proxy.

For the browser/itch.io client use `wss://pool.example.com`, not `ws://127.0.0.1:7000`. The latter connects to the **player's own** computer and non-secure WebSockets are not appropriate from an HTTPS game page.

Optionally install `server/sandbox-pool.service.example` as `/etc/systemd/system/sandbox-pool.service`, remove `.example`, customize binary path/project path and create a restricted `pool` service account. Then:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now sandbox-pool
sudo journalctl -u sandbox-pool -f
```

## 3. Recommended next milestone

Do not begin with full replicated physics. First implement **enter/exit room gameplay**:

1. On creating a room, server instantiates one separate `PoolRoom` world and records its membership.
2. On joining, client loads its own visual `PoolRoom`, with camera and a locally controlled player.
3. Peers exchange bounded/rate-limited player pose updates; all other players are rendered as remote proxies.
4. Add 1 real `RigidBody3D` ball with collision shapes and a validated server-side grab/release RPC.
5. Add server snapshots, interpolation, and reset all objects in that room.
6. Only then add the other balls, cue, rack, and VR input.

**Security/robustness:** Validate membership on every object RPC, never allow a client to issue operations on another room, reject duplicate grabs, limit pose/transform ranges and input rates, and release held objects on disconnect. Physics authority must remain on the server.

## Key existing files

- `network/pool_network.gd`: autoload + room server
- `ui/main.gd`: launch server / show lobby
- `objects/pool_room.tscn`: visual table scene
- `objects/pool_room.gd`: singleplayer/client/server mode scaffolding
- `player/player.gd`: desktop player movement
- `player/grabber.gd`: local-only grab controller

This package does not modify those files.
