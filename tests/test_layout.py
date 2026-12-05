"""12.0.2: the cursor is never taken from a box you're typing in (a password could land in the username box), and long names
and big amounts stay inside their boxes on phones and PC.   Run: python tests/test_layout.py"""
import os, sys, tempfile, threading, uuid
from datetime import date
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
os.environ["NO_PROXY"] = "127.0.0.1,localhost"; os.environ["no_proxy"] = "127.0.0.1,localhost"
REAL = dict(os.environ)
os.environ["HOME"] = os.environ["USERPROFILE"] = tempfile.mkdtemp()
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [os.path.join(HERE, "..", "backend"), os.path.join(HERE, "..", "tools"), HERE]
from fake_supabase import Fake
F = Fake(); os.environ["SUPABASE_URL"] = F.url
ids = {n: F.add_user(n, n.title() + "123", "admin") for n in ("gio", "tim")}
LONG = "Supercalifragilistic" * 4
for p in F.t["profiles"]:
    p["must_change_password"] = False
    if p["username"] == "tim": p["display_name"] = "Bartholomew Wolfeschlegelsteinhausenbergerdorff"
for i, st in enumerate(["green", "yellow", "orange", "red"]):
    F.t["leads"].append(dict(id=f"l{i}", name=LONG, phone="", owner_name=LONG, email="N/A", rating="4", reviews="9", website="N/A", address=LONG, search="x | y", btype="Roofing", hours="", status=st,
                             notes="", enriched=False, added_at=F.now(), called_at=F.now(), meeting_at=None, called_by=ids["tim"], version=1, updated_at=F.now(), created_at=F.now()))
t = date.today().isoformat()
F.t["deals"].append(dict(id=str(uuid.uuid4()), client=LONG, upfront=1234567.89, monthly=0, months=0, closed_at=t, first_bill=t, notes="", owner_id=ids["gio"], version=1, updated_at=F.now(), created_at=F.now()))
import leafline_backend as B
from playwright.sync_api import sync_playwright
api = B.Api(); api._ready.set()
srv = ThreadingHTTPServer(("127.0.0.1", 0), BaseHTTPRequestHandler); port = srv.server_address[1]
srv.RequestHandlerClass = B.make_handler(api, port, "dev"); srv.daemon_threads = True; threading.Thread(target=srv.serve_forever, daemon=True).start()
ok = fail = 0
def check(l, c, extra=""):
    global ok, fail
    if c: ok += 1; print("  PASS", l)
    else: fail += 1; print("  FAIL", l, extra)
URL = f"http://127.0.0.1:{port}/?t=dev&nointro"
with sync_playwright() as p:
    br = p.chromium.launch(executable_path=os.environ.get("LEAFLINE_CHROME", "/usr/bin/google-chrome"), args=["--no-sandbox"], env=REAL)
    pg = br.new_page(); pg.goto(URL); pg.wait_for_selector("#lgUser", state="visible", timeout=30000); pg.wait_for_timeout(500)
    # the exact moment it went wrong: the sign-in screen (re)opens while you're already in the password box
    pg.fill("#lgUser", "gio"); pg.focus("#lgPass"); pg.evaluate("()=>{showLogin('')}"); pg.wait_for_timeout(20); pg.focus("#lgPass"); pg.wait_for_timeout(200)
    pg.keyboard.type("Gio123")
    check("typing your password quickly never lands in the username box", pg.input_value("#lgUser") == "gio" and pg.input_value("#lgPass") == "Gio123", pg.input_value("#lgUser"))
    pg.evaluate("()=>document.activeElement.blur()"); pg.evaluate("()=>{showLogin('')}"); pg.wait_for_timeout(200)
    check("with nothing selected, the cursor still starts in the username box", pg.evaluate("()=>document.activeElement.id") == "lgUser")
    pg.click("#lgGo"); pg.wait_for_function("()=>S.ready&&S.me", timeout=40000); pg.wait_for_function("()=>S.called.length>=4", timeout=40000); pg.wait_for_timeout(800)
    pg.evaluate("()=>document.querySelectorAll('.ov').forEach(x=>x.remove())")
    pg.evaluate("()=>{openModal('<h2>x</h2><input id=q1><input id=q2>');document.querySelector('#q2').focus()}"); pg.wait_for_timeout(300)
    check("a pop-up doesn't move your cursor once you've picked a box", pg.evaluate("()=>document.activeElement.id") == "q2")
    pg.close()
    OUT = "(s)=>[...document.querySelectorAll(s)].filter(e=>{const r=e.getBoundingClientRect(),b=e.parentElement.closest('.col,.stat,.card,.dlg');return r.width&&b&&r.right>b.getBoundingClientRect().right+1}).map(e=>e.className+' '+e.textContent.slice(0,20))"
    for nm, w, h in (("PC", 1366, 768), ("small laptop", 1024, 768), ("tablet", 820, 1180), ("phone", 360, 740)):
        ctx = br.new_context(viewport=dict(width=w, height=h), is_mobile=w < 700, has_touch=w < 700); pg = ctx.new_page(); errs = []; pg.on("pageerror", lambda e: errs.append(str(e)))
        pg.goto(URL); pg.wait_for_function("()=>typeof S!=='undefined'&&S.ready&&S.me", timeout=40000); pg.wait_for_timeout(1500)
        pg.evaluate("()=>document.querySelectorAll('.ov').forEach(x=>x.remove())")
        pg.evaluate("async()=>{await go('called',true)}"); pg.wait_for_timeout(1000)
        r = pg.evaluate(OUT, "#pg-called .kc, #pg-called .kc *"); check(f"{nm}: Called Leads cards stay inside their column", not r, r[:3])
        check(f"{nm}: the cards are really there", pg.evaluate("()=>[...document.querySelectorAll('#pg-called .kc')].some(e=>e.getBoundingClientRect().width>50)"))
        pg.evaluate("async()=>{await go('profits',true)}"); pg.wait_for_timeout(1300)
        r = pg.evaluate(OUT, "#pg-profits .stat *, #pg-profits .prow, #pg-profits .prow>div:first-child"); check(f"{nm}: amounts and client names stay inside their boxes on Profits", not r, r[:3])
        pg.evaluate("async()=>{await go('calendar',true)}"); pg.wait_for_timeout(1200)
        r = pg.evaluate("()=>{const w=document.querySelector('#pg-calendar .cal-wrap').getBoundingClientRect();return [...document.querySelectorAll('#pg-calendar .cside>.card')].map(e=>Math.round(e.getBoundingClientRect().right-w.right))}")
        check(f"{nm}: the Calendar's day and Coming up boxes stay on the screen", r and max(r) <= 1, r)
        pg.evaluate("async()=>{await go('notes',true)}"); pg.wait_for_timeout(900)
        r = pg.evaluate("()=>document.querySelector('.nt-list').getBoundingClientRect().right<=innerWidth+1"); check(f"{nm}: the notes list stays on the screen", r)
        pg.evaluate("async()=>{await go('team',true)}"); pg.wait_for_selector("#pg-team .tm-p", timeout=20000)
        pg.evaluate("()=>[...document.querySelectorAll('#pg-team .tm-p')].find(e=>/Barth/.test(e.textContent)).click()"); pg.wait_for_selector(".ov.on .pcard", timeout=8000); pg.wait_for_timeout(900)
        r = pg.evaluate("()=>{const d=document.querySelector('.ov.on .dlg');d.scrollLeft=50;return [d.scrollLeft,d.scrollWidth-d.clientWidth]}"); check(f"{nm}: a profile card doesn't slide sideways", r[0] == 0 and r[1] <= 2, r)
        check(f"{nm}: no page errors", not errs, errs[:2]); ctx.close()
    # the More menu: real finger swipes reach the last page and come back up to the first, on every phone shape
    def swipe(cdp, pg, x, a, b):
        cdp.send("Input.dispatchTouchEvent", dict(type="touchStart", touchPoints=[dict(x=x, y=a)]))
        for k in range(1, 11): cdp.send("Input.dispatchTouchEvent", dict(type="touchMove", touchPoints=[dict(x=x, y=a + (b - a) * k / 10)])); pg.wait_for_timeout(12)
        cdp.send("Input.dispatchTouchEvent", dict(type="touchEnd", touchPoints=[])); pg.wait_for_timeout(500)
    HIT = """(which)=>{const bs=[...document.querySelectorAll('#sheetGrid button')],b=which==='last'?bs[bs.length-1]:bs[0],r=b.getBoundingClientRect(),
      e=document.elementFromPoint(r.left+r.width/2,r.top+r.height/2);return r.top>=0&&r.bottom<=innerHeight&&!!e&&b.contains(e)}"""
    for w, h in ((320, 568), (375, 667), (390, 664), (430, 932), (667, 375), (844, 390)):
        ctx = br.new_context(viewport=dict(width=w, height=h), is_mobile=True, has_touch=True); pg = ctx.new_page(); cdp = ctx.new_cdp_session(pg)
        pg.goto(URL); pg.wait_for_function("()=>typeof S!=='undefined'&&S.ready&&S.me", timeout=40000); pg.wait_for_timeout(1500)
        pg.evaluate("()=>{document.querySelectorAll('.ov').forEach(x=>x.remove());openSheet()}"); pg.wait_for_timeout(1000)
        box = pg.evaluate("()=>{const r=document.querySelector('#msheet .sp').getBoundingClientRect(),g=document.querySelector('#sheetGrid').getBoundingClientRect(),o=document.querySelector('#sheetOut').getBoundingClientRect();return {top:r.top,bot:r.bottom,gt:g.top,gb:g.bottom,out:o.top>=0&&o.bottom<=innerHeight,H:innerHeight}}")
        check(f"More menu {w}x{h}: fits on the screen, sign out in view", box["top"] >= 0 and box["bot"] <= box["H"] + 1 and box["out"], box)
        check(f"More menu {w}x{h}: the first page can be tapped when it opens", pg.evaluate(HIT, "first"))
        lo, hi = box["gt"] + 12, box["gb"] - 12
        for _ in range(14):
            if pg.evaluate(HIT, "last"): break
            swipe(cdp, pg, w / 2, hi, lo)
        check(f"More menu {w}x{h}: swiping down reaches the last page", pg.evaluate(HIT, "last"))
        for _ in range(14):
            if pg.evaluate("()=>document.querySelector('#sheetGrid').scrollTop") <= 0: break
            swipe(cdp, pg, w / 2, lo, hi)
        check(f"More menu {w}x{h}: and swiping back up reaches the first page again", pg.evaluate(HIT, "first") and pg.evaluate("()=>document.querySelector('#msheet').classList.contains('show')"))
        # the page behind never moves (iPhone hands a swipe the menu can't use to the page behind it): every swipe the
        # menu can't use is stopped, and the page behind is locked until the menu closes
        pg.evaluate("()=>{window.__tm=[];document.addEventListener('touchmove',e=>__tm.push(e.defaultPrevented),{passive:true})}")
        def stopped(x, a, b):
            pg.evaluate("()=>{__tm.length=0}"); swipe(cdp, pg, x, a, b); return pg.evaluate("()=>__tm.length>0&&__tm.every(Boolean)")
        b = pg.evaluate("()=>{const q=s=>{const r=document.querySelector(s).getBoundingClientRect();return [r.top,r.bottom]};return {sp:q('#msheet .sp'),grab:q('#msheet .grab'),sx:q('#msheet .sx')}}")
        check(f"More menu {w}x{h}: swipes on the handle and the bottom bar never reach the page behind",
              stopped(w / 2, b["grab"][0] + 2, b["grab"][0] + 200) and stopped(w / 2, b["sx"][0] + 8, b["sx"][0] - 200) and stopped(w / 2, b["sx"][0] + 8, b["sx"][0] + 100))
        if b["sp"][0] > 30: check(f"More menu {w}x{h}: swipes on the dimmed area above never reach the page behind", stopped(w / 2, 8, b["sp"][0] - 4))
        check(f"More menu {w}x{h}: pulling down at the top of the list never reaches the page behind", stopped(w / 2, lo, lo + 150))
        pg.evaluate("()=>{const g=document.querySelector('#sheetGrid');g.scrollTop=g.scrollHeight}"); pg.wait_for_timeout(100)
        if pg.evaluate("()=>{const g=document.querySelector('#sheetGrid');return g.scrollHeight>g.clientHeight+1}"):
            check(f"More menu {w}x{h}: pushing up at the end of the list never reaches the page behind", stopped(w / 2, hi, hi - 150))
            pg.evaluate("()=>{document.querySelector('#sheetGrid').scrollTop=60}"); pg.wait_for_timeout(100)
            check(f"More menu {w}x{h}: but the list itself still scrolls in the middle", not stopped(w / 2, hi, hi - 40))
        check(f"More menu {w}x{h}: the page behind is locked while the menu is open", pg.evaluate("()=>getComputedStyle(document.querySelector('.page.on')||document.querySelector('.page')).overflowY")=="hidden")
        pg.evaluate("()=>closeSheet()"); pg.wait_for_timeout(600)
        check(f"More menu {w}x{h}: and unlocked again once it closes", not pg.evaluate("()=>document.body.classList.contains('sheeton')") and pg.evaluate("()=>[...document.querySelectorAll('.page')].some(e=>getComputedStyle(e).overflowY!=='hidden')"))
        ctx.close()
    br.close()
print(f"\n{ok} passed, {fail} failed", flush=True); os._exit(1 if fail else 0)
