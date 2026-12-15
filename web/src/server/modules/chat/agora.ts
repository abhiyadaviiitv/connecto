import { createHash } from "node:crypto";
import agoraToken from "agora-token";
import { HttpError } from "../../shared/http-error";

const tokenTtl = 300;
const unavailable = () => new HttpError(503, "AGORA_CHAT_UNAVAILABLE", "Chat sign-in is unavailable");

// Preserve this derivation so profile edits and reauthentication reuse the same Chat user and history.
function chatUserId(brandId: string, accountId: string) {
  return createHash("sha256").update(JSON.stringify(["connecto-chat", brandId, accountId])).digest("hex");
}

async function ensureUser(usersUrl: string, authorization: string, username: string) {
  const headers = { Authorization: authorization, Accept: "application/json" };
  const userUrl = `${usersUrl}/${username}`;
  const request = (url: string, options?: RequestInit) =>
    fetch(url, { ...options, cache: "no-store", redirect: "error", signal: AbortSignal.timeout(5000) });

  try {
    const existing = await request(userUrl, { headers });
    if (existing.ok) return;
    if (existing.status !== 404) throw unavailable();

    const created = await request(usersUrl, {
      method: "POST",
      headers: { ...headers, "Content-Type": "application/json" },
      body: JSON.stringify({ username }),
    });
    if (created.ok) return;
    // Another sign-in may have registered this username after the initial lookup.
    if (created.status === 400 || created.status === 409) {
      const concurrentUser = await request(userUrl, { headers });
      if (concurrentUser.ok) return;
    }
  } catch {
    throw unavailable();
  }
  throw unavailable();
}

export async function issueAgoraChatCredentials(brandId: string, accountId: string, peerAccountId: string) {
  const host = process.env.AGORA_CHAT_REST_HOST;
  const appId = process.env.AGORA_APP_ID;
  const certificate = process.env.AGORA_APP_CERTIFICATE;
  const credentialFormat = /^[a-f\d]{32}$/i;
  if (!host || !/^[a-z0-9-]+\.chat\.agora\.io$/i.test(host) ||
      !appId || !certificate || !credentialFormat.test(appId) || !credentialFormat.test(certificate)) {
    throw unavailable();
  }

  const userId = chatUserId(brandId, accountId);
  const peerUserId = chatUserId(brandId, peerAccountId);
  const { ChatTokenBuilder } = agoraToken;
  const appToken = ChatTokenBuilder.buildAppToken(appId, certificate, 60);
  const usersUrl = `https://${host}/app-id/${appId}/users`;
  await Promise.all([userId, peerUserId].map((id) => ensureUser(usersUrl, `Bearer ${appToken}`, id)));
  const issuedAt = Math.floor(Date.now() / 1000);
  const token = ChatTokenBuilder.buildUserToken(appId, certificate, userId, tokenTtl);
  return { appId, userId, peerUserId, token, expiresAt: new Date((issuedAt + tokenTtl) * 1000) };
}
