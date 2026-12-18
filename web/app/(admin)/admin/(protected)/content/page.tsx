import Link from "next/link";
import { redirect } from "next/navigation";
import { listAdminContent, saveAdminContent } from "../../../../../src/server/modules/admin/operations";
import { requireAdmin } from "../../../../../src/server/modules/auth/admin";
import { getDatabase } from "../../../../../src/server/shared/db";
import { HttpError } from "../../../../../src/server/shared/http-error";

const path = "/admin/content";

async function saveContent(form: FormData) {
  "use server";
  const adminId = await requireAdmin("content.manage");
  const brandId = form.get("brandId");
  const back = typeof brandId === "string" && brandId.length <= 128 ? brandId : "";
  let result = "saved";
  try {
    await saveAdminContent(getDatabase(), adminId, {
      brandId, key: form.get("key"), locale: form.get("locale"), content: form.get("content"),
      published: form.get("published") === "yes", reason: form.get("reason"),
    });
  } catch (error) {
    result = error instanceof HttpError ? error.code : "failed";
  }
  redirect(`${path}?${new URLSearchParams({ brand: back, result })}`);
}

export default async function ContentPage({ searchParams }: {
  searchParams: Promise<{ brand?: string; entry?: string; result?: string }>;
}) {
  await requireAdmin("content.manage");
  const { brand, entry, result } = await searchParams;
  const { brands, selected, entries, truncated } = await listAdminContent(getDatabase(), brand);
  const editing = entries.find(({ id }) => id === entry);

  return (
    <section className="host-reviews">
      <header className="admin-page-header">
        <h1>Content management</h1>
        <p>Manage text entries by brand and locale.</p>
      </header>
      {result && <p role={result === "saved" ? "status" : "alert"}>
        {result === "saved" ? "Content saved." : result === "INVALID_CONTENT"
          ? "Check the content fields and enter a change reason." : "Could not save content. Try again."}
      </p>}
      {!selected ? <p>No enabled brands are available.</p> : <>
        <form action={path} className="host-review-actions">
          <label>Brand <select name="brand" defaultValue={selected.id}>
            {brands.map(({ id, name }) => <option value={id} key={id}>{name}</option>)}
          </select></label>
          <button>Show content</button>
        </form>
        <div className="admin-queue">
          <h2>{selected.name}</h2>
          {!entries.length && <p>No content entries for this brand.</p>}
          {entries.length > 0 && <div className="admin-table-wrap">
            <table className="admin-table">
              <thead><tr><th scope="col">Key</th><th scope="col">Locale</th><th scope="col">Status</th><th scope="col">Action</th></tr></thead>
              <tbody>{entries.map((row) => <tr key={row.id}>
                <td>{row.key}</td><td>{row.locale}</td>
                <td><span className="admin-status">{row.published ? "Published" : "Draft"}</span></td>
                <td><Link href={`${path}?${new URLSearchParams({ brand: selected.id, entry: row.id })}`}>Edit</Link></td>
              </tr>)}</tbody>
            </table>
          </div>}
          {truncated && <p>Showing the first 50 entries for this brand.</p>}
        </div>
        <article className="host-review-card">
          <h2>{editing ? "Edit content" : "Add or update content"}</h2>
          <form action={saveContent} className="host-review-form admin-content-form" key={editing?.id ?? selected.id}>
            <input type="hidden" name="brandId" value={selected.id} />
            <label>Content key <input name="key" required maxLength={80} defaultValue={editing?.key} readOnly={!!editing} /></label>
            <label>Locale <input name="locale" required maxLength={6} defaultValue={editing?.locale ?? "en"} readOnly={!!editing} /></label>
            <label>Content <textarea name="content" rows={8} required maxLength={10000} defaultValue={editing?.content} /></label>
            <label>Change reason <textarea name="reason" rows={2} required minLength={5} maxLength={500} /></label>
            <label><input type="checkbox" value="yes" name="published" defaultChecked={editing?.published} /> Published</label>
            <div className="host-review-actions"><button>Save content</button></div>
          </form>
        </article>
      </>}
    </section>
  );
}
