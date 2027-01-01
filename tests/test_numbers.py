"""12.1.1 numbers check: the Dashboard's meetings match the Team page and Leaderboard (meetings BOOKED, from the call log),
the Profits week chart only says "received" for confirmed money, the Leaderboard crowns nobody while everyone is on 0,
and a far-off deal date asks before saving. Found with a copy of the live data on 2026-12-08.
Run: python tests/test_numbers.py"""
import os, sys, tempfile, threading, functools, http.server, uuid
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo
os.environ["NO_PROXY"] = "127.0.0.1,localhost"; os.environ["no_proxy"] = "127.0.0.1,localhost"
REAL = dict(os.environ)
os.environ["HOME"] = os.environ["USERPROFILE"] = tempfile.mkdtemp()
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [os.path.join(HERE, "..", "backend"), os.path.join(HERE, "..", "tools"), HERE]
from fake_supabase import Fake
TZ = ZoneInfo("America/Toronto")
F = Fake(); os.environ["SUPABASE_URL"] = F.url
ids = {n: F.add_user(n, n.title() + "123", "admin" if n == "james" else "employee") for n in ("james", "gio")}
for p in F.t["profiles"]: p["must_change_password"] = False
now = datetime.now(TZ)
def at(days_ago, hour=11): return (now - timedelta(days=days_ago)).replace(hour=hour, minute=0, second=0, microsecond=0).astimezone(ZoneInfo("UTC")).isoformat()
# 6 businesses: 3 booked a meeting (2 of them later went "not interested", like the live data), 3 just called
for i in range(6):
    lid = f"L{i}"; st = ["red", "red", "green", "orange", "red", "yellow"][i]
    F.t["leads"].append(dict(id=lid, name=f"Business {i}", phone=f"+1-519-555-01{i:02d}", owner_name="N/A", email="N/A", rating="4", reviews="9", website="N/A", address="1 Main St",
                             search="x | y", btype="Roofing", hours="", status=st, notes="", enriched=False, added_at=at(20), called_at=at(2), meeting_at=at(-3, 14) if i == 2 else None,
                             called_by=ids["gio"], version=1, updated_at=F.now(), created_at=F.now(), phone_key=f"51955501{i:02d}"))
    outs = (["meeting_booked", "not_interested"] if i < 2 else ["meeting_booked"] if i == 2 else ["no_answer"])
    for k, o in enumerate(outs):
        F.t["call_log"].append(dict(id=str(uuid.uuid4()), lead_id=lid, employee_id=ids["gio"], credited_to=None, outcome=o, started_at=at(3 - k), ended_at=None, notes="",
                                    phone="", source="app", client_op_id=str(uuid.uuid4()), version=1, created_at=F.now(), updated_at=F.now(), updated_by=ids["gio"], duration_s=0))
for k in range(440):   # an old batch of no-answer calls, so the Call Log has more than the 400 it used to stop at
    F.t["call_log"].append(dict(id=str(uuid.uuid4()), lead_id="L3", employee_id=ids["gio"], credited_to=None, outcome="no_answer", started_at=at(40 + k % 30), ended_at=None, notes="",
                                phone="", source="app", client_op_id=str(uuid.uuid4()), version=1, created_at=F.now(), updated_at=F.now(), updated_by=ids["gio"], duration_s=0))
TOTAL_CALLS = len(F.t["call_log"])
today = now.date().isoformat()
F.t["deals"].append(dict(id=str(uuid.uuid4()), client="Paid Part", upfront=1000, monthly=175, months=0, closed_at=today, first_bill=today, notes="", owner_id=ids["james"],
                         confirmed=f"{today}:upfront", version=1, updated_at=F.now(), created_at=F.now()))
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

def run(br, label, url, signin):
    ctx = br.new_context(viewport=dict(width=1366, height=900)); pg = ctx.new_page(); errs = []; asked = []
    pg.on("pageerror", lambda e: errs.append(str(e)))
    pg.on("dialog", lambda d: (asked.append(d.message), d.dismiss()))
    pg.goto(url)
    if signin:
        pg.wait_for_selector("#lgUser", state="visible", timeout=30000); pg.fill("#lgUser", "james"); pg.fill("#lgPass", "James123"); pg.click("#lgGo")
    pg.wait_for_function("()=>typeof S!=='undefined'&&S.ready&&S.me&&S.stats", timeout=40000)
    pg.wait_for_function("()=>B.data&&B.data.stats", timeout=30000); pg.wait_for_timeout(1500)
    pg.evaluate("()=>document.querySelectorAll('.ov').forEach(x=>x.remove())")
    pg.evaluate("async()=>{await go('dash',true)}"); pg.wait_for_timeout(2500)
    card = lambda lb: pg.evaluate("(lb)=>{const c=[...document.querySelectorAll('#pg-dash .stat')].find(x=>x.querySelector('.lb').textContent===lb);return c?+c.querySelector('.vl').dataset.n:null}", lb)
    check(f"{label}: Meetings set up counts every meeting booked (3), not just businesses on Meeting right now (1)", card("Meetings set up") == 3, card("Meetings set up"))
    team = pg.evaluate("async()=>{const t=await api('get_team');return t.people.reduce((a,p)=>a+p.period.meetings,0)}")
    check(f"{label}: ...the same number the Team page shows", team == 3, team)
    check(f"{label}: Meeting rate = meetings booked / businesses called (3 / 6 = 50%)", abs((card("Meeting rate") or 0) - 50) < 0.05, card("Meeting rate"))
    check(f"{label}: the banner counts meetings still coming up (1)", "1 meeting coming up" in pg.inner_text("#pg-dash .hero"), pg.inner_text("#pg-dash .hero")[:120])
    pg.evaluate("async()=>{await go('profits',true)}"); pg.wait_for_timeout(2500)
    tips = pg.evaluate("()=>[...document.querySelectorAll('#pg-profits [title],#pg-profits [data-tip],#pg-profits [aria-label]')].map(e=>e.getAttribute('title')||e.dataset.tip||e.getAttribute('aria-label')).join('\\n')")
    body = pg.inner_text("#pg-profits") + "\n" + tips
    check(f"{label}: Profits says $1,000 received and $175 not confirmed yet for today (not '$1,175 received')", "$1,000 received" in body and "$175 not confirmed yet" in body and "$1,175 received" not in body, [x for x in body.split("\n") if "received" in x][:3])
    pg.evaluate("async()=>{setP('lbMetric','calls');setP('lbPeriod','week');await go('board',true)}"); pg.wait_for_timeout(2500)
    pg.evaluate("()=>{setP('lbMetric','money');setP('lbPeriod','all');drawRanks(true)}"); pg.wait_for_timeout(800)
    check(f"{label}: Leaderboard with money made shows the podium", pg.locator("#lbBody .pods .pod").count() >= 1)
    pg.evaluate("()=>{setP('lbMetric','calls');setP('lbPeriod','week');B.data=Object.assign({},B.data,{stats:[]});drawRanks(true)}"); pg.wait_for_timeout(600)
    check(f"{label}: everyone on 0: no podium, no crown, no #1", pg.locator("#lbBody .pods").count() == 0 and pg.locator("#lbBody .crown").count() == 0 and "#1" not in pg.inner_text("#lbBody"))
    check(f"{label}: ...but everyone is still listed", all(n in pg.inner_text("#lbBody") for n in ("James", "Gio")))
    pg.evaluate("async()=>{await go('profits',true)}"); pg.wait_for_timeout(1500)
    pg.evaluate("()=>dealModal({client:'',upfront:0,monthly:0,months:0,closed_at:'',first_bill:'',notes:''})"); pg.wait_for_selector("#dClosed")
    pg.fill("#dClient", "Typo Deal"); pg.fill("#dUp", "175"); pg.fill("#dClosed", "2031-11-08"); pg.fill("#dFirst", "2031-11-08")
    n0 = len(F.t["deals"]); pg.locator(".ov.on .btn.pri").last.click(); pg.wait_for_timeout(1200)
    check(f"{label}: a deal dated 2031 asks 'Is the year right?' and isn't saved when you cancel", any("Is the year right" in a for a in asked) and len(F.t["deals"]) == n0, asked[-1:] if asked else "no question")
    pg.evaluate("()=>document.querySelectorAll('.ov').forEach(x=>x.remove())")
    pg.evaluate("async()=>{await go('calls',true)}"); pg.wait_for_selector("#clRange [data-r]", timeout=15000)
    pg.locator('#clRange [data-r="all"]').click(); pg.wait_for_timeout(2500)
    shown = pg.evaluate("()=>{const b=document.querySelector('[data-cn]');return b?+b.dataset.cn:null}")
    check(f"{label}: Call Log 'All time' shows every call ({TOTAL_CALLS}), not just the newest 400", shown == TOTAL_CALLS, shown)
    noans = pg.evaluate("()=>{const b=document.querySelector('[data-o=\"no_answer\"] [data-cn]');return b?+b.dataset.cn:null}")
    check(f"{label}: ...and the outcome counts are complete too", noans == sum(1 for c in F.t["call_log"] if c["outcome"] == "no_answer"), noans)
    check(f"{label}: no page errors", not errs, errs[:2])
    ctx.close()

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=os.environ.get("LEAFLINE_CHROME", "/usr/bin/google-chrome"), args=["--no-sandbox"], env=REAL)
    run(br, "PC app", f"http://127.0.0.1:{pc_port}/?t=dev&nointro", True)
    run(br, "website", f"http://127.0.0.1:{web.server_address[1]}/?nointro", True)
    br.close()
print(f"\n{ok} passed, {fail} failed", flush=True); os._exit(1 if fail else 0)
