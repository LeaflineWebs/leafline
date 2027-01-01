"""12.6 folds the rarely used parts of pages away. Importing this opens them all in every page a test makes,
so the older tests can reach what's inside. The folding itself is tested in test_folds.py."""
from playwright.sync_api import Browser, BrowserContext
JS = """addEventListener('DOMContentLoaded',()=>{try{
 ['lead','leadm','pweek','team','board','client','ivc','ivt','ivx',...['accCard','extCard','themeCard','callCard','lgenCard','updCard','adPeople','adNew','adTargets','adNums','adExp','hlCard'].map(x=>'card:'+x)].forEach(k=>MORE[k]=true);
 ['note','tb','calls','cal'].forEach(k=>XTRA[k]=true)}catch(e){}})"""
_ctx, _page = Browser.new_context, Browser.new_page
def new_context(self, **k):
    c = _ctx(self, **k); c.add_init_script(JS); return c
def new_page(self, **k):
    p = _page(self, **k); p.add_init_script(JS); return p
Browser.new_context, Browser.new_page = new_context, new_page
