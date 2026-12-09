import test from "node:test";
import assert from "node:assert/strict";
import { WebSocket } from "ws";
import { createRelayServer, HEADER_BYTES } from "../src/relay.js";

function packFrame(peerId, mode, channel, payload) {
  const body = Buffer.from(payload);
  const buf = Buffer.alloc(HEADER_BYTES + body.length);
  buf.writeInt32LE(peerId, 0);
  buf.writeUInt8(mode, 4);
  buf.writeUInt8(channel, 5);
  body.copy(buf, HEADER_BYTES);
  return buf;
}

function unpackFrame(buf) {
  const b = Buffer.isBuffer(buf) ? buf : Buffer.from(buf);
  return {
    peerId: b.readInt32LE(0),
    mode: b.readUInt8(4),
    channel: b.readUInt8(5),
    payload: b.subarray(HEADER_BYTES),
  };
}

function connectWs(url) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(url);
    const queue = [];
    const waiters = [];

    ws.on("message", (data, isBinary) => {
      const item = isBinary ? { binary: true, data: Buffer.from(data) } : { binary: false, data: JSON.parse(data.toString("utf8")) };
      if (waiters.length > 0) {
        waiters.shift()(item);
      } else {
        queue.push(item);
      }
    });

    ws.nextMsg = (timeoutMs = 3000) =>
      new Promise((res, rej) => {
        if (queue.length > 0) return res(queue.shift());
        const t = setTimeout(() => rej(new Error("Timed out waiting for WS message")), timeoutMs);
        waiters.push((item) => {
          clearTimeout(t);
          res(item);
        });
      });

    ws.once("open", () => resolve(ws));
    ws.once("error", reject);
  });
}

test("full room lifecycle, metadata sync, binary routing, and host teardown", async () => {
  const relay = createRelayServer({ heartbeatMs: 0 });
  await new Promise((res) => relay.server.listen(0, "127.0.0.1", res));
  const { port } = relay.server.address();
  const baseHttp = `http://127.0.0.1:${port}`;
  const baseWs = `ws://127.0.0.1:${port}/ws`;

  try {
    // 1. Health check
    const healthRes = await fetch(`${baseHttp}/health`);
    assert.equal(healthRes.status, 200);
    const health = await healthRes.json();
    assert.equal(health.ok, true);
    assert.equal(health.rooms, 0);

    // 2. Host creates room
    const host = await connectWs(baseWs);
    host.send(
      JSON.stringify({
        type: "create_room",
        map: 2,
        room_type: "PUBLIC",
        name: "Arena Uji",
        hp: 250,
      }),
    );
    const created = await host.nextMsg();
    assert.equal(created.binary, false);
    assert.equal(created.data.type, "room_created");
    assert.equal(created.data.peer_id, 1);
    assert.match(created.data.code, /^[0-9A-HJKMNP-TV-Z]{3}-[0-9A-HJKMNP-TV-Z]{3}$/);
    const code = created.data.code;

    // 3. Global room list shows the room
    const list1 = await (await fetch(`${baseHttp}/api/rooms`)).json();
    assert.equal(list1.rooms.length, 1);
    assert.equal(list1.rooms[0].code, code);
    assert.equal(list1.rooms[0].map, 2);
    assert.equal(list1.rooms[0].hp, 250);
    assert.equal(list1.rooms[0].name, "Arena Uji");
    assert.equal(list1.rooms[0].state, "WAITING");

    // 4. Guest joins (case-insensitive, no dash)
    const guest = await connectWs(baseWs);
    guest.send(JSON.stringify({ type: "join_room", code: code.replace("-", "").toLowerCase() }));
    const joined = await guest.nextMsg();
    assert.equal(joined.data.type, "room_joined");
    assert.equal(joined.data.peer_id, 2);
    assert.equal(joined.data.code, code);

    const hostSawGuest = await host.nextMsg();
    assert.deepEqual(hostSawGuest.data, { type: "peer_joined", peer_id: 2 });

    // 5. Spectator joins
    const spec = await connectWs(baseWs);
    spec.send(JSON.stringify({ type: "join_room", code }));
    const specJoined = await spec.nextMsg();
    assert.equal(specJoined.data.type, "room_joined");
    assert.equal(specJoined.data.peer_id, 3);
    const hostSawSpec = await host.nextMsg();
    assert.deepEqual(hostSawSpec.data, { type: "peer_joined", peer_id: 3 });

    // 6. Host updates live room metadata
    host.send(JSON.stringify({ type: "update_room", players: 2, spectators: 1, state: "BATTLE" }));
    await new Promise((r) => setTimeout(r, 30));
    const list2 = await (await fetch(`${baseHttp}/api/rooms`)).json();
    assert.equal(list2.rooms[0].players, 2);
    assert.equal(list2.rooms[0].spectators, 1);
    assert.equal(list2.rooms[0].state, "BATTLE");

    // 7. Binary relay: guest -> host
    guest.send(packFrame(1, 2, 0, "hello-host"), { binary: true });
    const hostGotBin = await host.nextMsg();
    assert.equal(hostGotBin.binary, true);
    const u1 = unpackFrame(hostGotBin.data);
    assert.equal(u1.peerId, 2);
    assert.equal(u1.mode, 2);
    assert.equal(u1.channel, 0);
    assert.equal(u1.payload.toString("utf8"), "hello-host");

    // 8. Binary relay: host -> broadcast (0) reaches guest & spec
    host.send(packFrame(0, 2, 1, "bcast-all"), { binary: true });
    const gBcast = unpackFrame((await guest.nextMsg()).data);
    const sBcast = unpackFrame((await spec.nextMsg()).data);
    assert.equal(gBcast.peerId, 1);
    assert.equal(gBcast.channel, 1);
    assert.equal(gBcast.payload.toString("utf8"), "bcast-all");
    assert.equal(sBcast.peerId, 1);
    assert.equal(sBcast.payload.toString("utf8"), "bcast-all");

    // 9. Binary relay: host -> exclude (-2) reaches only spec (3)
    host.send(packFrame(-2, 2, 0, "only-spec"), { binary: true });
    const sExcl = unpackFrame((await spec.nextMsg()).data);
    assert.equal(sExcl.payload.toString("utf8"), "only-spec");

    // 10. Host disconnects spec
    host.send(JSON.stringify({ type: "disconnect_peer", peer_id: 3, force: false }));
    const specClosed = await spec.nextMsg();
    assert.equal(specClosed.data.type, "room_closed");
    const hostSawSpecLeft = await host.nextMsg();
    assert.deepEqual(hostSawSpecLeft.data, { type: "peer_left", peer_id: 3 });

    // 11. Joining nonexistent room fails cleanly
    const bad = await connectWs(baseWs);
    bad.send(JSON.stringify({ type: "join_room", code: "000-000" }));
    const errMsg = await bad.nextMsg();
    assert.equal(errMsg.data.type, "error");
    assert.equal(errMsg.data.code, "NOT_FOUND");

    // 12. Host leaves -> guest receives room_closed and room disappears
    host.close();
    const guestClosed = await guest.nextMsg();
    assert.equal(guestClosed.data.type, "room_closed");

    await new Promise((r) => setTimeout(r, 30));
    const list3 = await (await fetch(`${baseHttp}/api/rooms`)).json();
    assert.equal(list3.rooms.length, 0);
  } finally {
    await relay.close();
  }
});

test("serves official portal, self-hosted fonts, and allowlisted game assets safely", async () => {
  const relay = createRelayServer({ heartbeatMs: 0 });
  await new Promise((res) => relay.server.listen(0, "127.0.0.1", res));
  const { port } = relay.server.address();
  const baseHttp = `http://127.0.0.1:${port}`;
  try {
    const home = await fetch(`${baseHttp}/`);
    assert.equal(home.status, 200);
    const html = await home.text();
    assert.match(html, /Meriam Api/);
    assert.match(html, /Arifian Ilham Nur R/);
    assert.match(html, /Aksi Menjaga Bumi Asri/);

    const css = await fetch(`${baseHttp}/styles.css`);
    assert.equal(css.status, 200);
    const js = await fetch(`${baseHttp}/app.js`);
    assert.equal(js.status, 200);
    const fonts = await fetch(`${baseHttp}/fonts/fonts.css`);
    assert.equal(fonts.status, 200);
    const uin = await fetch(`${baseHttp}/game-assets/logo_uin.png`);
    assert.equal(uin.status, 200);
    const mascot = await fetch(`${baseHttp}/assets/mascot-amba.jpg`);
    assert.equal(mascot.status, 200);

    // Path traversal or non-allowlisted asset must be rejected with 404
    const blocked = await fetch(`${baseHttp}/game-assets/../project.godot`);
    assert.equal(blocked.status, 404);
  } finally {
    await relay.close();
  }
});
