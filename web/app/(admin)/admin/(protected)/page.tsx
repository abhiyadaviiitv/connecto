import { requireAdmin } from "../../../../src/server/modules/auth/admin";

export default async function AdminHome() {
  await requireAdmin();
  return <h1>Overview</h1>;
}
