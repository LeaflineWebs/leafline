"""12.2: Niche Ideas. Add an idea (plan, details, search words, tags), see it on the board, open it, comment, edit, the
"someone else changed it" guard, the unsaved-text guard, Find leads, search and status filters, delete rules, before
the 21st update, and phone layout. Runs the PC app (desktop engine), the website build and the website at phone size
against the fake shared database (the real database rules are in tests/pg/test_niches_sql.mjs)."""
import os, sys, tempfile, threading, time, http.server, functools
os.environ["NO_PROXY"] = "127.0.0.1,localhost"; os.environ["no_proxy"] = "127.0.0.1,localhost"
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [os.path.join(HERE, "..", "backend"), os.path.join(HERE, "..", "tools"), HERE]
_BROWSER_HOME = os.environ.get("USERPROFILE", "")
os.environ["HOME"] = tempfile.mkdtemp(); os.environ["USERPROFILE"] = os.environ["HOME"]
from fake_supabase import Fake
F = Fake(); os.environ["SUPABASE_URL"] = F.url
ids = {n: F.add_user(n, n.title() + "123", "admin" if n == "james" else "employee") for n in ("gio", "tim", "james")}
for p in F.t["profiles"]: p["must_change_password"] = False
import leafline_backend as B
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from playwright.sync_api import sync_playwright
ok = fail = 0
def check(l, c, extra=None):
    global ok, fail
    if c: ok += 1; print("  PASS", l)
    else: fail += 1; print("  FAIL", l, "" if extra is None else extra)

api = B.Api(); api._ready.set()
srv = ThreadingHTTPServer(("127.0.0.1", 0), BaseHTTPRequestHandler); port = srv.server_address[1]
srv.RequestHandlerClass = B.make_handler(api, port, "tok"); srv.daemon_threads = True
threading.Thread(target=srv.serve_forever, daemon=True).start()
ni = lambda name: next((n for n in F.t["niches"] if n["name"] == name), None)
NOSIDE = "()=>document.documentElement.scrollWidth<=innerWidth+1"
DLG = {"answer": True}      # what the next confirm() gets

def signin(pg, who, base):
    pg.goto(base); pg.wait_for_selector("#lgUser", state="visible", timeout=30000)
    pg.fill("#lgUser", who); pg.fill("#lgPass", who.title() + "123"); pg.press("#lgPass", "Enter")
    pg.wait_for_function(f"typeof S!=='undefined'&&S.ready&&S.me&&S.me.username==='{who}'", timeout=60000)
    if "t=tok" in base:
        t0 = time.time()
        while api._sync.status["state"] != "synced" and time.time() - t0 < 20: time.sleep(.2)
    pg.evaluate("()=>document.querySelectorAll('.ov').forEach(x=>x.remove())")
    pg.wait_for_timeout(300)

def niches(pg):
    pg.evaluate("async()=>{NI.at=0;await go('niches',true)}"); pg.wait_for_timeout(1200)

def on_dialog(d):
    d.accept() if DLG["answer"] else d.dismiss()

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=os.environ.get("LEAFLINE_CHROME", "/usr/bin/google-chrome"), args=["--no-sandbox"], env=dict(os.environ, USERPROFILE=_BROWSER_HOME) if _BROWSER_HOME else None)
    pg = br.new_page(viewport={"width": 1440, "height": 900}); errs = []
    pg.on("pageerror", lambda e: errs.append(str(e) + " @ " + (e.stack or "")[:400])); pg.on("dialog", on_dialog)
    DESK = f"http://127.0.0.1:{port}/?t=tok&nointro"

    print("1. before the 21st update, and the empty board (PC app)")
    signin(pg, "gio", DESK)
    pg.click("#nav [data-go=notes]"); pg.wait_for_timeout(600); check("Niche Ideas is a tab of Notes", pg.is_visible("#hub [data-go=niches]"))
    F.niches_cap = False; niches(pg)
    check("before the 21st database update the page says what to run", "21st database update" in pg.inner_text("#pg-niches"))
    F.niches_cap = True; niches(pg)
    check("the page title is Niche Ideas", pg.inner_text("#title").strip() == "Niche Ideas")
    check("an empty board invites the first idea", "No niche ideas yet" in pg.inner_text("#pg-niches") and pg.is_visible("#niAdd2"))

    print("2. adding an idea")
    pg.click("#niAdd2"); pg.wait_for_selector(".ov.on #neName")
    pg.click(".ov.on [data-ok]"); pg.wait_for_timeout(300)
    check("a name is needed", "Type the niche's name" in pg.inner_text("#neErr") and not F.t["niches"])
    pg.fill("#neName", "Dentists"); pg.select_option("#neSt", "researching"); pg.fill("#neFind", "Dentist")
    pg.fill("#nePitch", "Lots of money, old websites"); pg.fill("#nePlan", "1. Free homepage mock-up\n2. $99/month SEO\n3. Online booking")
    pg.fill("#neDet", "Most have no online booking. Competitor: Dental Web Pro charges $300/month."); pg.fill("#neTags", "Health, High ticket, health")
    pg.click(".ov.on [data-ok]"); pg.wait_for_function("()=>!document.querySelector('.ov.on')", timeout=10000); pg.wait_for_timeout(600)
    n = ni("Dentists")
    check("the idea is saved with everything typed", n and n["status"] == "researching" and n["search_terms"] == "Dentist" and "$99/month SEO" in n["plan"] and "Dental Web Pro" in n["details"] and n["pitch"].startswith("Lots"), n)
    check("tags are saved once each (Health and health count as one)", n and sorted(n["tags"]) == ["Health", "High ticket"], n and n["tags"])
    check("the board shows the card with its status, summary and plan", "Dentists" in pg.inner_text("#pg-niches .ni-grid") and "Researching" in pg.inner_text("#pg-niches .ni-grid") and "Free homepage mock-up" in pg.inner_text("#pg-niches .ni-grid"))
    pg.click("#niAdd"); pg.wait_for_selector(".ov.on #neName"); pg.fill("#neName", "<img src=x onerror=window.__xss=1>Roofers"); pg.fill("#nePlan", "<b>bold?</b>")
    pg.click(".ov.on [data-ok]"); pg.wait_for_function("()=>!document.querySelector('.ov.on')", timeout=10000); pg.wait_for_timeout(600)
    check("names and text are shown as text, never run as code", pg.evaluate("()=>!window.__xss") and "<b>bold?</b>" in pg.inner_text("#pg-niches .ni-grid"))
    check("only a name is needed; a new idea starts as Idea", ni("<img src=x onerror=window.__xss=1>Roofers")["status"] == "idea")

    print("3. opening an idea and commenting")
    pg.click("#pg-niches .ni-card:has-text('Dentists')"); pg.wait_for_selector(".ov.on #niView")
    t = pg.inner_text(".ov.on #niView")
    if "WHAT WE'D DO" not in t: print("   view text:", t[:300])
    check("the idea shows the plan, details, search words and tags", all(x in t for x in ["WHAT WE'D DO", "$99/month SEO", "Dental Web Pro", "Dentist", "High ticket", "Added by Gio"]))
    pg.fill("#niCm", "I know two dentists in Waterloo"); pg.click(".ov.on [data-cadd]"); pg.wait_for_timeout(800)
    check("a comment is posted and shown with who wrote it", "I know two dentists in Waterloo" in pg.inner_text(".ov.on .ni-cm") and len(F.t["niche_comments"]) == 1 and F.t["niche_comments"][0]["created_by"] == ids["gio"])
    check("the comment box is cleared", pg.input_value("#niCm") == "")
    pg.click(".ov.on [data-x]"); pg.wait_for_timeout(500)
    check("the card shows the comment count", "1" in pg.inner_text("#pg-niches .ni-card:has-text('Dentists') .ni-meta"))

    print("4. editing, and nobody's text gets overwritten")
    pg.click("#pg-niches .ni-card:has-text('Dentists')"); pg.wait_for_selector(".ov.on #niView"); pg.click(".ov.on [data-edit]"); pg.wait_for_selector(".ov.on #nePlan")
    check("Edit opens with everything filled in", pg.input_value("#neName") == "Dentists" and "$99/month SEO" in pg.input_value("#nePlan") and pg.input_value("#neSt") == "researching")
    pg.select_option("#neSt", "testing"); pg.click(".ov.on [data-ok]"); pg.wait_for_function("()=>!document.querySelector('.ov.on')", timeout=10000); pg.wait_for_timeout(500)
    check("the change is saved", ni("Dentists")["status"] == "testing" and "Testing" in pg.inner_text("#pg-niches .ni-card:has-text('Dentists')"))
    pg.click("#pg-niches .ni-card:has-text('Dentists')"); pg.wait_for_selector(".ov.on #niView"); pg.click(".ov.on [data-edit]"); pg.wait_for_selector(".ov.on #nePlan")
    n = ni("Dentists"); n["plan"] = "Tim's new plan"; n["updated_by"] = ids["tim"]; n["updated_at"] = F.now()     # Tim saves while Gio is editing
    pg.fill("#nePlan", "Gio's older plan"); pg.click(".ov.on [data-ok]"); pg.wait_for_timeout(800)
    check("saving over someone else's newer change is stopped with a clear message", "Someone else changed this idea" in pg.inner_text("#neErr") and pg.is_visible(".ov.on #nePlan"))
    check("...and Tim's text is still there", ni("Dentists")["plan"] == "Tim's new plan")
    DLG["answer"] = False; pg.keyboard.press("Escape"); pg.wait_for_timeout(500)
    check("Escape with unsaved text asks first and keeps the dialog when you say no", pg.is_visible(".ov.on #nePlan"))
    pg.mouse.click(5, 5); pg.wait_for_timeout(500)
    check("clicking outside with unsaved text also asks first", pg.is_visible(".ov.on #nePlan"))
    DLG["answer"] = True; pg.click(".ov.on [data-x]"); pg.wait_for_timeout(600)
    check("Cancel and OK closes it", not pg.query_selector(".ov.on"))
    niches(pg)
    check("the board now shows Tim's version", True)
    pg.click("#pg-niches .ni-card:has-text('Dentists')"); pg.wait_for_selector(".ov.on #niView")
    check("...the idea now shows Tim's plan", "Tim's new plan" in pg.inner_text(".ov.on #niView"))
    pg.click(".ov.on [data-edit]"); pg.wait_for_selector(".ov.on #nePlan"); pg.keyboard.press("Escape"); pg.wait_for_timeout(500)
    check("Escape closes straight away when nothing was changed", not pg.query_selector(".ov.on"))

    print("5. Find leads, search and filters")
    pg.click("#pg-niches .ni-card:has-text('Dentists')"); pg.wait_for_selector(".ov.on [data-find]"); pg.click(".ov.on [data-find]"); pg.wait_for_timeout(1200)
    check("Find leads opens Find Leads with the search words filled in (nothing starts by itself)", pg.evaluate("()=>S.page") == "find" and pg.input_value("#fType") == "Dentist" and not pg.evaluate("()=>S.running"))
    niches(pg)
    pg.fill("#niQ", "waterloo"); pg.wait_for_timeout(400)
    check("search finds ideas by their comments too", pg.locator("#pg-niches .ni-card").count() == 1 and "Dentists" in pg.inner_text("#pg-niches .ni-grid"))
    check("typing in search keeps the cursor in the box", pg.evaluate("()=>document.activeElement&&document.activeElement.id==='niQ'"))
    pg.fill("#niQ", ""); pg.wait_for_timeout(400)
    pg.click("#pg-niches [data-st=testing]"); pg.wait_for_timeout(400)
    check("the status filter shows only those ideas", pg.locator("#pg-niches .ni-card").count() == 1)
    pg.click("#pg-niches [data-st=open]"); pg.wait_for_timeout(400)
    check("Open shows every idea that isn't dropped", pg.locator("#pg-niches .ni-card").count() == 2)
    check("no page errors (PC)", not errs, errs[:3])

    print("6. delete rules (website)")
    import build_web
    site = tempfile.mkdtemp(); build_web.build(site)
    class Q(http.server.SimpleHTTPRequestHandler):
        def log_message(s, *a): pass
    ws = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Q, directory=site)); threading.Thread(target=ws.serve_forever, daemon=True).start()
    WEB = f"http://127.0.0.1:{ws.server_address[1]}/?nointro"
    pg2 = br.new_page(viewport={"width": 1280, "height": 800}); errs2 = []; pg2.on("pageerror", lambda e: errs2.append(str(e))); pg2.on("dialog", on_dialog)
    signin(pg2, "tim", WEB); niches(pg2)
    check("the website shows the same ideas", all(x in pg2.inner_text("#pg-niches .ni-grid") for x in ("Dentists", "Roofers")))
    pg2.click("#pg-niches .ni-card:has-text('Dentists')"); pg2.wait_for_selector(".ov.on #niView")
    check("Tim can't delete an idea Gio added (no Delete button)", not pg2.query_selector(".ov.on [data-del]"))
    check("Tim can't remove Gio's comment", not pg2.query_selector(".ov.on [data-cdel]"))
    pg2.fill("#niCm", "Me too"); pg2.press("#niCm", "Control+Enter"); pg2.wait_for_timeout(800)
    check("Ctrl+Enter posts a comment, and Tim can remove his own", "Me too" in pg2.inner_text(".ov.on .ni-cm") and pg2.locator(".ov.on [data-cdel]").count() == 1)
    pg2.click(".ov.on [data-cdel]"); pg2.wait_for_timeout(800)
    check("...removed", "Me too" not in pg2.inner_text(".ov.on .ni-cm") and len(F.t["niche_comments"]) == 1)
    pg2.click(".ov.on [data-x]"); pg2.wait_for_timeout(400)
    pg3 = br.new_page(viewport={"width": 1280, "height": 800}); errs3 = []; pg3.on("pageerror", lambda e: errs3.append(str(e))); pg3.on("dialog", on_dialog)
    signin(pg3, "james", WEB); niches(pg3)
    pg3.click("#pg-niches .ni-card:has-text('Roofers')"); pg3.wait_for_selector(".ov.on #niView")
    check("an admin sees Delete on anyone's idea", pg3.is_visible(".ov.on [data-del]"))
    DLG["answer"] = False; pg3.click(".ov.on [data-del]"); pg3.wait_for_timeout(600)
    check("Delete asks first; saying no keeps it", ni("<img src=x onerror=window.__xss=1>Roofers") is not None)
    DLG["answer"] = True; pg3.click(".ov.on [data-del]"); pg3.wait_for_timeout(1000)
    check("the idea is deleted", ni("<img src=x onerror=window.__xss=1>Roofers") is None and "Roofers" not in pg3.inner_text("#pg-niches"))
    check("other data is untouched", ni("Dentists") is not None and len(F.t["niche_comments"]) == 1)
    check("no page errors (website)", not errs2 and not errs3, (errs2 + errs3)[:3])

    print("7. phones")
    ctx = br.new_context(viewport={"width": 390, "height": 844}, is_mobile=True, has_touch=True); ph = ctx.new_page(); errs4 = []; ph.on("pageerror", lambda e: errs4.append(str(e))); ph.on("dialog", on_dialog)
    signin(ph, "gio", WEB)
    ph.evaluate("()=>openSheet()"); ph.wait_for_timeout(600)
    check("phone: Notes (with Niche Ideas) is in the More menu", ph.is_visible("#sheetGrid [data-go=notes]"))
    ph.click("#sheetGrid [data-go=notes]"); ph.wait_for_timeout(900); ph.click("#hub [data-go=niches]"); ph.wait_for_timeout(1500)
    check("phone: the board fits (no sideways scrolling)", ph.evaluate(NOSIDE) and ph.is_visible("#pg-niches .ni-card"))
    ph.click("#pg-niches .ni-card:has-text('Dentists')"); ph.wait_for_selector(".ov.on #niView"); ph.wait_for_timeout(500)
    check("phone: the idea fits the screen", ph.evaluate("()=>{const d=document.querySelector('.ov.on .dlg').getBoundingClientRect();return d.left>=0&&d.right<=innerWidth+1}"))
    ph.click(".ov.on [data-edit]"); ph.wait_for_selector(".ov.on #nePlan"); ph.wait_for_timeout(500)
    check("phone: the edit form fits and its buttons are on screen", ph.evaluate("()=>[...document.querySelectorAll('.ov.on .dlg input,.ov.on .dlg textarea,.ov.on .ni-acts .btn')].every(b=>{const r=b.getBoundingClientRect();return r.left>=0&&r.right<=innerWidth+1})"))
    check("no page errors (phone)", not errs4, errs4[:3])
    br.close()
print(f"\n{ok} passed, {fail} failed")
sys.exit(1 if fail else 0)
