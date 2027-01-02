"""In-memory stand-in for Supabase (auth + REST subset) to test the sync logic offline.
Mimics: password/refresh login, bearer tokens, eq/gte filters, order/limit/offset, on_conflict + ignore-duplicates,
version/updated_at bump on PATCH, unique phone + client_op_id (409/23505), FK on events.lead_id (409/23503),
admin-only delete for leads/deals. It does NOT test real Postgres RLS or the SQL file."""
import os, sys, tempfile
import json, re, socket, threading, time, uuid
from zoneinfo import ZoneInfo
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs


class Fake:
    def __init__(self):
        self.lock = threading.RLock(); self.users = {}; self.tokens = {}; self.refresh = {}
        self.t = {k: [] for k in ("profiles", "leads", "call_log", "deals", "events", "notes", "activity", "settings", "audit_log", "import_batches", "legacy_duplicates", "posts", "post_comments", "post_reactions", "user_settings", "expenses", "lead_requests", "meeting_checks", "deal_splits", "lead_stages", "app_status", "email_drafts", "clients", "client_deals", "client_events", "niches", "niche_comments")}
        self.mtg_cap = True; self.split_cap = True; self.p17_cap = True
        self.email_cap = True; self.email_fn = "ok"; self.email_reqs = []   # 18th update + the email-draft Edge Function ("ok" | "none" = not deployed | "nokey" | "busy")
        self.lead = dict(key="", cap=900, used=0); self.lead_cap = True; self.google_calls = 0
        self.files = {}; self.media_cap = True; self.posts_cap = True; self.credit_cap = True; self.paid_cap = True
        self.msg_url = None; self._msg_sig = None     # Messages: forwarded to tests/pg/server.mjs (real Postgres) when set
        self.admin_fn = "on"; self.banned = set(); self.admin_reqs = []   # 12.1 account manager stand-in
        self.down = False; self.done_cap = True; self.avatar_cap = True; self.pext_cap = True; self.drop_next_write = False; self.expire_tokens = False; self.n = 0; self.reqlog = []; self.paused = False; self.sig_cap = True
        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), self._handler())
        self.url = f"http://127.0.0.1:{self.httpd.server_address[1]}"
        # safety: a test that forgets its own setup must never open the real app folder or reach the real database
        os.environ["SUPABASE_URL"] = self.url
        if os.path.isdir(os.path.join(os.path.expanduser("~"), "LeaflineLeadFinder")):
            os.environ["LEAFLINE_DATA"] = tempfile.mkdtemp()
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

    def add_user(self, name, pw, role="employee"):
        uid = str(uuid.uuid4()); self.users[f"{name}@leaflineweb.com"] = dict(pw=pw, uid=uid)
        self.t["profiles"].append(dict(id=uid, username=name, display_name=name.title(), role=role, active=True,
                                       must_change_password=True, status_text="Offline", last_seen=None))
        return uid

    def now(self):
        self.n += 1
        return datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", f".{self.n % 1000000:06d}+00:00")

    def role(self, uid):
        if uid == "service": return "admin"
        p = next((p for p in self.t["profiles"] if p["id"] == uid), None)
        return p["role"] if p and p["active"] else None

    def _handler(self):
        F = self

        class H(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"
            def log_message(s, *a): pass

            def reply(s, code, obj=None, total=None):
                b = json.dumps(obj if obj is not None else []).encode()
                s.send_response(code); s.send_header("Content-Type", "application/json"); s.send_header("Content-Length", str(len(b)))
                s.send_header("Access-Control-Allow-Origin", "*"); s.send_header("Access-Control-Expose-Headers", "Content-Range")
                if total is not None: s.send_header("Content-Range", f"0-0/{total}")
                s.end_headers(); s.wfile.write(b)

            def hang_up(s):
                s.close_connection = True
                try: s.connection.shutdown(socket.SHUT_RDWR)
                except OSError: pass

            def go(s, method):
                if F.down: s.hang_up(); return
                u = urlparse(s.path); q = {k: v[0] for k, v in parse_qs(u.query).items()}
                n = int(s.headers.get("Content-Length") or 0); raw = s.rfile.read(n) if n else b""
                F.reqlog.append((time.time(), method, u.path, q.get("select", ""), "py" if "python" in (s.headers.get("User-Agent") or "").lower() else "web"))   # 12.0.1: tests count requests (data diet)
                if F.paused:                                                              # Supabase's answer when the free plan's limits are used up (after reading the request, like the real one)
                    return s.reply(402, {"message": "Service for this project is restricted due to the following violations: exceed_egress_quota."})
                if F.msg_url and s.msg(method, u, q, raw): return
                if u.path.startswith("/storage/v1/object/"): return s.storage(method, u.path, raw)
                body = json.loads(raw) if raw else None
                with F.lock:
                    if u.path == "/auth/v1/token": return s.auth(q, body)
                    if u.path == "/auth/v1/logout": return s.reply(204)
                    bearer = (s.headers.get("Authorization") or "")[7:]
                    uid = "service" if bearer == "sb_secret_test" else F.tokens.get(bearer)
                    if not uid or F.expire_tokens: return s.reply(401, {"message": "JWT expired"})
                    if u.path == "/functions/v1/email-draft" and method == "POST": return s.email_draft(body, uid)
                    if u.path == "/functions/v1/admin-users" and method == "POST": return s.admin_users(body or {}, uid)
                    if u.path == "/auth/v1/user":
                        for v in F.users.values():
                            if v["uid"] == uid: v["pw"] = body["password"]
                        return s.reply(200, {"id": uid})
                    r = s.rest(method, u.path.split("/rest/v1/")[1], q, body, uid)
                    if F.drop_next_write and method in ("POST", "PATCH"):
                        F.drop_next_write = False; s.hang_up(); return
                    return r

            def msg(s, method, u, q, raw):
                """Messages: msg_* functions and the private 'message-files' bucket go to the real-Postgres test server."""
                import urllib.request, urllib.error
                p = u.path; fwd = None; send_uid = True
                if p.startswith(("/rest/v1/rpc/msg_", "/rest/v1/rpc/inv_", "/rest/v1/rpc/team_", "/rest/v1/rpc/rem_")) and p != "/rest/v1/rpc/team_health" and method == "POST": fwd = ("POST", "/rpc/" + p.rsplit("/", 1)[1], raw)
                elif getattr(F, "fin_cap", False) and p.startswith(("/rest/v1/rpc/fin_", "/rest/v1/rpc/cli_")) and method == "POST": fwd = ("POST", "/rpc/" + p.rsplit("/", 1)[1], raw)   # 13.0: the real migration 22. team_health (migration 17) is mirrored here
                elif p.startswith("/storage/v1/object/upload/sign/message-files/"):
                    key = p.split("/message-files/", 1)[1]
                    if method == "POST": fwd = ("POST", "/storage/upload-sign", json.dumps({"path": key}).encode())
                    elif method == "PUT": fwd = ("PUT", "/storage/upload?token=" + q.get("token", ""), raw); send_uid = False
                elif p == "/storage/v1/object/sign/message-files" and method == "POST":
                    b = json.loads(raw or b"{}"); fwd = ("POST", "/storage/sign", json.dumps({"paths": b.get("paths", []), "expiresIn": b.get("expiresIn", 60)}).encode())
                elif p.startswith("/storage/v1/object/sign/message-files/") and method == "GET": fwd = ("GET", "/storage/get?token=" + q.get("token", ""), b""); send_uid = False
                elif p == "/storage/v1/object/message-files" and method == "DELETE": fwd = ("POST", "/storage/remove", raw)
                if not fwd: return False
                h = {"Content-Type": s.headers.get("Content-Type") or "application/json"}
                with F.lock:
                    if send_uid:
                        uid = F.tokens.get((s.headers.get("Authorization") or "")[7:])
                        if not uid or F.expire_tokens: s.reply(401, {"message": "JWT expired"}); return True
                        h["X-Uid"] = uid
                    sig = json.dumps([[(x["id"], x["username"], x["display_name"], x["role"], x["active"]) for x in F.t["profiles"]], F.tokens], sort_keys=True)
                    if sig != F._msg_sig:
                        body = json.dumps({"profiles": [{k: x[k] for k in ("id", "username", "display_name", "role", "active")} for x in F.t["profiles"]], "tokens": F.tokens}).encode()
                        urllib.request.urlopen(urllib.request.Request(F.msg_url + "/sync", data=body, method="POST", headers={"Content-Type": "application/json"}), timeout=30).read()
                        F._msg_sig = sig
                req = urllib.request.Request(F.msg_url + fwd[1], data=fwd[2] if fwd[0] != "GET" else None, method=fwd[0], headers=h)
                try:
                    r = urllib.request.urlopen(req, timeout=60); code, out, ct = r.status, r.read(), r.headers.get("Content-Type")
                except urllib.error.HTTPError as e:
                    code, out, ct = e.code, e.read(), e.headers.get("Content-Type")
                s.send_response(code); s.send_header("Content-Type", ct or "application/json"); s.send_header("Content-Length", str(len(out)))
                s.send_header("Access-Control-Allow-Origin", "*"); s.end_headers(); s.wfile.write(out)
                return True

            def storage(s, method, path, raw):
                if method == "GET" and path.startswith("/storage/v1/object/public/"):
                    f = F.files.get(path.split("/object/public/", 1)[1])
                    if not f: return s.reply(404, {"message": "not found"})
                    s.send_response(200); s.send_header("Content-Type", f[1]); s.send_header("Content-Length", str(len(f[0]))); s.send_header("Access-Control-Allow-Origin", "*"); s.end_headers(); s.wfile.write(f[0]); return
                bearer = (s.headers.get("Authorization") or "")[7:]; uid = F.tokens.get(bearer)
                if not uid: return s.reply(401, {"message": "JWT expired"})
                key = path.split("/storage/v1/object/", 1)[1]
                if not F.media_cap: return s.reply(400, {"message": "Bucket not found"})
                if key.split("/")[1] != uid: return s.reply(403, {"message": "new row violates row-level security policy"})
                if method == "POST":
                    if getattr(F, "cut_over", 0) and len(raw) > F.cut_over: return s.hang_up()     # like Supabase cutting off a file over its limit
                    if len(raw) > 8388608: return s.reply(413, {"message": "too large"})
                    F.files[key] = (raw, s.headers.get("Content-Type")); return s.reply(200, {"Key": key})
                if method == "DELETE": F.files.pop(key, None); return s.reply(200, [])
                return s.reply(405, {})

            def auth(s, q, body):
                if q["grant_type"] == "password":
                    u = F.users.get(body["email"])
                    if not u or u["pw"] != body["password"]: return s.reply(400, {"error": "invalid_credentials"})
                    uid = u["uid"]
                    if uid in F.banned: return s.reply(400, {"error": "user_banned", "error_description": "User is banned"})
                else:
                    uid = F.refresh.get(body["refresh_token"])
                    if not uid: return s.reply(400, {"error": "invalid_grant"})
                F.n += 1; at, rt = f"at-{uid}-{F.n}", f"rt-{uid}-{F.n}"; F.tokens[at] = uid; F.refresh[rt] = uid
                F.expire_tokens = False
                s.reply(200, {"access_token": at, "refresh_token": rt, "expires_in": 3600, "user": {"id": uid}})

            def admin_users(s, b, uid):
                """Stand-in for supabase/functions/admin-users (its real request handling is tested in tests/fn/test_admin_users.mjs)."""
                if F.admin_fn == "none": return s.reply(404, {"code": "NOT_FOUND", "message": "Requested function was not found"})
                F.admin_reqs.append(dict(uid=uid, body=b))
                me = next((p for p in F.t["profiles"] if p["id"] == uid), None)
                if not me or not me["active"] or me["role"] != "admin": return s.reply(403, {"ok": False, "code": "not_admin", "error": "Only an administrator can manage accounts."})
                import re as _re, secrets as _sec
                pw = "-".join(_sec.token_hex(2) for _ in range(3))
                if b.get("action") == "create":
                    name = " ".join(str(b.get("display_name") or "").split())[:60]
                    login = _re.sub(r"[^a-z0-9._-]", "", str(b.get("username") or name).lower())[:30]
                    if len(name) < 2 or len(login) < 2: return s.reply(400, {"ok": False, "error": "Type the person's name."})
                    hit = next((p for p in F.t["profiles"] if p["username"] == login), None)
                    if hit: return s.reply(409, {"ok": False, "code": "taken", "error": f'The login "{login}" is already taken. Pick another login name.' if hit["active"] else f'"{login}" already exists but is deactivated. Switch them back on in the People list instead.'})
                    nid = F.add_user(login, pw, "admin" if b.get("role") == "admin" else "employee")
                    prof = next(p for p in F.t["profiles"] if p["id"] == nid); prof["display_name"] = name
                    return s.reply(200, {"ok": True, "id": nid, "username": login, "display_name": name, "role": prof["role"], "password": pw})
                tid = str(b.get("id") or ""); who = next((p for p in F.t["profiles"] if p["id"] == tid), None)
                if tid == uid: return s.reply(400, {"ok": False, "error": "You can't change your own account here."})
                if not who: return s.reply(404, {"ok": False, "error": "That person wasn't found."})
                if b.get("action") == "reset":
                    for v in F.users.values():
                        if v["uid"] == tid: v["pw"] = pw
                    who["must_change_password"] = True
                    return s.reply(200, {"ok": True, "username": who["username"], "display_name": who["display_name"], "password": pw})
                if b.get("action") == "set_active":
                    who["active"] = bool(b.get("active"))
                    (F.banned.discard if who["active"] else F.banned.add)(tid)
                    if not who["active"]: F.tokens = {k: v for k, v in F.tokens.items() if v != tid}
                    return s.reply(200, {"ok": True, "active": who["active"], "signin_blocked": not who["active"]})
                return s.reply(400, {"ok": False, "error": "Unknown action."})

            def email_draft(s, body, uid):
                """Stand-in for supabase/functions/email-draft (its real request handling is tested in tests/fn/test_email_draft.mjs)."""
                if F.email_fn == "none": return s.reply(404, {"code": "NOT_FOUND", "message": "Requested function was not found"})
                F.email_reqs.append(dict(uid=uid, body=body))
                if F.email_fn == "nokey": return s.reply(503, {"ok": False, "code": "no_key", "error": "The email writer isn't set up yet: the AI key is missing in Supabase."})
                if not F.email_cap: return s.reply(503, {"ok": False, "code": "no_db", "error": "The email writer needs the 18th database update (RUN_IN_SUPABASE.sql)."})
                q = s.quota(uid, (body or {}).get("lead", {}).get("id", ""))
                if not q["ok"]: return s.reply(429 if q.get("limit_reached") else 403, {"ok": False, "code": "limit" if q.get("limit_reached") else "auth", "error": q["error"]})
                if F.email_fn == "busy": return s.reply(503, {"ok": False, "code": "busy", "error": "The AI is busy right now. Try again in a minute."})
                l = body["lead"]; first = (l.get("owner") or "").split(" ")[0] if l.get("owner") not in (None, "", "N/A") else ""
                return s.reply(200, {"ok": True, "subject": "A new website for " + l.get("name", ""), "used": q["used"], "limit": q["limit"],
                                     "body": ("Hi " + first + "," if first else "Hi " + l.get("name", "") + " team,") + "\n\nAI email about: " + (body.get("prompt") or "(no request)") + " [" + (body.get("tone") or "") + "/" + (body.get("kind") or "") + "]\n\nBest,"})

            def quota(s, uid, lead):
                """Mirrors email_quota_take() (18th update); the real rules are tested in tests/pg/test_email_sql.mjs."""
                p = next((p for p in F.t["profiles"] if p["id"] == uid), None)
                if not p or not p["active"]: return dict(ok=False, error="Sign in first.")
                now = datetime.now(timezone.utc); E = F.t["email_drafts"]
                n = sum(1 for r in E if r["user_id"] == uid and (now - datetime.fromisoformat(r["created_at"].replace("Z", "+00:00"))).total_seconds() < 86400)
                if n >= 150: return dict(ok=False, limit_reached=True, used=n, limit=150, error="You've written 150 emails in the last 24 hours, the most allowed. Try again later.")
                E.append(dict(id=len(E) + 1, user_id=uid, lead_id=str(lead or "")[:80], created_at=F.now()))
                return dict(ok=True, used=n + 1, limit=150)

            def rest(s, method, tbl, q, body, uid):
                if tbl == "rpc/email_quota_take":
                    if not F.email_cap: return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public.email_quota_take"})
                    return s.reply(200, s.quota(uid, (body or {}).get("p_lead", "")))
                if tbl in ("rpc/lead_stage_list", "rpc/lead_stage_set", "rpc/lead_guard", "rpc/me_status_report", "rpc/team_health"):   # mirrors migration 17; real rules in tests/pg/test_pipeline_health_sql.mjs
                    if not F.p17_cap: return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + tbl[4:]})
                    prof = {p["id"]: p for p in F.t["profiles"]}
                    if not uid or not prof.get(uid, {}).get("active"): return s.reply(400, {"code": "P0001", "message": "Sign in first"})
                    LS = F.t["lead_stages"]
                    if tbl == "rpc/lead_stage_list": return s.reply(200, [dict(r) for r in LS])
                    if tbl == "rpc/lead_stage_set":
                        lead = next((l for l in F.t["leads"] if l["id"] == body.get("p_lead")), None); st = body.get("p_stage") or ""
                        if not lead: return s.reply(400, {"code": "P0001", "message": "That business was not found"})
                        LS[:] = [r for r in LS if r["lead_id"] != lead["id"]]
                        if not st: return s.reply(200, dict(ok=True, lead_id=lead["id"], stage=None))
                        lbl = dict(called="Called", interested="Interested", meeting="Meeting", proposal="Proposal sent", won="Won", lost="Lost").get(st)
                        if not lbl: return s.reply(400, {"code": "P0001", "message": "That stage is not valid"})
                        LS.append(dict(lead_id=lead["id"], stage=st, updated_by=uid, updated_at=F.now()))
                        F.t["activity"].append(dict(id=len(F.t["activity"]) + 1, employee_id=uid, kind="pipeline", summary=prof[uid]["display_name"] + " moved " + lead["name"] + " to " + lbl, ref_table="leads", ref_id=lead["id"], created_at=F.now()))
                        return s.reply(200, dict(ok=True, lead_id=lead["id"], stage=st))
                    if tbl == "rpc/lead_guard":
                        now = datetime.now(timezone.utc); out = []
                        dig = lambda x: re.sub(r"\D", "", x or "")[-10:]
                        for it in (body.get("p_leads") if isinstance(body.get("p_leads"), list) else [])[:300]:
                            lid, k = it.get("id"), dig(it.get("key"))
                            hits = [c for c in F.t["call_log"] if c.get("lead_id") == lid or (len(k) >= 7 and dig(c.get("phone")) == k)]
                            at = lambda c: datetime.fromisoformat(c["started_at"].replace("Z", "+00:00"))
                            rec = sorted([c for c in hits if c.get("employee_id") != uid and (now - at(c)).days < 14], key=at, reverse=True)
                            dnc = sorted([(at(c), c.get("employee_id")) for c in hits if c["outcome"] == "not_interested"], reverse=True)
                            lead = next((l for l in F.t["leads"] if l["id"] == lid), None)
                            if lead and lead.get("status") == "red": dnc.insert(0, (datetime.fromisoformat((lead.get("called_at") or F.now()).replace("Z", "+00:00")), lead.get("called_by")))
                            if not rec and not dnc: continue
                            r = dict(id=lid, last_at=None, last_outcome=None, last_by=None, last_name=None, dnc_at=None, dnc_by=None, dnc_name=None)
                            if rec: r.update(last_at=rec[0]["started_at"], last_outcome=rec[0]["outcome"], last_by=rec[0].get("employee_id"), last_name=prof.get(rec[0].get("employee_id"), {}).get("display_name"))
                            if dnc: r.update(dnc_at=dnc[0][0].isoformat(), dnc_by=dnc[0][1], dnc_name=prof.get(dnc[0][1], {}).get("display_name"))
                            out.append(r)
                        return s.reply(200, out)
                    if tbl == "rpc/me_status_report":
                        b = body.get("p") if isinstance(body.get("p"), dict) else {}
                        F.t["app_status"][:] = [r for r in F.t["app_status"] if r["user_id"] != uid]
                        F.t["app_status"].append(dict(user_id=uid, version=str(b.get("version", ""))[:40], platform=str(b.get("platform", ""))[:40], sync_state=str(b.get("sync_state", ""))[:40],
                                                      pending=int(b.get("pending") or 0), last_error=str(b.get("last_error", ""))[:300], updated_at=F.now()))
                        return s.reply(200, {"ok": True})
                    if tbl == "rpc/team_health":
                        if F.role(uid) != "admin": return s.reply(400, {"code": "P0001", "message": "Administrators only"})
                        st = {r["user_id"]: r for r in F.t["app_status"]}
                        ups = {str(n): True for n in range(2, 22)}
                        ups.update({"7": F.paid_cap, "13": F.mtg_cap, "16": F.split_cap, "18": F.email_cap, "19": getattr(F, "clients_cap", True), "20": F.sig_cap, "21": getattr(F, "niches_cap", True)})
                        people = [dict(id=p["id"], name=p["display_name"], username=p["username"], role=p["role"], active=p["active"], last_seen=p.get("last_seen"),
                                       version=st.get(p["id"], {}).get("version"), platform=st.get(p["id"], {}).get("platform"), sync_state=st.get(p["id"], {}).get("sync_state"),
                                       pending=st.get(p["id"], {}).get("pending"), last_error=st.get(p["id"], {}).get("last_error"), reported_at=st.get(p["id"], {}).get("updated_at")) for p in F.t["profiles"]]
                        return s.reply(200, dict(updates=ups, checked_at=F.now(), people=people))
                if tbl.startswith("rpc/msg_"):           # Messages (migration 8) not run here: answer like Supabase does
                    return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + tbl[4:]})
                if tbl.startswith(("rpc/inv_", "rpc/team_", "rpc/rem_")):   # invoices + team cards (migration 14) run on real Postgres when msg_url is set; otherwise "not installed"
                    return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + tbl[4:]})
                if tbl.startswith("rpc/cli_"):           # mirrors migration 19 (clients); the real rules are tested in tests/pg/test_clients_sql.mjs
                    if not getattr(F, "clients_cap", True): return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + tbl[4:]})
                    if not F.role(uid): return s.reply(400, {"code": "P0001", "message": "Sign in first"})
                    err = lambda m: s.reply(400, {"code": "P0001", "message": m})
                    prof = {p["id"]: p for p in F.t["profiles"]}; C, CD, CE = F.t["clients"], F.t["client_deals"], F.t["client_events"]
                    def log(cid, kind, b): CE.append(dict(id=str(uuid.uuid4()), client_id=cid, kind=kind, body=b, created_by=uid, created_at=F.now()))
                    def cj(c):
                        ev = [e for e in CE if e["client_id"] == c["id"]]
                        return dict(c, deal_ids=[x["deal_id"] for x in CD if x["client_id"] == c["id"]], events=len(ev), last_event_at=max((e["created_at"] for e in ev), default=None),
                                    created_name=prof.get(c.get("created_by"), {}).get("display_name"))
                    find = lambda i: next((c for c in C if c["id"] == i), None)
                    fn = tbl[4:]
                    if fn == "cli_list": return s.reply(200, dict(admin=F.role(uid) == "admin", clients=[cj(c) for c in sorted(C, key=lambda c: (c["archived_at"] is not None, c["name"].lower()))]))
                    if fn == "cli_get":
                        c = find(body.get("p_id"))
                        if not c: return err("That client was not found")
                        tl = sorted((dict(e, created_name=prof.get(e["created_by"], {}).get("display_name")) for e in CE if e["client_id"] == c["id"]), key=lambda e: e["created_at"], reverse=True)
                        return s.reply(200, dict(cj(c), timeline=tl))
                    if fn == "cli_save":
                        b = body.get("p") or {}; nm = (b.get("name") or "").strip(); em = (b.get("email") or "").strip()
                        if not nm: return err("Type the client's name")
                        if em and not re.match(r"^[^\s@]+@[^\s@]+\.[^\s@]{2,}$", em): return err("That email doesn't look right")
                        st = b.get("status") or "active"; pr = b.get("priority") or "normal"
                        if st not in ("active", "pending", "inactive", "completed"): return err("Pick a status")
                        team, seen = [], set()
                        for t in b.get("team") or []:
                            if t.get("id") not in prof: return err("Pick teammates from the list")
                            if t["id"] in seen: continue
                            seen.add(t["id"]); team.append(dict(id=t["id"], role=(t.get("role") or "").strip()[:80]))
                        tags = sorted({(x or "").strip()[:30] for x in (b.get("tags") or []) if (x or "").strip()})
                        vals = dict(name=nm, company=(b.get("company") or "").strip(), contact=(b.get("contact") or "").strip(), phone=(b.get("phone") or "").strip(), email=em,
                                    address=(b.get("address") or "").strip(), website=(b.get("website") or "").strip(), status=st, priority=pr, tags=tags, team=team,
                                    notes=b.get("notes") or "", start_date=b.get("start_date") or None, next_date=b.get("next_date") or None,
                                    next_label=(b.get("next_label") or "").strip(), lead_id=b.get("lead_id") if any(l["id"] == b.get("lead_id") for l in F.t["leads"]) else None,
                                    updated_by=uid, updated_at=F.now())
                        if not b.get("id"):
                            c = dict(vals, id=str(uuid.uuid4()), start_date=vals["start_date"] or F.now()[:10], archived_at=None, created_by=uid, created_at=F.now()); C.append(c); log(c["id"], "change", "Client added")
                        else:
                            c = find(b["id"])
                            if not c: return err("That client was not found")
                            if c["status"] != st: log(c["id"], "change", f"Status: {c['status']} → {st}")
                            if c["priority"] != pr: log(c["id"], "change", f"Priority: {c['priority']} → {pr}")
                            c.update(vals)
                        return s.reply(200, cj(c))
                    if fn == "cli_archive":
                        c = find(body.get("p_id"))
                        if not c: return err("That client was not found")
                        on = body.get("p_on", True) is not False; c["archived_at"] = (c["archived_at"] or F.now()) if on else None; log(c["id"], "change", "Archived" if on else "Reactivated")
                        return s.reply(200, cj(c))
                    if fn == "cli_delete":
                        if F.role(uid) != "admin": return err("Only an admin can delete a client. You can archive it instead.")
                        c = find(body.get("p_id"))
                        if not c: return err("That client was already removed")
                        C.remove(c); CD[:] = [x for x in CD if x["client_id"] != c["id"]]; CE[:] = [x for x in CE if x["client_id"] != c["id"]]
                        return s.reply(200, {"ok": True})
                    if fn == "cli_link":
                        c = find(body.get("p_client")); d = next((r for r in F.t["deals"] if r["id"] == body.get("p_deal")), None)
                        if not c: return err("That client was not found")
                        if not d: return err("That deal was not found. If you just added it, wait for it to sync and try again.")
                        cur = next((x for x in CD if x["deal_id"] == d["id"]), None)
                        if body.get("p_on", True) is not False:
                            if not cur or cur["client_id"] != c["id"]:
                                if cur: log(cur["client_id"], "change", f"Service moved to {c['name']}: {d['client']}"); CD.remove(cur)
                                CD.append(dict(deal_id=d["id"], client_id=c["id"], linked_by=uid, linked_at=F.now())); log(c["id"], "change", "Service added: " + d["client"])
                        elif cur and cur["client_id"] == c["id"]:
                            CD.remove(cur); log(c["id"], "change", "Service removed: " + d["client"])
                        return s.reply(200, cj(c))
                    if fn == "cli_note":
                        if body.get("p_kind") not in ("note", "call", "meeting", "update"): return err("Pick what kind of entry this is")
                        if not (body.get("p_body") or "").strip(): return err("Write something first")
                        if not find(body.get("p_client")): return err("That client was not found")
                        log(body["p_client"], body["p_kind"], body["p_body"].strip()); return s.reply(200, CE[-1])
                    if fn == "cli_note_delete":
                        e = next((x for x in CE if x["id"] == body.get("p_id") and x["kind"] != "change" and (x["created_by"] == uid or F.role(uid) == "admin")), None)
                        if not e: return err("You can only remove your own notes")
                        CE.remove(e); return s.reply(200, {"ok": True})
                    return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + fn})
                if tbl.startswith("rpc/niche_"):         # mirrors migration 21 (niche ideas); the real rules are tested in tests/pg/test_niches_sql.mjs
                    if not getattr(F, "niches_cap", True): return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + tbl[4:]})
                    if not F.role(uid): return s.reply(400, {"code": "P0001", "message": "Sign in first"})
                    err = lambda m: s.reply(400, {"code": "P0001", "message": m})
                    prof = {p["id"]: p for p in F.t["profiles"]}; NS, NC = F.t["niches"], F.t["niche_comments"]
                    nm_of = lambda i: prof.get(i, {}).get("display_name")
                    def nj(n):
                        cs = sorted((c for c in NC if c["niche_id"] == n["id"]), key=lambda c: c["created_at"])
                        return dict(n, created_name=nm_of(n.get("created_by")), updated_name=nm_of(n.get("updated_by")),
                                    comments=[dict(id=c["id"], body=c["body"], created_by=c["created_by"], created_at=c["created_at"], created_name=nm_of(c["created_by"])) for c in cs])
                    find = lambda i: next((n for n in NS if n["id"] == i), None)
                    fn = tbl[4:]
                    if fn == "niche_list": return s.reply(200, dict(admin=F.role(uid) == "admin", me=uid, niches=[nj(n) for n in sorted(NS, key=lambda n: n["updated_at"], reverse=True)]))
                    if fn == "niche_save":
                        b = body.get("p") or {}; nm = (b.get("name") or "").strip(); st = b.get("status") or "idea"
                        if not nm: return err("Type the niche's name")
                        if len(nm) > 80: return err("Keep the name under 80 characters")
                        if st not in ("idea", "researching", "testing", "active", "dropped"): return err("Pick a status")
                        if len(b.get("plan") or "") > 8000 or len(b.get("details") or "") > 8000: return err("Keep the plan under 8000 characters")
                        tags = sorted({(x or "").strip()[:30] for x in (b.get("tags") or []) if (x or "").strip()})
                        if len(tags) > 12: return err("Up to 12 tags")
                        vals = dict(name=nm, status=st, pitch=(b.get("pitch") or "").strip(), plan=b.get("plan") or "", details=b.get("details") or "",
                                    search_terms=(b.get("search_terms") or "").strip(), tags=tags, updated_by=uid)
                        if not b.get("id"):
                            n = dict(vals, id=str(uuid.uuid4()), created_by=uid, created_at=F.now(), updated_at=F.now()); NS.append(n)
                        else:
                            n = find(b["id"])
                            if not n: return err("That idea was deleted by someone else")
                            if b.get("updated_at") and b["updated_at"] != n["updated_at"]:
                                return err("Someone else changed this idea while you were editing. Copy your text, close this and open the idea again.")
                            nu = F.now()
                            if nu <= n["updated_at"]: time.sleep(0.002); nu = F.now()
                            n.update(vals, updated_at=nu)
                        return s.reply(200, nj(n))
                    if fn == "niche_delete":
                        n = find(body.get("p_id"))
                        if not n: return err("That idea was already removed")
                        if n["created_by"] != uid and F.role(uid) != "admin": return err("Only the person who added this idea or an admin can delete it")
                        NS.remove(n); NC[:] = [c for c in NC if c["niche_id"] != n["id"]]; return s.reply(200, {"ok": True})
                    if fn == "niche_comment":
                        t = (body.get("p_body") or "").strip()
                        if not t: return err("Write something first")
                        if len(t) > 2000: return err("Keep comments under 2000 characters")
                        n = find(body.get("p_niche"))
                        if not n: return err("That idea was deleted by someone else")
                        NC.append(dict(id=str(uuid.uuid4()), niche_id=n["id"], body=t, created_by=uid, created_at=F.now())); return s.reply(200, nj(n))
                    if fn == "niche_comment_delete":
                        c = next((x for x in NC if x["id"] == body.get("p_id") and (x["created_by"] == uid or F.role(uid) == "admin")), None)
                        if not c: return err("You can only remove your own comments")
                        NC.remove(c); return s.reply(200, nj(find(c["niche_id"])))
                    return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + fn})
                if tbl.startswith("rpc/fin_"): return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + tbl[4:]})   # before migration 22
                if tbl.startswith("rpc/exp_"):           # mirrors migration 11 (company costs); the real rules are tested in tests/pg
                    if not getattr(F, "costs_cap", True): return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + tbl[4:]})
                    prof = {p["id"]: p for p in F.t["profiles"]}
                    if tbl == "rpc/exp_list":
                        return s.reply(200, [dict(e, charged_name=prof.get(e["charged_to"], {}).get("display_name"), created_name=prof.get(e["created_by"], {}).get("display_name"))
                                             for e in sorted(F.t["expenses"], key=lambda e: (e["spent_on"], e["created_at"]), reverse=True)])
                    if F.role(uid) != "admin": return s.reply(400, {"code": "P0001", "message": "Only an administrator can change company costs"})
                    if tbl == "rpc/exp_add":
                        to = body.get("p_to") or uid
                        if not body.get("p_label") or not (float(body.get("p_amount") or 0) > 0) or to not in prof: return s.reply(400, {"code": "P0001", "message": "Bad cost"})
                        e = dict(id=str(uuid.uuid4()), label=body["p_label"].strip(), amount=round(float(body["p_amount"]), 2), spent_on=body.get("p_on") or F.now()[:10],
                                 charged_to=to, created_by=uid, created_at=F.now()); F.t["expenses"].append(e)
                        return s.reply(200, {"id": e["id"]})
                    if tbl == "rpc/exp_delete":
                        n = len(F.t["expenses"]); F.t["expenses"][:] = [e for e in F.t["expenses"] if e["id"] != body.get("p_id")]
                        return s.reply(200, {"ok": True}) if len(F.t["expenses"]) < n else s.reply(400, {"code": "P0001", "message": "That cost was already removed"})
                if tbl.startswith("rpc/lead_"):          # mirrors migration 12 (phone search); the real rules are tested in tests/pg
                    if not F.lead_cap: return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + tbl[4:]})
                    if not F.role(uid): return s.reply(400, {"code": "P0001", "message": "Sign in first"})
                    fn, L, R = tbl[4:], F.lead, F.t["lead_requests"]
                    cfg = lambda: dict(key=L["key"], cap=L["cap"], used=L["used"], month=F.now()[:8] + "01", admin=F.role(uid) == "admin")
                    if fn == "lead_cfg": return s.reply(200, cfg())
                    if fn == "lead_cfg_set":
                        if F.role(uid) != "admin": return s.reply(400, {"code": "P0001", "message": "Only an administrator can change phone search settings"})
                        k = body.get("p_key")
                        if k is not None and k.strip() and not re.match(r"^[A-Za-z0-9_-]{20,100}$", k.strip()): return s.reply(400, {"code": "P0001", "message": "That does not look like a Google API key"})
                        if k is not None: L["key"] = k.strip()
                        L["cap"] = int(body.get("p_cap") or 0); return s.reply(200, cfg())
                    if fn == "lead_quota_take":
                        if L["used"] + 1 > L["cap"]: return s.reply(400, {"code": "P0001", "message": f"This month's limit of {L['cap']} Google searches is used up"})
                        L["used"] += 1; return s.reply(200, dict(used=L["used"], cap=L["cap"]))
                    if fn == "lead_add_found":
                        added = moved = skipped = 0; ids = []
                        for r in body.get("p_rows") or []:
                            pk = re.sub(r"\D", "", r.get("phone", ""))[-10:]
                            ex = next((x for x in F.t["leads"] if x["id"] == r["id"]), None) or next((x for x in F.t["leads"] if pk and x.get("phone_key") == pk), None)
                            if len(pk) < 7: skipped += 1; continue
                            if ex:
                                if ex["status"] != "none" or ex["id"] in ids: skipped += 1; continue
                                ex.update(search=body["p_search"], btype=body["p_btype"], version=ex.get("version", 0) + 1, updated_at=F.now()); moved += 1; ids.append(ex["id"]); continue
                            F.t["leads"].append(dict(id=r["id"], name=r["name"], phone=r["phone"], phone_key=pk, owner_name="N/A", email="N/A", rating=r.get("rating") or "N/A",
                                reviews=r.get("reviews") or "N/A", website=r.get("website") or "N/A", address=r.get("address") or "N/A", search=body["p_search"], btype=body["p_btype"],
                                hours=r.get("hours") or "", status="none", notes="", enriched=False, added_at=F.now(), called_at=None, meeting_at=None, added_by=uid, called_by=None,
                                source="google_places", version=1, updated_at=F.now(), created_at=F.now()))
                            added += 1; ids.append(r["id"])
                        return s.reply(200, dict(added=added, moved=moved, skipped=skipped, rows=[dict(x) for x in F.t["leads"] if x["id"] in ids]))
                    if fn == "lead_req_add":
                        if not (body.get("p_btype") or "").strip(): return s.reply(400, {"code": "P0001", "message": "Enter a business type"})
                        r = dict(id=str(uuid.uuid4()), owner_id=uid, country=body.get("p_country") or "", state=body.get("p_state") or "", city=body.get("p_city") or "",
                                 btype=body["p_btype"].strip(), q="", status="pending", found=0, skipped=0, message="", created_at=F.now(), claimed_at=None, age_s=0)
                        R.append(r); return s.reply(200, dict(r))
                    mine = [r for r in R if r["owner_id"] == uid]
                    if fn == "lead_req_claim":
                        r = next((r for r in mine if r["status"] == "pending"), None)
                        if not r: return s.reply(200, None)
                        r.update(status="running", claimed_at=F.now(), message="Your PC is starting the search..."); return s.reply(200, dict(r))
                    r = next((r for r in mine if r["id"] == body.get("p_id")), None)
                    if not r: return s.reply(400, {"code": "P0001", "message": "That search was not found"})
                    if fn == "lead_req_get": return s.reply(200, dict(r))
                    if fn == "lead_req_cancel":
                        okc = r["status"] in ("pending", "running")
                        if okc: r.update(status="cancelled", message="Stopped from your phone.")
                        return s.reply(200, dict(ok=okc))
                    if fn == "lead_req_update":
                        if r["status"] != "running": return s.reply(200, dict(ok=False, cancelled=r["status"] == "cancelled", status=r["status"]))
                        r.update(status=body["p_status"], found=body.get("p_found") or 0, skipped=body.get("p_skipped") or 0, message=body.get("p_text") or "", q=body.get("p_q") or r["q"])
                        return s.reply(200, dict(ok=True, cancelled=False, status=r["status"]))
                    return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + fn})
                if tbl == "deal_splits" and not F.split_cap: return s.reply(404, {"code": "PGRST205", "message": "Could not find the table 'public.deal_splits' in the schema cache"})
                if tbl.startswith("rpc/deal_"):          # mirrors migration 16 (profit splits); the real rules are tested in tests/pg/test_splits_sql.mjs
                    if not F.split_cap or tbl != "rpc/deal_split_set": return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + tbl[4:]})
                    prof = {p["id"]: p for p in F.t["profiles"]}
                    if not uid or not prof.get(uid, {}).get("active"): return s.reply(400, {"code": "P0001", "message": "Sign in first"})
                    d = next((r for r in F.t["deals"] if r["id"] == body.get("p_deal")), None)
                    if not d: return s.reply(400, {"code": "P0001", "message": "That deal was not found"})
                    if not (F.role(uid) == "admin" or d.get("owner_id") == uid): return s.reply(400, {"code": "P0001", "message": "Only an admin or the person this deal is credited to can split it"})
                    key = body.get("p_key") or ""; sh = body.get("p_shares")
                    if not re.match(r"^(\d{4}-\d{2}-\d{2}:(upfront|monthly))?$", key): return s.reply(400, {"code": "P0001", "message": "That payment is not valid"})
                    if not isinstance(sh, list) or not 1 <= len(sh) <= 8: return s.reply(400, {"code": "P0001", "message": "Split it between 1 and 8 people"})
                    ids = [x.get("id") for x in sh]; pcts = [x.get("pct") for x in sh]
                    if len(set(ids)) != len(ids): return s.reply(400, {"code": "P0001", "message": "Each teammate can only be in the split once"})
                    if any(not prof.get(i, {}).get("active") for i in ids): return s.reply(400, {"code": "P0001", "message": "Pick active teammates only"})
                    if any(not isinstance(p, (int, float)) or p <= 0 or p > 100 or round(p, 2) != p for p in pcts): return s.reply(400, {"code": "P0001", "message": "Each percent must be more than 0 and at most 100 (up to 2 decimals)"})
                    if round(sum(pcts), 2) != 100: return s.reply(400, {"code": "P0001", "message": "The percents must add up to 100 (they add up to %g)" % round(sum(pcts), 2)})
                    clean = [dict(id=i, pct=p) for i, p in zip(ids, pcts)]; S_ = F.t["deal_splits"]
                    for k in ([key] if key else []) + ([""] if (not key or body.get("p_default", True)) else []):
                        S_[:] = [r for r in S_ if not (r["deal_id"] == d["id"] and r["pay_key"] == k)]
                        S_.append(dict(deal_id=d["id"], pay_key=k, shares=clean, updated_by=uid, updated_at=F.now()))
                    F.t["activity"].append(dict(id=len(F.t["activity"]) + 1, employee_id=uid, kind="credit", summary=prof[uid]["display_name"] + " split " + d["client"] + ": " + ", ".join("%s %g%%" % (prof[i]["display_name"], p) for i, p in zip(ids, pcts)), ref_table="deals", ref_id=d["id"], created_at=F.now()))
                    return s.reply(200, dict(ok=True, deal_id=d["id"], pay_key=key, shares=clean))
                if tbl.startswith("rpc/mtg_"):           # mirrors migration 13 (confirming meetings); the real rules are tested in tests/pg
                    if not F.mtg_cap: return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + tbl[4:]})
                    if not F.role(uid): return s.reply(400, {"code": "P0001", "message": "Sign in first"})
                    M = F.t["meeting_checks"]; prof = {p["id"]: p for p in F.t["profiles"]}
                    if tbl == "rpc/mtg_list":
                        since = body.get("p_since") or ""
                        return s.reply(200, [dict(m, confirmed_name=prof.get(m["confirmed_by"], {}).get("display_name")) for m in M if m["meeting_key"] >= since])
                    lead, key = body.get("p_lead"), body.get("p_key") or ""
                    if tbl == "rpc/mtg_confirm":
                        if not re.match(r"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$", key): return s.reply(400, {"code": "P0001", "message": "That meeting time is not valid"})
                        if not any(r["id"] == lead for r in F.t["leads"]): return s.reply(400, {"code": "P0001", "message": "That business was not found"})
                        if key > datetime.now(ZoneInfo("America/Toronto")).strftime("%Y-%m-%d %H:%M"): return s.reply(400, {"code": "P0001", "message": "This meeting hasn't happened yet"})
                        if not any(m["lead_id"] == lead and m["meeting_key"] == key for m in M):
                            M.append(dict(lead_id=lead, meeting_key=key, confirmed_by=uid, confirmed_at=F.now()))
                        return s.reply(200, {"ok": True})
                    if tbl == "rpc/mtg_unconfirm":
                        n = len(M); M[:] = [m for m in M if not (m["lead_id"] == lead and m["meeting_key"] == key)]
                        return s.reply(200, {"ok": len(M) < n})
                    return s.reply(404, {"code": "PGRST202", "message": "Could not find the function"})
                if tbl.startswith("rpc/note_"):          # note reactions are tested on real Postgres (tests/pg)
                    return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + tbl[4:]})
                if tbl in ("rpc/me_settings_get", "rpc/me_settings_set"):   # mirrors migration 9: own row only
                    if not getattr(F, "settings_cap", True): return s.reply(404, {"code": "PGRST202", "message": "Could not find the function public." + tbl[4:]})
                    if not uid: return s.reply(401, {"message": "JWT"})
                    row = next((r for r in F.t["user_settings"] if r["user_id"] == uid), None)
                    if tbl.endswith("_set"):
                        if not isinstance(body.get("p_data"), dict): return s.reply(400, {"code": "P0001", "message": "Settings must be an object"})
                        if not row: row = dict(user_id=uid, data={}); F.t["user_settings"].append(row)
                        row["data"] = {**row["data"], **body["p_data"]}; row["updated_at"] = F.now()
                    return s.reply(200, {"data": row["data"], "updated_at": row["updated_at"]} if row else {})
                if tbl == "rpc/reassign_credit":        # mirrors public.reassign_credit() (migration 6)
                    if not F.credit_cap: return s.reply(404, {"code": "PGRST202", "message": "Could not find the function"})
                    me = uid; to = body["p_to"]; prof = {p["id"]: p for p in F.t["profiles"]}
                    if to not in prof or not prof[to]["active"]: return s.reply(400, {"code": "P0001", "message": "Pick an active teammate"})
                    if body["p_kind"] == "lead": row = next((r for r in F.t["leads"] if r["id"] == body["p_id"]), None); key = "called_by"; what = row and row["name"]
                    else: row = next((r for r in F.t["deals"] if r["id"] == body["p_id"]), None); key = "owner_id"; what = row and row["client"]
                    if not row: return s.reply(400, {"code": "P0001", "message": "not found"})
                    cur = row.get(key)
                    if not (F.role(me) == "admin" or cur is None or cur == me or to == me): return s.reply(400, {"code": "P0001", "message": "Only the person who has it, the person it is for, or an admin can move it"})
                    row[key] = to; row["version"] = row.get("version", 0) + 1; row["updated_at"] = F.now()
                    if body["p_kind"] == "lead":
                        for c in F.t["call_log"]:
                            if c.get("lead_id") == body["p_id"] and c["outcome"] in ("meeting_booked", "sale_completed"): c["credited_to"] = to
                    F.t["activity"].append(dict(id=len(F.t["activity"]) + 1, employee_id=me, kind="credit", summary=f"{prof[me]['display_name']} " + ("took credit for " + what if to == me else f"gave {what} to {prof[to]['display_name']}"), ref_table="leads", ref_id=body["p_id"], created_at=F.now()))
                    return s.reply(200, {"ok": True})
                if tbl == "rpc/daily_stats":            # mirrors public.daily_stats() in the SQL file
                    g = {}
                    for c in F.t["call_log"]:
                        d = datetime.fromisoformat(c["started_at"].replace("Z", "+00:00")).astimezone(ZoneInfo("America/Toronto")).date().isoformat()
                        if not (body["p_from"] <= d <= body["p_to"]): continue
                        r = g.setdefault((d, c["employee_id"]), dict(day=d, employee_id=c["employee_id"], calls=0, connections=0, leads=set(), meetings=0, sales=0))
                        r["calls"] += 1; r["leads"].add(c.get("lead_id"))
                        r["connections"] += c["outcome"] in ("interested", "not_interested", "follow_up", "meeting_booked", "sale_completed")
                        cr = c.get("credited_to") or c["employee_id"]
                        if c["outcome"] in ("meeting_booked", "sale_completed"):
                            r2 = g.setdefault((d, cr), dict(day=d, employee_id=cr, calls=0, connections=0, leads=set(), meetings=0, sales=0))
                            r2["meetings"] += c["outcome"] == "meeting_booked"; r2["sales"] += c["outcome"] == "sale_completed"
                    return s.reply(200, [dict({k: v for k, v in r.items() if k != "leads"}, prospects=len(r["leads"])) for r in g.values()])
                rows = F.t[tbl]
                if tbl == "events" and not F.done_cap:       # the optional 2nd migration has not been run
                    if "done" in q.get("select", "") or any(k in ("done", "done_at") for k in q) or any(k in ("done", "done_at", "done_by") for it in ((body if isinstance(body, list) else [body]) if body else []) for k in it):
                        return s.reply(400, {"code": "42703", "message": "column events.done does not exist"})
                cols = set(q.get("select", "").split(","))      # exact column names, like PostgREST
                if tbl == "deals" and not F.paid_cap and ("confirmed" in cols or any("confirmed" in it for it in ((body if isinstance(body, list) else [body]) if isinstance(body, (dict, list)) else []))):
                    return s.reply(400, {"code": "42703", "message": "column deals.confirmed does not exist"})
                if tbl == "profiles" and not F.sig_cap and "avatar_sig" in cols:
                    return s.reply(400, {"code": "42703", "message": "column profiles.avatar_sig does not exist"})
                if tbl == "profiles" and not F.avatar_cap and ("avatar" in cols or (isinstance(body, dict) and "avatar" in body)):
                    return s.reply(400, {"code": "42703", "message": "column profiles.avatar does not exist"})
                PX = ("bio", "thought", "thought_at", "title", "mood", "accent", "banner")
                if tbl == "profiles" and not F.pext_cap and (any(c in cols for c in PX) or (isinstance(body, dict) and any(c in body for c in PX))):
                    return s.reply(400, {"code": "42703", "message": "column profiles.bio does not exist"})
                if tbl.startswith("post") and not F.posts_cap: return s.reply(404, {"code": "PGRST205", "message": "Could not find the table 'public.posts' in the schema cache"})
                MX = ("avatar_url", "banner_url", "banner_pos")
                if tbl == "profiles" and not F.media_cap and (any(c in cols for c in MX) or (isinstance(body, dict) and any(c in body for c in MX))):
                    return s.reply(400, {"code": "42703", "message": "column profiles.avatar_url does not exist"})
                if tbl == "posts" and method == "PATCH":      # mirrors guard_post(): author is kept, edits are stamped
                    body = {k: v for k, v in body.items() if k not in ("id", "author_id", "created_at")}
                    if any(k in body for k in ("title", "body", "kind")): body.update(edited_by=uid, edited_at=F.now())
                if tbl in ("posts", "post_comments") and method == "POST" and any(it.get("author_id") != uid for it in (body if isinstance(body, list) else [body])): return s.reply(403, {"code": "42501"})
                if tbl == "post_reactions" and method == "DELETE" and q.get("user_id") != "eq." + uid: return s.reply(403, {"code": "42501"})
                if tbl == "notes" and F.role(uid) != "service":
                    rows = [r for r in rows if r.get("scope") == "shared" or r.get("owner_id") == uid] if method != "POST" else rows
                if tbl == "profiles" and method == "PATCH" and F.role(uid) != "admin" and q.get("id") != "eq." + uid: return s.reply(403, {"code": "42501"})
                if tbl == "settings" and method == "POST" and F.role(uid) != "admin": return s.reply(403, {"code": "42501"})
                def cmp(r, k, op, val):
                    v = r.get(k)
                    if op == "eq": return str(v).lower() == val.lower() if isinstance(v, bool) else str(v) == val
                    if op == "is": return v is None if val == "null" else str(v) == val
                    if op == "gte": return str(v) >= val
                    if op == "lt": return str(v) < val
                    if op == "in": return str(v) in val.strip("()").split(",")
                    return True
                def match(r):
                    for k, v in q.items():
                        if k in ("select", "order", "limit", "offset", "on_conflict"): continue
                        if k == "and":
                            for part in v.strip("()").split(","):
                                kk, op, val = part.split(".", 2)
                                if not cmp(r, kk, op, val): return False
                            continue
                        op, _, val = v.partition(".")
                        if not cmp(r, k, op, val): return False
                    return True
                prefer = s.headers.get("Prefer", "")
                if method == "GET":
                    out = [r for r in rows if match(r)]
                    for key in reversed(q.get("order", "").split(",")):
                        if key: out.sort(key=lambda r: str(r.get(key.split(".")[0])), reverse=key.endswith(".desc"))
                    off, lim = int(q.get("offset", 0)), int(q.get("limit", 100000))
                    if tbl == "profiles" and F.sig_cap:      # mirrors migration 20: the database computes md5(avatar)
                        import hashlib
                        return s.reply(200, [dict(r, avatar_sig=hashlib.md5((r.get("avatar") or "").encode()).hexdigest()) for r in out[off:off + lim]], total=len(out))
                    return s.reply(200, [dict(r) for r in out[off:off + lim]], total=len(out))
                if method == "POST":
                    made = []
                    for it in (body if isinstance(body, list) else [body]):
                        it = dict(it)
                        if tbl not in ("leads", "post_reactions"): it.setdefault("id", str(uuid.uuid4()))
                        if tbl == "post_reactions" and any(r["post_id"] == it["post_id"] and r["user_id"] == it["user_id"] and r["emoji"] == it["emoji"] for r in rows): return s.reply(409, {"code": "23505"})
                        if tbl == "posts": it.setdefault("pinned", False); it.setdefault("kind", "announcement"); it.setdefault("edited_by", None); it.setdefault("edited_at", None)
                        key = q.get("on_conflict")
                        if key and it.get(key) is not None and any(r.get(key) == it[key] for r in rows + made):
                            if "merge-duplicates" in prefer:
                                for r in rows:
                                    if r.get(key) == it[key]: r.update(it)
                                continue
                            if "ignore-duplicates" in prefer: continue
                            return s.reply(409, {"code": "23505"})
                        if tbl == "leads":
                            k = re.sub(r"\D", "", it.get("phone", ""))[-10:]
                            if k and any(re.sub(r"\D", "", r["phone"])[-10:] == k for r in rows + made):
                                return s.reply(409, {"code": "23505", "message": "leads_phone_key_uq"})
                        if tbl == "events" and it.get("lead_id") and not any(r["id"] == it["lead_id"] for r in F.t["leads"]):
                            return s.reply(409, {"code": "23503"})
                        if tbl == "call_log" and it.get("employee_id") != uid and F.role(uid) != "admin":
                            return s.reply(403, {"code": "42501"})
                        if tbl == "notes": it.setdefault("owner_id", uid)
                        it.update(version=1, updated_at=F.now(), created_at=F.now())
                        if tbl == "leads": it["phone_key"] = re.sub(r"\D", "", it.get("phone", ""))[-10:]
                        made.append(it)
                    rows.extend(made)
                    return s.reply(201, made if "representation" in prefer else [])
                if method == "PATCH":
                    out = []
                    for r in rows:
                        if match(r): r.update(body); r["version"] = r.get("version", 0) + 1; r["updated_at"] = F.now(); out.append(dict(r))
                    return s.reply(200, out if "representation" in prefer else [])
                if method == "DELETE":
                    ok = F.role(uid) == "admin" or tbl in ("events", "notes", "posts", "post_comments", "post_reactions")
                    gone = [r for r in rows if match(r)] if ok else []
                    if tbl == "notes" and F.role(uid) != "admin": gone = [r for r in gone if r.get("owner_id") == uid]
                    for r in gone: F.t[tbl].remove(r)
                    if tbl == "posts":
                        for t2 in ("post_comments", "post_reactions"): F.t[t2][:] = [r for r in F.t[t2] if r["post_id"] not in {g["id"] for g in gone}]
                    return s.reply(200, [dict(r) for r in gone] if "representation" in prefer else [])

            def do_OPTIONS(s):
                s.send_response(204); s.send_header("Access-Control-Allow-Origin", "*"); s.send_header("Access-Control-Allow-Methods", "GET,POST,PATCH,PUT,DELETE,OPTIONS")
                s.send_header("Access-Control-Allow-Headers", "authorization,apikey,content-type,prefer,x-client-info,x-upsert,cache-control"); s.send_header("Content-Length", "0"); s.end_headers()
            def do_GET(s): s.go("GET")
            def do_POST(s): s.go("POST")
            def do_PATCH(s): s.go("PATCH")
            def do_PUT(s): s.go("PUT")
            def do_DELETE(s): s.go("DELETE")
        return H
