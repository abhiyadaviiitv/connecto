export function apiError(status: number, code: string, message: string) {
  return Response.json({ error: { code, message } }, { status });
}
