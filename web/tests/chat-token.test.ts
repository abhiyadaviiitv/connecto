import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import test from "node:test";
import { issueConversationSubscription } from "../src/server/modules/chat/realtime";
import { issueAgoraChatCredentials } from "../src/server/modules/chat/agora";

test("Agora sign-in provisions missing users and accepts a concurrent registration", async (t) => {
  const settings = {
    AGORA_CHAT_REST_HOST: "a61.chat.agora.io",
    AGORA_APP_ID: "a".repeat(32),
    AGORA_APP_CERTIFICATE: "b".repeat(32),
  };
  for (const [name, value] of Object.entries(settings)) {
    const previous = process.env[name];
    process.env[name] = value;
    t.after(() => {
      if (previous === undefined) delete process.env[name];
      else process.env[name] = previous;
    });
  }

  const users = new Set<string>();
  let registrations = 0;
  t.mock.method(globalThis, "fetch", async (url: string, options: RequestInit) => {
    if (options.method === "POST") {
      const { username } = JSON.parse(String(options.body));
      users.add(username);
      registrations++;
      return new Response(null, { status: registrations === 1 ? 409 : 200 });
    }
    const username = new URL(url).pathname.split("/").at(-1)!;
    return new Response(null, { status: users.has(username) ? 200 : 404 });
  });

  const customer = await issueAgoraChatCredentials("brand-a", "customer", "host");
  const host = await issueAgoraChatCredentials("brand-a", "host", "customer");
  assert.equal(registrations, 2);
  assert.equal(customer.userId, host.peerUserId);
  assert.equal(customer.peerUserId, host.userId);
  assert.notEqual(customer.token, host.token);
  const renewed = await issueAgoraChatCredentials("brand-a", "customer", "host");
  assert.equal(renewed.userId, customer.userId);
  assert.equal(renewed.peerUserId, customer.peerUserId);
  assert.equal(registrations, 2);
  const differentPeer = await issueAgoraChatCredentials("brand-a", "customer", "another-host");
  assert.equal(differentPeer.userId, customer.userId);
  assert.equal(registrations, 3);
  const otherBrand = await issueAgoraChatCredentials("brand-b", "customer", "host");
  assert.notEqual(customer.userId, otherBrand.userId);
});

test("a conversation token has a short, signed, subscribe-only capability", (t) => {
  const existing = process.env.ABLY_API_KEY;
  t.after(() => {
    if (existing === undefined) delete process.env.ABLY_API_KEY;
    else process.env.ABLY_API_KEY = existing;
  });
  delete process.env.ABLY_API_KEY;
  assert.throws(() => issueConversationSubscription("test-room", "customer"), { code: "CHAT_REALTIME_UNAVAILABLE" });
  process.env.ABLY_API_KEY = "test.key:secret";
  const issued = issueConversationSubscription("test-room", "customer");
  const [header, claims, signature] = issued.token.split(".");
  const payload = JSON.parse(Buffer.from(claims, "base64url").toString());
  assert.equal(payload["x-ably-clientId"], "customer");
  assert.deepEqual(JSON.parse(payload["x-ably-capability"]), { "conversation:test-room": ["subscribe"] });
  assert.equal(payload.exp - payload.iat, 60);
  assert.equal(issued.expiresAt.getTime(), payload.exp * 1000);
  assert.equal(signature, createHmac("sha256", "secret").update(`${header}.${claims}`).digest("base64url"));
  assert.throws(() => issueConversationSubscription("*", "customer"), { code: "CHAT_REALTIME_UNAVAILABLE" });
});
