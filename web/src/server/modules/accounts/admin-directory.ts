import type { Db, Filter } from "mongodb";
import { ageOnUtcDate } from "../onboarding/policy";

export const accountRoles = ["customer", "host"] as const;
export const accountStatuses = ["active", "pending", "suspended", "deleted"] as const;

type Account = {
  id: string;
  displayName: string;
  role: typeof accountRoles[number];
  accountStatus: typeof accountStatuses[number];
  ageVerified: boolean;
  birthDate?: Date;
  brandIds?: string[];
  isDummy: boolean;
  createdAt: Date;
};

export function parseAccountFilters(params: Record<string, string | string[] | undefined>) {
  const role = accountRoles.find((value) => value === params.role);
  const status = accountStatuses.find((value) => value === params.status);
  const query = typeof params.q === "string" ? params.q.trim().slice(0, 80) : "";
  const requestedPage = typeof params.page === "string" ? Number(params.page) : 1;
  const page = Number.isInteger(requestedPage) && requestedPage >= 1 && requestedPage <= 1000 ? requestedPage : 1;
  return { role, status, query, page };
}

export async function listAdminAccounts(db: Db, filters: ReturnType<typeof parseAccountFilters>) {
  const { role, status, query, page } = filters;
  const match: Filter<Account> = {
    isDummy: false,
    role: role ?? { $in: [...accountRoles] },
    ...(status ? { accountStatus: status } : {}),
  };
  if (query) {
    const literal = [...query].map((char) => "\\^$.*+?()[]{}|".includes(char) ? "\\" + char : char).join("");
    match.$or = [{ id: query }, { displayName: { $regex: literal, $options: "i" } }];
  }
  const pageSize = 25;
  const accounts = await db.collection<Account>("users").find(match, {
    projection: { _id: 0, id: 1, displayName: 1, role: 1, accountStatus: 1, ageVerified: 1, birthDate: 1, brandIds: 1, createdAt: 1 },
  }).sort({ createdAt: -1, id: 1 }).skip((page - 1) * pageSize).limit(pageSize + 1).toArray();
  const now = new Date();
  const rows = accounts.slice(0, pageSize).map(({ birthDate, ...account }) => ({
    ...account,
    reportedAge: birthDate instanceof Date && Number.isFinite(birthDate.getTime()) && birthDate <= now
      ? (ageOnUtcDate(birthDate, now) >= 18 ? "adult" as const : "minor" as const)
      : null,
  }));
  return { accounts: rows, hasNextPage: page < 1000 && accounts.length > pageSize };
}
