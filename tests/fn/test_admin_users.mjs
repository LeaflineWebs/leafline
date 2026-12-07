// 12.1 account manager: the Supabase Edge Function behind the Admin page's "Add a person" (supabase/functions/admin-users),
// run in Node against a fake Supabase.   Run:  node tests/fn/test_admin_users.mjs
import { handle, loginFor, tempPassword, serviceKey } from "../../supabase/functions/admin-users/index.ts";
import { randomBytes } from "node:crypto";

let ok = 0, fail = 0;
const check = (label, cond, extra) => { if (cond) { ok++; console.log("  PASS", label); } else { fail++; console.log("  FAIL", label, extra !== undefined ? JSON.stringify(extra).slice(0, 400) : ""); } };

const ADMIN = "11111111-1111-1111-1111-111111111111", EMP = "22222222-2222-2222-2222-222222222222", OFF = "33333333-3333-3333-3333-333333333333";
function fake(o = {}) {
  const db = { profiles: [
      { id: ADMIN, username: "james", display_name: "James", role: "admin", active: true, must_change_password: false },
      { id: EMP, username: "gio", display_name: "Gio", role: "employee", active: true, must_change_password: false },
      { id: OFF, username: "kyle", display_name: "Kyle", role: "employee", active: false, must_change_password: false },
    ], users: { [ADMIN]: { banned: false }, [EMP]: { banned: false }, [OFF]: { banned: true } }, calls: [] };
  const env = { SUPABASE_URL: "https://db.example.co/", SUPABASE_SERVICE_ROLE_KEY: "service-secret", ...(o.env || {}) };
  const tokens = { "admin-token": ADMIN, "emp-token": EMP, "off-token": OFF, ...(o.tokens || {}) };
  const res = (status, body) => new Response(body === undefined ? null : JSON.stringify(body), { status });
  const fetchFn = async (u, init = {}) => {
    const url = new URL(u), h = init.headers || {}, method = init.method || "GET", body = init.body ? JSON.parse(init.body) : null;
    db.calls.push({ path: url.pathname + url.search, method, h, body });
    if (o.down) throw new Error("network down");
    if (url.pathname === "/auth/v1/user") { const id = tokens[(h.Authorization || "").replace(/^Bearer /, "")]; return id ? res(200, { id }) : res(401, { msg: "bad jwt" }); }
    const isService = h.apikey === "service-secret" && h.Authorization === "Bearer service-secret";
    if (!isService) return res(401, { msg: "service key required" });
    if (url.pathname === "/rest/v1/profiles") {
      const q = Object.fromEntries(url.searchParams);
      const match = (p) => (!q.id || p.id === q.id.replace("eq.", "")) && (!q.username || p.username === q.username.replace("eq.", ""));
      if (method === "GET") return res(200, db.profiles.filter(match));
      if (method === "POST") { if (o.profileFails) return res(500, { msg: "boom" }); db.profiles.push({ active: true, ...body }); return res(201, [body]); }
      if (method === "PATCH") { db.profiles.filter(match).forEach((p) => Object.assign(p, body)); return res(204); }
    }
    if (url.pathname === "/auth/v1/admin/users" && method === "POST") {
      if (o.authTaken) return res(422, { msg: "A user with this email address has already been registered" });
      const id = "44444444-4444-4444-4444-44444444444" + (Object.keys(db.users).length % 10); db.users[id] = { banned: false, email: body.email, password: body.password }; return res(200, { id });
    }
    const m = url.pathname.match(/^\/auth\/v1\/admin\/users\/(.+)$/);
    if (m) {
      if (method === "DELETE") { delete db.users[m[1]]; return res(200, {}); }
      if (method === "PUT") { const usr = db.users[m[1]]; if (!usr) return res(404, {}); if (body.password) usr.password = body.password; if (body.ban_duration) usr.banned = body.ban_duration !== "none"; return res(200, { id: m[1] }); }
    }
    return res(404, { msg: "no route " + url.pathname });
  };
  return { db, deps: { env: (k) => env[k] === null ? undefined : env[k], fetch: fetchFn, random: (n) => new Uint8Array(randomBytes(n)) } };
}
const req = (body, token = "admin-token", method = "POST") => new Request("https://fn.example/admin-users", {
  method, headers: { ...(token ? { Authorization: "Bearer " + token } : {}), apikey: "pub-key", "Content-Type": "application/json" },
  body: method === "POST" ? (typeof body === "string" ? body : JSON.stringify(body)) : undefined });
const run = async (r, d) => { const x = await handle(r, d); return { status: x.status, cors: x.headers.get("access-control-allow-origin"), body: x.status === 204 ? null : await x.json() }; };

console.log("helpers");
check("login names are tidy (\"Mary Ann\" -> maryann, accents dropped)", loginFor("Mary Ann") === "maryann" && loginFor("José O'Neil") === "joseoneil" && loginFor("  ") === "");
const pw = tempPassword((n) => new Uint8Array(randomBytes(n)));
check("temporary passwords are 12 easy-to-read characters in 3 groups", /^[a-zA-Z2-9]{4}-[a-zA-Z2-9]{4}-[a-zA-Z2-9]{4}$/.test(pw) && !/[01lIO]/.test(pw), pw);
check("each temporary password is different", new Set(Array.from({ length: 50 }, () => tempPassword((n) => new Uint8Array(randomBytes(n))))).size === 50);
check("the secret key comes from Supabase's own setting (old or new style)", serviceKey((k) => ({ SUPABASE_SERVICE_ROLE_KEY: "a" })[k]) === "a"
  && serviceKey((k) => ({ SUPABASE_SECRET_KEYS: '{"default":"sb_secret_x"}' })[k]) === "sb_secret_x" && serviceKey(() => undefined) === "");

console.log("who may use it");
let f = fake(), r = await run(new Request("https://fn.example/admin-users", { method: "OPTIONS" }), f.deps);
check("the browser's pre-check (OPTIONS) is answered with CORS headers", r.status === 204 && r.cors === "*");
r = await run(req({ action: "create", display_name: "Sarah" }, null), f.deps);
check("no sign-in: refused", r.status === 401 && r.body.code === "auth");
r = await run(req({ action: "create", display_name: "Sarah" }, "stolen-token"), f.deps);
check("an expired or fake sign-in: refused", r.status === 401);
r = await run(req({ action: "create", display_name: "Sarah" }, "emp-token"), f.deps);
check("an employee: refused, nothing created", r.status === 403 && r.body.code === "not_admin" && !f.db.profiles.some((p) => p.username === "sarah"));
f.db.profiles[0].active = false;
r = await run(req({ action: "create", display_name: "Sarah" }), f.deps);
check("a deactivated administrator: refused", r.status === 403);
f = fake({ env: { SUPABASE_SERVICE_ROLE_KEY: null } }); r = await run(req({ action: "create", display_name: "Sarah" }), f.deps);
check("without the secret key: a clear 'not set up' answer", r.status === 503 && r.body.code === "no_key");
f = fake({ down: true }); r = await run(req({ action: "create", display_name: "Sarah" }), f.deps);
check("database unreachable: a clear answer, no crash", r.status === 502 && r.body.ok === false);
r = await run(req("{not json"), fake().deps);
check("unreadable request: refused", r.status === 400);

console.log("adding a person");
f = fake(); r = await run(req({ action: "create", display_name: "  Sarah   Lee ", role: "employee" }), f.deps);
const sarah = f.db.profiles.find((p) => p.username === "sarahlee");
check("an administrator adds Sarah Lee: login sarahlee, temporary password returned once", r.status === 200 && r.body.ok && r.body.username === "sarahlee" && /^\S{4}-\S{4}-\S{4}$/.test(r.body.password), r.body);
check("the profile is saved with her name, as an employee, and must change the password", sarah && sarah.display_name === "Sarah Lee" && sarah.role === "employee" && sarah.must_change_password === true, sarah);
check("the sign-in uses <login>@leaflineweb.com with that password", f.db.users[sarah.id] && f.db.users[sarah.id].email === "sarahlee@leaflineweb.com" && f.db.users[sarah.id].password === r.body.password);
check("the secret key is only ever sent to Supabase, never returned", !JSON.stringify(r.body).includes("service-secret"));
r = await run(req({ action: "create", display_name: "Boss", role: "admin" }), f.deps);
check("an administrator can be added too", r.body.ok && f.db.profiles.find((p) => p.username === "boss").role === "admin");
r = await run(req({ action: "create", display_name: "Gio" }), f.deps);
check("a login that's taken: refused with a clear message", r.status === 409 && /already taken/.test(r.body.error));
r = await run(req({ action: "create", display_name: "Kyle" }), f.deps);
check("a deactivated person's login: told to switch them back on instead", r.status === 409 && /deactivated/.test(r.body.error));
r = await run(req({ action: "create", display_name: "Gio", username: "gio2" }), f.deps);
check("a different login name can be chosen", r.body.ok && r.body.username === "gio2");
r = await run(req({ action: "create", display_name: "x" }), f.deps);
check("a name that's too short: refused", r.status === 400);
f = fake({ profileFails: true }); const before = Object.keys(f.db.users).length;
r = await run(req({ action: "create", display_name: "Dana" }), f.deps);
check("if the profile can't be saved, the half-made sign-in is removed again", r.status === 502 && Object.keys(f.db.users).length === before);
f = fake({ authTaken: true }); r = await run(req({ action: "create", display_name: "Erin" }), f.deps);
check("if Supabase already has that sign-in: 'already taken', not a crash", r.status === 409);

console.log("passwords and switching people off / on");
f = fake(); r = await run(req({ action: "reset", id: EMP }), f.deps);
check("reset: a new temporary password, and Gio must change it at next sign-in", r.body.ok && f.db.users[EMP].password === r.body.password && f.db.profiles.find((p) => p.id === EMP).must_change_password === true);
r = await run(req({ action: "reset", id: ADMIN }), f.deps);
check("nobody can reset their own password here", r.status === 400);
r = await run(req({ action: "set_active", id: EMP, active: false }), f.deps);
check("deactivate: data access off AND the sign-in itself blocked", r.body.ok && f.db.profiles.find((p) => p.id === EMP).active === false && f.db.users[EMP].banned === true);
r = await run(req({ action: "set_active", id: EMP, active: true }), f.deps);
check("reactivate: both switched back on", r.body.ok && f.db.profiles.find((p) => p.id === EMP).active === true && f.db.users[EMP].banned === false);
r = await run(req({ action: "set_active", id: ADMIN, active: false }), f.deps);
check("nobody can deactivate themselves", r.status === 400 && f.db.profiles[0].active === true);
r = await run(req({ action: "reset", id: "not-a-uuid" }), f.deps);
check("a bad person id: refused", r.status === 400);
r = await run(req({ action: "reset", id: "99999999-9999-9999-9999-999999999999" }), f.deps);
check("an unknown person: 'not found'", r.status === 404);
r = await run(req({ action: "delete_everything" }), f.deps);
check("unknown actions: refused", r.status === 400);

console.log(`\n${ok} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
