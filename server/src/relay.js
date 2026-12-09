import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import crypto from "node:crypto";
import { WebSocketServer, WebSocket } from "ws";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PUBLIC_DIR = path.resolve(__dirname, "../public");
const GAME_ASSETS_DIR = path.resolve(__dirname, "../../assets");

const ALLOWED_GAME_ASSETS = new Set([
  "app_icon.png",
  "logo_uin.png",
  "title_logo.png",
  "menu_bg_main.png",
  "preview_tank_player.png",
  "preview_tank_enemy.png",
  "preview_tank_enemy2.png",
  "preview_tank_enemy3.png",
  "preview_tank_bronze.png",
  "preview_tank_violet.png",
  "preview_tank_teal.png",
  "maps/map_valley.png",
  "maps/map_ruins.png",
  "maps/map_night.png",
  "maps/map_rural.png",
  "maps/map_sunset.png",
]);

const MIME_TYPES = {
  ".html": "text/html; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".js": "application/javascript; charset=utf-8",
  ".woff2": "font/woff2",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".svg": "image/svg+xml",
  ".ico": "image/x-icon",
};

function serveStaticFile(res, filePath, cacheControl) {
  fs.readFile(filePath, (err, data) => {
    if (err) {
      res.writeHead(404, { "Content-Type": "application/json; charset=utf-8" });
      res.end(JSON.stringify({ error: "Not found" }));
      return;
    }
    const ext = path.extname(filePath).toLowerCase();
    res.writeHead(200, {
      "Content-Type": MIME_TYPES[ext] || "application/octet-stream",
      "Cache-Control": cacheControl,
      "X-Content-Type-Options": "nosniff",
    });
    res.end(data);
  });
}

// Same Crockford base32 alphabet used by OnlineLobby in Godot (no I/L/O/U).
export const ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
export const HEADER_BYTES = 6; // int32LE peer_id + uint8 mode + uint8 channel
export const DEFAULT_MAX_PEERS = 16;
export const MAX_PACKET_BYTES = 256 * 1024;
export const DEFAULT_MAX_ROOMS = 500;
export const DEFAULT_HEARTBEAT_MS = 25_000;

export function normalizeCode(raw) {
  return String(raw ?? "")
    .trim()
    .toUpperCase()
    .replace(/[-\s]/g, "");
}

export function formatCode(norm) {
  if (norm.length === 6) {
    return `${norm.slice(0, 3)}-${norm.slice(3)}`;
  }
  return norm;
}

export function sanitizeName(raw) {
  return String(raw ?? "")
    .replace(/\|/g, "/")
    .replace(/[\r\n]+/g, " ")
    .trim()
    .slice(0, 24);
}

function generateRoomKey(existingRooms) {
  for (let attempt = 0; attempt < 64; attempt++) {
    const bytes = crypto.randomBytes(6);
    let key = "";
    for (let i = 0; i < 6; i++) {
      key += ALPHABET[bytes[i] & 31];
    }
    if (!existingRooms.has(key)) {
      return key;
    }
  }
  return null;
}

function sendJson(ws, payload) {
  if (ws.readyState === WebSocket.OPEN) {
    ws.send(JSON.stringify(payload));
  }
}

function clampInt(val, min, max, fallback) {
  const n = Number(val);
  if (!Number.isFinite(n)) return fallback;
  return Math.max(min, Math.min(max, Math.trunc(n)));
}

export function createRelayServer(options = {}) {
  const maxRooms = options.maxRooms ?? DEFAULT_MAX_ROOMS;
  const heartbeatMs = options.heartbeatMs ?? DEFAULT_HEARTBEAT_MS;
  const startedAt = Date.now();

  /** @type {Map<string, any>} */
  const rooms = new Map();

  function listRooms() {
    const out = [];
    for (const room of rooms.values()) {
      out.push({
        code: room.displayCode,
        players: room.players,
        state: room.state,
        map: room.map,
        type: room.type,
        name: room.name,
        spectators: room.spectators,
        hp: room.hp,
      });
    }
    out.sort((a, b) => {
      if (a.state !== b.state) {
        return a.state === "WAITING" ? -1 : 1;
      }
      return a.code.localeCompare(b.code);
    });
    return out;
  }

  function closeRoom(room, reason = "Host left the room") {
    if (!rooms.has(room.key)) return;
    rooms.delete(room.key);
    for (const [peerId, peerWs] of room.peers.entries()) {
      peerWs._room = null;
      peerWs._peerId = 0;
      if (peerId !== 1) {
        sendJson(peerWs, { type: "room_closed", reason });
        try {
          peerWs.close(1000, reason);
        } catch {
          // ignore close errors
        }
      }
    }
    room.peers.clear();
  }

  function detachSocket(ws) {
    const room = ws._room;
    const peerId = ws._peerId;
    if (!room || !peerId) return;

    ws._room = null;
    ws._peerId = 0;

    if (peerId === 1) {
      closeRoom(room, "Host left the room");
      return;
    }

    if (room.peers.get(peerId) === ws) {
      room.peers.delete(peerId);
      const hostWs = room.peers.get(1);
      if (hostWs) {
        sendJson(hostWs, { type: "peer_left", peer_id: peerId });
      }
    }
  }

  function handleControl(ws, rawText) {
    let msg;
    try {
      msg = JSON.parse(rawText);
    } catch {
      sendJson(ws, { type: "error", code: "BAD_JSON", message: "Invalid JSON control message" });
      return;
    }
    if (!msg || typeof msg.type !== "string") {
      return;
    }

    switch (msg.type) {
      case "ping": {
        sendJson(ws, { type: "pong" });
        return;
      }

      case "create_room": {
        if (ws._room) {
          sendJson(ws, { type: "error", code: "ALREADY_IN_ROOM", message: "Already in a room" });
          return;
        }
        if (rooms.size >= maxRooms) {
          sendJson(ws, { type: "error", code: "SERVER_FULL", message: "Server room limit reached" });
          ws.close(1013, "Server full");
          return;
        }
        const key = generateRoomKey(rooms);
        if (!key) {
          sendJson(ws, { type: "error", code: "CODE_EXHAUSTED", message: "Could not allocate room code" });
          ws.close(1011, "Allocation failed");
          return;
        }
        const displayCode = formatCode(key);
        const room = {
          key,
          displayCode,
          createdAt: Date.now(),
          maxPeers: clampInt(msg.max_peers, 2, 32, DEFAULT_MAX_PEERS),
          refuseNew: false,
          nextPeerId: 2,
          players: 1,
          spectators: 0,
          state: "WAITING",
          map: clampInt(msg.map, 0, 99, 0),
          type: String(msg.room_type ?? "PUBLIC").toUpperCase() === "PRIVATE" ? "PRIVATE" : "PUBLIC",
          name: sanitizeName(msg.name),
          hp: clampInt(msg.hp, 50, 9999, 200),
          peers: new Map([[1, ws]]),
        };
        rooms.set(key, room);
        ws._room = room;
        ws._peerId = 1;
        sendJson(ws, { type: "room_created", code: displayCode, peer_id: 1 });
        return;
      }

      case "join_room": {
        if (ws._room) {
          sendJson(ws, { type: "error", code: "ALREADY_IN_ROOM", message: "Already in a room" });
          return;
        }
        const key = normalizeCode(msg.code);
        const room = rooms.get(key);
        if (!room) {
          sendJson(ws, { type: "error", code: "NOT_FOUND", message: "Room not found" });
          ws.close(1000, "Room not found");
          return;
        }
        if (room.refuseNew) {
          sendJson(ws, { type: "error", code: "REFUSED", message: "Room is closed to new connections" });
          ws.close(1000, "Refused");
          return;
        }
        if (room.peers.size >= room.maxPeers) {
          sendJson(ws, { type: "error", code: "FULL", message: "Room is full" });
          ws.close(1000, "Room full");
          return;
        }
        const peerId = room.nextPeerId++;
        room.peers.set(peerId, ws);
        ws._room = room;
        ws._peerId = peerId;

        sendJson(ws, { type: "room_joined", code: room.displayCode, peer_id: peerId });
        const hostWs = room.peers.get(1);
        if (hostWs) {
          sendJson(hostWs, { type: "peer_joined", peer_id: peerId });
        }
        return;
      }

      case "update_room": {
        const room = ws._room;
        if (!room || ws._peerId !== 1) return;
        if (msg.players !== undefined) {
          room.players = clampInt(msg.players, 1, 2, room.players);
        }
        if (msg.spectators !== undefined) {
          room.spectators = clampInt(msg.spectators, 0, 16, room.spectators);
        }
        if (msg.state === "WAITING" || msg.state === "BATTLE") {
          room.state = msg.state;
        }
        if (msg.map !== undefined) {
          room.map = clampInt(msg.map, 0, 99, room.map);
        }
        if (msg.room_type !== undefined) {
          room.type = String(msg.room_type).toUpperCase() === "PRIVATE" ? "PRIVATE" : "PUBLIC";
        }
        if (msg.name !== undefined) {
          room.name = sanitizeName(msg.name);
        }
        if (msg.hp !== undefined) {
          room.hp = clampInt(msg.hp, 50, 9999, room.hp);
        }
        return;
      }

      case "set_refuse_new": {
        const room = ws._room;
        if (!room || ws._peerId !== 1) return;
        room.refuseNew = Boolean(msg.enable);
        return;
      }

      case "disconnect_peer": {
        const room = ws._room;
        if (!room || ws._peerId !== 1) return;
        const targetId = clampInt(msg.peer_id, 2, 2_147_483_647, 0);
        if (!targetId) return;
        const targetWs = room.peers.get(targetId);
        if (!targetWs) return;
        room.peers.delete(targetId);
        targetWs._room = null;
        targetWs._peerId = 0;
        sendJson(targetWs, { type: "room_closed", reason: "Disconnected by host" });
        try {
          targetWs.close(1000, "Disconnected by host");
        } catch {
          // ignore
        }
        if (!msg.force) {
          sendJson(ws, { type: "peer_left", peer_id: targetId });
        }
        return;
      }

      case "leave_room": {
        detachSocket(ws);
        try {
          ws.close(1000, "Left room");
        } catch {
          // ignore
        }
        return;
      }

      default:
        return;
    }
  }

  function handleBinary(ws, data) {
    const room = ws._room;
    const senderId = ws._peerId;
    if (!room || !senderId) return;

    const buf = Buffer.isBuffer(data) ? data : Buffer.from(data);
    if (buf.length < HEADER_BYTES || buf.length > MAX_PACKET_BYTES + HEADER_BYTES) {
      return;
    }

    const target = buf.readInt32LE(0);
    // Rebuild packet with authoritative sender_id so peers cannot spoof sender identity.
    const out = Buffer.allocUnsafe(buf.length);
    out.writeInt32LE(senderId, 0);
    buf.copy(out, 4, 4);

    if (senderId === 1) {
      // Host -> client(s)
      if (target === 0) {
        for (const [peerId, peerWs] of room.peers.entries()) {
          if (peerId !== 1 && peerWs.readyState === WebSocket.OPEN) {
            peerWs.send(out, { binary: true });
          }
        }
      } else if (target > 0) {
        const peerWs = room.peers.get(target);
        if (peerWs && target !== 1 && peerWs.readyState === WebSocket.OPEN) {
          peerWs.send(out, { binary: true });
        }
      } else {
        const excludeId = -target;
        for (const [peerId, peerWs] of room.peers.entries()) {
          if (peerId !== 1 && peerId !== excludeId && peerWs.readyState === WebSocket.OPEN) {
            peerWs.send(out, { binary: true });
          }
        }
      }
      return;
    }

    // Client -> host (star topology matching Godot SceneMultiplayer)
    if (target === 1 || target === 0) {
      const hostWs = room.peers.get(1);
      if (hostWs && hostWs.readyState === WebSocket.OPEN) {
        hostWs.send(out, { binary: true });
      }
    } else if (target > 1) {
      const peerWs = room.peers.get(target);
      if (peerWs && target !== senderId && peerWs.readyState === WebSocket.OPEN) {
        peerWs.send(out, { binary: true });
      }
    }
  }

  const server = http.createServer((req, res) => {
    const url = new URL(req.url ?? "/", "http://localhost");

    res.setHeader("Access-Control-Allow-Origin", "*");
    res.setHeader("Access-Control-Allow-Methods", "GET, OPTIONS");
    res.setHeader("Access-Control-Allow-Headers", "Content-Type");

    if (req.method === "OPTIONS") {
      res.writeHead(204);
      res.end();
      return;
    }

    if (req.method === "GET" && url.pathname === "/health") {
      res.writeHead(200, {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": "no-store",
      });
      res.end(
        JSON.stringify({
          ok: true,
          service: "apimeriam-relay",
          version: "1.0.0",
          rooms: rooms.size,
          clients: wss.clients.size,
          uptime_sec: Math.floor((Date.now() - startedAt) / 1000),
        }),
      );
      return;
    }

    if (req.method === "GET" && url.pathname === "/api/rooms") {
      res.writeHead(200, {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": "no-store",
      });
      res.end(JSON.stringify({ rooms: listRooms() }));
      return;
    }

    if (req.method === "GET" && (url.pathname === "/" || url.pathname === "/index.html")) {
      serveStaticFile(res, path.join(PUBLIC_DIR, "index.html"), "public, max-age=120");
      return;
    }

    if (req.method === "GET" && url.pathname.startsWith("/game-assets/")) {
      const rel = url.pathname.slice("/game-assets/".length);
      if (ALLOWED_GAME_ASSETS.has(rel)) {
        const target = path.resolve(GAME_ASSETS_DIR, rel);
        if (target.startsWith(GAME_ASSETS_DIR + path.sep)) {
          serveStaticFile(res, target, "public, max-age=86400");
          return;
        }
      }
    }

    if (req.method === "GET" && (url.pathname === "/styles.css" || url.pathname === "/app.js" || url.pathname.startsWith("/fonts/") || url.pathname.startsWith("/assets/"))) {
      const rel = url.pathname.replace(/^\/+/, "");
      const target = path.resolve(PUBLIC_DIR, rel);
      if (target.startsWith(PUBLIC_DIR + path.sep)) {
        const cache = url.pathname.endsWith(".woff2")
          ? "public, max-age=31536000, immutable"
          : url.pathname.startsWith("/assets/")
            ? "public, max-age=86400"
            : "public, max-age=300";
        serveStaticFile(res, target, cache);
        return;
      }
    }

    res.writeHead(404, { "Content-Type": "application/json; charset=utf-8" });
    res.end(JSON.stringify({ error: "Not found" }));
  });

  const wss = new WebSocketServer({
    noServer: true,
    maxPayload: MAX_PACKET_BYTES + HEADER_BYTES + 1024,
  });

  server.on("upgrade", (req, socket, head) => {
    const url = new URL(req.url ?? "/", "http://localhost");
    if (url.pathname !== "/ws") {
      socket.write("HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n");
      socket.destroy();
      return;
    }
    wss.handleUpgrade(req, socket, head, (ws) => {
      wss.emit("connection", ws, req);
    });
  });

  wss.on("connection", (ws) => {
    ws._isAlive = true;
    ws._room = null;
    ws._peerId = 0;

    ws.on("pong", () => {
      ws._isAlive = true;
    });

    ws.on("message", (data, isBinary) => {
      ws._isAlive = true;
      if (isBinary) {
        handleBinary(ws, data);
      } else {
        handleControl(ws, data.toString("utf8"));
      }
    });

    ws.on("close", () => {
      detachSocket(ws);
    });

    ws.on("error", () => {
      detachSocket(ws);
    });
  });

  const heartbeatTimer =
    heartbeatMs > 0
      ? setInterval(() => {
          for (const ws of wss.clients) {
            if (!ws._isAlive) {
              detachSocket(ws);
              ws.terminate();
              continue;
            }
            ws._isAlive = false;
            try {
              ws.ping();
            } catch {
              // ignore
            }
          }
        }, heartbeatMs)
      : null;

  if (heartbeatTimer?.unref) {
    heartbeatTimer.unref();
  }

  async function close() {
    if (heartbeatTimer) clearInterval(heartbeatTimer);
    for (const room of Array.from(rooms.values())) {
      closeRoom(room, "Server shutting down");
    }
    for (const ws of wss.clients) {
      try {
        ws.close(1001, "Server shutting down");
      } catch {
        // ignore
      }
    }
    await new Promise((resolve) => wss.close(resolve));
    await new Promise((resolve) => server.close(resolve));
  }

  return { server, wss, rooms, listRooms, close };
}
