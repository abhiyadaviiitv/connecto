import agoraToken from "agora-token";
import { HttpError } from "../../shared/http-error";

type RoomAccess = { channel: string; uid: number; deadline: Date };

const credentialFormat = /^[a-f\d]{32}$/i;
const maxTokenSeconds = 60;

export function issueRtcToken({ channel, uid, deadline }: RoomAccess) {
  const now = Date.now();
  const duration = Math.min(maxTokenSeconds, Math.floor((deadline.getTime() - now) / 1000));
  if (duration < 1) {
    throw new HttpError(409, "INVALID_CALL_STATE", "The call connection window has ended");
  }

  const appId = process.env.AGORA_APP_ID;
  const certificate = process.env.AGORA_APP_CERTIFICATE;
  if (!appId || !certificate || !credentialFormat.test(appId) || !credentialFormat.test(certificate)) {
    throw new HttpError(503, "RTC_UNAVAILABLE", "RTC authorization is unavailable");
  }
  const token = agoraToken.RtcTokenBuilder.buildTokenWithUid(
    appId, certificate, channel, uid, agoraToken.RtcRole.PUBLISHER, duration, duration,
  );
  if (!token) throw new HttpError(503, "RTC_UNAVAILABLE", "RTC authorization is unavailable");

  const expiresAt = new Date((Math.floor(now / 1000) + duration) * 1000);
  return { appId, channel, uid, token, expiresAt };
}
