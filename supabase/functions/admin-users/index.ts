// Leafline 12.1: the account manager behind the Admin page (add a person, reset a password, deactivate / reactivate).
//
//  * Creating a sign-in needs Supabase's secret key. It lives ONLY here: Supabase gives every Edge Function its own
//    secret key (SUPABASE_SERVICE_ROLE_KEY). The app and the website never see it.
//  * Every request carries the caller's own sign-in. The function asks Supabase who that is and then checks the
//    profiles table: only an ACTIVE ADMINISTRATOR gets anything done. Nobody can change themselves here.
//  * New people get a random temporary password, shown once to the admin, and must choose their own at first sign-in
//    (must_change_password), exactly like tools/seed_users.py "add". Nothing is ever emailed: the address
//    <login>@leaflineweb.com is only a login handle.
//  * Deactivating blocks the sign-in itself (Supabase ban) as well as all data (profiles.active = false). Every call,
//    lead, deal and note they made stays. Reactivating undoes both.
//  * Set up: SETUP_SUPABASE.md > "Account manager".
//
// The request handling is plain TypeScript with fetch passed in, so tests/fn/test_admin_users.mjs can run it in Node.

export const CORS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",          // no cookies: the sign-in travels in the Authorization header
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Max-Age": "86400",
};
const MAX_BODY_BYTES = 4000;

export type Deps = {
  env: (k: string) => string | undefined;
  fetch: typeof fetch;
  random: (n: number) => Uint8Array;
};

const json = (status: number, obj: unknown) =>
  new Response(JSON.stringify(obj), { status, headers: { ...CORS, "Content-Type": "application/json" } });

/** The login name for a display name: lower case letters, digits, dot, dash, underscore ("Mary Ann" -> "maryann"). */
export function loginFor(name: string): string {
  return String(name || "").normalize("NFKD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/[^a-z0-9._-]/g, "").slice(0, 30);
}

/** A temporary password people can read out loud: no 0/O/1/l/I. 12 characters, ~70 bits. */
export function tempPassword(random: (n: number) => Uint8Array): string {
  const abc = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ23456789";
  const bytes = random(24);
  let out = "";
  for (const b of bytes) { if (b < 54 * 4) out += abc[b % 54]; if (out.length === 12) break; }
  while (out.length < 12) out += abc[random(1)[0] % 54];   // (practically never: 24 bytes almost always give 12)
  return out.slice(0, 4) + "-" + out.slice(4, 8) + "-" + out.slice(8, 12);
}

/** The function's own secret key (Supabase sets it for every Edge Function). */
export function serviceKey(env: Deps["env"]): string {
  const legacy = env("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  try {   // newer projects: {"default": "sb_secret_..."}
    const keys = JSON.parse(env("SUPABASE_SECRET_KEYS") || "{}");
    const first = keys.default || Object.values(keys)[0];
    if (typeof first === "string" && first) return first;
  } catch { /* ignore */ }
  return env("LEAFLINE_SECRET_KEY") || "";
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  if (req.method !== "POST") return json(405, { ok: false, error: "Use POST." });
  const auth = req.headers.get("authorization") || "";
  if (!/^bearer\s+\S+/i.test(auth)) return json(401, { ok: false, code: "auth", error: "Sign in first." });

  const raw = await req.text();
  if (raw.length > MAX_BODY_BYTES) return json(413, { ok: false, error: "That request is too big." });
  let b: any;
  try { b = JSON.parse(raw || "{}"); } catch { return json(400, { ok: false, error: "That request wasn't readable." }); }
  if (!b || typeof b !== "object") return json(400, { ok: false, error: "That request wasn't readable." });

  const base = (deps.env("SUPABASE_URL") || "").replace(/\/+$/, "");
  const secret = serviceKey(deps.env);
  if (!base || !secret) return json(503, { ok: false, code: "no_key", error: "The account manager isn't set up yet." });
  const pub = req.headers.get("apikey") || deps.env("SUPABASE_ANON_KEY") || "";
  const S = { apikey: secret, Authorization: "Bearer " + secret, "Content-Type": "application/json" };
  const call = async (path: string, init: RequestInit = {}) => {
    const r = await deps.fetch(base + path, { ...init, headers: { ...S, ...(init.headers || {}) } });
    let body: any = null;
    try { body = await r.json(); } catch { /* empty */ }
    return { status: r.status, ok: r.ok, body };
  };

  // ---- who is asking? (their own sign-in) and are they an active administrator? (the database decides)
  let me: any;
  try {
    const r = await deps.fetch(base + "/auth/v1/user", { headers: { apikey: pub, Authorization: auth } });
    if (!r.ok) return json(401, { ok: false, code: "auth", error: "Your sign-in has expired. Sign in again." });
    me = await r.json();
  } catch {
    return json(502, { ok: false, error: "Couldn't reach the database. Try again." });
  }
  const myId = me && me.id;
  if (!myId) return json(401, { ok: false, code: "auth", error: "Sign in first." });
  let mine: any;
  try {
    mine = await call(`/rest/v1/profiles?id=eq.${encodeURIComponent(myId)}&select=id,role,active`);
  } catch {
    return json(502, { ok: false, error: "Couldn't reach the database. Try again." });
  }
  const prof = Array.isArray(mine.body) ? mine.body[0] : null;
  if (!prof || !prof.active || prof.role !== "admin") return json(403, { ok: false, code: "not_admin", error: "Only an administrator can manage accounts." });

  const domain = (deps.env("LEAFLINE_EMAIL_DOMAIN") || "leaflineweb.com").replace(/^@/, "");
  try {
    if (b.action === "create") {
      const display = String(b.display_name || "").replace(/\s+/g, " ").trim().slice(0, 60);
      if (display.length < 2) return json(400, { ok: false, error: "Type the person's name." });
      const login = loginFor(b.username || display);
      if (login.length < 2) return json(400, { ok: false, error: "The login name needs at least 2 letters or numbers." });
      const role = b.role === "admin" ? "admin" : "employee";
      const taken = await call(`/rest/v1/profiles?username=eq.${encodeURIComponent(login)}&select=id,active`);
      if (Array.isArray(taken.body) && taken.body.length) {
        return json(409, { ok: false, code: "taken", error: taken.body[0].active
          ? `The login "${login}" is already taken. Pick another login name.`
          : `"${login}" already exists but is deactivated. Switch them back on in the People list instead.` });
      }
      const password = tempPassword(deps.random);
      const u = await call("/auth/v1/admin/users", { method: "POST", body: JSON.stringify({
        email: `${login}@${domain}`, password, email_confirm: true, user_metadata: { username: login } }) });
      if (!u.ok || !u.body || !u.body.id) {
        const why = JSON.stringify(u.body || {}).toLowerCase();
        if (u.status === 422 || why.includes("already")) return json(409, { ok: false, code: "taken", error: `The login "${login}" is already taken. Pick another login name.` });
        return json(502, { ok: false, error: "Supabase didn't create the sign-in. Try again." });
      }
      const p = await call("/rest/v1/profiles", { method: "POST", headers: { Prefer: "return=representation" },
        body: JSON.stringify({ id: u.body.id, username: login, display_name: display, role, must_change_password: true }) });
      if (!p.ok) {   // never leave a sign-in without a profile behind
        await call(`/auth/v1/admin/users/${u.body.id}`, { method: "DELETE" }).catch(() => null);
        return json(502, { ok: false, error: "Supabase didn't save the profile, so nothing was created. Try again." });
      }
      return json(200, { ok: true, id: u.body.id, username: login, display_name: display, role, password });
    }

    if (b.action === "reset" || b.action === "set_active") {
      const id = String(b.id || "");
      if (!/^[0-9a-f-]{36}$/i.test(id)) return json(400, { ok: false, error: "Pick a person first." });
      if (id === myId) return json(400, { ok: false, error: "You can't change your own account here." });
      const who = await call(`/rest/v1/profiles?id=eq.${id}&select=id,username,display_name`);
      if (!Array.isArray(who.body) || !who.body.length) return json(404, { ok: false, error: "That person wasn't found." });
      if (b.action === "reset") {
        const password = tempPassword(deps.random);
        const r = await call(`/auth/v1/admin/users/${id}`, { method: "PUT", body: JSON.stringify({ password }) });
        if (!r.ok) return json(502, { ok: false, error: "Supabase didn't change the password. Try again." });
        await call(`/rest/v1/profiles?id=eq.${id}`, { method: "PATCH", headers: { Prefer: "return=minimal" }, body: JSON.stringify({ must_change_password: true }) });
        return json(200, { ok: true, username: who.body[0].username, display_name: who.body[0].display_name, password });
      }
      const active = !!b.active;
      const p = await call(`/rest/v1/profiles?id=eq.${id}`, { method: "PATCH", headers: { Prefer: "return=minimal" }, body: JSON.stringify({ active }) });
      if (!p.ok) return json(502, { ok: false, error: "Supabase didn't save that. Try again." });
      const r = await call(`/auth/v1/admin/users/${id}`, { method: "PUT", body: JSON.stringify({ ban_duration: active ? "none" : "876000h" }) });
      return json(200, { ok: true, active, signin_blocked: !active && r.ok });
    }
  } catch {
    return json(502, { ok: false, error: "Couldn't reach the database. Try again." });
  }
  return json(400, { ok: false, error: "Unknown action." });
}

// ---- Deno (Supabase) entry point. Skipped when the tests import this file in Node.
declare const Deno: any;
if (typeof Deno !== "undefined" && Deno.serve) {
  Deno.serve((req: Request) => handle(req, {
    env: (k) => Deno.env.get(k),
    fetch: (u, o) => fetch(u, o),
    random: (n) => crypto.getRandomValues(new Uint8Array(n)),
  }));
}
