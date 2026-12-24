"""12.4: Auto dial. Find Leads > Auto dial goes down the list and calls every business: the details card before each
call, the result card after it (owner + notes), a second call after the first No answer, "No answer" after the second,
Not interested / Interested / Meeting set up, Skip, Stop, picking up after the page was closed mid-call, and the phone
layout. Runs the PC app (desktop engine), the website build and the website at phone size against the fake database."""
import os, sys, tempfile, threading, time, http.server, functools
from datetime import datetime, timezone, timedelta
os.environ["NO_PROXY"] = "127.0.0.1,localhost"; os.environ["no_proxy"] = "127.0.0.1,localhost"
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [os.path.join(HERE, "..", "backend"), os.path.join(HERE, "..", "tools"), HERE]
_BROWSER_HOME = os.environ.get("USERPROFILE", "")
os.environ["HOME"] = tempfile.mkdtemp(); os.environ["USERPROFILE"] = os.environ["HOME"]
from fake_supabase import Fake
F = Fake(); os.environ["SUPABASE_URL"] = F.url
ids = {n: F.add_user(n, n.title() + "123", "admin") for n in ("gio", "tim")}
for p in F.t["profiles"]: p["must_change_password"] = False
NOW = datetime.now(timezone.utc); iso = lambda d: d.isoformat()
def lead(i, name, phone, owner="N/A", notes="", reviews="50"):
    F.t["leads"].append(dict(id=i, name=name, phone=phone, owner_name=owner, email="N/A", rating="4.8", reviews=reviews, website="https://" + i.lower() + ".ca",
        address="1 King St, London ON", search="Roofers | London", btype="Roofer", hours="", status="none", notes=notes, enriched=False,
        added_at=iso(NOW - timedelta(days=3)), called_at=None, meeting_at=None, called_by=None, version=1, updated_at=F.now(), created_at=F.now(),
        phone_key="".join(c for c in phone if c.isdigit())[-10:]))
def seed(prefix):
    D = {"P": "010", "W": "020", "M": "030"}[prefix]
    lead(prefix + "1", prefix + " Maple Roofing", "(519) 555-" + D + "1", owner="Sam Lee", notes="Ask for Sam", reviews="90")
    lead(prefix + "2", prefix + " Oak Roofing", "519-555-" + D + "2", reviews="80")
    lead(prefix + "3", prefix + " Cedar Roofing", "519-555-" + D + "3", reviews="70")
    lead(prefix + "4", prefix + " Elm Roofing", "519-555-" + D + "4", reviews="60")
    lead(prefix + "5", prefix + " No Phone Roofing", "", reviews="50")
seed("P")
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
row = lambda i: next((l for l in F.t["leads"] if l["id"] == i), None)
NOSIDE = "()=>document.documentElement.scrollWidth<=innerWidth+1"

def signin(pg, who, base):
    pg.goto(base); pg.wait_for_selector("#lgUser", state="visible", timeout=30000)
    pg.fill("#lgUser", who); pg.fill("#lgPass", who.title() + "123"); pg.press("#lgPass", "Enter")
    pg.wait_for_function(f"typeof S!=='undefined'&&S.ready&&S.me&&S.me.username==='{who}'", timeout=60000)
    if "t=tok" in base:
        t0 = time.time()
        while api._sync.status["state"] != "synced" and time.time() - t0 < 20: time.sleep(.2)
    pg.evaluate("()=>document.querySelectorAll('.ov').forEach(x=>x.remove())"); pg.wait_for_timeout(300)

def find_all(pg, prefix):
    pg.evaluate("async()=>{go('find');S.scope='all';const s=document.querySelector('#scope');if(s){s.value='all';s.dispatchEvent(new Event('change'))}await reload()}")
    pg.fill("#gq", prefix + " "); pg.dispatch_event("#gq", "input"); pg.wait_for_timeout(900); pg.wait_for_selector("#adBtn", state="visible", timeout=10000)

def wait_status(i, st, secs=20):
    t0 = time.time()
    while time.time() - t0 < secs:
        r = row(i)
        if r and r["status"] == st: return True
        time.sleep(.25)
    return False

card = lambda pg: pg.text_content("#adSheet .adc") if pg.is_visible("#adSheet.on") else ""
CLOSE_OV = "()=>document.querySelectorAll('.ov').forEach(x=>x.remove())"
AWAY = "async()=>{Object.defineProperty(document,'hidden',{configurable:true,get:()=>true});document.dispatchEvent(new Event('visibilitychange'));await new Promise(r=>setTimeout(r,200));Object.defineProperty(document,'hidden',{configurable:true,get:()=>false});document.dispatchEvent(new Event('visibilitychange'))}"

def run(pg, prefix, errs, label):
    find_all(pg, prefix)
    check(f"Auto dial is on Find Leads ({label})", pg.is_visible("#adBtn") and "Auto dial" in pg.inner_text("#adBtn"), pg.evaluate("()=>{const b=document.querySelector('#adBtn');return b?[b.innerText,b.getBoundingClientRect().width,S.page]:'missing'}"))
    pg.click("#adBtn"); pg.wait_for_selector(".ov.on .dlg")
    t = pg.inner_text(".ov.on .dlg")
    check(f"it asks first, counting only businesses with a phone number ({label})", "Auto dial 4 businesses?" in t, t[:80])
    check(f"it explains the second call and the No answer rule ({label})", "second time" in t and "No answer" in t)
    pg.click(".ov.on [data-adstart]"); pg.wait_for_selector("#adSheet.on #adCall"); pg.wait_for_timeout(400)
    c = card(pg)
    check(f"the first card shows the business before the call: name, owner, phone, notes ({label})",
          prefix + " Maple Roofing" in c and "Sam Lee" in c and ("(519) 555-0101" in c or "(519) 555-0201" in c) and "Ask for Sam" in c, c[:200])
    check(f"it says where you are in the list and which try it is ({label})", "1 of 4" in c and "1st try" in c)
    check(f"a computer can't call, so Call copies the number ({label})", "Copy number" in pg.inner_text("#adCall"))
    pg.click("#adCall")
    pg.wait_for_selector("#adSheet.on [data-adres]", timeout=8000)
    c = card(pg)
    check(f"after Call, the result card asks how it went ({label})", "How did the call go?" in c and "No answer (call again)" in c)
    check(f"the result card has the owner and notes ready to edit ({label})", pg.input_value("#adOwner") == "Sam Lee" and pg.input_value("#adNotes") == "Ask for Sam")
    pg.fill("#adNotes", "Ask for Sam. Rang out")
    pg.click("[data-adres=orange]"); pg.wait_for_selector("#adSheet.on #adCall"); pg.wait_for_timeout(500)
    c = card(pg)
    check(f"first No answer: the same business comes up again for a second call ({label})", prefix + " Maple Roofing" in c and "2nd try" in c, c[:120])
    check(f"first No answer doesn't mark it yet ({label})", row(prefix + "1")["status"] == "none")
    pg.click("[data-adlog]"); pg.wait_for_selector("#adSheet.on [data-adres]")
    check(f"the second try's result card says plain No answer ({label})", "No answer (call again)" not in card(pg) and "No answer" in card(pg))
    pg.click("[data-adres=orange]"); pg.wait_for_timeout(300)
    check(f"second No answer marks it No answer ({label})", wait_status(prefix + "1", "orange"))
    t0 = time.time()
    while "Rang out" not in (row(prefix + "1")["notes"] or "") and time.time() - t0 < 15: time.sleep(.25)
    check(f"the notes were saved ({label})", "Rang out" in (row(prefix + "1")["notes"] or ""))
    pg.wait_for_selector("#adSheet.on #adCall"); pg.wait_for_timeout(500)
    c = card(pg)
    check(f"then the next business comes up ({label})", prefix + " Oak Roofing" in c and "2 of 4" in c and "1st try" in c, c[:120])
    check(f"no owner shows as Not known ({label})", "Not known" in c)
    pg.click("[data-adlog]"); pg.wait_for_selector("#adSheet.on [data-adres]"); pg.fill("#adOwner", "Pat Oak")
    pg.click("[data-adres=red]")
    check(f"Not interested marks it and saves the owner ({label})", wait_status(prefix + "2", "red") and row(prefix + "2")["owner_name"] == "Pat Oak")
    pg.wait_for_selector("#adSheet.on #adCall"); pg.wait_for_timeout(500)
    check(f"next: the third business ({label})", prefix + " Cedar Roofing" in card(pg))
    pg.click("[data-adskip]"); pg.wait_for_timeout(600)
    check(f"Skip moves on without marking ({label})", prefix + " Elm Roofing" in card(pg) and row(prefix + "3")["status"] == "none")
    pg.click("[data-adlog]"); pg.wait_for_selector("#adSheet.on [data-adres]"); pg.click("[data-adres=yellow]")
    check(f"Interested marks it ({label})", wait_status(prefix + "4", "yellow"))
    pg.wait_for_selector("#adPill.on", timeout=8000); pg.wait_for_timeout(500)
    check(f"after Interested the card steps aside for the follow-up, with a Keep dialing bar ({label})",
          not pg.is_visible("#adSheet.on") and "That was the last one" in pg.inner_text("#adPill"))
    pg.evaluate(CLOSE_OV); pg.click("#adPill [data-adgo]"); pg.wait_for_selector(".ov.on .dlg")
    t = pg.inner_text(".ov.on .dlg")
    check(f"at the end of the list it says so, with the count ({label})", "Auto dial finished" in t and "3 marked, 1 skipped" in t, t)
    check(f"the saved list is cleared at the end ({label})", pg.evaluate("()=>localStorage.getItem('lf_ad')") is None)
    pg.evaluate(CLOSE_OV)
    # a second round: only the skipped one is left; Meeting set up asks for the meeting time
    find_all(pg, prefix); pg.click("#adBtn"); pg.wait_for_selector(".ov.on .dlg")
    check(f"the next round has only the business still to call ({label})", "Auto dial 1 business?" in pg.inner_text(".ov.on .dlg"))
    pg.click(".ov.on [data-adstart]"); pg.wait_for_selector("#adSheet.on #adCall"); pg.click("[data-adlog]"); pg.wait_for_selector("#adSheet.on [data-adres]")
    pg.click("[data-adres=green]")
    check(f"Meeting set up marks it ({label})", wait_status(prefix + "3", "green"))
    pg.wait_for_selector(".ov.on .dlg", timeout=8000)
    check(f"and asks when the meeting is ({label})", "When is the meeting?" in pg.inner_text(".ov.on .dlg"))
    pg.evaluate(CLOSE_OV); pg.click("#adPill [data-adend]"); pg.wait_for_timeout(500)
    check(f"Stop ends it ({label})", not pg.is_visible("#adPill.on") and not pg.is_visible("#adSheet.on") and pg.evaluate("()=>!AD.on"))
    check(f"no page errors ({label})", not errs, errs[:3])

with sync_playwright() as p:
    br = p.chromium.launch(executable_path=os.environ.get("LEAFLINE_CHROME", "/usr/bin/google-chrome"), args=["--no-sandbox"], env=dict(os.environ, USERPROFILE=_BROWSER_HOME) if _BROWSER_HOME else None)
    pg = br.new_page(viewport={"width": 1440, "height": 900}); errs = []
    pg.on("pageerror", lambda e: errs.append(str(e) + " @ " + (e.stack or "")[:400]))
    ONLY = os.environ.get("ONLY", "")
    print("1. PC app (desktop engine)")
    signin(pg, "gio", f"http://127.0.0.1:{port}/?t=tok&nointro")
    if ONLY in ("", "pc"): run(pg, "P", errs, "PC")
    pg.close()

    print("2. website")
    seed("W")
    import build_web
    site = tempfile.mkdtemp(); build_web.build(site)
    class Q(http.server.SimpleHTTPRequestHandler):
        def log_message(s, *a): pass
    ws = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Q, directory=site)); threading.Thread(target=ws.serve_forever, daemon=True).start()
    WEB = f"http://127.0.0.1:{ws.server_address[1]}/?nointro"
    pg2 = br.new_page(viewport={"width": 1280, "height": 800}); errs2 = []; pg2.on("pageerror", lambda e: errs2.append(str(e)))
    signin(pg2, "tim", WEB)
    if ONLY in ("", "web"): run(pg2, "W", errs2, "website")
    pg2.close()

    print("3. phone")
    seed("M")
    ctx = br.new_context(viewport={"width": 390, "height": 844}, is_mobile=True, has_touch=True, device_scale_factor=2)
    ph = ctx.new_page(); errs3 = []; ph.on("pageerror", lambda e: errs3.append(str(e)))
    signin(ph, "gio", WEB); find_all(ph, "M")
    check("the phone can call", ph.evaluate("()=>canCall()"))
    check("Auto dial is on the phone's Find Leads", ph.is_visible("#adBtn"))
    ph.tap("#adBtn"); ph.wait_for_selector(".ov.on .dlg"); ph.tap(".ov.on [data-adstart]"); ph.wait_for_selector("#adSheet.on #adCall"); ph.wait_for_timeout(300)
    box = ph.evaluate("()=>{const r=document.querySelector('#adSheet .adc').getBoundingClientRect();return [r.left,r.top,r.width,r.height,innerWidth,innerHeight]}")
    check("on a phone the card fills the screen", box[0] == 0 and box[1] == 0 and abs(box[2] - box[4]) < 1 and abs(box[3] - box[5]) < 2, box)
    check("nothing runs off the side", ph.evaluate(NOSIDE))
    check("the call button says Call now", "Call now" in ph.inner_text("#adCall"))
    check("it counts down to the call after the tap", "Calling in" in ph.inner_text("#adCd"))
    ph.tap("#adHold"); ph.wait_for_timeout(1500)
    check("Wait stops the countdown", "Tap Call when you're ready" in ph.inner_text("#adCd") and ph.evaluate("()=>AD.phase") == "next")
    ph.evaluate("()=>{const a=document.querySelector('#adCall');a.addEventListener('click',e=>e.preventDefault(),{once:true})}")
    ph.tap("#adCall"); ph.wait_for_timeout(700)
    check("tapping Call starts the call", ph.evaluate("()=>AD.phase") == "calling", ph.evaluate("()=>[AD.phase,AD.on,document.querySelector('#adCd')?.textContent]"))
    ph.evaluate(AWAY); ph.wait_for_selector("#adSheet.on [data-adres]", timeout=5000)
    check("coming back from the call opens the result card", "How did the call go?" in card(ph))
    ph.screenshot(path=os.path.join(os.environ.get("SCR", tempfile.gettempdir()), "ad_phone_result.png"))
    ph.reload(); ph.wait_for_function("typeof S!=='undefined'&&S.ready&&S.me", timeout=60000)
    ph.wait_for_selector("#adSheet.on [data-adres]", timeout=20000)
    check("if the page was closed during the call, the result card opens again for that business", "M Maple Roofing" in card(ph))
    ph.tap("[data-adres=orange]"); ph.wait_for_selector("#adSheet.on #adCall"); ph.wait_for_timeout(300)
    check("first No answer on the phone: second try, counting down again", "2nd try" in card(ph) and "Call again" in ph.inner_text("#adCall") and "Calling in" in ph.inner_text("#adCd"))
    ph.screenshot(path=os.path.join(os.environ.get("SCR", tempfile.gettempdir()), "ad_phone_next.png"))
    ph.evaluate("()=>{window.__dialed=[];adDial=t=>window.__dialed.push(t)}")
    ph.wait_for_timeout(4000)
    check("after the countdown it dials the business by itself", ph.evaluate("()=>window.__dialed")==["tel:+15195550301"], ph.evaluate("()=>window.__dialed"))
    ph.wait_for_timeout(3000)
    check("if the phone doesn't start the call by itself, the card waits for a tap", ph.evaluate("()=>AD.on&&AD.phase==='next'") and "Tap Call" in ph.inner_text("#adCd"), ph.inner_text("#adCd"))
    ph.tap("[data-adstop]"); ph.wait_for_timeout(500)
    check("Stop closes it on the phone", not ph.is_visible("#adSheet.on") and ph.evaluate("()=>localStorage.getItem('lf_ad')") is None)
    check("Stop on the second try didn't mark anything", row("M1")["status"] == "none")
    check("no page errors (phone)", not errs3, errs3[:3])
    ctx.close(); br.close()

print(f"\n{ok} passed, {fail} failed")
sys.stdout.flush(); os._exit(1 if fail else 0)
