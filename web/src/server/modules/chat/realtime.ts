import { createHmac } from "node:crypto";
import { HttpError } from "../../shared/http-error";

const ttlSeconds = 60;

export function issueConversationSubscription(conversationId: string, accountId: string) {
  const value = process.env.ABLY_API_KEY;
  const key = value?.match(/^([\w-]+\.[\w-]+):([\w-]+)$/);
  if (!key || !/^[a-zA-Z0-9_-]+$/.test(conversationId)) {
    throw new HttpError(503, "CHAT_REALTIME_UNAVAILABLE", "Chat realtime is unavailable");
  }

  const channel = `conversation:${conversationId}`;
  const iat = Math.floor(Date.now() / 1000);
  const exp = iat + ttlSeconds;
  const header = { alg: "HS256", typ: "JWT", kid: key[1] };
  const claims = {
    iat, exp,
    "x-ably-clientId": accountId,
    "x-ably-capability": JSON.stringify({ [channel]: ["subscribe"] }),
  };
  const body = [header, claims].map((part) => Buffer.from(JSON.stringify(part)).toString("base64url")).join(".");
  const signature = createHmac("sha256", key[2]).update(body).digest("base64url");
  return { channel, token: `${body}.${signature}`, expiresAt: new Date(exp * 1000) };
}
