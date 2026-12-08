import { getApp, getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { HttpError } from "../../shared/http-error";

export function firebaseAuth() {
  const projectId = process.env.FIREBASE_PROJECT_ID;
  if (!projectId || (process.env.NODE_ENV === "production" && process.env.FIREBASE_AUTH_EMULATOR_HOST)) {
    throw new HttpError(503, "AUTH_UNAVAILABLE", "Authentication is unavailable");
  }
  return getAuth(getApps().length ? getApp() : initializeApp({ projectId }));
}
