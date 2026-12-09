import { createRelayServer } from "./relay.js";

const HOST = process.env.HOST || "127.0.0.1";
const PORT = Number(process.env.PORT || 8770);

const relay = createRelayServer();

relay.server.listen(PORT, HOST, () => {
  console.log(`[apimeriam-relay] listening on http://${HOST}:${PORT} (ws path /ws)`);
});

async function shutdown(signal) {
  console.log(`[apimeriam-relay] received ${signal}, shutting down...`);
  await relay.close();
  process.exit(0);
}

process.on("SIGINT", () => shutdown("SIGINT"));
process.on("SIGTERM", () => shutdown("SIGTERM"));
