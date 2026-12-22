import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { randomUUID } from "node:crypto";
import { once } from "node:events";
import { createServer } from "node:net";
import { setTimeout as delay } from "node:timers/promises";
import { MongoClient } from "mongodb";

const uri = "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true";
const database = "ct_release_" + randomUUID().replaceAll("-", "");
const loopback = "127.0.0.1";
const env: NodeJS.ProcessEnv = {
  ...process.env,
  NODE_ENV: "production",
  CONNECTO_LOCAL_RELEASE_REHEARSAL: "1",
  NEXT_TELEMETRY_DISABLED: "1",
  MONGODB_URI: uri,
  MONGODB_DB: database,
  FIREBASE_PROJECT_ID: "",
  FIREBASE_AUTH_EMULATOR_HOST: "",
  GOOGLE_APPLICATION_CREDENTIALS: "",
  CONNECTO_DEV_STAFF_FIREBASE_API_KEY: "",
  CONNECTO_DEV_DISCOVERY_FIXTURES: "false",
  CONNECTO_SANDBOX_RECHARGE: "false",
  AGORA_APP_ID: "",
  AGORA_APP_CERTIFICATE: "",
  AGORA_CHAT_REST_HOST: "",
  AGORA_RTC_WEBHOOK_SECRET: "local-rehearsal-fixture",
  ABLY_API_KEY: "",
  RAZORPAY_KEY_ID: "",
  RAZORPAY_KEY_SECRET: "",
  RAZORPAY_WEBHOOK_SECRET: "",
  RAZORPAY_ENABLE_LIVE: "false",
  ONBOARDING_CONSENT_VERSION: "",
  ONBOARDING_TERMS_URL: "",
  ONBOARDING_PRIVACY_URL: "",
  CONNECTO_ANDROID_DOWNLOAD_URL: "https://downloads.example.invalid/connecto.apk",
  CONNECTO_IOS_DOWNLOAD_URL: "https://testflight.apple.com/join/EXAMPLE0",
};
const children: ReturnType<typeof start>[] = [];
const client = new MongoClient(uri, { serverSelectionTimeoutMS: 5_000 });
const db = client.db(database);
const next = "node_modules/next/dist/bin/next";

function start(args: string[]) {
  const processHandle = spawn(process.execPath, args, { env, stdio: "inherit" });
  const exit = once(processHandle, "exit");
  void exit.catch(() => {});
  return { processHandle, exit };
}

async function run(args: string[]) {
  const [code, signal] = await start(args).exit;
  if (code !== 0) throw new Error(`${args.join(" ")} exited with ${code ?? signal}`);
}

async function poll(check: () => Promise<boolean>, label: string) {
  const until = Date.now() + 30_000;
  while (Date.now() < until) {
    if (await check()) return;
    await delay(350);
  }
  throw new Error(`Timed out waiting for ${label}.`);
}

async function availablePort() {
  const socket = createServer().listen(0, loopback);
  await once(socket, "listening");
  const address = socket.address();
  assert(address && typeof address !== "string");
  await new Promise<void>((resolve, reject) => {
    socket.close(error => error ? reject(error) : resolve());
  });
  return address.port;
}

try {
  await db.command({ ping: 1 });
  console.info(`Rehearsing on Node ${process.version} with an isolated loopback database.`);
  await run([next, "build", "--webpack"]);
  await run(["--import", "tsx", "scripts/setup-db.ts"]);
  await run(["--import", "tsx", "scripts/setup-db.ts"]);

  const port = await availablePort();
  const server = start([next, "start", "--hostname", loopback, "--port", String(port)]);
  children.push(server);
  const base = `http://${loopback}:${port}`;
  await poll(async () => {
    assert.equal(server.processHandle.exitCode, null, "Production web process exited early");
    try {
      const response = await fetch(base + "/api/health", { signal: AbortSignal.timeout(2_000) });
      return response.ok && (await response.json()).status === "ok";
    } catch {
      return false;
    }
  }, "production health");

  const publicPage = await fetch(base + "/");
  assert.equal(publicPage.status, 200);
  const publicHtml = await publicPage.text();
  assert.match(publicHtml, /href="https:\/\/downloads\.example\.invalid\/connecto\.apk"/);
  assert.match(publicHtml, /href="https:\/\/testflight\.apple\.com\/join\/EXAMPLE0"/);
  assert.match(publicHtml, /href="\/admin"/);
  console.info("Public app page and configured install links passed.");
  const admin = await fetch(base + "/admin/reconciliation", { redirect: "manual" });
  assert.equal(admin.status, 307);
  assert.equal(new URL(admin.headers.get("location")!, base).pathname, "/admin/login");
  assert.equal((await fetch(base + "/api/auth/me")).status, 401);
  const webhook = await fetch(base + "/api/webhooks/agora-rtc", { method: "POST", body: "{}" });
  assert.equal(webhook.status, 503);
  assert.equal((await webhook.json()).error.code, "RTC_EVENTS_DISABLED");
  console.info("Production health, staff redirect, mobile authentication, and RTC development guard passed.");

  const id = randomUUID();
  const ringingExpiresAt = new Date(Date.now() - 1_000);
  const createdAt = new Date(ringingExpiresAt.getTime() - 30_000);
  const customerId = "rehearsal-customer";
  const hostId = "rehearsal-host";
  await db.collection("interaction_sessions").insertOne({
    id, customerId, hostId, brandId: "rehearsal", service: "audio", status: "ringing",
    idempotencyKey: id, ringingExpiresAt, createdAt, chargedPaise: 0, connectedSeconds: 0,
    priceSnapshot: { amountPaise: 600, currency: "INR", unit: "minute", rateVersion: 1,
      hostShareBps: 5000, billingIncrementSeconds: 60 },
  });
  await db.collection("host_reservations").insertOne({
    id: randomUUID(), sessionId: id, customerId, hostId, expiresAt: ringingExpiresAt, createdAt,
  });

  const worker = start(["--import", "tsx", "worker/index.ts", "--watch-calls"]);
  children.push(worker);
  await poll(async () => {
    assert.equal(worker.processHandle.exitCode, null, "Call expiry worker exited early");
    return (await db.collection("interaction_sessions").findOne({ id }))?.status === "missed";
  }, "call expiry");
  assert.equal(await db.collection("host_reservations").countDocuments({ sessionId: id }), 0);
  assert.equal(await db.collection("session_events").countDocuments({
    sessionId: id, operationId: "expire", type: "missed",
  }), 1);
  assert.equal(await db.collection("billing_entries").countDocuments(), 0);
  console.info("The separate expiry worker released the reservation and recorded one missed-call event with zero charges.");
} finally {
  for (const child of children.reverse()) {
    if (child.processHandle.exitCode === null && child.processHandle.signalCode === null) {
      child.processHandle.kill();
    }
    await child.exit.catch(() => {});
  }
  try {
    await db.dropDatabase();
  } finally {
    await client.close();
  }
}
