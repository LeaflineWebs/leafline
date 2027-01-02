// 22nd update (13.0): the money ledger. Real migrations on a real Postgres. Made-up clients.
// Run:  cd tests/pg && node test_finance_sql.mjs
import { freshDb, addUser, as } from "./db.mjs";
import { randomUUID as uuid } from "crypto";
let ok = 0, fail = 0;
const check = (label, cond, extra) => { if (cond) { ok++; console.log("  PASS", label); } else { fail++; console.log("  FAIL", label, extra !== undefined ? JSON.stringify(extra).slice(0, 500) : ""); } };
const U = { gio: uuid(), james: uuid(), gone: uuid() };
const db = await freshDb({ twice: true });
check("all migrations run, and run again safely", true);
await addUser(db, U.gio, "gio"); await addUser(db, U.james, "james", { role: "admin" }); await addUser(db, U.gone, "gone", { active: false });
const v = async (who, sql, p = []) => { const r = await as(db, who && U[who], sql, p); return r.ok ? r.rows[0].v : r; };
const J = (fn, p, who = "james") => v(who, `select public.${fn}($1) as v`, [p]);
const get = (who = "james") => v(who, "select public.fin_get() as v");
const q = async (sql, p = []) => (await db.query(sql, p)).rows;
const T = (await q("select public.inv_today()::text d"))[0].d, day = async (n) => (await q("select (public.inv_today() + $1::int)::text d", [n]))[0].d;
const sum = (es, f) => es.filter(f).reduce((a, e) => a + +e.amount, 0), collected = (e) => e.kind === "income" && e.status === "paid" && e.verified;
const cl = async (name, extra = {}) => (await J("cli_save", { name, ...extra })).id;

console.log("clients: statuses and who does what");
const maple = await cl("Maple", { sales_id: U.gio, delivery_id: U.james, admin_id: U.james, service: "Website" });
let r = (await q("select * from public.clients where id=$1", [maple]))[0];
check("seller, service person and admin person are kept apart", r.sales_id === U.gio && r.delivery_id === U.james && r.service === "Website", r);
await J("cli_save", { id: maple, name: "Maple" });
r = (await q("select * from public.clients where id=$1", [maple]))[0];
check("an older app version saving the client doesn't wipe them", r.sales_id === U.gio && r.service === "Website", r);
for (const s of ["prospective", "approved", "terminated", "inactive"]) { r = await J("cli_save", { name: "S " + s, status: s }); check(`status ${s} is accepted`, r.status === s, r); }

console.log("payments");
r = await J("fin_save", { kind: "income", description: "Website", client_id: maple, amount: 500, status: "pending", team_id: U.gio });
const pend = r.id; let g = await get();
check("a pending amount is not collected", sum(g.entries, collected) === 0 && sum(g.entries, (e) => e.status === "pending") === 500, g.entries);
r = await J("fin_save", { kind: "income", description: "Website again", client_id: maple, amount: 500, status: "pending" });
check("the same amount, date and client twice is stopped", /DUPLICATE/.test(r.error), r);
r = await v("james", "select public.fin_paid($1,$2) as v", [pend, await day(40)]); check("can't be received in the future", /future/.test(r.error), r);
r = await v("james", "select public.fin_paid($1,$2,$3) as v", [pend, T, U.james]);
check("marking it paid makes it collected, with who received it", r.status === "paid" && r.verified && r.received_by === U.james && r.team_id === U.gio, r);
r = await J("fin_save", { kind: "income", description: "Cash", client_id: maple, amount: 20, status: "paid", on_date: T, verified: false }); g = await get();
check("paid but not verified doesn't count as collected", sum(g.entries, collected) === 500);
r = await J("fin_save", { kind: "income", description: "Old one", client_id: maple, amount: 77, status: "paid", verified: true });
check("a received payment may have no date yet (it isn't guessed)", r.on_date === null && r.verified, r);
r = await J("fin_save", { kind: "income", description: "Bundle", client_id: maple, amount: 100, status: "paid", on_date: T, parts: [{ label: "A", amount: 60 }, { label: "B", amount: 30 }] });
check("parts that don't add up are refused", /add up/.test(r.error), r);
r = await J("fin_save", { kind: "income", description: "US job", client_id: maple, amount: 150, currency: "USD", status: "paid", on_date: T, verified: true }); check("USD keeps its currency", r.currency === "USD", r);
r = await J("fin_save", { id: pend, kind: "income", description: "Website", client_id: maple, amount: 450, status: "paid", on_date: T, verified: true });
check("a correction needs a reason", /why/.test(r.error), r);
r = await J("fin_save", { id: pend, kind: "income", description: "Website", client_id: maple, amount: 450, status: "paid", on_date: T, verified: true, team_id: U.gio, reason: "Typed wrong" });
let h = await v("james", "select public.fin_history($1) as v", [pend]);
check("the history keeps the old value, the new one, who, when and why", +h[0].old.amount === 500 && +h[0].new.amount === 450 && h[0].who === "James" && h[0].at && h[0].new.reason === "Typed wrong", h[0]);
r = await v("james", "select public.fin_refund($1,500,$2,'Changed mind') as v", [pend, T]); check("can't refund more than was paid", /at most/.test(r.error), r);
r = await v("james", "select public.fin_refund($1,50,$2,'Changed mind') as v", [pend, T]); check("a refund is its own row", r.kind === "refund" && r.refund_of === pend, r);
r = await v("james", "select public.fin_void($1,'x') as v", [pend]); check("a refunded payment can't be voided underneath it", r.ok === false, r);

console.log("who may do what");
g = await get("gio"); check("a teammate never gets the company card", g.card === null && g.admin === false, g.card);
await J("fin_save", { kind: "expense", description: "Lunch", amount: 12, on_date: T, spend: "personal" }); await J("fin_save", { kind: "expense", description: "Hosting", amount: 8, on_date: T, spend: "business", method: "company_card" });
await J("fin_save", { kind: "repayment", description: "Paid back", amount: 5, on_date: T, verified: true });
g = await get("gio"); check("...or personal spending and repayments, but sees business costs", !g.entries.some((e) => e.kind === "repayment" || e.spend === "personal") && g.entries.some((e) => e.description === "Hosting"));
r = await J("fin_save", { kind: "income", description: "My sale", client_id: maple, amount: 900, status: "paid", on_date: T, verified: true, team_id: U.james }, "gio");
check("a teammate can only suggest a sale, in their own name", r.status === "potential" && !r.verified && r.team_id === U.gio, r);
for (const [n, sql, p] of [["change a record", "select public.fin_save($1) as v", [{ id: pend, kind: "income", amount: 1, description: "x", reason: "hack" }]], ["mark paid", "select public.fin_paid($1,$2) as v", [r.id, T]], ["change the card", "select public.fin_card_save($1) as v", [{ bank_funds: 1, reason: "hack" }]],
  ["read the history", "select public.fin_history() as v", []], ["add a cost", "select public.fin_save($1) as v", [{ kind: "expense", amount: 1, description: "x", on_date: T }]]]) { const z = await v("gio", sql, p); check(`a teammate can't ${n}`, z.ok === false && /admin/.test(z.error), z); }
for (const t of ["fin_entries", "fin_recurring", "fin_card"]) { const z = await as(db, U.james, `select * from public.${t}`); check(`${t} can't be read or written directly`, z.ok === false, z); }
r = await get("gone"); check("a deactivated account gets nothing", r.ok === false, r); r = await get(null); check("signed out gets nothing", r.ok === false, r);

console.log("repeating charges");
const first = (await q("select (date_trunc('month', public.inv_today()) + interval '1 month')::date::text d"))[0].d;
r = await J("fin_rec_save", { client_id: maple, label: "Hosting plan", amount: 25, first_on: first }); const rec = r.id;
g = await get(); check("a new charge starts switched off and bills nothing", r.status === "pending" && !g.entries.some((e) => e.recurring_id === rec), r);
r = await v("james", "select public.fin_rec_on($1,$2) as v", [rec, first]); await get(); g = await get();
let bills = g.entries.filter((e) => e.recurring_id === rec);
check("switched on, the next bill appears once, unpaid, on the right day", r.status === "active" && r.activated_on === T && bills.length === 1 && bills[0].status === "pending" && bills[0].due_date === first, bills);
check("a scheduled bill is not collected money", !bills.some(collected));
r = await J("fin_rec_save", { client_id: maple, label: "Photo updates", amount: 10, optional: true }); const opt = r.id; await get();
check("an optional extra never switches itself on", (await get()).recurring.find((x) => x.id === opt).status === "pending");
r = await J("fin_rec_save", { id: rec, client_id: maple, label: "Hosting plan", amount: 30, first_on: first, reason: "New price" }); g = await get();
check("a new price changes the unpaid bill", +g.entries.find((e) => e.recurring_id === rec).amount === 30);
r = await v("james", "select public.fin_rec_off($1,'Client left') as v", [rec]); g = await get(); bills = g.entries.filter((e) => e.recurring_id === rec);
check("switched off: the future bill is voided, still in the history", r.status === "cancelled" && bills.length === 1 && bills[0].status === "void", bills);
await v("james", "select public.fin_rec_on($1,$2) as v", [rec, first]); g = await get();
check("switched on again, the bill comes back", g.entries.filter((e) => e.recurring_id === rec && e.status === "pending").length === 1);
await J("cli_save", { id: maple, name: "Maple", status: "terminated" }); g = await get();
check("ending the contract stops every charge but keeps payments", g.recurring.filter((x) => x.client_id === maple).every((x) => x.status === "cancelled") && !g.entries.some((e) => e.recurring_id === rec && e.status === "pending") && g.entries.some((e) => e.id === pend && e.status === "paid"));
r = await v("james", "select public.fin_rec_on($1,$2) as v", [rec, first]); check("a terminated client can't be billed again by accident", /isn't active/.test(r.error), r);
check("the 31st becomes the last day of a short month", (await q("select public.fin_rec_day('2027-01-31','month',1)::text d"))[0].d === "2027-02-28");

r = await v("james", "select public.cli_delete($1) as v", [maple]); check("a client with money records can't be deleted, only archived", /Archive/.test(r.error), r);

console.log("the company card");
const before = (await q("select count(*)::int n from public.fin_entries"))[0].n;
r = await J("fin_card_save", { original_funds: 1000, bank_funds: 400, card_balance: 90, credit_limit: 5000, reason: "From the bank app" });
check("figures are saved with the limit kept apart", +r.original_funds === 1000 && +r.bank_funds === 400 && +r.credit_limit === 5000, r);
check("updating balances adds no transactions", (await q("select count(*)::int n from public.fin_entries"))[0].n === before);
g = await get(); check("repayments made before the bank figure count as already inside it", g.entries.filter((e) => e.kind === "repayment").every((e) => e.in_balance));
await J("fin_save", { kind: "repayment", description: "More", amount: 100, on_date: T, verified: true }); g = await get();
check("a later repayment isn't inside it yet", g.entries.find((e) => e.description === "More").in_balance === false);
r = await J("fin_card_save", { bank_funds: 1 }); check("a balance change needs a reason", /why/.test(r.error), r);
let bad = null; try { await db.query("insert into public.fin_card (id) values (2)"); } catch (e) { bad = e.message; } check("there can only be one company card", !!bad);
h = await v("james", "select public.fin_history('1') as v"); check("old card figures stay in the history", h.length >= 1 && +h[0].old.original_funds === 0, h[0]);

console.log("invoices and old costs");
const item = [{ description: "Logo", qty: 1, unit_price: 300, taxable: false }];
let inv = await J("inv_save", { client_name: "Oak", issue_date: T, due_date: await day(10), items: item, status: "sent" }); g = await get();
let row = g.entries.filter((e) => e.invoice_id === inv.id); check("an issued invoice is money owed, once", row.length === 1 && row[0].status === "pending" && +row[0].amount === 300, row);
r = await v("james", "select public.fin_paid($1,$2) as v", [row[0].id, T]); check("its payment is recorded on the invoice, not twice", /invoice/i.test(r.error), r);
r = await v("james", "select public.inv_pay($1,300,$2,'e-Transfer','','') as v", [inv.id, T]); g = await get(); row = g.entries.filter((e) => e.invoice_id === inv.id);
check("paying the invoice turns the same row into collected money", row.length === 1 && collected(row[0]), row);
await v("james", "select public.inv_unpay($1) as v", [inv.id]); await v("james", "select public.inv_set_status($1,'void','Mistake') as v", [inv.id]); g = await get();
check("voiding the invoice takes the amount away", !g.entries.some((e) => e.invoice_id === inv.id && e.status !== "void"));
r = await v("james", "select public.exp_add('Domain', 6, $1, $2) as v", [T, U.gio]); g = await get(); check("a cost added the old way reaches the ledger", g.entries.some((e) => e.kind === "expense" && e.description === "Domain" && +e.amount === 6));

console.log("copying in old deals");
const D1 = uuid(), D2 = uuid();
await db.query(`insert into public.deals (id, client, upfront, monthly, months, closed_at, first_bill, owner_id, confirmed) values ($1,'Oak',175,15,3,'2031-01-08','2030-01-08',$3,'2026-11-08:upfront,2026-11-08:monthly'), ($2,'Pine',900,50,0,'2026-11-01','2026-11-01',$3,'')`, [D1, D2, U.gio]);
const dealsBefore = JSON.stringify(await q("select * from public.deals order by id"));
const fs = await import("fs"), sql = fs.readFileSync(new URL("../../supabase/migrations/20270101000022_finance.sql", import.meta.url), "utf8"); await db.exec(sql); await db.exec(sql);
r = await q("select * from public.fin_entries where source_key like 'deal:%'");
check("confirmed payments come in once, on the day they were confirmed for, even if the deal's dates moved", r.length === 2 && sum(r, () => true) === 190 && r.every((x) => x.verified), r);
check("a deal nobody confirmed brings in nothing", !r.some((x) => x.source_key.includes(D2)));
check("the deals themselves are untouched", JSON.stringify(await q("select * from public.deals order by id")) === dealsBefore);
r = await as(db, U.james, "select public.team_health() as v"); check("the health check reports update 22", r.ok && r.rows[0].v.updates["22"] === true && r.rows[0].v.updates["21"] === true, r);
console.log(`\n${ok} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
