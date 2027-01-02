"""13.0: the money ledger in the real app. Before the 22nd database update every page works as it did; after it, Profits
becomes Money (overview, ledger, recurring, company card, calculator) and the dashboard, calendar, leaderboard and client
pages read the same records. Real Postgres with the real migrations (tests/pg/server.mjs), PC and phone. Made-up clients."""
import os, sys, tempfile, threading, time
os.environ["NO_PROXY"] = "127.0.0.1,localhost"; os.environ["no_proxy"] = "127.0.0.1,localhost"
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [os.path.join(HERE, "..", "backend"), HERE]
_HOME = os.environ.get("USERPROFILE", ""); os.environ["HOME"] = tempfile.mkdtemp(); os.environ["USERPROFILE"] = os.environ["HOME"]
import msg_harness
if not msg_harness.available(): print("0 passed, 0 failed (needs Node and tests/pg/node_modules)"); sys.exit(0)
from datetime import date, timedelta
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from fake_supabase import Fake
F = Fake(); os.environ["SUPABASE_URL"] = F.url; F.msg_url = msg_harness.start_pg_server(); F.fin_cap = False
ids = {n: F.add_user(n, n.title() + "123", "admin" if n == "james" else "employee") for n in ("gio", "james")}
for p in F.t["profiles"]: p["must_change_password"] = False
T = date.today(); ago = lambda n: (T - timedelta(days=n)).isoformat()
F.t["deals"].append(dict(id="d0000000-0000-4000-8000-000000000001", client="Old deal", upfront=0, monthly=125, months=0, closed_at=ago(70), first_bill=ago(70), notes="", owner_id=ids["gio"],
                         confirmed="", version=1, updated_at=F.now(), created_at=F.now()))
import leafline_backend as B
from playwright.sync_api import sync_playwright
ok = fail = 0
def check(l, c, x=""):
    global ok, fail
    if c: ok += 1; print("  PASS", l)
    else: fail += 1; print("  FAIL", l, x)
api = B.Api(); api._ready.set()
srv = ThreadingHTTPServer(("127.0.0.1", 0), BaseHTTPRequestHandler); port = srv.server_address[1]
srv.RequestHandlerClass = B.make_handler(api, port, "tok"); srv.daemon_threads = True; threading.Thread(target=srv.serve_forever, daemon=True).start()
def go(pg, v): pg.evaluate("v=>{document.querySelectorAll('.ov').forEach(x=>x.remove());return go(v,true)}", v); pg.wait_for_timeout(700)
def tab(pg, k): pg.click(f"[data-ft={k}]"); pg.wait_for_timeout(250)
def rpc(pg, fn, args): return pg.evaluate("([f,a])=>finRpc(f,a)", [fn, args])
def calc(pg): return pg.evaluate("()=>{const o=finCalc(FIN.data,cliToday());return o}")
def signin(pg, who):
    pg.wait_for_selector("#lgUser", state="visible", timeout=30000); pg.fill("#lgUser", who); pg.fill("#lgPass", who.title() + "123"); pg.press("#lgPass", "Enter")
ready = lambda pg: pg.wait_for_function("typeof S!=='undefined'&&S.ready&&S.me", timeout=60000)
with sync_playwright() as p:
    br = p.chromium.launch(executable_path=os.environ.get("LEAFLINE_CHROME", "/usr/bin/google-chrome"), args=["--no-sandbox"], env=dict(os.environ, USERPROFILE=_HOME) if _HOME else None)
    pg = br.new_page(viewport=dict(width=1366, height=900)); errs = []; pg.on("pageerror", lambda e: errs.append(str(e) + (e.stack or "")[:300]))
    U = f"http://127.0.0.1:{port}/?t=tok&nointro"; pg.goto(U); signin(pg, "james"); ready(pg); pg.wait_for_timeout(2500)
    print("1. before the database update"); pg.wait_for_function("()=>(S.deals||[]).length", timeout=30000); go(pg, "profits"); pg.wait_for_selector("#pg-profits [data-add]")
    check("Profits looks and works as before", pg.is_visible("#pg-profits [data-add]") and not pg.evaluate("()=>FIN.on") and "Old deal" in pg.inner_text("#pg-profits"))
    print("2. after it"); F.fin_cap = True; pg.evaluate("()=>finLoad(true)"); pg.wait_for_timeout(500)
    check("Money replaces Profits with its five parts", pg.evaluate("()=>[...document.querySelectorAll('[data-ft]')].map(b=>b.textContent).join()") == "Overview,Ledger,Recurring,Company card,Calculator", pg.inner_text("#pg-profits")[:200])
    check("the page and its tab are called Money", pg.inner_text("#title") == "Money" and "Money" in pg.inner_text("#hub .on"), pg.inner_text("#hub"))
    check("an old deal nobody confirmed brings in nothing", pg.evaluate("()=>S.stats.money.month.total") == 0 and calc(pg)["mrr"]["CAD"] == 0)
    C = {}
    for n, st in (("Maple", "active"), ("Oak", "pending"), ("Pine", "terminated"), ("Birch", "prospective"), ("Cedar US", "active")):
        C[n] = rpc(pg, "cli_save", {"p": {"name": n, "status": st}})["data"]["id"]
    pay = lambda **k: rpc(pg, "fin_save", {"p": dict(dict(kind="income", status="paid", verified=True, on_date=ago(0), description="Website", team_id=ids["gio"]), **k)})
    pay(client_id=C["Maple"], amount=405, parts=[dict(label="Panel", amount=375), dict(label="Domain", amount=30)]); pay(client_id=C["Pine"], amount=125, on_date=ago(60)); pay(client_id=C["Cedar US"], amount=150, currency="USD", team_id=ids["james"])
    pay(client_id=C["Oak"], amount=550, status="pending"); pay(client_id=C["Oak"], amount=500, on_date="")
    rpc(pg, "fin_rec_save", {"p": dict(client_id=C["Birch"], label="Platform", amount=800, status="prospective")})
    nx = (T.replace(day=28) + timedelta(days=4)).replace(day=1).isoformat()
    h = rpc(pg, "fin_rec_save", {"p": dict(client_id=C["Maple"], label="Hosting", amount=25, first_on=nx)})["data"]; rpc(pg, "fin_rec_save", {"p": dict(client_id=C["Maple"], label="Photo updates", amount=10, optional=True)})
    pg.evaluate("()=>finLoad(true)"); pg.wait_for_timeout(500); o = calc(pg)
    check("collected counts only received money, CAD and USD apart", o["got"] == dict(CAD=1030, USD=150), o["got"]); check("owed is kept apart", o["owed"]["CAD"] == 550 and o["earned"]["CAD"] == 1580, o["owed"])
    check("an ended contract's money is history inside collected", o["past"]["CAD"] == 125, o["past"]); check("possible plans never count as confirmed", o["mrr"]["CAD"] == 0 and o["mrrMaybe"]["CAD"] == 835, [o["mrr"], o["mrrMaybe"]])
    ym = T.isoformat()[:7]; check("this month has only what arrived this month", o["months"][ym] == dict(CAD=405, USD=150), o["months"]); check("money with no date is in no month, and the page says so", o["undated"]["CAD"] == 500 and "date isn't recorded" in pg.inner_text("#fnBody"))
    print("3. buttons: recurring"); tab(pg, "rec"); pg.click(f"[data-rec='{h['id']}'][data-act=on]"); pg.wait_for_selector("#foD"); check("the first bill keeps its date", pg.input_value("#foD") == nx); pg.click(".ov [data-ok]"); pg.wait_for_timeout(900); o = calc(pg)
    check("activating moves it to confirmed monthly, not to collected", o["mrr"]["CAD"] == 25 and o["got"]["CAD"] == 1030 and o["owed"]["CAD"] == 550, o["mrr"]); check("the next 12 months are 12 bills", o["sched"]["CAD"] == 300, o["sched"])
    pg.click(f"[data-rec='{h['id']}'][data-act=off]"); pg.fill("#faR", "Client left"); pg.click(".ov [data-ok]"); pg.wait_for_timeout(900); o = calc(pg); check("stopping it takes the future money away", o["mrr"]["CAD"] == 0 and o["sched"]["CAD"] == 0, o["sched"])
    print("4. buttons: owed and received"); tab(pg, "over"); pg.click("#fnBody [data-finpay]"); pg.click(".ov [data-ok]"); pg.wait_for_timeout(900); o = calc(pg); check("Received moves it from owed to collected, once", o["got"]["CAD"] == 1580 and o["owed"]["CAD"] == 0 and o["earned"]["CAD"] == 1580, o["got"])
    print("5. buttons: adding a cost, a repayment and a duplicate"); tab(pg, "card"); pg.click("[data-fadd=exp]"); pg.fill("#feD", "Lunch"); pg.fill("#feA", "$40"); pg.select_option("#feP", "personal"); pg.click(".ov [data-ok]"); pg.wait_for_timeout(900)
    pg.click("[data-fadd=exp]"); pg.fill("#feD", "Domain"); pg.fill("#feA", "30"); pg.click(".ov [data-ok]"); pg.wait_for_timeout(900); o = calc(pg); check("costs are split into business and personal", o["exp"]["CAD"] == 70 and o["biz"]["CAD"] == 30 and o["pers"]["CAD"] == 40, [o["biz"], o["pers"]])
    pg.click("[data-fadd=exp]"); pg.fill("#feD", "Domain"); pg.fill("#feA", "30"); pg.click(".ov [data-ok]"); pg.wait_for_timeout(700); check("the same cost twice is stopped", "already recorded" in pg.inner_text(".ov .fn-err")); pg.click(".ov [data-x]"); pg.wait_for_timeout(400)
    pg.click("#fnBal"); pg.fill("#fb_original_funds", "1000"); pg.fill("#fb_bank_funds", "400"); pg.fill("#fb_card_balance", "90"); pg.fill("#fb_credit_limit", "5000"); pg.click(".ov [data-ok]"); pg.wait_for_timeout(600); check("balances need a reason", "why" in pg.inner_text(".ov .fn-err"))
    n0 = pg.evaluate("()=>FIN.data.entries.length"); pg.fill("#fb_r", "Checked the bank"); pg.click(".ov [data-ok]"); pg.wait_for_timeout(900); o = calc(pg); check("new balances, no new transactions", o["need"] == 600 and pg.evaluate("()=>FIN.data.entries.length") == n0, o["need"]); t = pg.inner_text("#fnBody")
    check("the card limit is shown but never counted", "$5,000" in t and "not money we have" in t)
    pg.click("[data-fadd=back]"); pg.fill("#feD", "Paid back"); pg.fill("#feA", "100"); pg.click(".ov [data-ok]"); pg.wait_for_timeout(900); o = calc(pg); check("a repayment lowers what's left to repay", o["need"] == 500 and o["back"] == 100, o["need"])
    rpc(pg, "fin_card_save", {"p": dict(bank_funds=500, reason="Now in the bank")}); pg.evaluate("()=>finLoad(true)"); pg.wait_for_timeout(500); o = calc(pg); check("once the bank figure includes it, it isn't taken off twice", o["need"] == 500 and o["back"] == 100, o["need"])
    pg.click("#fnHist"); pg.wait_for_selector(".fn-hist"); t = pg.inner_text(".fn-hist"); check("the history shows old and new figures, who and why", "In the bank: 400 → 500" in t and "James" in t and "Now in the bank" in t, t[:300]); pg.click(".ov [data-x]"); pg.wait_for_timeout(400)
    print("6. the calculator"); tab(pg, "calc"); pg.fill("#fc_orig", "2000"); check("it works things out while you type", pg.inner_text("#fcRes") == "$1,500" and "nothing is saved" in pg.inner_text("#fcHow"), pg.inner_text("#fcRes")); pg.click("#fcReset"); pg.wait_for_timeout(300); check("...and goes back to the real figures", pg.inner_text("#fcRes") == "$500")
    print("7. correcting, refunding, voiding"); tab(pg, "ledger"); pg.fill("#fnQ", "maple"); pg.click("#fnList [data-fin]"); check("a payment shows what it was made of", "Panel: $375" in pg.inner_text(".ov")); pg.click(".ov [data-r]"); pg.wait_for_selector("#faA"); pg.fill("#faA", "5"); pg.fill("#faR", "Overpaid"); pg.click(".ov [data-ok]"); pg.wait_for_timeout(900); o = calc(pg); check("a refund comes off collected", o["got"]["CAD"] == 1575, o["got"])
    print("8. the rest of the app agrees"); go(pg, "dash"); t = pg.inner_text(".mtile"); m = calc(pg)["months"][ym]["CAD"]; check("the dashboard shows the same month", pg.evaluate("()=>S.stats.money.month.made") == m and "owed to us" in t, t)
    pg.evaluate("()=>ensureBoard(true)"); pg.wait_for_timeout(900); r = pg.evaluate("()=>{const t=cliToday(),x=tally(B.data,'2000-01-01',t);return Object.fromEntries(B.data.people.map(p=>[p.name,[x[p.id].money,x[p.id].sales]]))}")
    check("sales go to the person who made them (USD not mixed into CAD)", r["Gio"] == [1575, 3] and r["James"] == [0, 1], r)
    go(pg, "clients"); t = pg.inner_text("#pg-clients"); check("ended contracts leave the client list but can be found", "Pine" not in t and "Maple" in t and pg.evaluate("()=>CLI.list.some(c=>c.name==='Pine')")); check("a US client shows US dollars", "US$150" in t, t[:400])
    for tb in ("over", "svc", "money", "act"): pg.evaluate("([i,t])=>cliOpen(i,t)", [C["Maple"], tb]); pg.wait_for_timeout(600)
    pg.evaluate("i=>cliOpen(i,'money')", C["Maple"]); pg.wait_for_timeout(600); check("the client page lists the same payment", "$405" in pg.inner_text("#pg-clients"))
    pg.evaluate("()=>cliEdit(CLI.list.find(c=>c.name==='Maple'))"); pg.wait_for_selector("#ceName"); pg.click("[data-more=client]>summary"); pg.select_option("#ceSa", ids["gio"]); pg.select_option("#ceDe", ids["james"]); pg.fill("#ceSv", "Website"); pg.click(".ov [data-ok]"); pg.wait_for_timeout(1000)
    c = pg.evaluate("()=>CLI.list.find(c=>c.name==='Maple')"); check("who sold it and who does the work are saved apart", c["sales_id"] == ids["gio"] and c["delivery_id"] == ids["james"] and c["service"] == "Website", c)
    go(pg, "calendar"); check("the calendar drops the old deal's bills", not pg.evaluate("()=>S.cal.data.items.some(i=>i.title==='Old deal')") and pg.evaluate("()=>S.cal.data.items.some(i=>i.title==='Maple')")); go(pg, "team"); check("the Team page loads", pg.is_visible(".tm-tiles"))
    print("9. a teammate"); cx = br.new_context(viewport=dict(width=390, height=844), is_mobile=True, has_touch=True); ph = cx.new_page(); ph.on("pageerror", lambda e: errs.append("phone " + str(e)))
    ph.goto(U); ready(ph); ph.wait_for_timeout(1500)
    for v in ("profits",):
        go(ph, v)
        for k in ("over", "ledger", "rec", "card", "calc"): tab(ph, k); check(f"phone, {k}: nothing sticks out sideways", ph.evaluate("()=>document.documentElement.scrollWidth<=innerWidth+1&&document.querySelector('.page.on').scrollWidth<=document.querySelector('.page.on').clientWidth+1"))
    tok = pg.evaluate("()=>1"); g = F.tokens
    import urllib.request, json
    t = json.loads(urllib.request.urlopen(urllib.request.Request(F.url + "/auth/v1/token?grant_type=password", data=json.dumps(dict(email="gio@leaflineweb.com", password="Gio123")).encode(), headers={"Content-Type": "application/json"})).read())["access_token"]
    d = json.loads(urllib.request.urlopen(urllib.request.Request(F.url + "/rest/v1/rpc/fin_get", data=b"{}", headers={"Content-Type": "application/json", "Authorization": "Bearer " + t})).read())
    check("a teammate's app never receives the card, repayments or personal spending", d["card"] is None and not any(e["kind"] == "repayment" or e["spend"] == "personal" for e in d["entries"]) and len(d["entries"]) > 3)
    pg.evaluate("d=>{d.entries.forEach(e=>e.amount=+e.amount);FIN.data=d;FIN.at=Date.now();FIN.tab='card';S.lastSig={}}", d); pg.evaluate("()=>go('profits',true)"); pg.wait_for_timeout(600)
    check("...and the page has no card or calculator for them", pg.evaluate("()=>[...document.querySelectorAll('[data-ft]')].length") == 3 and "Suggest a sale" in pg.inner_text("#pg-profits"))
    check("no page errors", not errs, errs[:3]); br.close()
print(f"\n{ok} passed, {fail} failed"); sys.stdout.flush(); os._exit(1 if fail else 0)
