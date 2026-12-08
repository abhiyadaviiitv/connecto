import { apiError } from "./api-error";

export class HttpError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
  ) {
    super(message);
  }
}

export function respondToApiError(error: unknown) {
  if (error instanceof HttpError) {
    return apiError(error.status, error.code, error.message);
  }
  return apiError(503, "SERVICE_UNAVAILABLE", "Service unavailable");
}
