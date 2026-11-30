/* Run with Playwright installed: node --test test_ui_languages.cjs
 * Entirely mocked API: no production data, credentials or email requests.
 */
const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {chromium} = require('playwright');
const root = __dirname;
const job = {id:1, order_number:'TEST-001', brief_description:'Práca', location_id:1, location_name:'Dolný Kubín', active:true, norm_mode:'time', parts:[{id:1,item_number:'P-123',part_name:'Uložiť',norm_per_hour:120}],errors:[{id:1,name:'Práca'}],reporting_enabled:false};
const user = {id:1, name:'Práca', display_name:'Práca', role:'admin',personal_number:'TEST',location_ids:[1]};
const locations = [{id:1,name:'Práca',city:'Dolný Kubín',km_enabled:true,reporting_enabled:false}];
const questions = JSON.parse(fs.readFileSync(path.join(root,'quality/oktorun_questions.json'),'utf8'));
const pending = {id:1,user_id:1,user_name:'Práca',personal_number:'TEST',location_id:1,location_name:'Práca',work_date:'2026-11-30',type:'Práca',time_from:'06:00',time_to:'14:00',break_minutes:30,hours:7.5,status:'pending',note:'Uložiť',billing_confirmed:true};

async function fixture(browser, role='admin', lang='sk') {
  const page = await browser.newPage({viewport:{width:1365,height:900}});
  const errors=[]; page.on('pageerror',e=>errors.push(e.message));
  await page.addInitScript(({lang})=>{if(!localStorage.getItem('miell_language'))localStorage.setItem('miell_language',lang);localStorage.setItem('dochadzka_token','test-only');},{lang});
  await page.route('**/*',async route=>{
    const url=new URL(route.request().url()), p=url.pathname;
    if(p.includes('/api/')){
      let data={};
      if(p==='/api/me')data={...user,role};
      else if(p==='/quality/api/me')data={user:{...user,role}};
      else if(p==='/quality/api/dashboard')data={jobs:[{...job,checked:28,ok:27,nok:1}],checked:28,ok:27,nok:1,active_jobs:1};
      else if(p==='/quality/api/jobs')data={jobs:[job]};
      else if(p==='/quality/api/users')data={users:[user]};
      else if(p==='/quality/api/jobs/1')data={job};
      else if(p.endsWith('/documents'))data={documents:[]};
      else if(p.endsWith('/progress'))data={messages:[]};
      else if(p.endsWith('/employees'))data={employees:[user]};
      else if(p.endsWith('/project-managers'))data={managers:[user]};
      else if(p.endsWith('/records'))data={records:[],totals:{}};
      else if(p.endsWith('/oktorun/start'))data={approved:false,generation:1,revision:'TEST',questions:questions.items||questions.questions||questions};
      else if(p==='/api/users')data=[{...user,role:'employee',active:true,location_names:['Práca']}];
      else if(p.endsWith('/locations'))data=p.startsWith('/quality/')?{locations}:locations;
      else if(p==='/api/shifts')data=[];
      else if(p==='/api/attendance')data=[pending];
      else if(p.endsWith('/presence/overview'))data={locations:[{...locations[0],people:[]}]};
      else if(p.endsWith('/presence/me'))data={present:false,email_configured:true};
      return route.fulfill({json:data});
    }
    let rel=p==='/'?'portal.html':p==='/admin'?'admin.html':p==='/quality/'?'quality/static/index.html':p.startsWith('/quality/')?'quality/static/'+p.substring(9):p.substring(1);
    const file=path.resolve(root,rel);
    if(!file.startsWith(root+path.sep)||!fs.existsSync(file))return route.fulfill({status:404,body:''});
    const types={'.js':'application/javascript','.html':'text/html','.css':'text/css','.png':'image/png'};
    await route.fulfill({body:fs.readFileSync(file),contentType:types[path.extname(file)]||'application/octet-stream'});
  });
  return {page,errors};
}
async function lang(page, code) {
  await page.locator('.miell-language select:visible').first().selectOption(code);
  await page.waitForFunction(code=>document.documentElement.lang===code,code);
}

test('SK / EN / HU preserve form values, raw data, events and dynamically inserted UI',async()=>{
  const browser=await chromium.launch({channel:process.env.UI_TEST_CHANNEL||'chrome',headless:true});
  try{
    const {page,errors}=await fixture(browser,'employee');
    await page.goto('http://miell.test/?view=attendance');
    await page.waitForSelector('#attendanceForm:visible');
    await page.locator('#workNote').fill('Uložiť – poznámka nemá byť preložená');
    await page.locator('#timeFrom').fill('07:20');
    await lang(page,'hu');
    assert.equal(await page.locator('#saveAttendance').innerText(),'Küldés jóváhagyásra');
    assert.equal(await page.locator('#workType').inputValue(),'Práca');
    assert.equal(await page.locator('#workType option').first().innerText(),'Munka');
    assert.equal(await page.locator('#workLocation option').first().innerText(),'Práca');
    assert.equal(await page.locator('#userName').innerText(),'Práca');
    assert.equal(await page.locator('#timeFrom').inputValue(),'07:20');
    assert.equal(await page.locator('#workNote').inputValue(),'Uložiť – poznámka nemá byť preložená');
    await page.locator('#passwordButton').click();
    assert.equal(await page.locator('#passwordDialog h2').innerText(),'Jelszó módosítása');
    await lang(page,'en');
    assert.equal(await page.locator('#passwordDialog h2').innerText(),'Change password');
    await page.locator('#closePassword').click();
    await lang(page,'sk');
    assert.equal(await page.locator('#saveAttendance').innerText(),'Odoslať na schválenie');
    assert.equal(await page.locator('#workType').inputValue(),'Práca');
    await lang(page,'hu'); await page.reload();
    await page.waitForSelector('#attendanceForm:visible');
    assert.equal(await page.locator('html').getAttribute('lang'),'hu');
    assert.deepEqual(errors,[]);
    await page.close();
  }finally{await browser.close();}
});

test('Admin and Quality dynamic screens translate without changing job data or reloading',async()=>{
  const browser=await chromium.launch({channel:process.env.UI_TEST_CHANNEL||'chrome',headless:true});
  try{
    const {page,errors}=await fixture(browser,'admin','en');
    await page.goto('http://miell.test/admin');
    await page.waitForSelector('#app:not(.hidden)');
    assert.equal(await page.locator('[data-tab="employees"]').innerText(),'Employees');
    await page.locator('[data-tab="employees"]').click();
    await page.locator('#newEmployee').click();
    await page.waitForSelector('dialog[open]');
    await lang(page,'hu');
    assert.ok((await page.locator('dialog[open]').innerText()).includes('Jogosultság'));
    await page.goto('http://miell.test/quality/');
    await page.waitForSelector('.job-card');
    await lang(page,'hu');
    assert.equal(await page.locator('.job-card-desc').innerText(),'Práca');
    await page.locator('[data-view="new"]').click();
    await page.waitForSelector('#rJob');
    await page.locator('#rJob').selectOption('1');
    await page.waitForSelector('#rOperatorTime');
    await page.locator('#rOperatorTime').fill('01:20');
    await page.locator('#rDelivery').fill('S123456');
    assert.ok((await page.locator('#view').innerText()).includes('Megbízás dokumentumai'));
    assert.equal(await page.locator('#recordErrors label span').first().innerText(),'Práca');
    await lang(page,'en');
    assert.equal(await page.locator('#rOperatorTime').inputValue(),'01:20');
    assert.equal(await page.locator('#rDelivery').inputValue(),'S123456');
    assert.ok((await page.locator('#view').innerText()).includes('Job documents'));
    assert.ok((await page.locator('#saveRecord').innerText()).includes('Save record'));
    await page.locator('[data-view="records"]').click();
    await page.waitForSelector('#fUserInput');
    await lang(page,'hu');
    await page.locator('#fUserInput').click();
    assert.equal(await page.locator('#fUserOptions span').innerText(),'Práca');
    await page.locator('#fShiftInput').click();
    assert.equal(await page.locator('#fShiftOptions label').first().innerText(),'R. – Délelőtt');
    await page.locator('#fShiftOptions input[value="R"]').check();
    assert.equal(await page.locator('#fShiftInput').getAttribute('placeholder'),'1 kiválasztva');
    assert.deepEqual(await page.evaluate(()=>getMulti('fShift')),['R']);
    assert.deepEqual(errors,[]);
    await page.close();
  }finally{await browser.close();}
});

test('Operator OKtoRUN translates all 13 questions and keeps yes/no values',async()=>{
  const browser=await chromium.launch({channel:process.env.UI_TEST_CHANNEL||'chrome',headless:true});
  try{
    const {page,errors}=await fixture(browser,'employee','hu');
    await page.goto('http://miell.test/quality/');
    await page.waitForSelector('#rJob'); await page.locator('#rJob').selectOption('1');
    await page.waitForSelector('#oktorunForm');
    const legends=await page.locator('#oktorunForm legend').allTextContents();
    assert.equal(legends.length,13);
    assert.ok(legends[0].includes('Biztonságos a munkakörnyezet?'));
    await page.locator('input[name="ok-1"][value="no"]').check();
    await lang(page,'en');
    assert.equal(await page.locator('input[name="ok-1"]:checked').inputValue(),'no');
    assert.ok((await page.locator('#oktorunForm legend').first().innerText()).includes('Is the work environment safe?'));
    const sample=await page.evaluate(()=>MiellI18n.t('Skontrolovaných 90 z 100 ks. Zostáva skontrolovať 10 ks.'));
    assert.equal(sample,'Checked 90 of 100 parts. 10 parts remain.');
    assert.deepEqual(errors,[]);
    await page.setViewportSize({width:390,height:844});
    const overflow = await page.evaluate(() => [...document.querySelectorAll('body *')].filter(e => e.getBoundingClientRect().right > innerWidth + 2 && getComputedStyle(e).display !== 'none').map(e=>[e.tagName,e.id,e.className,e.getBoundingClientRect().right]).slice(0,8));
    assert.equal(overflow.length,0,JSON.stringify(overflow));
    fs.mkdirSync(path.join(root,'tmp/ui-screens'),{recursive:true});
    await page.screenshot({path:path.join(root,'tmp/ui-screens/quality-en-mobile.png'),fullPage:true});
    await page.close();
  }finally{await browser.close();}
});
