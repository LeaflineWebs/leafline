"""Leafline niche ideas (12.2): a shared board of niches (kinds of businesses) the team could focus on.

Each idea has a name, where it stands (Idea, Researching, Testing, Focusing on it, Dropped), a one-line summary, what we
would do for that niche (the plan), the details (prices, competitors, research), the words to type in Find Leads, tags,
and comments from teammates. "Find leads" opens Find Leads with the niche's search words filled in.

The rules (who can see, add, edit, delete) live in the database: supabase/migrations/20261221000021_niches.sql.
Saving sends the version the person started from, so two people editing the same idea can't overwrite each other."""

NICHE_CSS = r'''
/* ================= Niche ideas (12.2) ================= */
@media (min-width:861px){#pg-niches{padding-bottom:40px}}
.ni-head{display:flex;align-items:flex-end;justify-content:space-between;gap:14px;flex-wrap:wrap;margin-bottom:4px}
.ni-head h3{font-size:20px;font-weight:800}.ni-head .muted{font-size:13px;margin-top:2px;max-width:640px;line-height:1.45}
.ni-bar{display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin:10px 0 14px}
.ni-qw{position:relative;flex:1 1 240px;min-width:0;display:flex}
.ni-qw .ic{position:absolute;left:12px;top:50%;transform:translateY(-50%);width:17px;height:17px;color:var(--muted);pointer-events:none}
.ni-q{flex:1;min-width:0;height:40px;padding:0 14px 0 38px;border-radius:14px;background:rgba(0,0,0,.16);border:1px solid var(--line);color:var(--text)}
.ni-bar select{height:40px;min-width:0}
.ni-counts{display:flex;gap:6px;flex-wrap:wrap;margin:0 0 12px}
.ni-counts button{height:30px;padding:0 12px;border-radius:15px;font-size:12.5px;font-weight:700;background:rgba(255,255,255,.04);border:1px solid var(--line);color:var(--text2);cursor:pointer}
.ni-counts button.on{color:var(--text);border-color:var(--accent-line);background:rgba(var(--accent-rgb),.12)}
.ni-counts button b{font-variant-numeric:tabular-nums;margin-left:4px}
.ni-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(300px,1fr));gap:12px}
.ni-card{display:flex;flex-direction:column;gap:8px;min-width:0;text-align:left;padding:16px;border-radius:20px;background:rgba(0,0,0,.14);border:1px solid var(--line);cursor:pointer;
  transition:background-color var(--d-hover,.15s) var(--e-out,ease),border-color var(--d-hover,.15s) var(--e-out,ease)}
.ni-card:hover,.ni-card:focus-visible{background:rgba(255,255,255,.045);border-color:var(--accent-line)}
.ni-card.drop{opacity:.6}
.ni-top{display:flex;align-items:flex-start;justify-content:space-between;gap:10px;min-width:0}
.ni-top b{font-size:16px;font-weight:800;min-width:0;overflow-wrap:anywhere}
.ni-pitch{font-size:13.5px;color:var(--text2);line-height:1.45;overflow-wrap:anywhere}
.ni-plan{font-size:13px;color:var(--muted);line-height:1.5;white-space:pre-wrap;overflow-wrap:anywhere;display:-webkit-box;-webkit-line-clamp:3;-webkit-box-orient:vertical;overflow:hidden}
.ni-tags{display:flex;gap:4px;flex-wrap:wrap;min-width:0}
.ni-tag{display:inline-flex;align-items:center;height:22px;padding:0 8px;border-radius:11px;font-size:11.5px;font-weight:600;background:rgba(255,255,255,.06);color:var(--text2);border:1px solid var(--line);max-width:100%;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.ni-meta{margin-top:auto;padding-top:4px;font-size:12px;color:var(--muted);display:flex;gap:6px;flex-wrap:wrap;align-items:center}
.ni-meta .ic{width:14px;height:14px;vertical-align:-2px}
.ni-st{display:inline-flex;align-items:center;gap:5px;height:22px;padding:0 8px;border-radius:11px;font-size:11.5px;font-weight:700;white-space:nowrap;flex:none;background:rgba(255,255,255,.06);color:var(--text2);border:1px solid var(--line)}
.ni-st i{width:7px;height:7px;border-radius:50%;background:currentColor}
.ni-st.s-idea{color:#C9B8FF;background:rgba(201,184,255,.1);border-color:rgba(201,184,255,.3)}
.ni-st.s-researching{color:#8FC7F0;background:rgba(143,199,240,.1);border-color:rgba(143,199,240,.3)}
.ni-st.s-testing{color:#EBC15C;background:rgba(235,193,92,.1);border-color:rgba(235,193,92,.3)}
.ni-st.s-active{color:#5BE39A;background:rgba(91,227,154,.1);border-color:rgba(91,227,154,.3)}
.ni-st.s-dropped{color:var(--muted)}
.ni-empty{margin-top:14px}
.dlg.ni-wide{width:min(720px,94vw)}
.ni-dlg h2{display:flex;align-items:center;gap:10px;flex-wrap:wrap;overflow-wrap:anywhere}
.ni-dlg .ni-sub{margin:6px 0 0;font-size:13px;color:var(--muted);line-height:1.5;overflow-wrap:anywhere}
.ni-sec{margin-top:16px}
.ni-sec h4{font-size:11.5px;font-weight:800;letter-spacing:.6px;text-transform:uppercase;color:var(--muted);margin:0 0 6px}
.ni-txt{font-size:14px;line-height:1.55;white-space:pre-wrap;overflow-wrap:anywhere;color:var(--text)}
.ni-txt.none{color:var(--muted);font-style:italic}
.ni-find{display:flex;gap:10px;align-items:center;flex-wrap:wrap}
.ni-find .ni-txt{flex:1 1 200px;min-width:0}
.ni-cm{display:flex;flex-direction:column;gap:8px;max-height:min(40vh,360px);overflow-y:auto;overscroll-behavior:contain}
.ni-c{padding:10px 12px;border-radius:14px;background:rgba(0,0,0,.16);border:1px solid var(--line);min-width:0}
.ni-c .hd{display:flex;align-items:center;gap:8px;font-size:12px;color:var(--muted)}
.ni-c .hd b{color:var(--text);font-size:12.5px}.ni-c .hd .sp{flex:1}
.ni-c .hd button{color:var(--muted);font-size:12px;padding:2px 6px;border-radius:8px}.ni-c .hd button:hover{color:#FF9AA0;background:rgba(255,120,120,.08)}
.ni-c p{margin:4px 0 0;font-size:13.5px;line-height:1.5;white-space:pre-wrap;overflow-wrap:anywhere}
.ni-add{display:flex;gap:8px;align-items:flex-end;margin-top:10px}
.ni-add textarea{flex:1;min-width:0;resize:vertical;font:inherit;font-size:14px;line-height:1.45}
.ni-dlg textarea.inp{resize:vertical;font:inherit;font-size:14px;line-height:1.5;width:100%}
.ni-acts{display:flex;gap:8px;flex-wrap:wrap;margin-top:18px;align-items:center}.ni-acts .sp{flex:1}
.ni-err{color:#FF9AA0;font-size:13px;min-height:18px;margin-top:6px;overflow-wrap:anywhere}
.ni-cnt{float:right;font-weight:500;color:var(--muted);font-size:11.5px}
@media (max-width:860px){
  .ni-grid{grid-template-columns:minmax(0,1fr)}
  .ni-bar select{flex:1 1 40%}
  .ni-acts .btn{flex:1 1 auto}.ni-acts .sp{display:none}
}
'''

NICHE_JS = r'''
/* ================= Niche ideas (12.2) ================= */
const NI={list:null,admin:false,me:null,missing:false,err:"",at:0,loading:null,
  f:(()=>{const d={q:"",st:"open",sort:"updated"};try{return Object.assign(d,JSON.parse(localStorage.getItem("lf_ni_f")||"{}"),{q:""})}catch(e){return d}})()};
const NI_MISSING="Niche ideas need the 21st database update. An admin opens RUN_IN_SUPABASE.sql, copies all of it into Supabase > SQL Editor and presses Run. Nothing existing is changed.";
const NI_ST={idea:"Idea",researching:"Researching",testing:"Testing",active:"Focusing on it",dropped:"Dropped"};
async function niRpc(fn,args){let r;try{r=await api("sb_rpc",fn,args||{})}catch(e){r={ok:false,error:e.message}}
  r=r||{ok:false,error:"No answer from the database."};if(r.missing)NI.missing=true;return r}
const niErr=r=>r&&r.missing?NI_MISSING:r&&r.offline?"You're offline. Try again when you're back online.":String((r&&r.error)||"Something went wrong.").replace(/^.*?ERROR:\s*/,"");
function niPersist(){try{localStorage.setItem("lf_ni_f",JSON.stringify({...NI.f,q:""}))}catch(e){}}
function niLoad(force){
  if(!S.me)return Promise.resolve(false);
  if(!force&&NI.list&&Date.now()-NI.at<30000)return Promise.resolve(true);
  if(NI.loading)return NI.loading;
  NI.loading=niRpc("niche_list").then(r=>{
    if(r.ok&&r.data){NI.list=r.data.niches||[];NI.admin=!!r.data.admin;NI.me=r.data.me||null;NI.missing=false;NI.err="";NI.at=Date.now()}
    else if(r.missing){NI.list=[];NI.at=Date.now()}else NI.err=niErr(r);
    return r.ok}).finally(()=>{NI.loading=null});
  return NI.loading;
}
const niFind=id=>(NI.list||[]).find(n=>n.id===id);
function niPut(n){if(!n||!n.id)return;const l=NI.list||(NI.list=[]),i=l.findIndex(x=>x.id===n.id);if(i<0)l.unshift(n);else l[i]=n}
const niMine=n=>!!n&&!!S.me&&(n.created_by===S.me.id||NI.admin);
const niAgo=s=>{if(!s)return "";const t=new Date(s).getTime();if(isNaN(t))return "";const m=(Date.now()-t)/6e4;
  return m<1?"just now":m<60?Math.round(m)+" min ago":m<1440?Math.round(m/60)+" h ago":m<2880?"yesterday":new Date(t).toLocaleDateString("en-US",{month:"short",day:"numeric",year:new Date(t).getFullYear()===new Date().getFullYear()?undefined:"numeric"})};
const niStChip=st=>`<span class="ni-st s-${esc(st)}"><i></i>${esc(NI_ST[st]||st)}</span>`;
const niTags=n=>(n.tags||[]).length?`<div class="ni-tags">${n.tags.map(t=>`<span class="ni-tag">${esc(t)}</span>`).join("")}</div>`:"";
function niMatches(n){
  const f=NI.f,q=f.q.trim().toLowerCase();
  if(f.st==="open"&&n.status==="dropped")return false;
  if(NI_ST[f.st]&&n.status!==f.st)return false;
  if(q){const hay=[n.name,n.pitch,n.plan,n.details,n.search_terms,...(n.tags||[]),n.created_name,...(n.comments||[]).map(c=>c.body)].join(" ").toLowerCase();if(!q.split(/\s+/).every(w=>hay.includes(w)))return false}
  return true;
}
function niSorted(rows){
  const rank={active:0,testing:1,researching:2,idea:3,dropped:4},rk=x=>x in rank?rank[x]:5,s=NI.f.sort;
  const by={updated:(a,b)=>String(b.updated_at).localeCompare(String(a.updated_at)),name:(a,b)=>a.name.localeCompare(b.name),
    status:(a,b)=>rk(a.status)-rk(b.status)||a.name.localeCompare(b.name),added:(a,b)=>String(b.created_at).localeCompare(String(a.created_at))}[s]||((a,b)=>0);
  return rows.slice().sort(by);
}
function niCardHTML(n){
  const nc=(n.comments||[]).length,who=n.updated_name||n.created_name;
  return `<div role="listitem" tabindex="0" class="ni-card${n.status==="dropped"?" drop":""}" data-ni="${esc(n.id)}" aria-label="${esc(n.name)}, open">
    <div class="ni-top"><b>${esc(n.name)}</b>${niStChip(n.status)}</div>
    ${n.pitch?`<div class="ni-pitch">${esc(n.pitch)}</div>`:""}
    ${n.plan?`<div class="ni-plan">${esc(n.plan)}</div>`:""}
    ${niTags(n)}
    <div class="ni-meta"><span>${who?esc(who)+" · ":""}${esc(niAgo(n.updated_at))}</span>${nc?`<span>· ${ic("chat")} ${nc}</span>`:""}</div>
  </div>`;
}
async function renderNiches(q){
  const pg=$("#pg-niches");if(!pg)return;
  if(!NI.list&&!pg.firstElementChild)pg.innerHTML=`<div class="card empty pop" style="margin-top:30px"><b>Loading niche ideas…</b></div>`;
  await niLoad(!q);
  if(S.page!=="niches")return;
  const head=`<div class="ni-head"><div><h3>Niche ideas</h3><div class="muted">Kinds of businesses we could focus on: what we'd do for them, why it could work, and the details. Everyone on the team can add ideas, edit them and comment.</div></div><div class="acts"><button class="btn pri" id="niAdd">${ic("plus")}Add a niche idea</button></div></div>`;
  if(NI.missing){pg.dataset.sig="";pg.innerHTML=`<div class="ni-head"><div><h3>Niche ideas</h3></div></div><div class="card empty pop"><div class="bub">${ic("bulb")}</div><b>Not switched on yet</b><div>${esc(NI_MISSING)}</div></div>`;hydrateIcons(pg);return}
  if(NI.err&&!NI.list){pg.dataset.sig="";pg.innerHTML=`<div class="card empty pop" style="margin-top:30px"><b>Couldn't load niche ideas</b><div>${esc(NI.err)}</div><button class="btn" id="niRetry">Try again</button></div>`;$("#niRetry",pg).onclick=()=>renderNiches(false);return}
  const all=NI.list||[],f=NI.f,rows=niSorted(all.filter(niMatches));
  const sig=JSON.stringify([all,f,S.me&&S.me.id]);
  if(q&&pg.dataset.sig===sig)return;pg.dataset.sig=sig;
  const qa=document.activeElement,hadQ=qa&&qa.id==="niQ",sel=hadQ?[qa.selectionStart,qa.selectionEnd]:null,top=pg.scrollTop;
  const cnt=k=>all.filter(n=>k==="open"?n.status!=="dropped":k==="all"?true:n.status===k).length;
  const chips=[["open","Open"],...Object.entries(NI_ST),["all","All"]].filter(([k])=>k==="open"||k==="all"||cnt(k)>0||f.st===k);
  pg.innerHTML=head+(all.length?`<div class="ni-bar">
      <label class="ni-qw"><i class="ic" data-ic="search"></i><input class="ni-q" id="niQ" placeholder="Search ideas, plans, details, comments" value="${esc(f.q)}" aria-label="Search niche ideas" autocomplete="off"></label>
      <select class="inp" id="niSort" aria-label="Sort">${[["updated","Recently changed"],["added","Newest added"],["name","Name"],["status","Furthest along"]].map(([k,t])=>`<option value="${k}"${f.sort===k?" selected":""}>${t}</option>`).join("")}</select>
    </div>
    <div class="ni-counts" role="group" aria-label="Filter by status">${chips.map(([k,t])=>`<button type="button" data-st="${k}" class="${f.st===k?"on":""}" aria-pressed="${f.st===k}">${esc(t)}<b>${cnt(k)}</b></button>`).join("")}</div>
    ${rows.length?`<div class="ni-grid" role="list">${rows.map(niCardHTML).join("")}</div>`:`<div class="card empty ni-empty"><b>No ideas match</b><div>Try another search or status.</div></div>`}`
    :`<div class="card empty ni-empty pop"><div class="bub">${ic("bulb")}</div><b>No niche ideas yet</b><div>Write down the first one: a kind of business we could go after and what we'd do for them.</div><button class="btn pri" id="niAdd2">${ic("plus")}Add a niche idea</button></div>`);
  hydrateIcons(pg);pg.scrollTop=top;
  $("#niAdd",pg).onclick=()=>niEdit(null);const a2=$("#niAdd2",pg);if(a2)a2.onclick=()=>niEdit(null);
  const qi=$("#niQ",pg);
  if(qi){qi.oninput=()=>{NI.f.q=qi.value;renderNiches(true)};if(hadQ){qi.focus();try{qi.setSelectionRange(sel[0],sel[1])}catch(e){}}}
  const so=$("#niSort",pg);if(so)so.onchange=()=>{NI.f.sort=so.value;niPersist();renderNiches(true)};
  $$("[data-st]",pg).forEach(b=>b.onclick=()=>{NI.f.st=b.dataset.st;niPersist();renderNiches(true)});
  $$("[data-ni]",pg).forEach(c=>{c.onclick=()=>niOpen(c.dataset.ni);c.onkeydown=e=>{if(e.key==="Enter"||e.key===" "){e.preventDefault();niOpen(c.dataset.ni)}}});
}
function niRefresh(){if(S.page==="niches"){const pg=$("#pg-niches");if(pg)pg.dataset.sig="";renderNiches(true)}}

/* ---------- one idea: everything about it, plus comments ---------- */
function niOpen(id){
  const n0=niFind(id);if(!n0)return;
  let n=n0;
  openModal(`<div class="ni-dlg" id="niView"></div>`,(ov,close)=>{
    $(".dlg",ov).classList.add("ni-wide");
    const box=$("#niView",ov);
    const paint=keep=>{
      const draft=keep?($("#niCm",box)||{}).value||"":"";
      const sec=(t,v,empty)=>`<div class="ni-sec"><h4>${t}</h4><div class="ni-txt${v?"":" none"}">${v?esc(v):empty}</div></div>`;
      box.innerHTML=`<h2>${esc(n.name)} ${niStChip(n.status)}</h2>
        <div class="ni-sub">${n.created_name?"Added by "+esc(n.created_name)+" · ":""}${esc(niAgo(n.created_at))}${n.updated_name&&n.updated_at!==n.created_at?" · changed by "+esc(n.updated_name)+" "+esc(niAgo(n.updated_at)):""}</div>
        ${n.pitch?`<div class="ni-sec"><div class="ni-txt">${esc(n.pitch)}</div></div>`:""}
        ${sec("What we'd do",n.plan,"No plan written yet.")}
        ${sec("Details",n.details,"No details yet.")}
        <div class="ni-sec"><h4>Find Leads search words</h4><div class="ni-find"><div class="ni-txt${n.search_terms?"":" none"}">${n.search_terms?esc(n.search_terms):"None yet."}</div>${n.search_terms?`<button class="btn sm" data-find>${ic("search")}Find leads</button>`:""}</div></div>
        ${(n.tags||[]).length?`<div class="ni-sec"><h4>Tags</h4>${niTags(n)}</div>`:""}
        <div class="ni-sec"><h4>Comments</h4>
          ${(n.comments||[]).length?`<div class="ni-cm">${n.comments.map(c=>`<div class="ni-c"><div class="hd"><b>${esc(c.created_name||"Teammate")}</b><span>${esc(niAgo(c.created_at))}</span><span class="sp"></span>${S.me&&(c.created_by===S.me.id||NI.admin)?`<button type="button" data-cdel="${esc(c.id)}" aria-label="Remove comment">Remove</button>`:""}</div><p>${esc(c.body)}</p></div>`).join("")}</div>`:`<div class="ni-txt none">No comments yet.</div>`}
          <div class="ni-add"><textarea class="inp" id="niCm" rows="2" maxlength="2000" placeholder="Add a comment, an idea or something you found out" aria-label="Comment">${esc(draft)}</textarea><button class="btn pri" data-cadd>Post</button></div>
          <div class="ni-err" id="niCErr" role="alert"></div></div>
        <div class="ni-acts">${niMine(n)?`<button class="btn" data-del>${ic("trash")}Delete</button>`:""}<span class="sp"></span><button class="btn" data-x>Close</button><button class="btn pri" data-edit>${ic("edit")}Edit</button></div>`;
      hydrateIcons(box);const cm=$(".ni-cm",box);if(cm)cm.scrollTop=cm.scrollHeight;
      $("[data-x]",box).onclick=close;
      $("[data-edit]",box).onclick=()=>{close();niEdit(n)};
      const fb=$("[data-find]",box);if(fb)fb.onclick=()=>{close();niFindLeads(n)};
      const db=$("[data-del]",box);if(db)db.onclick=async()=>{
        if(!confirm(`Delete the niche idea "${n.name}"? Its comments are deleted too. This can't be undone.`))return;
        db.disabled=true;const r=await niRpc("niche_delete",{p_id:n.id});db.disabled=false;
        if(!r.ok){$("#niCErr",box).textContent=niErr(r);return}
        NI.list=(NI.list||[]).filter(x=>x.id!==n.id);close();toast(`${n.name} deleted`);niRefresh()};
      const post=$("[data-cadd]",box),ta=$("#niCm",box),err=$("#niCErr",box);
      post.onclick=async()=>{const t=ta.value.trim();err.textContent="";if(!t){ta.focus();return}
        post.disabled=true;post.textContent="Posting…";const r=await niRpc("niche_comment",{p_niche:n.id,p_body:t});post.disabled=false;post.textContent="Post";
        if(!r.ok){err.textContent=niErr(r);return}
        ta.value="";n=r.data;niPut(n);paint(false);niRefresh()};
      ta.onkeydown=e=>{if(e.key==="Enter"&&(e.ctrlKey||e.metaKey)){e.preventDefault();post.click()}};
      $$("[data-cdel]",box).forEach(b=>b.onclick=async()=>{
        if(!confirm("Remove this comment?"))return;
        b.disabled=true;const r=await niRpc("niche_comment_delete",{p_id:b.dataset.cdel});b.disabled=false;
        if(!r.ok){err.textContent=niErr(r);return}
        n=r.data;niPut(n);paint(true);niRefresh()});
    };
    paint(false);
  });
}
/* Find Leads with the niche's search words filled in (nothing starts until you press Search) */
function niFindLeads(n){
  go("find").then(()=>{const t=$("#fType");if(t){t.value=String(n.search_terms||"").slice(0,80);t.dispatchEvent(new Event("input",{bubbles:true}))}openFindForm(true);
    toast(`Search words for ${n.name} filled in. Add the area and press Search.`)});
}

/* ---------- add / edit ---------- */
function niEdit(n){
  const isNew=!n;n=n||{name:"",status:"idea",pitch:"",plan:"",details:"",search_terms:"",tags:[]};
  return openModal(`<div class="ni-dlg"><h2>${isNew?"Add a niche idea":"Edit "+esc(n.name)}</h2>
    <p class="ni-sub">Only the name is needed. Write as much or as little as you like, you can always come back to it.</p>
    <div class="fg">
      <div style="grid-column:1/3"><label class="l" for="neName">Niche</label><input class="inp" id="neName" maxlength="80" value="${esc(n.name)}" placeholder="e.g. Dentists, Roofers, Med spas"></div>
      <div><label class="l" for="neSt">Where it stands</label><select class="inp" id="neSt">${Object.entries(NI_ST).map(([k,t])=>`<option value="${k}"${n.status===k?" selected":""}>${t}</option>`).join("")}</select></div>
      <div><label class="l" for="neFind">Find Leads search words</label><input class="inp" id="neFind" maxlength="80" value="${esc(n.search_terms)}" placeholder="e.g. Dentist"></div>
      <div style="grid-column:1/3"><label class="l" for="nePitch">In one line: why this niche?</label><input class="inp" id="nePitch" maxlength="300" value="${esc(n.pitch)}" placeholder="e.g. Lots of money, most of their websites are old"></div>
      <div style="grid-column:1/3"><label class="l" for="nePlan">What we'd do for them <span class="ni-cnt" id="nePlanN"></span></label><textarea class="inp" id="nePlan" rows="7" maxlength="8000" placeholder="The offer, the services, the price, how we'd pitch it, the first steps...">${esc(n.plan)}</textarea></div>
      <div style="grid-column:1/3"><label class="l" for="neDet">Details <span class="ni-cnt" id="neDetN"></span></label><textarea class="inp" id="neDet" rows="5" maxlength="8000" placeholder="Research, competitors, what they usually pay, objections, contacts, links...">${esc(n.details)}</textarea></div>
      <div style="grid-column:1/3"><label class="l" for="neTags">Tags</label><input class="inp" id="neTags" maxlength="300" value="${esc((n.tags||[]).join(", "))}" placeholder="e.g. Health, High ticket, Local"></div>
    </div>
    <div class="ni-err" id="neErr" role="alert"></div>
    <div class="ni-acts"><span class="sp"></span><button class="btn" data-x>Cancel</button><button class="btn pri" data-ok>${ic("check")}${isNew?"Add idea":"Save"}</button></div></div>`,(ov,cl)=>{
    $(".dlg",ov).classList.add("ni-wide");
    const v=s=>$(s,ov).value;
    const cur=()=>JSON.stringify([v("#neName").trim(),v("#neSt"),v("#nePitch").trim(),v("#nePlan"),v("#neDet"),v("#neFind").trim(),v("#neTags").split(",").map(t=>t.trim()).filter(Boolean).join(", ")]);
    const base0=cur(),dirty=()=>cur()!==base0;
    const sure=()=>!dirty()||confirm("Close without saving? What you typed here will be lost.");
    /* clicking outside or pressing Escape never throws away what you typed */
    const outside=e=>{if(e.target===ov&&!sure())e.stopImmediatePropagation()};
    const esc_=e=>{if(!ov.isConnected||!ov.classList.contains("on")){guard();return}
      if(e.key==="Escape"&&ov===[...document.querySelectorAll(".ov")].pop()&&!sure())e.stopImmediatePropagation()};
    const guard=()=>window.removeEventListener("keydown",esc_,true);
    ov.addEventListener("mousedown",outside,true);window.addEventListener("keydown",esc_,true);
    const cnt=(ta,lab)=>{const f=()=>{const l=ta.value.length;lab.textContent=l>6000?`${l} / 8000`:""};ta.addEventListener("input",f);f()};
    cnt($("#nePlan",ov),$("#nePlanN",ov));cnt($("#neDet",ov),$("#neDetN",ov));
    $("[data-x]",ov).onclick=()=>{if(sure()){guard();cl()}};
    $("[data-ok]",ov).onclick=async()=>{const e=$("#neErr",ov),b=$("[data-ok]",ov);e.textContent="";
      const nm=v("#neName").trim();if(!nm){e.textContent="Type the niche's name.";return $("#neName",ov).focus()}
      const tags=[],seenT=new Set();v("#neTags").split(",").map(t=>t.trim().replace(/^#/,"").slice(0,30)).filter(Boolean).forEach(t=>{if(!seenT.has(t.toLowerCase())){seenT.add(t.toLowerCase());tags.push(t)}});
      if(tags.length>12){e.textContent="Up to 12 tags.";return $("#neTags",ov).focus()}
      const p={id:n.id||null,updated_at:n.updated_at||null,name:nm,status:v("#neSt"),pitch:v("#nePitch").trim(),plan:v("#nePlan"),details:v("#neDet"),search_terms:v("#neFind").trim(),tags};
      b.disabled=true;b.textContent="Saving…";const r=await niRpc("niche_save",{p});b.disabled=false;b.innerHTML=ic("check")+(isNew?"Add idea":"Save");hydrateIcons(b);
      if(!r.ok){e.textContent=niErr(r);if(/Someone else changed|deleted/.test(e.textContent))niLoad(true).then(niRefresh);return}
      niPut(r.data);guard();cl();toast(isNew?`${r.data.name} added`:"Saved");logNote(isNew?`New niche idea: ${r.data.name}`:`Updated niche idea: ${r.data.name}`);
      niRefresh();niLoad(true).then(niRefresh)};
    softFocus($(isNew?"#neName":"#nePlan",ov),ov,140)});
}
/* keep the list fresh while it's open (other people add ideas and comments too) */
setInterval(()=>{if(S.ready&&S.page==="niches"&&!document.hidden&&!$(".ov.on"))niLoad(true).then(()=>renderNiches(true))},60000);
'''


def inject(ui):
    """Adds the Niche ideas page to the shared page."""
    css_at, js_at = "</style>\n</head>", "</script>\n</body>"
    assert ui.count(css_at) == 1 and ui.count(js_at) == 1
    return ui.replace(css_at, NICHE_CSS + css_at, 1).replace(js_at, NICHE_JS + js_at, 1)
