"""12.6: the folded-away parts start shut, open with a tap and stay open; on the PC app and on a phone."""
import os, sys, threading, tempfile, time
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..")); HERE = os.path.dirname(os.path.abspath(__file__))
_HOME = os.environ.get("USERPROFILE")
os.environ["HOME"] = os.environ["USERPROFILE"] = tempfile.mkdtemp()   # never the real app folder
sys.path[:0] = [HERE, os.path.join(ROOT, "backend")]
from fake_supabase import Fake
F = Fake(); os.environ["SUPABASE_URL"] = F.url
ids = {n: F.add_user(n, n.title() + "123", r) for n, r in (("james", "admin"), ("gio", "employee"))}
for p in F.t["profiles"]: p["must_change_password"] = False
for i, (nm, st) in enumerate([("Auto One", "none"), ("Auto Two", "yellow")]):
    F.t["leads"].append(dict(id=f"L{i}", name=nm, phone=f"(519) 555-010{i}", owner_name="N/A", email="N/A", rating="4.6", reviews="12", website="N/A", address="1 King St", search="Auto | London", btype="Auto", hours="", status=st, notes="", enriched=False,
                             added_at=F.now(), called_at=F.now() if st != "none" else None, meeting_at=None, called_by=ids["james"] if st != "none" else None, version=1, updated_at=F.now(), created_at=F.now(), phone_key=f"519555010{i}"))
import leafline_backend as B
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from playwright.sync_api import sync_playwright
ok = fail = 0
def check(l, c, extra=""):
    global ok, fail
    if c: ok += 1; print("  PASS", l)
    else: fail += 1; print("  FAIL", l, extra)
api = B.Api(); api._ready.set()
srv = ThreadingHTTPServer(("127.0.0.1", 0), BaseHTTPRequestHandler); port = srv.server_address[1]
srv.RequestHandlerClass = B.make_handler(api, port, "tok"); srv.daemon_threads = True
threading.Thread(target=srv.serve_forever, daemon=True).start()
def go(pg, page): pg.evaluate("async p=>{await go(p,true)}", page); pg.wait_for_timeout(900)
def box(pg, key, inside, label):
    s = f"[data-more='{key}']"
    check(f"{label}: starts shut", not pg.is_visible(inside)); pg.click(s + ">summary"); pg.wait_for_timeout(200)
    check(f"{label}: one tap opens it", pg.is_visible(inside))
with sync_playwright() as p:
    br = p.chromium.launch(executable_path=os.environ.get("LEAFLINE_CHROME", "/usr/bin/google-chrome"), args=["--no-sandbox"], env=dict(os.environ, USERPROFILE=_HOME) if _HOME else None)
    for tag, o in (("PC", dict(viewport=dict(width=1366, height=900))), ("phone", dict(viewport=dict(width=390, height=844), is_mobile=True, has_touch=True))):
        print(tag); pg = br.new_context(**o).new_page(); errs = []; pg.on("pageerror", lambda e: errs.append(str(e)))
        pg.goto(f"http://127.0.0.1:{port}/?t=tok&nointro")
        if tag == "PC":   # the phone-size window uses the same engine, already signed in
            pg.wait_for_selector("#lgUser", state="visible", timeout=30000); pg.fill("#lgUser", "james"); pg.fill("#lgPass", "James123"); pg.press("#lgPass", "Enter")
        pg.wait_for_function("typeof S!=='undefined'&&S.ready&&S.me", timeout=60000); pg.wait_for_timeout(2500)
        pg.evaluate("async()=>{document.querySelectorAll('.ov').forEach(x=>x.remove());await reload()}")
        go(pg, "account"); check("Settings: only Account details is open", pg.is_visible("#aSave") and not pg.is_visible("#xSave") and not pg.is_visible("#updBtn"))
        pg.click("#updCard .fh"); check("Settings: a tap opens App & updates", pg.is_visible("#pnBtn") and pg.get_attribute("#updCard .fh", "aria-expanded") == "true")
        go(pg, "dash"); go(pg, "account"); check("Settings: it's still open after leaving and coming back", pg.is_visible("#pnBtn"))
        pg.click("#updCard .fh"); check("Settings: another tap shuts it", not pg.is_visible("#pnBtn"))
        go(pg, "admin"); pg.wait_for_selector("#hlCard .fh", timeout=20000); check("Admin: People is open, the rest is shut", pg.is_visible("#adPeople .tbl") and not pg.is_visible("#tgSave") and not pg.is_visible("#anGo") and not pg.is_visible("#hlRe"))
        pg.click("#adNew .fh"); check("Admin: a tap opens Add a person", pg.is_visible("#anGo"))
        go(pg, "team"); box(pg, "team", ".tm-feed", "Team chart and activity")
        pg.evaluate("async()=>{await renderTeam()}"); pg.wait_for_timeout(300); check("Team: a refresh doesn't shut it", pg.is_visible(".tm-feed"))
        pg.evaluate("async()=>{const t=new Date().toISOString().slice(0,10);if(!S.deals.length)await api('save_deal',{client:'Maple',upfront:500,monthly:0,months:0,closed_at:t,notes:''});await reload()}"); go(pg, "profits"); pg.click("[data-more=pweek]>summary"); pg.wait_for_timeout(1300)
        check("Profits: the folded chart shows its bars when opened", pg.evaluate("()=>[...document.querySelectorAll('[data-more=pweek] .b0')].some(e=>e.getBoundingClientRect().height>5)"), pg.evaluate("()=>S.deals.length"))
        go(pg, "calls"); check("Call Log: dates and people start hidden", not pg.is_visible("#clWho") and pg.is_visible("#clQ")); pg.click("#pg-calls [data-xtra]"); check("Call Log: Filters shows them", pg.is_visible("#clWho") and pg.is_visible("#clFrom"))
        go(pg, "calendar"); check("Calendar: types start hidden", not pg.is_visible(".cal-filters")); pg.click("#pg-calendar [data-xtra]"); check("Calendar: Filters shows them", pg.is_visible(".cal-filters"))
        go(pg, "clients"); pg.evaluate("()=>cliEdit(null)"); pg.wait_for_selector(".ov.on #ceName"); box(pg, "client", "#ceTags", "New client: more details"); pg.evaluate("()=>document.querySelectorAll('.ov').forEach(x=>x.remove())")
        go(pg, "called"); pg.evaluate("()=>leadModal(S.called[0])"); pg.wait_for_selector(".ov.on #mNotes"); box(pg, "leadm", ".ov [data-more] .fact", "Lead: hours and credit"); pg.evaluate("()=>document.querySelectorAll('.ov').forEach(x=>x.remove())")
        go(pg, "find"); check("unknown hours aren't shown on the call list", "Hours N/A" not in pg.inner_text("#list")); check("no sideways scrolling", pg.evaluate("()=>document.documentElement.scrollWidth<=innerWidth+1"))
        for v in ("dash", "profits", "clients"):
            go(pg, v); pg.wait_for_selector(f"#pg-{v} .stat .lb", timeout=15000)
            gaps = pg.evaluate("v=>[...document.querySelectorAll(`#pg-${v} .stat`)].map(e=>e.querySelector('.lb').offsetTop-parseFloat(getComputedStyle(e).paddingTop))", v)
            check(f"{v}: number cards have no empty gap at the top", gaps and max(gaps) <= 2, gaps)
        check("no page errors", not errs, errs[:3])
    br.close()
print(f"\n{ok} passed, {fail} failed"); sys.stdout.flush(); os._exit(1 if fail else 0)
