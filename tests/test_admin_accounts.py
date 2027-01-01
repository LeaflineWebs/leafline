"""12.1 Admin page account manager: add a person, give someone a new password, switch people off and on, on both the
PC app and the website. The Supabase function itself is tested in tests/fn/test_admin_users.mjs; here the fake Supabase
stands in for it.   Run: python tests/test_admin_accounts.py"""
import os, sys, tempfile, threading, functools, http.server
os.environ["NO_PROXY"] = "127.0.0.1,localhost"; os.environ["no_proxy"] = "127.0.0.1,localhost"
REAL = dict(os.environ)
os.environ["HOME"] = os.environ["USERPROFILE"] = tempfile.mkdtemp()
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [os.path.join(HERE, "..", "backend"), os.path.join(HERE, "..", "tools"), HERE]
from fake_supabase import Fake
F = Fake(); os.environ["SUPABASE_URL"] = F.url
ids = {n: F.add_user(n, n.title() + "123", "admin" if n == "james" else "employee") for n in ("james", "gio", "kyle")}
for p in F.t["profiles"]:
    p["must_change_password"] = False
    if p["username"] == "kyle": p["active"] = False
F.banned.add(ids["kyle"])
import leafline_backend as B, build_web
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from playwright.sync_api import sync_playwright
import folds   # opens the folded-away parts (12.6)
api = B.Api(); api._ready.set()
srv = ThreadingHTTPServer(("127.0.0.1", 0), BaseHTTPRequestHandler); pc_port = srv.server_address[1]
srv.RequestHandlerClass = B.make_handler(api, pc_port, "dev"); srv.daemon_threads = True; threading.Thread(target=srv.serve_forever, daemon=True).start()
site = tempfile.mkdtemp(); build_web.build(site)
class Q(http.server.SimpleHTTPRequestHandler):
    def log_message(s, *a): pass
web = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Q, directory=site)); threading.Thread(target=web.serve_forever, daemon=True).start()
ok = fail = 0
def check(l, c, extra=""):
    global ok, fail
    if c: ok += 1; print("  PASS", l)
    else: fail += 1; print("  FAIL", l, extra)

def run(br, label, url, w, h, n):
    global ok
    ctx = br.new_context(viewport=dict(width=w, height=h), is_mobile=w < 700, has_touch=w < 700); pg = ctx.new_page(); errs = []
    pg.on("pageerror", lambda e: errs.append(str(e))); pg.on("dialog", lambda d: d.accept())
    pg.goto(url); pg.wait_for_selector("#lgUser", state="visible", timeout=30000)
    pg.fill("#lgUser", "james"); pg.fill("#lgPass", "James123"); pg.click("#lgGo")
    pg.wait_for_function("()=>typeof S!=='undefined'&&S.ready&&S.me", timeout=40000); pg.wait_for_timeout(800)
    pg.evaluate("()=>document.querySelectorAll('.ov').forEach(x=>x.remove())")
    pg.evaluate("async()=>{await go('admin',true)}"); pg.wait_for_selector("#anName", timeout=20000)
    tag = f"{label} {w}px:"
    check(f"{tag} the Admin page has an 'Add a person' form", pg.is_visible("#anName") and pg.is_visible("#anGo"))
    check(f"{tag} Kyle (deactivated) is tucked away, with a button to show him", "Kyle" not in pg.inner_text("#pg-admin .tbl") and pg.is_visible("#adOff"))
    who = f"sarah{n}"
    pg.fill("#anName", f"Sarah {n}"); pg.wait_for_timeout(100)
    check(f"{tag} the login name fills itself in from the name", pg.input_value("#anLogin") == who, pg.input_value("#anLogin"))
    pg.click("#anGo"); pg.wait_for_selector(".ad-pw", timeout=15000)
    box = pg.inner_text(".ad-pw")
    prof = next((p for p in F.t["profiles"] if p["username"] == who), None)
    check(f"{tag} the account is created and its login and temporary password are shown once", prof is not None and who in box and "Password" in box, box[:200])
    pw = pg.inner_text(".ad-cr code:last-of-type")
    check(f"{tag} the new person can sign in with that password (and must choose their own)", F.users.get(f"{who}@leaflineweb.com", {}).get("pw") == pw and prof["must_change_password"])
    check(f"{tag} the new person is in the People list straight away", f"Sarah {n}" in pg.inner_text("#pg-admin .tbl"))
    check(f"{tag} the form is cleared for the next person", pg.input_value("#anName") == "" and pg.input_value("#anLogin") == "")
    pg.click("#anHide"); pg.wait_for_timeout(200)
    pg.fill("#anName", "Gio"); pg.click("#anGo"); pg.wait_for_timeout(1200)
    check(f"{tag} a login that's taken gets a clear message, nothing is created", "already taken" in pg.inner_text("body") and sum(p["username"] == "gio" for p in F.t["profiles"]) == 1)
    pg.fill("#anName", ""); pg.fill("#anLogin", "")
    btn = pg.locator(f'[data-reset="{ids["gio"]}"]')
    old = F.users["gio@leaflineweb.com"]["pw"]; btn.click(); pg.wait_for_selector(".ad-pw", timeout=15000)
    check(f"{tag} 'New password' gives Gio a new temporary password", F.users["gio@leaflineweb.com"]["pw"] != old and F.users["gio@leaflineweb.com"]["pw"] in pg.inner_text(".ad-pw"))
    pg.click("#anHide")
    pg.locator(f'[data-act="{prof["id"]}"]').click(); pg.wait_for_timeout(1500)
    check(f"{tag} switching someone off blocks their sign-in too, and hides them", not prof["active"] and prof["id"] in F.banned and f"Sarah {n}" not in pg.inner_text("#pg-admin .tbl"))
    pg.click("#adOff"); pg.wait_for_timeout(600)
    check(f"{tag} 'Show deactivated people' lists them again, dimmed", f"Sarah {n}" in pg.inner_text("#pg-admin .tbl") and pg.locator("tr.ad-off").count() >= 2)
    pg.locator(f'[data-act="{prof["id"]}"]').click(); pg.wait_for_timeout(1500)
    check(f"{tag} switching them back on undoes both", prof["active"] and prof["id"] not in F.banned)
    r = pg.evaluate("()=>{const p=document.querySelector('#pg-admin');return p.scrollWidth-p.clientWidth}")
    check(f"{tag} nothing on the Admin page sticks out sideways", r <= 2, r)
    check(f"{tag} no page errors", not errs, errs[:2])
    # without the Supabase function set up: a clear pointer, and switching people off still works (data only)
    F.admin_fn = "none"
    pg.fill("#anName", "Later Person"); pg.click("#anGo"); pg.wait_for_timeout(1200)
    check(f"{tag} not set up in Supabase yet: says so, points to ADMIN_TOOLS", "isn't switched on" in pg.inner_text("body") and not any(p["username"] == "laterperson" for p in F.t["profiles"]))
    g = next(p for p in F.t["profiles"] if p["username"] == "gio")
    pg.locator(f'[data-act="{ids["gio"]}"]').click(); pg.wait_for_timeout(1500)
    check(f"{tag} ...and switching someone off still works the old way", not g["active"])
    g["active"] = True; F.admin_fn = "on"
    ctx.close()

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=os.environ.get("LEAFLINE_CHROME", "/usr/bin/google-chrome"), args=["--no-sandbox"], env=REAL)
    run(br, "PC app", f"http://127.0.0.1:{pc_port}/?t=dev&nointro", 1366, 800, 1)
    run(br, "website", f"http://127.0.0.1:{web.server_address[1]}/?nointro", 1366, 800, 2)
    run(br, "phone", f"http://127.0.0.1:{web.server_address[1]}/?nointro", 390, 800, 3)
    br.close()
emp = [r for r in F.admin_reqs if r["uid"] == ids["gio"]]
check("no request to the account manager ever came from an employee", not emp)
check("Kyle (deactivated and blocked) still can't sign in", ids["kyle"] in F.banned)
print(f"\n{ok} passed, {fail} failed", flush=True); os._exit(1 if fail else 0)
