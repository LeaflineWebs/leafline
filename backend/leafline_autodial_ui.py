"""Leafline auto dialer (12.4): go down the Find Leads list and call every business, one after another.

Press "Auto dial" on Find Leads. A full-screen card shows the next business (company, owner, phone, type, address,
rating, hours, notes) and then calls it. When you come back to the app after the call, the result card asks how it
went (No answer / Not interested / Interested / Meeting set up) with the owner's name and notes. A first "No answer"
calls the same business a second time straight away; a second "No answer" marks it "No answer". Then the next
business comes up and is called.

Phones only let a web page start a call right after a tap, so the next call starts from the tap on the result. If the
phone doesn't allow it, the card waits with a big Call button (one tap). On a computer (which can't place calls) the
Call button copies the number and "Log result" opens the result card, so the same list works with a phone beside you.

The list is saved on this device, so if the phone closes the page during a call, Leafline opens the result card for that
business when you come back. Marking uses the same database calls as the rest of Find Leads."""

AD_CSS = r'''
/* ================= Auto dialer (12.4) ================= */
#adBtn .ic{width:15px;height:15px}
/* under pop-ups (the "Called recently" check, the meeting time) so they show on top of it */
.adl{position:fixed;inset:0;z-index:65;display:grid;place-items:center;padding:20px;background:rgba(4,10,7,.62);-webkit-backdrop-filter:blur(8px);backdrop-filter:blur(8px);
  opacity:0;pointer-events:none;transition:opacity var(--d-pop,.25s) var(--e-out,ease)}
.adl.on{opacity:1;pointer-events:auto}
.adl .adc{width:min(560px,100%);max-height:calc(100dvh - 40px);overflow:auto;padding:22px;border-radius:28px;
  background:linear-gradient(180deg,var(--card2),var(--card));border:1px solid var(--line2,var(--line));box-shadow:var(--sh-lg,0 24px 50px rgba(0,0,0,.5)),var(--hi);
  transform:translateY(10px) scale(.98);transition:transform var(--d-pop,.25s) var(--e-spring,ease)}
.adl.on .adc{transform:none}
.ad-top{display:flex;align-items:center;gap:10px;margin-bottom:14px}
.ad-top .ad-pg{font-size:12.5px;font-weight:800;letter-spacing:.3px;color:var(--accent-hi);text-transform:uppercase}
.ad-top .ad-try{font-size:12px;font-weight:700;padding:3px 9px;border-radius:999px;background:var(--accent-soft);color:var(--accent-hi)}
.ad-top .ad-try.two{background:rgba(235,149,90,.18);color:#F4BC8F}
.ad-top span.sp{flex:1}
.ad-bar{height:4px;border-radius:2px;background:rgba(255,255,255,.07);overflow:hidden;margin:-4px 0 16px}.ad-bar i{display:block;height:100%;background:var(--accent);border-radius:2px;transition:width .4s var(--e-out,ease)}
.adl h2{font-size:22px;line-height:1.2;overflow-wrap:anywhere}
.adl .ad-sub{color:var(--muted);font-size:13.5px;margin-top:4px;overflow-wrap:anywhere}
.ad-facts{display:grid;grid-template-columns:1fr 1fr;gap:10px;margin:16px 0}
.ad-facts>div{padding:10px 12px;border-radius:14px;background:rgba(0,0,0,.18);border:1px solid var(--line);min-width:0}
.ad-facts .k{font-size:11px;font-weight:800;letter-spacing:.4px;text-transform:uppercase;color:var(--muted)}
.ad-facts .v{font-size:14.5px;font-weight:700;margin-top:3px;overflow-wrap:anywhere}
.ad-facts .adw{grid-column:1/-1}
.ad-facts .v.adnt{font-weight:500;font-size:13.5px;white-space:pre-wrap;color:var(--text2,var(--text))}
.ad-go{display:flex;align-items:center;justify-content:center;gap:10px;width:100%;height:58px;border-radius:20px;font-size:17px;font-weight:800;text-decoration:none;
  background:linear-gradient(160deg,var(--accent),var(--accent2));color:var(--accent-text);box-shadow:0 10px 22px rgba(0,0,0,.3),0 0 24px var(--glow-soft),var(--hi)}
.ad-go .ic{width:22px;height:22px}.ad-go:active{transform:scale(.97)}
.ad-cd{text-align:center;font-size:13.5px;color:var(--muted);margin-top:10px;min-height:20px}.ad-cd b{color:var(--accent-hi)}
.ad-row{display:flex;gap:8px;margin-top:12px;flex-wrap:wrap}.ad-row .btn{flex:1;justify-content:center;min-width:0}
.adl .sb{margin-top:6px}
.adl label.l{margin-top:12px}
.adl textarea.inp{width:100%;min-height:84px;resize:vertical;background:var(--bg)}
.adl .ad-err{color:#FF9AA0;font-size:13px;margin-top:8px;min-height:0}
.ad-q{font-size:15px;font-weight:700;margin:2px 0 10px}
/* paused / resume pill */
.adpill{position:fixed;left:50%;bottom:24px;z-index:58;transform:translate(-50%,20px);opacity:0;pointer-events:none;display:flex;align-items:center;gap:10px;max-width:calc(100vw - 28px);
  padding:8px 8px 8px 16px;border-radius:999px;background:var(--card2);border:1px solid var(--accent-line,var(--line));box-shadow:var(--sh-lg,0 18px 40px rgba(0,0,0,.5)),0 0 24px var(--glow-soft);
  transition:transform var(--d-pop,.25s) var(--e-spring,ease),opacity var(--d-pop,.25s)}
.adpill.on{transform:translate(-50%,0);opacity:1;pointer-events:auto}
.adpill span{font-size:13.5px;font-weight:600;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.adpill .btn{flex:none}
@media (max-width:860px){
  .adl{padding:0;place-items:stretch}
  .adl .adc{width:100%;max-height:none;height:100dvh;border-radius:0;border:0;padding:calc(16px + env(safe-area-inset-top)) 16px calc(18px + env(safe-area-inset-bottom));display:flex;flex-direction:column}
  .adl .adc>.ad-grow{flex:1}.adl .ad-facts{flex:none;align-content:start}
  /* toasts go to the top so they never cover the call button or the countdown */
  body.adlopen .toast{bottom:auto;top:calc(10px + env(safe-area-inset-top))}
  .adl .sb{grid-template-columns:1fr 1fr}.adl .st{height:56px;font-size:14px}
  .adpill{bottom:calc(96px + env(safe-area-inset-bottom))}
}
'''

AD_JS = r'''
/* ================= Auto dialer (12.4) ================= */
const AD_KEY="lf_ad";
const AD={on:false,ids:[],snap:{},i:0,tries:{},phase:"",id:null,done:0,skipped:0,cdT:null,away:false,t:0,el:null,pill:null};
/* a business on the list: the live copy, or the copy taken at the start when another search is showing; gone once
   it's marked (it's then in Called Leads) */
const adLead=id=>S.find.find(x=>x.id===id)||((S.called||[]).some(x=>x.id===id)?null:AD.snap[id]||null);
function adSave(){try{if(!AD.on){localStorage.removeItem(AD_KEY);return}
  localStorage.setItem(AD_KEY,JSON.stringify({ids:AD.ids,snap:AD.snap,i:AD.i,tries:AD.tries,phase:AD.phase,id:AD.id,done:AD.done,skipped:AD.skipped,t:Date.now()}))}catch(e){}}
function adLoad(){try{const s=JSON.parse(localStorage.getItem(AD_KEY)||"null");if(!s||!Array.isArray(s.ids)||Date.now()-s.t>6*3600e3)return null;return s}catch(e){return null}}
function adEl(){if(AD.el&&AD.el.isConnected)return AD.el;const d=document.createElement("div");d.className="adl";d.id="adSheet";d.setAttribute("role","dialog");d.setAttribute("aria-modal","true");
  d.setAttribute("aria-label","Auto dial");d.innerHTML='<div class="adc"></div>';document.body.appendChild(d);return AD.el=d}
function adPill(){if(AD.pill&&AD.pill.isConnected)return AD.pill;const p=document.createElement("div");p.className="adpill";p.id="adPill";p.setAttribute("role","region");p.setAttribute("aria-label","Auto dial");
  p.innerHTML='<span></span><button type="button" class="btn sm pri" data-adgo>Keep dialing</button><button type="button" class="btn sm" data-adend>Stop</button>';document.body.appendChild(p);
  $("[data-adgo]",p).onclick=()=>{adHidePill();adNext(true)};$("[data-adend]",p).onclick=()=>{adHidePill();adStop()};return AD.pill=p}
function adHidePill(){if(AD.pill)AD.pill.classList.remove("on")}
function adShowPill(text){const p=adPill();$("span",p).textContent=text;p.classList.add("on")}
function adClose(){clearInterval(AD.cdT);AD.cdT=null;document.body.classList.remove("adlopen");if(AD.el){AD.el.classList.remove("on")}}
function adOpen(html,wire){const d=adEl(),c=$(".adc",d);c.innerHTML=html;hydrateIcons(c);wire&&wire(c);document.body.classList.add("adlopen");requestAnimationFrame(()=>d.classList.add("on"));
  const f=$("[data-adfocus]",c);f&&setTimeout(()=>f.focus({preventScroll:true}),80)}
const adLeft=()=>AD.ids.slice(AD.i).filter(id=>adLead(id)).length;
/* who to call: the businesses on the list right now (your search, filter and sort), the ones with a phone number */
function adQueue(){return visibleFind().filter(l=>telHref(l.phone)).map(l=>l.id)}
function adStart(){
  if(AD.on){adNext(false);return}
  const ids=adQueue();if(!ids.length)return toast("No businesses with a phone number on this list.",{bad:1});
  const first=S.active&&ids.includes(S.active)?S.active:ids[0];
  openModal(`<h2>Auto dial ${num(ids.length)} business${ids.length===1?"":"es"}?</h2>
    <p class="muted" style="margin:8px 0 14px;line-height:1.55;font-size:13.5px">Leafline goes down this list in order and calls each one. Before each call you see the company, the owner and your notes. After each call you mark how it went and add notes.<br><br>
    No answer? It calls them a second time. No answer again and they're marked <b>No answer</b>.${canCall()?"":"<br><br>This computer can't place calls: Call copies the number, so you can dial on your phone."}</p>
    <div class="ad-row" style="justify-content:flex-end"><button class="btn" data-x>Cancel</button>${first!==ids[0]?`<button class="btn" data-top>Start at the top</button>`:""}<button class="btn pri" data-adstart>${ic("phone")}Start</button></div>`,
  (ov,close)=>{$("[data-x]",ov).onclick=close;
    const go=from=>{close();setTimeout(()=>adNext(true),320);Object.assign(AD,{on:true,ids,snap:Object.fromEntries(ids.map(id=>[id,{...S.find.find(x=>x.id===id)}])),i:Math.max(0,ids.indexOf(from)),tries:{},phase:"",id:null,done:0,skipped:0});adSave()};
    $("[data-adstart]",ov).onclick=()=>go(first);const t=$("[data-top]",ov);if(t)t.onclick=()=>go(ids[0])});
}
/* the next business: show it, then call it. `tapped` = this runs straight after a tap, so the phone lets the page start the call */
function adNext(tapped){
  adHidePill();clearInterval(AD.cdT);AD.cdT=null;
  while(AD.i<AD.ids.length&&!adLead(AD.ids[AD.i]))AD.i++;      // marked by someone else (or on another screen) since
  if(AD.i>=AD.ids.length){adFinish();return}
  const l=adLead(AD.ids[AD.i]);AD.id=l.id;AD.phase="next";adSave();
  S.active=l.id;lastDetail=null;
  const n=AD.tries[l.id]||0,tot=AD.ids.length,pos=Math.min(AD.i+1,tot),has=v=>v&&v!==NA;
  const tel=telHref(l.phone);
  adOpen(`<div class="ad-top"><span class="ad-pg">Auto dial · ${pos} of ${tot}</span>${n?`<span class="ad-try two">2nd try</span>`:`<span class="ad-try">1st try</span>`}<span class="sp"></span><button type="button" class="btn sm" data-adstop>Stop</button></div>
    <div class="ad-bar"><i style="width:${Math.round((pos-1)/tot*100)}%"></i></div>
    <h2>${esc(l.name)}</h2><div class="ad-sub">${esc([l.btype,l.address].filter(has).join(" · "))}</div>
    <div class="ad-facts">
      <div><div class="k">Owner / contact</div><div class="v">${has(l.owner)?esc(l.owner):'<span class="muted">Not known</span>'}</div></div>
      <div><div class="k">Phone</div><div class="v">${esc(l.phone)}</div></div>
      <div><div class="k">Open now?</div><div class="v">${l.open==="open"?"Open now":l.open==="closed"?"Closed":"Hours N/A"}</div></div>
      <div><div class="k">Google rating</div><div class="v">${has(l.rating)?esc(l.rating)+" ★":NA}${has(l.reviews)?` <span class="muted" style="font-weight:500">(${esc(num(l.reviews))})</span>`:""}</div></div>
      ${has(l.email)?`<div class="adw"><div class="k">Email</div><div class="v">${esc(l.email)}</div></div>`:""}
      ${has(l.website)?`<div class="adw"><div class="k">Website</div><div class="v">${esc(String(l.website).replace(/^https?:\/\/(www\.)?/,"").replace(/\/$/,""))}</div></div>`:""}
      ${l.notes?`<div class="adw"><div class="k">Your notes</div><div class="v adnt">${esc(l.notes)}</div></div>`:""}
    </div>${typeof guardBanner==="function"?guardBanner(l):""}<div class="ad-grow"></div>
    <a class="ad-go tel" id="adCall" href="${esc(tel)}" data-ph="${esc(l.phone)}" data-adfocus>${ic("phone")}${canCall()?(n?"Call again":"Call now"):"Copy number"}</a>
    <div class="ad-cd" id="adCd" aria-live="polite"></div>
    <div class="ad-row"><button type="button" class="btn" data-adskip>Skip</button><button type="button" class="btn" data-adlog>${canCall()?"Log result":"I called, log result"}</button></div>`,
  c=>{$("[data-adstop]",c).onclick=adStop;$("[data-adskip]",c).onclick=()=>{AD.skipped++;AD.i++;adSave();adNext(true)};$("[data-adlog]",c).onclick=()=>adResult(true);
    $("#adCall",c).addEventListener("click",()=>{clearInterval(AD.cdT);AD.cdT=null;$("#adCd").textContent="";adCalling()})});
  /* dial by itself after a short look at the details, while the tap that got here still counts */
  const ua=navigator.userActivation;
  /* a business flagged "called recently" / "not interested" is never dialed by itself: Call asks first */
  const flagged=typeof PPkey==="function"&&typeof GUARD!=="undefined"&&(k=>k&&GUARD.key[k]&&!(GUARD.ack[k]&&Date.now()-GUARD.ack[k]<600000))(PPkey(l.phone));
  if(flagged)$("#adCd").textContent="Called recently or not interested. Tap Call to check.";
  if(tapped&&canCall()&&!flagged&&(!ua||ua.isActive)){let s=3;const cd=$("#adCd");
    const paint=()=>{cd.innerHTML=`Calling in <b>${s}</b>… <button type="button" class="btn sm" id="adHold" style="margin-left:8px">Wait</button>`;$("#adHold").onclick=()=>{clearInterval(AD.cdT);AD.cdT=null;cd.textContent="Tap Call when you're ready."}};
    paint();AD.cdT=setInterval(()=>{s--;if(s>0){paint();return}clearInterval(AD.cdT);AD.cdT=null;
      if(!AD.on||AD.phase!=="next"||AD.id!==l.id)return;
      if(ua&&!ua.isActive){cd.textContent="Tap Call to dial.";return}
      cd.textContent="Calling…";adCalling();adDial(tel);
      setTimeout(()=>{if(AD.phase==="calling"&&!AD.away&&!document.hidden){AD.phase="next";adSave();cd.textContent="Tap Call to dial."}},2500)},1000)}
}
/* starts the call (the phone asks or dials) */
function adDial(tel){location.href=tel}
function adCalling(){AD.phase="calling";AD.away=false;AD.t=Date.now();adSave();if(!canCall())setTimeout(()=>{if(AD.phase==="calling"&&AD.on)adResult(false)},400)}
document.addEventListener("visibilitychange",()=>{if(!AD.on)return;
  if(document.hidden){if(AD.phase==="calling")AD.away=true;return}
  if(AD.phase==="calling"&&AD.away){AD.away=false;setTimeout(()=>{if(AD.on&&AD.phase!=="result")adResult(false)},450)}});
/* how did it go */
function adResult(){
  clearInterval(AD.cdT);AD.cdT=null;adHidePill();
  const l=adLead(AD.id);if(!l){AD.i++;adSave();adNext(false);return}
  AD.phase="result";adSave();
  const n=AD.tries[l.id]||0,has=v=>v&&v!==NA;
  adOpen(`<div class="ad-top"><span class="ad-pg">Auto dial · ${Math.min(AD.i+1,AD.ids.length)} of ${AD.ids.length}</span>${n?`<span class="ad-try two">2nd try</span>`:`<span class="ad-try">1st try</span>`}<span class="sp"></span><button type="button" class="btn sm" data-adstop>Stop</button></div>
    <h2>${esc(l.name)}</h2><div class="ad-sub">${esc(l.phone)}</div>
    <div class="ad-q" style="margin-top:14px">How did the call go?</div>
    <div class="sb">${ORDER.map(k=>`<button class="st ${ST[k].cls}" data-adres="${k}">${k==="orange"&&!n?"No answer (call again)":ST[k].label}</button>`).join("")}</div>
    <label class="l" for="adOwner">Owner / contact</label><input class="inp" id="adOwner" maxlength="80" style="width:100%" value="${esc(has(l.owner)?l.owner:"")}" placeholder="N/A - type a name">
    <label class="l" for="adNotes">Call notes</label><textarea class="inp" id="adNotes" maxlength="2000" placeholder="What was said, when to call back...">${esc(l.notes||"")}</textarea>
    <div class="ad-err" id="adErr" role="alert"></div><div class="ad-grow"></div>
    <div class="ad-row"><button type="button" class="btn" data-adagain>${ic("phone")}Call again</button><button type="button" class="btn" data-adskip>Skip, don't mark</button></div>`,
  c=>{$("[data-adstop]",c).onclick=adStop;$("[data-adagain]",c).onclick=()=>{adNotesSave(l).then(()=>adNext(true))};
    $("[data-adskip]",c).onclick=async()=>{if(await adNotesSave(l)){AD.skipped++;AD.i++;adSave();adNext(true)}};
    $$("[data-adres]",c).forEach(b=>b.onclick=()=>adMark(l,b.dataset.adres,b))});
}
async function adNotesSave(l){
  const o=$("#adOwner"),nt=$("#adNotes");if(!o||!nt)return true;const ow=o.value.trim(),no=nt.value.trim();
  if((ow||NA)===l.owner&&no===(l.notes||""))return true;
  try{const r=await api("save_lead",l.id,ow,no,null);if(r&&r.ok===false){$("#adErr").textContent=r.error||"Couldn't save the notes.";return false}
    l.owner=(r&&r.owner)||ow||NA;l.notes=no;return true}catch(e){$("#adErr").textContent="Couldn't save the notes: "+e.message;return false}}
async function adMark(l,status,btn){
  if(AD.busy)return;AD.busy=true;$$("[data-adres]").forEach(b=>b.disabled=true);
  try{
    if(!(await adNotesSave(l)))return;
    const tries=(AD.tries[l.id]||0)+1;
    /* first "No answer": nothing is marked yet, the same business is called again straight away */
    if(status==="orange"&&tries<2){AD.tries[l.id]=tries;adSave();toast("No answer. Calling "+l.name+" a second time.");adNext(true);return}
    const snap={...l};
    try{const r=await api("mark",[l.id],status);if(r&&r.ok===false)throw new Error(r.error||"Couldn't mark it")}
    catch(e){$("#adErr").textContent="Couldn't mark it: "+e.message;return}
    delete AD.tries[l.id];AD.done++;AD.i++;adSave();
    S.find=S.find.filter(x=>x.id!==l.id);delete AD.snap[l.id];logNote(`${l.name} marked "${ST[status].label}" (auto dial)`);
    await reload();
    if(status==="orange"){autoFollow("no_answer",[snap]).catch(()=>{});adNext(true);return}
    if(status==="red"){toast(l.name+": "+ST.red.label);adNext(true);return}
    /* Interested / Meeting: set the follow-up or the meeting time first, then keep going */
    adClose();const nx=AD.ids.slice(AD.i).map(adLead).find(Boolean);
    adShowPill(nx?"Next: "+nx.name:"That was the last one");
    if(status==="green")meetingModal([l.id]);else autoFollow("interested",[snap]).catch(()=>{});
  }finally{AD.busy=false;$$("[data-adres]").forEach(b=>b.disabled=false)}
}
function adFinish(){const d=AD.done,s=AD.skipped;AD.on=false;adSave();adClose();adHidePill();reload();
  alertBox("Auto dial finished",`You went through the whole list.\n\n${d} marked${s?`, ${s} skipped`:""}.`)}
function adStop(){if(!AD.on){adClose();return}const d=AD.done;AD.on=false;AD.phase="";adSave();adClose();adHidePill();reload();
  toast(d?`Auto dial stopped. ${d} marked.`:"Auto dial stopped.")}
/* the button on Find Leads */
(function(){const tools=$("#pg-find .tools");if(!tools||$("#adBtn"))return;const b=document.createElement("button");b.className="chip";b.id="adBtn";b.type="button";
  b.title="Call every business on this list, one after another";b.innerHTML=`${ic("phone")}<span>Auto dial</span>`;const ex=$("#fExport");tools.insertBefore(b,ex?ex.nextSibling:null);
  b.onclick=adStart})();
/* came back to the app (the page may have been closed during a call): pick up where the list was */
function adResume(){if(AD.on||!S.ready)return;const s=adLoad();if(!s)return;
  Object.assign(AD,{on:true,ids:s.ids,snap:s.snap||{},i:s.i,tries:s.tries||{},phase:s.phase,id:s.id,done:s.done||0,skipped:s.skipped||0});
  if(s.phase==="calling"||s.phase==="result"){if(S.page!=="find")go("find");adResult()}
  else{const nx=AD.ids.slice(AD.i).map(adLead).find(Boolean);adShowPill(nx?"Auto dial: next "+nx.name:"Auto dial")}}
{let tries=0;const t=setInterval(()=>{if(++tries>120){clearInterval(t);return}if(S.ready&&S.me&&Array.isArray(S.called)){clearInterval(t);setTimeout(adResume,600)}},500)}
document.addEventListener("keydown",e=>{if(e.key==="Escape"&&AD.el&&AD.el.classList.contains("on")&&!$(".ov.on")){e.preventDefault();adStop()}});
'''


def inject(ui):
    """Adds the auto dialer to the shared page."""
    css_at, js_at = "</style>\n</head>", "</script>\n</body>"
    assert ui.count(css_at) == 1 and ui.count(js_at) == 1
    return ui.replace(css_at, AD_CSS + css_at, 1).replace(js_at, AD_JS + js_at, 1)
