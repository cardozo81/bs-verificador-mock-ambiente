'use strict';
// Reuse the test-only Playwright/Edge already present in the portal CI.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {pathToFileURL,fileURLToPath}=require('node:url');
const {chromium}=require('playwright');
const root=path.resolve(process.argv[2]||'');
assert.match(path.basename(path.dirname(root)),/^bc-homologacao-[a-f0-9]{32}$/);
assert.equal(path.basename(root),'Offline');
const manifest=JSON.parse(fs.readFileSync(path.join(root,'manifest.json'),'utf8'));
assert.equal(manifest.records,23);
const members=new Set(manifest.components.map(x=>x.path));
const html=new Set([...members].filter(x=>x.endsWith('.html')));
assert.ok(html.size>23);
(async()=>{
 const browser=await chromium.launch({channel:'msedge',headless:true});
 const external=[],errors=[],dialogs=[];
 try{
  const ctx=await browser.newContext({viewport:{width:1366,height:900}});
  await ctx.route('http**',route=>{external.push(route.request().url());return route.abort();});
  const page=await ctx.newPage();
  page.on('pageerror',e=>errors.push(e.message));
  page.on('dialog',async d=>{dialogs.push(d.message());await d.dismiss();});
  const fileUrl=name=>pathToFileURL(path.join(root,name)).href;
  const queue=['index.html'],visited=new Set();
  let dangerList=null,dangerPair=null,dangerDiff=null;
  while(queue.length){
   const name=queue.shift();
   if(visited.has(name))continue;
   visited.add(name);
   await page.goto(fileUrl(name),{waitUntil:'load'});
   assert.equal(await page.locator('main h1').count(),1,name);
   assert.equal(await page.locator('script,iframe,object,embed,img,svg').count(),0,'active markup in '+name);
   assert.equal(await page.evaluate(()=>typeof window.__bcFixtureExecuted),'undefined',name);
   const csp=await page.locator('meta[http-equiv="Content-Security-Policy"]').getAttribute('content');
   assert.match(csp,/default-src 'none'/);
   for(const link of await page.locator('a[href]').evaluateAll(nodes=>nodes.map(n=>({url:n.href,text:n.textContent})))){
    const url=new URL(link.url);
    assert.equal(url.protocol,'file:',name+' external link');
    const target=path.resolve(fileURLToPath(url));
    assert.equal(path.dirname(target),root,'link escaped the package');
    const leaf=path.basename(target);
    assert.ok(members.has(leaf)||leaf==='manifest.json','unlisted target '+leaf);
    assert.ok(fs.statSync(target).isFile(),'missing target '+leaf);
    if(leaf.endsWith('.html')&&!visited.has(leaf))queue.push(leaf);
    if(link.text==='danger.skye'){dangerList=name;dangerPair=leaf;}
   }
   if(name.startsWith('diff-')&&(await page.locator('pre').allTextContents()).some(t=>t.includes('window.__bcFixtureExecuted'))){
    dangerDiff=name;
    const captured=(await page.locator('pre').allTextContents()).join('\n');
    assert.ok(captured.includes('<script>window.__bcFixtureExecuted='));
    assert.ok(captured.includes('<img src="https://example.invalid/bc-fixture"'));
    assert.equal(await page.locator('details').count(),2);
   }
  }
  assert.deepEqual([...visited].sort(),[...html].sort(),'all manifest HTML is reachable from index');
  assert.ok(dangerList&&dangerPair&&dangerDiff,'hostile literal is reachable');
  // Exercise real navigation and native details interaction, not only URL reads.
  await page.goto(fileUrl(dangerList));
  await page.getByRole('link',{name:'danger.skye',exact:true}).click();
  assert.equal(page.url(),fileUrl(dangerPair));
  await page.locator('a[href="'+dangerDiff+'"]').click();
  assert.equal(page.url(),fileUrl(dangerDiff));
  await page.locator('details').nth(1).locator('summary').click();
  assert.equal(await page.locator('details').nth(1).evaluate(e=>e.open),true);
  await page.getByRole('link',{name:'Arquivo',exact:true}).click();
  assert.equal(page.url(),fileUrl(dangerPair));
  assert.deepEqual(external,[],'no network requests');
  assert.deepEqual(errors,[],'no page errors');
  assert.deepEqual(dialogs,[],'no dialogs');
  console.log('PASS offline extracted comparison bundle: '+visited.size+' reachable HTML pages; inert content and navigation; sources closed');
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;});
