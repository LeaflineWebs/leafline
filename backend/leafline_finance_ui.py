"""Leafline money (13.0): the Profits tab becomes "Money": overview, ledger, recurring, the company card and a calculator.

Every figure is worked out here from the ledger (fin_entries, fin_recurring, fin_card); nothing is typed in by hand or
stored twice. The dashboard, leaderboard, calendar and client pages read the same records. The rules (who can see and
change what) live in the database: supabase/migrations/20270101000022_finance.sql. Until that update has been run, FIN.on
stays false and every page works exactly as before, from the deals."""

FIN_CSS = r'''
/* ================= Money (13.0) ================= */
.fn-tabs{display:flex;gap:10px;align-items:center;justify-content:space-between;flex-wrap:wrap}
.fn-tabs .cp-tabs{margin:0}
.fn-2{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:14px;margin-top:14px;align-items:start}
.fn-c{padding:16px 18px;min-width:0}.fn-c>h3,.fn-h{display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin:0 0 8px}
.fn-c.wide{margin-top:14px}
.fn-l{display:grid;grid-template-columns:minmax(0,1fr) auto;gap:2px 14px;padding:9px 0;border-bottom:1px solid var(--line);font-size:14px}
.fn-l:last-child{border-bottom:none}.fn-l b{font-variant-numeric:tabular-nums;text-align:right}.fn-l small{grid-column:1/-1;color:var(--muted);font-size:12px;line-height:1.4}
.fn-l span i{display:inline-block;width:9px;height:9px;border-radius:50%;margin-right:8px;vertical-align:1px}
.fn-g{color:#5BE39A}.fn-y{color:#EBC15C}.fn-m{color:#A9B8F5}.fn-o{color:var(--muted)}.fn-r{color:#FF9AA0}
i.fn-g{background:#5BE39A}i.fn-y{background:#EBC15C}i.fn-m{background:transparent;box-shadow:inset 0 0 0 2px #A9B8F5}i.fn-o{background:#7d8a83}i.fn-r{background:#FF9AA0}
.fn-row{display:grid;grid-template-columns:minmax(0,1fr) auto;gap:4px 14px;padding:12px 14px;border-radius:14px;background:rgba(0,0,0,.14);border:1px solid var(--line);align-items:center;text-align:left;width:100%;color:inherit}
button.fn-row{cursor:pointer}button.fn-row:hover{border-color:var(--accent-line)}
.fn-row b{display:block;font-size:14px;overflow-wrap:anywhere}.fn-row small{display:block;font-size:12.5px;color:var(--muted);overflow-wrap:anywhere;margin-top:1px}
.fn-row .am{text-align:right;font-weight:800;font-variant-numeric:tabular-nums;white-space:nowrap}.fn-row .am small{font-weight:600}.fn-row .am small.fn-g{color:#5BE39A}.fn-row .am small.fn-y{color:#EBC15C}.fn-row .am small.fn-m{color:#A9B8F5}.fn-row .am small.fn-r{color:#FF9AA0}
@media (min-width:861px){.fn-row:has(.ra){grid-template-columns:minmax(0,1fr) auto auto}.fn-row:has(.ra) .ra{grid-column:auto;margin-left:6px;min-width:190px}}
.fn-row .ra{grid-column:1/-1;display:flex;gap:6px;flex-wrap:wrap;justify-content:flex-end}
.fn-rows{display:flex;flex-direction:column;gap:6px}.fn-row.off{opacity:.6}
.fn-note{font-size:13px;line-height:1.5;color:var(--text2);padding:11px 14px;border-radius:14px;background:rgba(235,193,92,.09);border:1px solid rgba(235,193,92,.28);margin-top:14px}
.fn-bar{display:flex;gap:8px;flex-wrap:wrap;margin:14px 0 12px}.fn-bar .inp{flex:1 1 220px;min-width:0}.fn-bar select{height:42px;min-width:0}
.fn-calc .inp,.fn-2 .inp{width:100%}.fn-acts .btn[hidden]{display:none}.fn-calc{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px}.fn-res{margin-top:14px;padding:16px 18px;border-radius:18px;background:rgba(0,0,0,.18);border:1px solid var(--line)}
.fn-res b{display:block;font-size:32px;font-weight:800;font-variant-numeric:tabular-nums}.fn-res small{color:var(--text2);font-size:13px;line-height:1.5}
.fn-src{font-size:11.5px;color:var(--muted);font-weight:600;margin-top:4px;display:block}
.fn-hist{max-height:50vh;overflow:auto}.fn-hist>div{padding:10px 0;border-bottom:1px solid var(--line);font-size:13px;line-height:1.5}.fn-hist small{display:block;color:var(--muted)}
.fn-chk{display:flex;gap:9px;align-items:center;font-size:13.5px;min-height:42px}.fn-err{color:#FF9AA0;font-size:13px;min-height:18px;margin-top:8px}
.fn-acts{display:flex;gap:8px;flex-wrap:wrap;justify-content:flex-end;margin-top:14px}
.cl-st.s-prospective{color:#A9B8F5;background:rgba(169,184,245,.1);border-color:rgba(169,184,245,.3)}.cl-st.s-approved{color:#8FC7F0;background:rgba(143,199,240,.1);border-color:rgba(143,199,240,.3)}
.cl-st.s-terminated{color:#FF9AA0;background:rgba(255,120,120,.08);border-color:rgba(255,120,120,.25)}
@media (max-width:860px){.fn-2,.fn-calc{grid-template-columns:minmax(0,1fr)}.fn-tabs .cp-tabs{width:100%;flex-wrap:nowrap}.fn-tabs .cp-tabs button{flex:1 1 auto;justify-content:center;padding:0 4px;font-size:12.5px;min-width:0}.fn-pc{display:none}.fn-card{text-transform:capitalize}.fn-tabs>.btn{width:100%;justify-content:center}.fn-acts .btn{flex:1 1 auto;justify-content:center}}
'''

FIN_JS = r'''
/* ================= Money (13.0) =================
   FIN.on is true once the 22nd database update has been run. All totals come from finCalc(), from the ledger rows. */
var FIN={on:localStorage.getItem("lf_fin")==="1",data:null,at:0,loading:null,err:"",tab:"over",q:"",kind:"all",st:"all",cur:"all",calc:{}};
const FIN_TAB={over:"Overview",ledger:"Ledger",rec:"Recurring",card:"Company card",calc:"Calculator"};
const FIN_KIND={income:"Client payment",funds:"Other money in",expense:"Expense",repayment:"Repayment",refund:"Refund"};
const FIN_CLASS={one_time:"One-time",recurring:"Monthly",annual:"Yearly",optional:"Optional extra"};
const FIN_CAT=["Software","Hosting","Domains","Marketing","Operating","Other"];
const FIN_WAY={"":"Not recorded",company_card:"Company card",bank:"Bank",etransfer:"e-Transfer",cash:"Cash",other:"Other"};
const FIN_SRC={manual:"Typed in",invoice:"Invoice",recurring:"Recurring charge",import:"Copied from the old records"};
const CLI_PAST=["terminated","inactive","completed"];
const r2=n=>Math.round(n*100)/100;
const fusd=(n,cur)=>(cur==="USD"?(n<0?"\u2212":"")+"US"+usd(Math.abs(n)):usd(n));
const fboth=o=>!o.CAD&&o.USD?fusd(o.USD,"USD"):usd(o.CAD)+(o.USD?" + "+fusd(o.USD,"USD"):"");
const finAdd=(o,e,s=1)=>{o[e.currency]=r2((o[e.currency]||0)+s*e.amount);return o};
const finErr=r=>r&&r.offline?"You're offline. Try again when you're back online.":String((r&&r.error)||"Something went wrong.").replace(/^.*?ERROR:\s*/,"");
async function finRpc(fn,args){try{return (await api("sb_rpc",fn,args||{}))||{ok:false}}catch(e){return {ok:false,error:e.message}}}
const finClient=id=>(CLI.list||[]).find(c=>c.id===id)||null;
const finName=e=>{const c=finClient(e.client_id);return c?c.name:""};
const finWho=id=>{if(!id)return "";const t=teamList().find(x=>x[0]===id),p=t?null:(S.people||[]).find(x=>x.id===id);return t?t[1]:p?p.display_name:"Former teammate"};
const finGone=id=>{const c=id&&finClient(id);return !!(c&&c.archived_at)};
function finStatuses(){Object.keys(CLI_ST).forEach(k=>delete CLI_ST[k]);Object.assign(CLI_ST,{active:"Active",pending:"Pending payment",prospective:"Prospective",approved:"Approved, needs details",terminated:"Contract ended",inactive:"Inactive",completed:"Completed"});finName_("Money")}
function finName_(n){TITLES.profits=n;HUBS.forEach(h=>h.forEach(x=>{if(x[0]==="profits")x[1]=n}));if(S.page){paintHub();if(S.page==="profits")$("#title").textContent=n}}
if(FIN.on)finStatuses();

function finLoad(force){
  if(!S.me)return Promise.resolve(false);
  if(!force&&FIN.at&&Date.now()-FIN.at<60000)return Promise.resolve(FIN.on);
  if(FIN.loading)return FIN.loading;
  FIN.loading=Promise.all([finRpc("fin_get"),cliLoad(!!force)]).then(([r])=>{
    const was=JSON.stringify([FIN.on,FIN.data]);
    if(r.ok&&r.data&&Array.isArray(r.data.entries)){const d=r.data;d.entries.forEach(e=>e.amount=+e.amount);d.recurring.forEach(e=>e.amount=+e.amount);
      if(!FIN.on){FIN.on=true;finStatuses();try{localStorage.setItem("lf_fin","1")}catch(e){}}
      FIN.data=d;FIN.err="";FIN.at=Date.now()}
    else if(r.missing){FIN.at=Date.now();if(FIN.on){FIN.on=false;FIN.data=null;finName_("Profits");localStorage.removeItem("lf_fin")}}
    else FIN.err=finErr(r);
    if(JSON.stringify([FIN.on,FIN.data])!==was)finChanged();
    return FIN.on}).finally(()=>{FIN.loading=null});
  return FIN.loading;
}
function finChanged(){
  if(FIN.on){COSTS.missing=false;COSTS.list=finCosts()}
  S.stats=finStats(S.stats);S.lastSig={};
  if(S.page==="dash")renderDash(true);else if(S.page==="profits")renderProfits(true);else if(S.page==="calendar")renderCalendar(true);
  else if(S.page==="clients"){const pg=$("#pg-clients");if(pg)pg.dataset.sig="";renderClients(true)}
  if(B.data){B.badges=computeBadges(B.data);paintBadges();if(S.page==="board")drawRanks(false)}
}
const finRefresh=()=>finLoad(true);
/* costs in the shape the dashboard and leaderboard already use. Canadian dollars only; personal spending isn't a business cost */
const finCosts=()=>((FIN.data||{}).entries||[]).filter(e=>e.kind==="expense"&&e.status!=="void"&&e.spend!=="personal"&&e.currency==="CAD").map(e=>({id:e.id,label:e.description,amount:e.amount,spent_on:e.on_date||"",charged_to:e.team_id,charged_name:finWho(e.team_id)}));

/* the k-th bill of a charge; the 31st becomes the last day of a short month (same rule as the database) */
function finBill(first,every,k){const [y,m,d]=first.split("-").map(Number),t=y*12+m-1+k*(every==="year"?12:1),yy=Math.floor(t/12),mm=t%12,n=new Date(yy,mm+1,0).getDate();return `${yy}-${String(mm+1).padStart(2,"0")}-${String(Math.min(d,n)).padStart(2,"0")}`}
function finNextBill(r,today){if(!r.first_on)return "";for(let k=0;k<1300;k++){const d=finBill(r.first_on,r.every,k);if(d>=today)return d}return ""}
const finGot=e=>e.kind==="income"&&e.status==="paid"&&e.verified;
const finBack=e=>e.kind==="refund"&&e.status==="paid"&&e.verified;
/* a bill from a recurring charge is "scheduled" until its day comes; anything else unpaid is owed now */
const finLater=(e,today)=>!!e.recurring_id&&e.due_date>today;
function finCalc(d,today){
  const Z=()=>({CAD:0,USD:0}),o={got:Z(),owed:Z(),once:Z(),unver:Z(),maybe:Z(),past:Z(),sched:Z(),undated:Z(),mrr:Z(),mrrMaybe:Z(),yearly:Z(),exp:Z(),biz:Z(),pers:Z(),unsorted:Z(),back:0,backNew:0,owedList:[],nOverdue:0,months:{}};
  const live=d.entries.filter(e=>e.status!=="void"),yr=finBill(today,"year",1),have=new Set();
  for(const e of live){
    if(e.recurring_id&&e.due_date)have.add(e.recurring_id+e.due_date);
    if(finGot(e)||finBack(e)){const s=finGot(e)?1:-1,c=finClient(e.client_id);finAdd(o.got,e,s);if(e.class==="one_time")finAdd(o.once,e,s);if(c&&CLI_PAST.concat(c.archived_at?[c.status]:[]).includes(c.status))finAdd(o.past,e,s);
      if(e.on_date)finAdd(o.months[e.on_date.slice(0,7)]=o.months[e.on_date.slice(0,7)]||Z(),e,s);else finAdd(o.undated,e,s)}
    else if(e.kind==="income"&&e.status==="paid")finAdd(o.unver,e);
    else if(e.kind==="income"&&e.status==="potential")finAdd(o.maybe,e);
    else if(e.kind==="income"&&e.status==="pending"&&!finGone(e.client_id)){if(finLater(e,today)){if(e.due_date<=yr)finAdd(o.sched,e)}else{finAdd(o.owed,e);o.owedList.push(e);if(e.due_date&&e.due_date<today)o.nOverdue++}}
    else if(e.kind==="expense"){finAdd(o.exp,e);finAdd(e.spend==="business"?o.biz:e.spend==="personal"?o.pers:o.unsorted,e)}
    else if(e.kind==="repayment"&&e.verified&&e.currency==="CAD"){o.back=r2(o.back+e.amount);if(!e.in_balance)o.backNew=r2(o.backNew+e.amount)}
  }
  o.started="";
  for(const r of d.recurring){if(r.status==="cancelled"||finGone(r.client_id))continue;
    if(r.status==="active"){finAdd(r.every==="year"?o.yearly:o.mrr,r);if(r.every==="month"&&r.first_on>today&&(!o.started||r.first_on<o.started))o.started=r.first_on;
      for(let k=0;k<1300;k++){const day=finBill(r.first_on,r.every,k);if(day>yr)break;if(day>today&&!have.has(r.id+day))finAdd(o.sched,r)}}
    else if(r.every==="month")finAdd(o.mrrMaybe,r)}
  o.earned={CAD:r2(o.got.CAD+o.owed.CAD),USD:r2(o.got.USD+o.owed.USD)};
  const c=d.card;if(c){o.orig=+c.original_funds;o.bank=+c.bank_funds;o.card=+c.card_balance;o.need=finNeed(o.orig,o.bank,o.backNew)}
  o.owedList.sort((a,b)=>(a.due_date||"9999").localeCompare(b.due_date||"9999")||finName(a).localeCompare(finName(b)));
  return o;
}
/* Original funds - what is in the bank now - repayments that aren't in that bank figure yet */
const finNeed=(orig,bank,back)=>r2(orig-bank-back);
/* the shape the dashboard tile and the "Did these happen?" window already use */
function finMoney(d,today){
  const ym=today.slice(0,7),[y,m]=ym.split("-").map(Number),n=new Date(y,m,0).getDate(),all=new Array(n).fill(0),made=new Array(n).fill(0),o=finCalc(d,today);
  for(const e of d.entries){if(e.status==="void"||e.currency!=="CAD")continue;
    if((finGot(e)||finBack(e))&&(e.on_date||"").slice(0,7)===ym){const i=+e.on_date.slice(8)-1,a=finGot(e)?e.amount:-e.amount;all[i]=r2(all[i]+a);made[i]=r2(made[i]+a)}
    else if(e.kind==="income"&&e.status==="pending"&&(e.due_date||"").slice(0,7)===ym&&!finGone(e.client_id)){const i=+e.due_date.slice(8)-1;all[i]=r2(all[i]+e.amount)}}
  const mk=r2(made.reduce((a,b)=>a+b,0)),tot=r2(all.reduce((a,b)=>a+b,0));
  const todo=o.owedList.filter(e=>e.due_date&&e.due_date<=today&&e.source!=="invoice").map(e=>({deal_id:"fin:"+e.id,client:finName(e)||e.description,date:e.due_date,amount:e.amount,kind:e.description}));
  return {today,month:{label:new Date(y,m-1,1).toLocaleDateString("en-US",{month:"long",year:"numeric"}),made:mk,rest:r2(tot-mk),total:tot,daily:all,daily_made:made,today:+today.slice(8),days:n},
    note:`${usd(o.owed.CAD)} owed to us · ${usd(o.mrr.CAD)}/month confirmed`,
    week:{payments:[],days:[],received:0,projected:0,upcoming:0,closed:0},all:{collected:o.got.CAD,on_the_way:o.sched.CAD,mrr:o.mrr.CAD,deals:0,unconfirmed:todo.reduce((a,p)=>a+p.amount,0),to_confirm:todo}};
}
function finStats(s){if(S.me&&Date.now()-FIN.at>60000)setTimeout(()=>finLoad(false),0);return FIN.on&&s?{...s,money:FIN.data?finMoney(FIN.data,cliToday()):null}:s}
function finTeam(t){   /* Team page: sales and money of the day, from the ledger */
  if(!FIN.on||!FIN.data)return;const today=cliToday(),es=FIN.data.entries;
  const sold=finSales(es,today,today),paid=es.filter(e=>finGot(e)&&e.on_date===today&&e.currency==="CAD");
  t.totals.sales=Object.values(sold).reduce((a,b)=>a+b,0);t.people.forEach(p=>p.today.sales=sold[p.id]||0);t.revenue_today=r2(paid.reduce((a,e)=>a+e.amount,0));t.deals_today=paid.length}
/* one sale = one client someone brought in, counted on the day of that client's first confirmed record */
function finSales(es,from,to){const first={};for(const e of es){if(e.kind!=="income"||!["paid","pending"].includes(e.status)||e.recurring_id||!e.team_id)continue;const d=e.on_date||String(e.created_at).slice(0,10),k=e.client_id||e.id;if(!first[k]||d<first[k].d)first[k]={d,who:e.team_id}}
  const n={};Object.values(first).forEach(f=>{if(f.d>=from&&f.d<=to)n[f.who]=(n[f.who]||0)+1});return n}
function finCal(items,lo,hi){
  if(!FIN.on||!FIN.data||!Array.isArray(items))return items;const today=cliToday();
  const add=FIN.data.entries.filter(e=>e.kind==="income"&&(e.status==="pending"||e.status==="paid")&&!finGone(e.client_id)).map(e=>({e,d:e.status==="paid"?e.on_date:e.due_date})).filter(x=>x.d&&x.d>=lo&&x.d<=hi)
    .map(({e,d})=>({src:"payment",key:"p:"+e.id,title:(finName(e)||e.description)+(e.currency==="USD"?" (USD)":""),date:d,time:"",amount:e.amount,kind:e.recurring_id?"monthly":"upfront",paid:e.status==="paid",due:d<=today&&e.source!=="invoice",deal_id:"fin:"+e.id}));
  return items.filter(i=>i.src!=="payment"&&i.src!=="closed").concat(add).sort((a,b)=>a.date.localeCompare(b.date)||(a.time||"").localeCompare(b.time||""))}

/* ---------- the other pages, switched over (each one falls back to the old way while FIN.on is false) ---------- */
{const o=loadCosts;loadCosts=function(f){const l=finLoad(f);return FIN.on?l.then(()=>COSTS.list||[]):o(f)}}   /* this also runs when the app opens */
{const o=tally;tally=function(d,from,to){if(!FIN.on||!FIN.data)return o(d,from,to);const m=o({...d,deals:[]},from,to),es=FIN.data.entries;
  for(const e of es){const x=m[e.team_id];if(x&&e.currency==="CAD"&&(finGot(e)||finBack(e))&&(e.on_date?e.on_date>=from&&e.on_date<=to:from==="2000-01-01"))x.money=r2(x.money+(finGot(e)?e.amount:-e.amount))}
  const s=finSales(es,from,to);for(const k in m)m[k].sales=s[k]||0;return m}}
{const o=dealModal;dealModal=function(d){if(!FIN.on)return o(d);if(d&&d.id)return toast("Old deals are kept for the record. Money now lives in the ledger.",{action:{label:"Open Money",fn:()=>go("profits")}});finEdit(null,{description:d&&d.client||""})}}
{const o=cliUnlinked;cliUnlinked=function(){return FIN.on?[]:o()}}
{const o=cliAddService;cliAddService=function(c){if(!FIN.on)return o(c);
  openModal(`<h2>Add to ${esc(c.name)}</h2><p class="muted" style="margin:8px 0 14px;font-size:13.5px">Is it one amount, or does it repeat?</p><div class="fn-acts" style="justify-content:flex-start"><button class="btn pri" data-one>${ic("dollar")}One payment</button>${FIN.data&&FIN.data.admin?`<button class="btn" data-rec>${ic("clock")}Every month or year</button>`:""}</div>`,(ov,close)=>{
    $("[data-one]",ov).onclick=()=>{close();setTimeout(()=>finEdit(null,{client_id:c.id}),280)};const r=$("[data-rec]",ov);if(r)r.onclick=()=>{close();setTimeout(()=>finRecEdit(null,c.id),280)}})}}
{const o=cliMoney;cliMoney=function(c){
  if(!FIN.on)return o(c);
  const es=((FIN.data||{}).entries||[]).filter(e=>e.client_id===c.id&&e.status!=="void"),rs=((FIN.data||{}).recurring||[]).filter(r=>r.client_id===c.id),today=cliToday(),sum=(a,cur)=>r2(a.filter(e=>e.currency===cur).reduce((t,e)=>t+(e.kind==="refund"?-e.amount:e.amount),0));
  const row=e=>({date:e.on_date||e.due_date||"",amt:e.kind==="refund"?-e.amount:e.amount,kind:e.class,paid:e.status==="paid",d:{client:e.description,id:"fin:"+e.id},e});
  const got=es.filter(e=>finGot(e)||finBack(e)),owed=es.filter(e=>e.kind==="income"&&e.status==="pending"&&!finLater(e,today)),later=es.filter(e=>e.kind==="income"&&e.status==="pending"&&finLater(e,today)),act=rs.filter(r=>r.status==="active"&&r.every==="month");
  const srt=a=>a.map(row).sort((x,y)=>x.date.localeCompare(y.date)),due=srt(owed),fut=srt(later),over=due.filter(p=>p.date&&p.date<today);
  return {fin:1,es,rs,deals:rs.filter(r=>r.status!=="cancelled").map(r=>({client:r.label})).concat(es.filter(e=>e.kind==="income"&&!e.recurring_id).map(e=>({client:e.description}))),all:[],past:srt(got).concat(due),due,fut,inv:cliInvoices(c),invLate:[],invOwe:0,
    paid:sum(got,"CAD"),us:{paid:sum(got,"USD"),owe:sum(owed,"USD")},owe:sum(owed,"CAD"),dealOwe:sum(owed,"CAD"),overdue:over.length,overdueAmt:r2(over.reduce((a,p)=>a+p.amt,0)),monthly:sum(act,"CAD"),upfront:sum(got.concat(owed).filter(e=>!e.recurring_id),"CAD"),freq:act.length?"Monthly":es.length?"One-time":"",next:fut[0]||null}}}
{const o=cliSvcTab;cliSvcTab=function(c,m){if(!m.fin)return o(c,m);
  return `<div class="card cp-card"><h4>Services <button class="btn sm pri" id="cpSvc">${ic("plus")}Add</button></h4>${c.service?`<p class="muted" style="margin:0 0 10px;font-size:13.5px">${esc(c.service)}</p>`:""}
   ${m.rs.length?`<div class="cp-sec">Repeating</div><div class="fn-rows">${m.rs.map(r=>finRecRow(r,1)).join("")}</div>`:""}
   <div class="cp-sec">Payments for work</div><div class="fn-rows">${m.es.filter(e=>!e.recurring_id).map(e=>finRow(e,1)).join("")||'<div class="muted" style="font-size:13px">Nothing recorded yet.</div>'}</div></div>`}}
{const o=cliMoneyTab;cliMoneyTab=function(c,m){if(!m.fin)return o(c,m);
  const rows=(a,t)=>a.length?`<div class="fn-rows">${a.map(p=>finRow(p.e,1)).join("")}</div>`:`<div class="muted" style="font-size:13px;padding:0 4px">${t}</div>`,hist=m.past.filter(p=>p.paid).reverse();
  return `<div class="card cp-card"><div class="cp-sec">Owed</div>${rows(m.due,"Nothing owed.")}${m.fut.length?`<div class="cp-sec">Coming up</div>${rows(m.fut)}`:""}<div class="cp-sec">Received</div>${rows(hist,"No payments received yet.")}
    ${m.inv.length?`<div class="cp-sec">Invoices</div><div class="cp-rows">${m.inv.map(i=>`<div class="cp-r"><div style="min-width:0"><b>Invoice ${esc(i.number)}</b><small>${esc(invShort(i.issue_date))} · ${esc(i.status)}</small></div><div class="amt">${esc(invMoney(i.total,i.currency))}</div><div class="ra"><button class="btn sm" data-inv="${esc(i.id)}">Open</button></div></div>`).join("")}</div>`:""}</div>`}}
/* any page: clicks on ledger and recurring rows */
document.addEventListener("click",e=>{const b=e.target.closest&&e.target.closest("[data-fin],[data-finpay],[data-rec]");if(!b||!FIN.data)return;const k=b.dataset;
  if(k.finpay){e.stopPropagation();return finPayAsk(k.finpay)}
  if(k.rec){const r=FIN.data.recurring.find(x=>x.id===k.rec);if(!r)return;return k.act==="on"?finRecOn(r):k.act==="off"?finRecOff(r):finRecEdit(r)}
  const x=FIN.data.entries.find(x=>x.id===k.fin);if(x)finOpen(x)});
const finCliCard=m=>{const b=(k,v,s,c="")=>`<div><small>${k}</small><b class="${c}">${v}</b><span>${s}</span></div>`;
  return b("Received",fboth({CAD:m.paid,USD:m.us.paid}),`${m.past.filter(p=>p.paid).length} payment${m.past.filter(p=>p.paid).length===1?"":"s"}`)+b("Owed",m.owe||m.us.owe?fboth({CAD:m.owe,USD:m.us.owe}):"Nothing",m.overdue?`${m.overdue} overdue`:m.due.length?"not received yet":"",m.owe||m.us.owe?"cl-owe":"cl-ok")+b("Monthly",m.monthly?usd(m.monthly)+"/mo":"—",m.monthly?"confirmed":"Nothing confirmed")+b("Next bill",m.next?usd(m.next.amt):"—",m.next?esc(cliDate(m.next.date)):"None scheduled")};
const finPays=m=>m.monthly?`<b>${usd(m.monthly)}</b>/mo`:m.paid||m.us.paid?`<b>${fboth({CAD:m.paid,USD:m.us.paid})}</b><span class="sub">received</span>`:'<span class="muted">—</span>';
const finOwes=m=>m.owe||m.us.owe?`<b class="cl-owe">${fboth({CAD:m.owe,USD:m.us.owe})}</b>`:'<span class="cl-ok">Nothing</span>';

/* ---------- rows ---------- */
function finState(e){const t=cliToday();
  if(e.status==="void")return ["Voided","fn-o"];if(e.status==="potential")return ["Possible","fn-m"];
  if(e.kind==="refund")return ["Refunded","fn-r"];if(e.kind==="expense")return [e.spend==="business"?"Business":e.spend==="personal"?"Personal":"Not sorted","fn-o"];
  if(e.status==="paid"){if(!e.verified)return ["Not verified","fn-y"];if(e.kind==="income"){const back=r2(FIN.data.entries.filter(x=>x.refund_of===e.id&&x.status!=="void").reduce((a,x)=>a+x.amount,0));if(back>=e.amount)return ["Fully refunded","fn-r"]}return [e.kind==="income"?"Received":"Verified","fn-g"]}
  if(finLater(e,t))return ["Scheduled","fn-m"];return e.due_date&&e.due_date<t?["Overdue","fn-r"]:["Owed","fn-y"]}
function finRow(e,bare){const [s,c]=finState(e),n=finName(e),out=e.kind==="expense"||e.kind==="refund",d=e.on_date||e.due_date;
  return `<button type="button" class="fn-row${e.status==="void"?" off":""}" data-fin="${esc(e.id)}"><div style="min-width:0"><b>${esc(!bare&&n?n:e.description)}</b><small>${[d?esc(cliDate(d)):e.status==="paid"?"date not recorded":"",!bare&&n?esc(e.description):"",e.kind!=="income"?FIN_KIND[e.kind]:"",e.team_id&&(e.kind==="income"||e.kind==="expense")?esc(finWho(e.team_id)):""].filter(Boolean).join(" · ")}</small></div><div class="am">${out?"\u2212":""}${fusd(e.amount,e.currency)}<small class="${c}">${s}</small></div></button>`}
function finOwedRow(e){return `<div class="fn-row"><div style="min-width:0"><b>${esc(finName(e)||e.description)}</b><small>${esc(e.description)}${e.due_date?" · due "+esc(cliDate(e.due_date)):" · no due date"}${e.team_id?" · "+esc(finWho(e.team_id)):""}</small></div><div class="am">${fusd(e.amount,e.currency)}</div>${FIN.data.admin?`<div class="ra"><button class="btn sm" data-fin="${esc(e.id)}">Details</button>${e.source==="invoice"?`<button class="btn sm" data-go="invoices">${ic("receipt")}Open invoices</button>`:`<button class="btn sm pri" data-finpay="${esc(e.id)}">${ic("check")}Received</button>`}</div>`:""}</div>`}
function finRecRow(r,bare){const t=cliToday(),S_={active:["Active","fn-g"],pending:[r.optional?"Off":"Not active yet","fn-y"],prospective:["Possible","fn-m"],cancelled:["Stopped","fn-o"]}[r.status],nx=r.status==="active"?finNextBill(r,t):"";
  return `<div class="fn-row${r.status==="cancelled"?" off":""}"><div style="min-width:0"><b>${esc(!bare&&finClient(r.client_id)?finClient(r.client_id).name:r.label)}</b><small>${[bare?"":esc(r.label),r.optional?"Optional extra":"",nx?"next bill "+esc(cliDate(nx)):"",r.cancelled_on&&r.status==="cancelled"?"stopped "+esc(cliDate(r.cancelled_on)):""].filter(Boolean).join(" · ")||"No first bill date yet"}</small></div><div class="am">${fusd(r.amount,r.currency)}/${r.every==="year"?"yr":"mo"}<small class="${S_[1]}">${S_[0]}</small></div>
   ${FIN.data.admin?`<div class="ra"><button class="btn sm" data-rec="${esc(r.id)}">${ic("edit")}Edit</button>${r.status==="active"?`<button class="btn sm" data-rec="${esc(r.id)}" data-act="off">Stop</button>`:`<button class="btn sm pri" data-rec="${esc(r.id)}" data-act="on">${ic("check")}Activate</button>`}</div>`:""}</div>`}

/* ---------- the Money page ---------- */
{const o=renderProfits;renderProfits=function(q){
  if(!FIN.on){o(q);return void finLoad(false)}
  const pg=$("#pg-profits"),d=FIN.data;if(!d){pg.innerHTML=`<div class="card empty pop" style="margin-top:30px"><b>${FIN.err?"Couldn't load the money records":"Loading money…"}</b>${esc(FIN.err)}${FIN.err?'<button class="btn" id="fnRetry" style="margin-top:8px">Try again</button>':""}</div>`;const b=$("#fnRetry",pg);if(b)b.onclick=finRefresh;return void finLoad(!!FIN.err&&!q)}
  const today=cliToday(),sig=JSON.stringify([d,CLI.list,FIN.tab,FIN.kind,FIN.st,FIN.cur,today]);if(q&&S.lastSig.profits===sig)return;S.lastSig.profits=sig;
  const tabs=Object.keys(FIN_TAB).filter(k=>d.admin||!["card","calc"].includes(k));if(!tabs.includes(FIN.tab))FIN.tab="over";
  const o2=finCalc(d,today),sc=pg.scrollTop,add=FIN.tab==="rec"?(d.admin?["rec","Add a charge"]:null):FIN.tab==="calc"?null:FIN.tab==="card"?["exp","Add expense"]:["inc",d.admin?"Add":"Suggest a sale"];
  pg.innerHTML=`<div class="fn-tabs pop"><div class="cp-tabs" role="tablist" aria-label="Money">${tabs.map(k=>`<button role="tab" data-ft="${k}" class="${k===FIN.tab?"on":""}" aria-selected="${k===FIN.tab}">${k==="card"?'<span><span class="fn-pc">Company </span><span class="fn-card">card</span></span>':FIN_TAB[k]}</button>`).join("")}</div>${add?`<button class="btn pri" data-fadd="${add[0]}">${ic("plus")}${add[1]}</button>`:""}</div>
   <div id="fnBody">${{over:finOver,ledger:finLedger,rec:finRecTab,card:finCardTab,calc:finCalcTab}[FIN.tab](d,o2,today)}</div>`;
  hydrateIcons(pg);pg.scrollTop=q?sc:0;
  $$("[data-ft]",pg).forEach(b=>b.onclick=()=>{FIN.tab=b.dataset.ft;S.lastSig.profits="";renderProfits(false)});
  $$("[data-fadd]",pg).forEach(b=>b.onclick=()=>{const k=b.dataset.fadd;k==="rec"?finRecEdit(null):finEdit(null,k==="exp"?{kind:"expense",method:"company_card"}:k==="back"?{kind:"repayment"}:{})});
  if(FIN.tab==="ledger")finLedgerWire(pg);if(FIN.tab==="card")finCardWire(pg,d);if(FIN.tab==="calc")finCalcWire(pg,d,o2);finLoad(false)}}
const finStat=(l,v,s)=>`<div class="stat pop"><div class="lb">${l}</div><div class="vl">${v}</div><div class="dl">${s||"&nbsp;"}</div></div>`;
const finL=(c,l,v,h)=>`<div class="fn-l"><span>${c?`<i class="${c}"></i>`:""}${l}</span><b class="${c==="fn-o"?"":c||""}">${v}</b>${h?`<small>${h}</small>`:""}</div>`;
const finUS=o=>o.USD?`plus ${fusd(o.USD,"USD")}, kept separate`:"";
function finOver(d,o,today){
  const ym=today.slice(0,7),mname=new Date(today+"T12:00:00").toLocaleDateString("en-US",{month:"long"}),mo=o.months[ym]||{CAD:0,USD:0},cs=CLI.list||[],cur=cs.filter(c=>!c.archived_at),n=k=>cur.filter(c=>c.status===k).length;
  const ms=Object.keys(o.months).sort().reverse(),by={};d.entries.forEach(e=>{if(!e.team_id||e.status==="void")return;const p=by[e.team_id]=by[e.team_id]||{got:{CAD:0,USD:0},owed:{CAD:0,USD:0}};if(finGot(e)||finBack(e))finAdd(p.got,e,finGot(e)?1:-1);else if(e.kind==="income"&&e.status==="pending"&&!finLater(e,today)&&!finGone(e.client_id))finAdd(p.owed,e)});
  const sales=finSales(d.entries,"2000-01-01","9999-12-31"),ids=[...new Set([...teamList().map(t=>t[0]),...Object.keys(by)])].sort((a,b)=>((by[b]||{got:{}}).got.CAD||0)-((by[a]||{got:{}}).got.CAD||0)||finWho(a).localeCompare(finWho(b))),olds=S.deals||[];
  return `<div class="stats">${finStat("Collected",usd(o.got.CAD),finUS(o.got)||"received and verified")}${finStat("Owed to us",usd(o.owed.CAD),o.nOverdue?`${o.nOverdue} overdue`:finUS(o.owed)||`${o.owedList.length} payment${o.owedList.length===1?"":"s"}`)}${finStat("Monthly, confirmed",usd(o.mrr.CAD),o.started?`first bill ${esc(cliDate(o.started))}`:finUS(o.mrr)||"active plans only")}${finStat("Received in "+mname,usd(mo.CAD),finUS(mo)||"by the day it arrived")}</div>
   ${o.undated.CAD||o.undated.USD?`<div class="fn-note"><b>${fboth(o.undated)} was received, but the date isn't recorded.</b> It counts as collected, but not in any month until someone adds the date. ${d.entries.filter(e=>finGot(e)&&!e.on_date).map(e=>`<button class="btn sm" data-fin="${esc(e.id)}" style="margin:4px 4px 0 0">${esc(finName(e)||e.description)} · ${fusd(e.amount,e.currency)}</button>`).join("")}</div>`:""}
   ${o.unver.CAD||o.unver.USD?`<div class="fn-note">${fboth(o.unver)} is marked received but not verified, so it isn't counted yet.</div>`:""}
   <div class="card fn-c wide pop"><div class="fn-h"><h3>Owed to us</h3></div>${o.owedList.length?`<div class="fn-rows">${o.owedList.map(finOwedRow).join("")}</div>`:'<div class="muted" style="font-size:13.5px">Nobody owes anything right now.</div>'}</div>
   <div class="fn-2">
    <div><div class="card fn-c pop"><h3>Revenue</h3>${finL("fn-g","Earned",fboth(o.earned),"Collected plus owed")}${finL("fn-g","Collected",fboth(o.got))}${finL("fn-g","One-time work, collected",fboth(o.once))}${finL("fn-y","Owed",fboth(o.owed))}${finL("fn-g","Monthly, confirmed",fboth(o.mrr)+"/mo")}${finL("fn-m","Monthly, possible",fboth(o.mrrMaybe)+"/mo","Not agreed or not active. Never counted as income")}${o.maybe.CAD||o.maybe.USD?finL("fn-m","One-time, possible",fboth(o.maybe),"Waiting for an admin to confirm"):""}${finL("fn-m","Scheduled, next 12 months",fboth(o.sched),"Future bills on active plans")}${finL("fn-o","From past clients",fboth(o.past),"Already inside Collected")}</div>
     <div class="card fn-c pop" style="margin-top:14px"><h3>Clients</h3>${finL("fn-g","Active",num(n("active")))}${finL("fn-y","Pending payment",num(n("pending")))}${finL("fn-m","Prospective",num(n("prospective")))}${n("approved")?finL("fn-m","Approved, needs details",num(n("approved"))):""}${finL("fn-o","Contract ended",num(n("terminated")))}${finL("","Invoices not paid",num((INV.list||[]).filter(i=>i.status==="sent").length))}</div></div>
    <div>
     <div class="card fn-c pop"><h3>Expenses</h3>${finL("","Total",fboth(o.exp))}${finL("","Business",fboth(o.biz))}${d.admin?finL("","Personal",fboth(o.pers)):""}${o.unsorted.CAD||o.unsorted.USD?finL("fn-y","Not sorted yet",fboth(o.unsorted),"Open it in the ledger and pick business or personal"):""}</div>
     ${d.card?`<div class="card fn-c pop" style="margin-top:14px"><h3>Company money</h3>${finMoneyRows(d,o)}</div>`:""}
</div></div>
   <div style="margin-top:14px">${moreBox("finmonth","Month by month",ms.length?ms.map(k=>finL("fn-g",new Date(k+"-15").toLocaleDateString("en-US",{month:"long",year:"numeric"}),fboth(o.months[k]))).join("")+(o.undated.CAD||o.undated.USD?finL("fn-y","Date not recorded",fboth(o.undated)):""):"No dated payments yet.")}</div>
   <div style="margin-top:10px">${moreBox("finteam","Sales by person",ids.map(id=>{const p=by[id]||{got:{CAD:0,USD:0},owed:{CAD:0,USD:0}},s=sales[id]||0;return `<div class="fn-l"><span>${esc(finWho(id))}</span><b>${fboth(p.got)}</b><small>${s} sale${s===1?"":"s"}${p.owed.CAD||p.owed.USD?` · ${fboth(p.owed)} still owed`:""}</small></div>`}).join(""))}</div>
   ${olds.length?`<div style="margin-top:10px">${moreBox("findeals","Old deals, for the record",`<p class="muted" style="font-size:13px;margin:0 0 6px">These aren't used for any total any more. Their confirmed payments are in the ledger.</p>`+olds.map(x=>`<div class="fn-l"><span>${esc(x.client)}</span><b>${esc(terms(x))}</b><small>Closed ${esc(cliDate(x.closed_at))}${x.notes?" · "+esc(x.notes):""}</small></div>`).join(""))}</div>`:""}`}
function finMoneyRows(d,o){const c=d.card;return finL("","Original funds",usd(o.orig))+finL("","In the bank now",usd(o.bank),c.bank_at?`Updated ${esc(cliAgo(c.bank_at))}${c.updated_name?" by "+esc(c.updated_name):""} · ${c.verified?"verified":"typed in, not verified"}`:"Not entered yet")+finL("","Owed on the company card",usd(o.card))+finL("","Repaid so far",usd(o.back))+finL(o.need>0?"fn-y":"fn-g","Still to repay",usd(Math.max(0,o.need)),o.need<0?`${usd(-o.need)} more than the original funds`:c.bank_at?"":"Enter the balances first")}

/* ---------- ledger ---------- */
function finLedRows(d){const q=FIN.q.trim().toLowerCase().split(/\s+/).filter(Boolean),t=cliToday();return d.entries.filter(e=>{
  if(FIN.kind!=="all"&&e.kind!==FIN.kind)return false;if(FIN.cur!=="all"&&e.currency!==FIN.cur)return false;
  const s=FIN.st;if(s==="all"?e.status==="void":s==="void"?e.status!=="void":s==="paid"?e.status!=="paid":s==="owed"?!(e.status==="pending"&&!finLater(e,t)):s==="later"?!(e.status==="pending"&&finLater(e,t)):s==="maybe"?e.status!=="potential":s==="unver"?!(e.status==="paid"&&!e.verified):false)return false;
  if(q.length){const h=[finName(e),e.description,e.notes,finWho(e.team_id),e.amount,e.category,e.on_date,e.id].join(" ").toLowerCase();return q.every(w=>h.includes(w))}return true})}
function finLedger(d){const op=(k,o)=>Object.entries(o).map(([v,n])=>`<option value="${v}"${FIN[k]===v?" selected":""}>${n}</option>`).join("");
  return `<div class="fn-bar pop"><input class="inp" id="fnQ" type="search" placeholder="Search client, person, amount" aria-label="Search the ledger" value="${esc(FIN.q)}"><select class="inp" style="flex:0 1 170px" id="fnK" aria-label="Type">${op("kind",{all:"All types",...FIN_KIND})}</select><select class="inp" style="flex:0 1 160px" id="fnS" aria-label="Status">${op("st",{all:"All statuses",paid:"Paid",owed:"Owed",later:"Scheduled",maybe:"Possible",unver:"Not verified",...(d.admin?{void:"Voided"}:{})})}</select><select class="inp" style="flex:0 1 120px" id="fnC" aria-label="Currency">${op("cur",{all:"CAD + USD",CAD:"CAD",USD:"USD"})}</select></div><div class="fn-rows pop" id="fnList">${finLedList(d)}</div>`}
const finLedList=d=>{const r=finLedRows(d);return r.slice(0,300).map(e=>finRow(e)).join("")+(r.length>300?`<div class="muted" style="font-size:13px;padding:8px">${r.length-300} more. Search to narrow it down.</div>`:"")||'<div class="card empty" style="padding:26px"><b>Nothing here</b>Nothing matches.</div>'};
function finLedgerWire(pg){const p=()=>{$("#fnList",pg).innerHTML=finLedList(FIN.data)};$("#fnQ",pg).oninput=e=>{FIN.q=e.target.value;p()};[["#fnK","kind"],["#fnS","st"],["#fnC","cur"]].forEach(([s,k])=>$(s,pg).onchange=e=>{FIN[k]=e.target.value;p()})}

/* ---------- recurring ---------- */
function finRecTab(d,o){const g=(t,f,e)=>{const a=d.recurring.filter(f);return a.length||e?`<div class="card fn-c wide pop"><div class="fn-h"><h3>${t}</h3></div>${a.length?`<div class="fn-rows">${a.map(r=>finRecRow(r)).join("")}</div>`:`<div class="muted" style="font-size:13.5px">${e}</div>`}</div>`:""};
  return `<div class="stats iv-3">${finStat("Confirmed",usd(o.mrr.CAD)+"/mo",finUS(o.mrr)||(o.yearly.CAD?`plus ${usd(o.yearly.CAD)} a year`:"active plans"))}${finStat("Possible",usd(o.mrrMaybe.CAD)+"/mo",finUS(o.mrrMaybe)||"not counted")}${finStat("Next 12 months",usd(o.sched.CAD),finUS(o.sched)||"not received yet")}</div>
   ${g("Active",r=>r.status==="active","No active plans yet.")}${g("Not active yet",r=>r.status==="pending"&&!r.optional)}${g("Optional extras",r=>r.status==="pending"&&r.optional)}${g("Possible",r=>r.status==="prospective")}${g("Stopped",r=>r.status==="cancelled")}
   <p class="muted" style="font-size:13px;margin:12px 4px">A bill appears under Owed on its day. It only counts as money once someone presses Received.</p>`}

/* ---------- the company card ---------- */
function finCardTab(d,o){const c=d.card,cc=d.entries.filter(e=>["expense","repayment","funds"].includes(e.kind)||e.method==="company_card").filter(e=>e.status!=="void"),back=cc.filter(e=>e.kind==="repayment"),rest=cc.filter(e=>e.kind!=="repayment");
  return `<div class="fn-2"><div class="card fn-c pop"><div class="fn-h"><h3>Company money</h3><button class="btn sm pri" id="fnBal">${ic("edit")}Update balances</button></div>${finMoneyRows(d,o)}${c.credit_limit!==null?finL("fn-o","Card limit",usd(c.credit_limit),"A limit is not money we have. It isn't used in any total"):""}</div>
    <div class="card fn-c pop"><h3>Spending</h3>${finL("","Total expenses",fboth(o.exp))}${finL("","Business",fboth(o.biz))}${finL("","Personal",fboth(o.pers))}${finL(o.unsorted.CAD||o.unsorted.USD?"fn-y":"","Not sorted yet",fboth(o.unsorted))}</div></div>
   <div class="card fn-c wide pop"><div class="fn-h"><h3>Repayments</h3><button class="btn sm" data-fadd="back">${ic("plus")}Add repayment</button></div>${back.length?`<div class="fn-rows">${back.map(e=>finRow(e)).join("")}</div>`:'<div class="muted" style="font-size:13.5px">No repayments recorded.</div>'}</div>
   <div class="card fn-c wide pop"><div class="fn-h"><h3>Transactions</h3><button class="btn sm" id="fnHist">${ic("clock")}Change history</button></div>${rest.length?`<div class="fn-rows">${rest.slice(0,200).map(e=>finRow(e)).join("")}</div>`:'<div class="muted" style="font-size:13.5px">No transactions yet.</div>'}</div>`}
function finCardWire(pg,d){$("#fnBal",pg).onclick=()=>finBalances(d.card);$("#fnHist",pg).onclick=()=>finHistory(null,"Money changes")}
function finBalances(c,pre){const f=(k,l,v,h)=>`<div><label class="l" for="fb_${k}">${l}</label><input class="inp" id="fb_${k}" inputmode="decimal" value="${esc(v===null||v===undefined?"":String(+v))}">${h?`<span class="fn-src">${h}</span>`:""}</div>`;c={...c,...pre};
  openModal(`<h2>Update balances</h2><p class="muted" style="margin:6px 0 0;font-size:13.5px;line-height:1.5">Type what the bank and card show right now. The old figures stay in the history, and no transaction is added.</p>
   <div class="fg">${f("bank_funds","In the bank now",c.bank_funds,"Includes every repayment recorded until now")}${f("card_balance","Owed on the card now",c.card_balance)}${f("original_funds","Original funds",c.original_funds)}${f("credit_limit","Card limit (optional)",c.credit_limit,"Shown only, never counted as money")}
    <div style="grid-column:1/3"><label class="l" for="fb_r">Why are you updating it?</label><input class="inp" id="fb_r" maxlength="300" placeholder="e.g. Checked the bank app"></div><label class="fn-chk" style="grid-column:1/3"><input type="checkbox" id="fb_v"> I checked these against the bank and card statements</label></div><div class="fn-err" role="alert"></div><div class="fn-acts"><button class="btn" data-x>Cancel</button><button class="btn pri" data-ok>${ic("check")}Save</button></div>`,(ov,close)=>{
   $("[data-x]",ov).onclick=close;$("[data-ok]",ov).onclick=()=>{const p={reason:$("#fb_r",ov).value,verified:$("#fb_v",ov).checked};for(const k of ["bank_funds","card_balance","original_funds","credit_limit"])p[k]=finNum($("#fb_"+k,ov).value);finSend(ov,close,"fin_card_save",{p},"Balances saved")}})}
const finNum=v=>String(v||"").replace(/[$,\s]/g,"");
async function finSend(ov,close,fn,args,msg){const b=$("[data-ok]",ov),e=$(".fn-err",ov);e.textContent="";b.disabled=true;const r=await finRpc(fn,args);b.disabled=false;
  if(!r.ok){const t=finErr(r);if(t.includes("DUPLICATE")&&args.p){e.innerHTML=`The same amount, date and client is already recorded. <button class="btn sm" data-force style="margin-top:6px">Save it anyway</button>`;$("[data-force]",ov).onclick=()=>finSend(ov,close,fn,{p:{...args.p,force:true}},msg)}else e.textContent=t;return false}
  close();toast(msg);await finRefresh();return true}

/* ---------- the calculator ---------- */
function finCalcTab(d,o){const c=d.card,src=c.bank_at?(c.verified?"Verified":"Typed in, not verified"):"Not entered yet",v={orig:o.orig,bank:o.bank,exp:o.exp.CAD,back:o.backNew,...FIN.calc},f=(k,l,h)=>`<div><label class="l" for="fc_${k}">${l}</label><input class="inp" id="fc_${k}" data-fc="${k}" inputmode="decimal" value="${esc(String(v[k]))}"><span class="fn-src">${h}</span></div>`;
  return `<div class="card fn-c wide pop"><h3>What still has to be repaid</h3><div class="fn-calc">${f("orig","Original funds",src)}${f("bank","In the bank now",src)}${f("back","Paid back, not in the bank figure yet",o.back!==o.backNew?`From the ledger. ${usd(r2(o.back-o.backNew))} more was repaid and is already in the bank figure`:"From the ledger")}${f("exp","Company expenses","From the ledger. Shown for reference; it doesn't change the result")}</div>
    <div class="fn-res" aria-live="polite"><small>Remaining repayment</small><b id="fcRes"></b><small id="fcHow"></small></div><div class="fn-acts"><button class="btn" id="fcReset">Use the real figures</button><button class="btn pri" id="fcSave">${ic("check")}Save as the real balances</button></div></div>
   <div class="card fn-c wide pop"><h3>Everything, worked out from the ledger</h3>${[["Revenue earned",fboth(o.earned)],["Revenue collected",fboth(o.got)],["Owed to us",fboth(o.owed)],["Monthly, confirmed",fboth(o.mrr)],["Monthly, possible",fboth(o.mrrMaybe)],["Scheduled, next 12 months",fboth(o.sched)],["Business expenses",fboth(o.biz)],["Personal expenses",fboth(o.pers)],["Original funds",usd(o.orig)],["In the bank now",usd(o.bank)],["Remaining repayment",usd(Math.max(0,o.need))]].map(([a,b])=>finL("",a,b)).join("")}</div>`}
function finCalcWire(pg,d,o){const real={orig:o.orig,bank:o.bank,exp:o.exp.CAD,back:o.backNew},val=k=>{const n=parseFloat(finNum($("#fc_"+k,pg).value));return isNaN(n)?0:n};
  const run=()=>{const n=finNeed(val("orig"),val("bank"),val("back")),off=["orig","bank","exp","back"].some(k=>val(k)!==real[k]);$("#fcRes",pg).textContent=usd(Math.max(0,n));$("#fcHow",pg).textContent=`${usd(val("orig"))} original − ${usd(val("bank"))} in the bank − ${usd(val("back"))} paid back`+(n<0?`. That's ${usd(-n)} more than the original funds.`:"")+(off?" · Trying other numbers, nothing is saved.":"");$("#fcReset",pg).hidden=!off;$("#fcSave",pg).hidden=val("orig")===real.orig&&val("bank")===real.bank};
  $$("[data-fc]",pg).forEach(i=>i.oninput=()=>{FIN.calc[i.dataset.fc]=i.value;run()});$("#fcReset",pg).onclick=()=>{FIN.calc={};S.lastSig.profits="";renderProfits(true)};
  $("#fcSave",pg).onclick=()=>{const p={original_funds:val("orig"),bank_funds:val("bank")};FIN.calc={};finBalances(d.card,p)};run()}

/* ---------- windows ---------- */
const finPpl=(v,none)=>{const t=teamList();if(v&&!t.some(x=>x[0]===v))t.push([v,finWho(v)]);return `<option value="">${none}</option>`+t.map(([id,n])=>`<option value="${esc(id)}"${id===v?" selected":""}>${esc(n)}</option>`).join("")};
const finClis=v=>`<option value="">No client</option>`+(CLI.list||[]).filter(c=>!c.archived_at||c.id===v).sort((a,b)=>a.name.localeCompare(b.name)).map(c=>`<option value="${esc(c.id)}"${c.id===v?" selected":""}>${esc(c.name)}</option>`).join("");
const finOpt=(o,v)=>Object.entries(o).map(([k,n])=>`<option value="${k}"${k===v?" selected":""}>${n}</option>`).join("");
function finEdit(e,pre){
  const isNew=!e,adm=FIN.data&&FIN.data.admin;if(!FIN.data)return toast("Money is still loading. Try again in a moment.");
  e={kind:"income",status:"pending",currency:"CAD",class:"one_time",amount:"",description:"",on_date:"",due_date:"",client_id:"",team_id:adm?"":S.me.id,received_by:"",method:"",category:"",spend:"business",verified:true,in_balance:false,notes:"",parts:[],...(e||{}),...(pre||{})};
  const kinds=adm?{income:"Client payment",expense:"Expense",repayment:"Repayment",funds:"Other money in"}:{income:"Client payment"},W="grid-column:1/3";
  const draw=(ov,close)=>{const k=e.kind,inc=k==="income",ex=k==="expense";ov.firstElementChild.innerHTML=`<h2>${isNew?(adm?"Add a record":"Suggest a sale"):"Correct this record"}</h2>${adm?"":'<p class="muted" style="margin:6px 0 0;font-size:13.5px">An admin confirms it before it counts.</p>'}
   <div class="fg">${isNew&&adm?`<div style="${W}"><label class="l" for="feK">What is it?</label><select class="inp" id="feK">${finOpt(kinds,k)}</select></div>`:""}
    ${inc?`<div style="${W}"><label class="l" for="feC">Client</label><select class="inp" id="feC">${finClis(e.client_id)}</select></div>`:""}
    <div style="${W}"><label class="l" for="feD">What is it for?</label><input class="inp" id="feD" maxlength="200" value="${esc(e.description)}" placeholder="${ex?"e.g. Domain renewal":"e.g. Website"}"></div>
    <div><label class="l" for="feA">Amount</label><input class="inp" id="feA" inputmode="decimal" value="${esc(String(e.amount))}" placeholder="0.00"></div><div><label class="l" for="feCu">Currency</label><select class="inp" id="feCu">${finOpt({CAD:"CAD",USD:"USD"},e.currency)}</select></div>
    ${inc&&adm?`<div><label class="l" for="feS">Status</label><select class="inp" id="feS">${finOpt({pending:"Owed, not received",paid:"Received",potential:"Possible"},e.status)}</select></div>`:""}
    ${!inc||e.status==="paid"?`<div><label class="l" for="feO">Date${inc?" it arrived":""}</label><input class="inp" id="feO" type="date" max="${cliToday()}" value="${esc(e.on_date||(inc?"":cliToday()))}">${inc?'<span class="fn-src">Leave empty if you don\'t know</span>':""}</div>`:adm?`<div><label class="l" for="feU">Due</label><input class="inp" id="feU" type="date" value="${esc(e.due_date||"")}"></div>`:""}
    ${ex?`<div><label class="l" for="feP">Business or personal?</label><select class="inp" id="feP">${finOpt({business:"Business",personal:"Personal","":"Not sure yet"},e.spend)}</select></div><div><label class="l" for="feM">Paid with</label><select class="inp" id="feM">${finOpt(FIN_WAY,e.method)}</select></div>`:""}
    ${adm&&!inc?`<div><label class="l" for="feT">${k==="repayment"?"Who repaid it?":k==="expense"?"Who is it for?":"Who handled it?"}</label><select class="inp" id="feT">${finPpl(e.team_id,"Nobody")}</select></div>`:""}
    ${inc&&adm?`<div style="${W}"><label class="l" for="feT">Who made the sale?</label><select class="inp" id="feT">${finPpl(e.team_id,"Nobody")}</select></div>`:""}
    ${k==="repayment"?`<label class="fn-chk" style="${W}"><input type="checkbox" id="feB"${e.in_balance?" checked":""}> The bank figure already includes this</label>`:""}
    ${adm&&(!inc||e.status==="paid")?`<label class="fn-chk" style="${W}"><input type="checkbox" id="feV"${e.verified?" checked":""}> I checked that the money ${ex?"was spent":"arrived"}</label>`:""}
    ${isNew?"":`<div style="${W}"><label class="l" for="feR">Why are you changing it?</label><input class="inp" id="feR" maxlength="300" placeholder="e.g. Wrong amount"></div>`}
    ${adm?moreBox("finedit","More",`<div class="fg">${inc?`<div><label class="l" for="feRe">Who received the money?</label><select class="inp" id="feRe">${finPpl(e.received_by,"Not recorded")}</select></div><div><label class="l" for="feM">How was it paid?</label><select class="inp" id="feM">${finOpt(FIN_WAY,e.method)}</select></div><div><label class="l" for="feCl">Type</label><select class="inp" id="feCl">${finOpt(FIN_CLASS,e.class)}</select></div>`:""}${ex?`<div><label class="l" for="feCa">Category</label><select class="inp" id="feCa">${finOpt(Object.fromEntries(FIN_CAT.map(x=>[x,x])),e.category||"Other")}</select></div><div><label class="l" for="feC">For a client?</label><select class="inp" id="feC">${finClis(e.client_id)}</select></div>`:""}<div style="${W}"><label class="l" for="feN">Notes</label><textarea class="inp" id="feN" rows="2" maxlength="2000">${esc(e.notes)}</textarea></div></div>`).replace('class="more"','class="more wide"'):""}</div>
   <div class="fn-err" role="alert"></div><div class="fn-acts"><button class="btn" data-x>Cancel</button><button class="btn pri" data-ok>${ic("check")}${isNew?"Add":"Save"}</button></div>`;hydrateIcons(ov);
   const g=s=>$(s,ov),keep=()=>{for(const [s,f] of [["#feC","client_id"],["#feD","description"],["#feA","amount"],["#feCu","currency"],["#feS","status"],["#feO","on_date"],["#feU","due_date"],["#feP","spend"],["#feM","method"],["#feT","team_id"],["#feRe","received_by"],["#feCl","class"],["#feCa","category"],["#feN","notes"]])if(g(s))e[f]=g(s).value;if(g("#feV"))e.verified=g("#feV").checked;if(g("#feB"))e.in_balance=g("#feB").checked};
   if(g("#feK"))g("#feK").onchange=()=>{keep();e.kind=g("#feK").value;draw(ov,close)};if(g("#feS"))g("#feS").onchange=()=>{keep();draw(ov,close)};
   g("[data-x]").onclick=close;g("[data-ok]").onclick=()=>{const why=g("#feR");keep();const amt=finNum(e.amount);if(!e.description.trim())return g(".fn-err").textContent="Say what it is for.";if(!(+amt>0))return g(".fn-err").textContent="Enter an amount above 0.";
    const p={id:isNew?null:e.id,kind:e.kind,status:inc?e.status:"paid",description:e.description.trim(),amount:amt,currency:e.currency,on_date:!inc||e.status==="paid"?e.on_date:"",due_date:e.due_date||"",client_id:inc||ex?e.client_id||"":"",team_id:e.team_id||"",received_by:e.received_by||"",method:e.method,class:e.class,category:inc?"Client payment":ex?e.category||"Other":"",spend:ex?e.spend:"",verified:!!e.verified,in_balance:!!e.in_balance,notes:e.notes||"",reason:why?why.value:""};
    if((e.parts||[]).length&&+amt===r2(e.parts.reduce((a,x)=>a+ +x.amount,0)))p.parts=e.parts;else if((e.parts||[]).length)p.parts=[];finSend(ov,close,"fin_save",{p},isNew?(adm?"Added":"Sent to an admin to confirm"):"Saved")}};
  openModal("",draw)}
function finOpen(e){const adm=FIN.data.admin,[s]=finState(e),kv=(k,v)=>v?`<dt>${k}</dt><dd>${v}</dd>`:"",orig=e.refund_of&&FIN.data.entries.find(x=>x.id===e.refund_of),inv=e.source==="invoice",open=e.status!=="void"&&adm;
  openModal(`<h2>${e.kind==="expense"||e.kind==="refund"?"\u2212":""}${fusd(e.amount,e.currency)}</h2><p class="muted" style="margin:4px 0 14px">${esc(e.description)}</p><dl class="cp-kv">${kv("Client",esc(finName(e)))}${kv("Type",FIN_KIND[e.kind]+(e.kind==="income"?" · "+FIN_CLASS[e.class]:e.category?" · "+esc(e.category):""))}${kv("Status",s)}${kv("Date",e.on_date?esc(cliDate(e.on_date)):e.status==="paid"?"Not recorded":"")}${kv("Due",e.status!=="paid"&&e.due_date?esc(cliDate(e.due_date)):"")}${kv("Currency",e.currency)}${kv(e.kind==="income"?"Sold by":"Person",esc(finWho(e.team_id)))}${kv("Received by",esc(finWho(e.received_by)))}${kv("Paid with",e.method?esc(FIN_WAY[e.method]||e.method):"")}${kv("Checked",e.status==="paid"?(e.verified?"Verified":"Not verified"):"")}${(e.parts||[]).length?kv("Made of",e.parts.map(p=>`${esc(p.label)}: ${fusd(+p.amount,e.currency)}`).join("<br>")):""}${orig?kv("Refund of",esc(orig.description)):""}${kv("Notes",esc(e.notes))}${kv("Last change",esc(e.reason))}${kv("Came from",FIN_SRC[e.source]+(e.created_name?", "+esc(e.created_name):""))}${kv("ID",`<small>${esc(e.id)}</small>`)}</dl>
   ${inv?'<p class="muted" style="font-size:13px;margin-top:12px">This follows its invoice. Change it on the Invoices page.</p>':""}
   <div class="fn-acts"><button class="btn" data-x>Close</button>${adm?`<button class="btn" data-h>${ic("clock")}History</button>`:""}${open&&!inv?`<button class="btn" data-v>Void</button>`:""}${open&&finGot(e)?`<button class="btn" data-r>Refund</button>`:""}${open&&!inv&&e.kind==="income"&&e.status==="paid"?`<button class="btn" data-u>Not received</button>`:""}${open&&!inv&&e.kind!=="refund"?`<button class="btn" data-e>${ic("edit")}Correct</button>`:""}${open&&!inv&&e.kind==="income"&&e.status!=="paid"?`<button class="btn pri" data-p>${ic("check")}Received</button>`:""}</div>`,(ov,close)=>{
   const on=(k,f)=>{const b=$(`[data-${k}]`,ov);if(b)b.onclick=()=>{close();if(f)setTimeout(f,280)}};on("x");on("h",()=>finHistory(e.id,e.description));on("e",()=>finEdit(e));on("p",()=>finPayAsk(e.id));
   on("v",()=>finAsk("Void this record?","It stops counting everywhere but stays in the history.","Void",r=>["fin_void",{p_id:e.id,p_reason:r},"Voided"]));on("u",()=>finAsk("Not received after all?","It goes back to owed.","Move to owed",r=>["fin_unpaid",{p_id:e.id,p_reason:r},"Moved back to owed"]));
   on("r",()=>finAsk("Record a refund","The payment stays, and the refund is taken off.","Record refund",(r,o2)=>["fin_refund",{p_id:e.id,p_amount:finNum($("#faA",o2).value)||null,p_on:$("#faD",o2).value||null,p_reason:r},"Refund recorded"],`<div><label class="l" for="faA">Amount</label><input class="inp" id="faA" inputmode="decimal" value="${e.amount}"></div><div><label class="l" for="faD">Date</label><input class="inp" id="faD" type="date" value="${cliToday()}" max="${cliToday()}"></div>`))})}
function finAsk(t,p,btn,f,extra=""){openModal(`<h2>${t}</h2><p class="muted" style="margin:8px 0 0;font-size:13.5px">${p}</p><div class="fg">${extra}<div style="grid-column:1/3"><label class="l" for="faR">Why?</label><input class="inp" id="faR" maxlength="300"></div></div><div class="fn-err" role="alert"></div><div class="fn-acts"><button class="btn" data-x>Cancel</button><button class="btn pri" data-ok>${btn}</button></div>`,(ov,close)=>{
  $("[data-x]",ov).onclick=close;$("[data-ok]",ov).onclick=()=>{const a=f($("#faR",ov).value,ov);finSend(ov,close,...a)};softFocus($("#faR",ov),ov,140)})}
function finPayAsk(id){const e=FIN.data&&FIN.data.entries.find(x=>x.id===id);if(!e)return;if(!FIN.data.admin)return toast("Only an admin can confirm payments.");
  openModal(`<h2>${fusd(e.amount,e.currency)} received?</h2><p class="muted" style="margin:6px 0 0">${esc(finName(e)||e.description)}</p><div class="fg"><div><label class="l" for="fpD">Day it arrived</label><input class="inp" id="fpD" type="date" max="${cliToday()}" value="${cliToday()}"></div><div><label class="l" for="fpM">How?</label><select class="inp" id="fpM">${finOpt(FIN_WAY,e.method)}</select></div><div style="grid-column:1/3"><label class="l" for="fpW">Who received it?</label><select class="inp" id="fpW">${finPpl(e.received_by,"Not recorded")}</select></div></div><div class="fn-err" role="alert"></div><div class="fn-acts"><button class="btn" data-x>Cancel</button><button class="btn pri" data-ok>${ic("check")}Yes, received</button></div>`,(ov,close)=>{
   $("[data-x]",ov).onclick=close;$("[data-ok]",ov).onclick=()=>finSend(ov,close,"fin_paid",{p_id:e.id,p_on:$("#fpD",ov).value||null,p_to:$("#fpW",ov).value||null,p_method:$("#fpM",ov).value},"Payment received. It now counts as collected.")})}
function finRecEdit(r,cid){const isNew=!r;r={client_id:cid||"",label:"",amount:"",currency:"CAD",every:"month",status:"pending",optional:false,first_on:"",team_id:"",notes:"",...(r||{})};const act=r.status==="active";
  openModal(`<h2>${isNew?"Add a repeating charge":"Edit charge"}</h2><p class="muted" style="margin:6px 0 0;font-size:13.5px">${isNew?"It starts switched off. Press Activate when the client agrees.":act?"A new price applies to bills that aren't paid yet.":""}</p><div class="fg"><div style="grid-column:1/3"><label class="l" for="frC">Client</label><select class="inp" id="frC">${finClis(r.client_id)}</select></div><div style="grid-column:1/3"><label class="l" for="frL">What is it for?</label><input class="inp" id="frL" maxlength="120" value="${esc(r.label)}" placeholder="e.g. Hosting"></div>
   <div><label class="l" for="frA">Amount</label><input class="inp" id="frA" inputmode="decimal" value="${esc(String(r.amount))}"></div><div><label class="l" for="frU">Currency</label><select class="inp" id="frU">${finOpt({CAD:"CAD",USD:"USD"},r.currency)}</select></div><div><label class="l" for="frE">How often?</label><select class="inp" id="frE"${act?" disabled":""}>${finOpt({month:"Every month",year:"Every year"},r.every)}</select></div><div><label class="l" for="frF">First bill</label><input class="inp" id="frF" type="date" value="${esc(r.first_on||"")}"${act?" disabled":""}></div>
   ${["pending","prospective"].includes(r.status)?`<div><label class="l" for="frS">Status</label><select class="inp" id="frS">${finOpt({pending:"Agreed, not active yet",prospective:"Possible"},r.status)}</select></div>`:""}<div><label class="l" for="frT">Who made the sale?</label><select class="inp" id="frT">${finPpl(r.team_id,"Nobody")}</select></div><label class="fn-chk" style="grid-column:1/3"><input type="checkbox" id="frO"${r.optional?" checked":""}> Optional extra, only on when the client asks</label>
   ${isNew?"":`<div style="grid-column:1/3"><label class="l" for="frR">Why are you changing it?</label><input class="inp" id="frR" maxlength="300"></div>`}</div><div class="fn-err" role="alert"></div><div class="fn-acts"><button class="btn" data-x>Cancel</button><button class="btn pri" data-ok>${ic("check")}${isNew?"Add":"Save"}</button></div>`,(ov,close)=>{const v=s=>{const x=$(s,ov);return x?x.value:""};
   $("[data-x]",ov).onclick=close;$("[data-ok]",ov).onclick=()=>finSend(ov,close,"fin_rec_save",{p:{id:r.id||null,client_id:v("#frC"),label:v("#frL").trim(),amount:finNum(v("#frA")),currency:v("#frU"),every:v("#frE"),first_on:v("#frF"),status:v("#frS")||r.status,team_id:v("#frT"),optional:$("#frO",ov).checked,notes:r.notes||"",reason:v("#frR")}},isNew?"Added. It isn't active yet":"Saved")})}
function finRecOn(r){const t=cliToday(),n=new Date(t+"T12:00:00");n.setMonth(n.getMonth()+1,1);openModal(`<h2>Activate ${esc(r.label)}?</h2><p class="muted" style="margin:8px 0 0;font-size:13.5px">${fusd(r.amount,r.currency)} every ${r.every}. It counts as confirmed from now on, and bills show up by themselves.</p><div class="fg"><div style="grid-column:1/3"><label class="l" for="foD">First bill</label><input class="inp" id="foD" type="date" value="${esc(r.first_on&&r.first_on>=t?r.first_on:isoDay(n))}"></div></div><div class="fn-err" role="alert"></div><div class="fn-acts"><button class="btn" data-x>Cancel</button><button class="btn pri" data-ok>${ic("check")}Activate</button></div>`,(ov,close)=>{$("[data-x]",ov).onclick=close;$("[data-ok]",ov).onclick=()=>finSend(ov,close,"fin_rec_on",{p_id:r.id,p_first:$("#foD",ov).value||null},"Active")})}
const finRecOff=r=>finAsk(`Stop ${esc(r.label)}?`,"Future bills go away. Payments already received stay.","Stop it",w=>["fin_rec_off",{p_id:r.id,p_reason:w},"Stopped"]);
const FIN_FLD={amount:"Amount",on_date:"Date",due_date:"Due",description:"What for",client_id:"Client",currency:"Currency",status:"Status",class:"Type",category:"Category",spend:"Business or personal",method:"Paid with",team_id:"Person",received_by:"Received by",verified:"Verified",in_balance:"In the bank figure",notes:"Notes",label:"What for",every:"How often",first_on:"First bill",optional:"Optional",original_funds:"Original funds",bank_funds:"In the bank",card_balance:"Owed on the card",credit_limit:"Card limit"};
async function finHistory(id,title){const r=await finRpc("fin_history",{p_id:id});if(!r.ok)return toast(finErr(r),{bad:1});
  const val=(k,v)=>v===null||v===undefined||v===""?"empty":k==="client_id"?(finClient(v)||{name:"a client"}).name:k==="team_id"||k==="received_by"?finWho(v):v===true?"yes":v===false?"no":String(v);
  const one=h=>{const n=h.new||{},o=h.old,ch=o?Object.keys(FIN_FLD).filter(k=>k in n&&JSON.stringify(n[k])!==JSON.stringify(o[k])).map(k=>`${FIN_FLD[k]}: ${esc(val(k,o[k]))} → <b>${esc(val(k,n[k]))}</b>`):[`Added: <b>${esc(n.description||n.label||"")}</b> ${n.amount?fusd(+n.amount,n.currency):""}`];
    return ch.length?`<div>${id||!o?"":`<b>${esc(n.description||n.label||"Balances")}</b><br>`}${ch.join("<br>")}<small>${esc(h.who||"The app")} · ${esc(new Date(h.at).toLocaleString("en-US",{dateStyle:"medium",timeStyle:"short"}))}${o&&n.reason?" · "+esc(n.reason):""}</small></div>`:""};
  openModal(`<h2>History</h2><p class="muted" style="margin:4px 0 8px">${esc(title)}</p><div class="fn-hist">${(r.data||[]).map(one).join("")||"No changes yet."}</div><div class="fn-acts"><button class="btn" data-x>Close</button></div>`,(ov,close)=>{$("[data-x]",ov).onclick=close})}
setInterval(()=>{if(S.ready&&S.me&&!document.hidden&&!$(".ov.on"))finLoad(false)},90000);
'''


def inject(ui):
    """Adds the Money pages to the shared page. Must run last: it switches over functions the other modules define."""
    css_at, js_at = "</style>\n</head>", "</script>\n</body>"
    assert ui.count(css_at) == 1 and ui.count(js_at) == 1
    return ui.replace(css_at, FIN_CSS + css_at, 1).replace(js_at, FIN_JS + js_at, 1)
