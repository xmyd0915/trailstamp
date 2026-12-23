// Exercise the delivered local HTML, using an independently installed Playwright.
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const {pathToFileURL, fileURLToPath} = require('node:url');
const engines = require(process.env.TRAILSTAMP_PLAYWRIGHT || 'playwright');
const engine = process.env.TRAILSTAMP_ENGINE || 'chromium';
assert.ok(['chromium', 'firefox', 'webkit'].includes(engine), 'unknown browser engine: '+engine);

(async () => {
  const root = path.resolve(process.argv[2]);
  const browser = await engines[engine].launch({headless: true,
    ...(process.env.TRAILSTAMP_BROWSER ? {executablePath: process.env.TRAILSTAMP_BROWSER} : {})});
  const failures = [], network = [];
  try {
    const context = await browser.newContext({viewport: {width: 1280, height: 900}});
    await context.addInitScript(() => {
      window.controlEvents=[];
      for(const type of ['pointerdown','pointerup','click','blur'])document.addEventListener(type,event=>{
        const button=document.getElementById('map-clear');
        controlEvents.push({type,target:event.target.id||event.target.tagName,
          scroll:scrollY,buttonY:button?.getBoundingClientRect().y,focus:document.activeElement?.id});
        if(controlEvents.length>30)controlEvents.shift();
      },true);
    });
    const page = await context.newPage();
    page.on('pageerror', error => failures.push(error.message));
    page.on('request', request => {if (/^https?:/.test(request.url())) network.push(request.url());});
    const open = async name => {
      await page.goto(pathToFileURL(path.join(root, name)).href);
      if (await page.locator('#photo-map').count()) {
        await page.waitForFunction(() => {
          const pin = document.querySelector('.map-pin circle');
          return pin && Math.abs(Number(pin.getAttribute('r')) * pin.getScreenCTM().a - 14) < .1;
        });
      }
    };
    const visible = () => page.locator('tbody tr:not([hidden])').count();
    const pins = () => page.locator('.map-pin:not([hidden])').count();
    const view = () => page.locator('#photo-map').getAttribute('viewBox').then(s => s.split(' ').map(Number));
    await open('preview.html');
    assert.equal(await visible(), 4); assert.equal(await pins(), 3);
    const labelSize = await page.locator('.map-pin text').first().evaluate(el => {
      const box=el.getBoundingClientRect();return {width:box.width,height:box.height,font:el.getAttribute('font-size')};
    });
    assert.ok(labelSize.height >= 8 && labelSize.height <= 20, JSON.stringify(labelSize));
    await page.locator('.map-pin').first().screenshot({path:path.join(root,'marker.png')});
    const initial = await view();
    await page.locator('#map-zoom-in').click();
    assert.ok((await view())[2] < initial[2] * .51);
    await page.locator('#photo-map').focus();
    await page.keyboard.press('ArrowRight');
    const moved = await view(); assert.ok(moved[0] > initial[0]);
    await page.keyboard.press('0');
    assert.ok(Math.abs((await view())[2] - initial[2]) < 1e-9);
    await page.locator('.map-pin').first().click();
    assert.equal(await visible(), 1); assert.equal(await pins(), 1);
    assert.equal(await page.evaluate(() => document.activeElement.id), 'photo-0');
    await page.locator('#photo-0 .map-return').click();
    assert.ok(page.url().endsWith('#map-title'));
    await page.locator('#map-clear').click();
    assert.equal(await visible(), 4); assert.equal(await pins(), 3);
    await page.locator('#search').fill('Inn2');
    assert.equal(await visible(), 1); assert.equal(await pins(), 1);
    await page.locator('.map-pin:not([hidden])').click();
    await page.locator('#search').fill('no such photograph');
    assert.equal(await visible(), 0); assert.equal(await pins(), 0);
    assert.ok(await page.evaluate(() => scrollY <= Math.max(0,document.documentElement.scrollHeight-innerHeight)+1),
      'filtering must settle the scroll position before the next control click');
    assert.equal(await page.locator('#map-clear').isVisible(), true);
    await page.locator('#map-clear').click();
    try {await page.waitForFunction(() => document.getElementById('map-clear').hidden, null, {timeout:5000});}
    catch(error){console.error(engine+' control events',await page.evaluate(()=>controlEvents));throw error;}
    assert.equal(await page.locator('#map-clear').isVisible(), false, 'clearing a selection after searching must activate the button');
    assert.equal(await page.evaluate(() => document.activeElement.id), 'search');
    await page.locator('#search').fill('');
    await page.locator('[data-filter="skipped"]').click();
    assert.equal(await visible(), 1); assert.equal(await pins(), 0);
    assert.equal(await page.locator('#map-empty').isVisible(), true);
    await page.locator('[data-filter="all"]').click();
    await page.locator('#map-fit').click();
    await page.locator('#photo-map').scrollIntoViewIfNeeded();
    const bounds = await page.locator('#photo-map').boundingBox();
    const beforeDrag = await view();
    await page.locator('#photo-map').evaluate(el => el.addEventListener('pointerdown',
      event => el.dataset.testPointerId=String(event.pointerId),{once:true}));
    await page.mouse.move(bounds.x+35, bounds.y+35);
    await page.mouse.down();
    await page.mouse.move(bounds.x+95, bounds.y+65, {steps: 5});
    const duringDrag = await view();
    assert.ok(duringDrag[0] < beforeDrag[0]);
    const pointerId=Number(await page.locator('#photo-map').getAttribute('data-test-pointer-id'));
    await page.locator('#photo-map').dispatchEvent('pointercancel', {pointerId});
    await page.mouse.move(bounds.x+120, bounds.y+100);
    await page.mouse.up();
    assert.deepEqual(await view(), duringDrag);
    assert.equal(await visible(), 4, 'dragging must not select a photograph');
    await page.locator('#map-fit').click();
    if (process.env.TRAILSTAMP_SCREENSHOTS) {
      const labels = await page.locator('.map-pin text').evaluateAll(elements => elements.map(el => ({text:el.textContent,height:el.getBoundingClientRect().height,font:el.getAttribute('font-size')})));
      assert.ok(labels.every(label => label.height >= 8 && label.height <= 20), JSON.stringify(labels));
      fs.mkdirSync(process.env.TRAILSTAMP_SCREENSHOTS, {recursive: true});
      await page.screenshot({path: path.join(process.env.TRAILSTAMP_SCREENSHOTS, 'desktop.png'), fullPage: true});
    }
    await page.setViewportSize({width: 390, height: 844});
    await page.waitForFunction(() => document.documentElement.scrollWidth <= innerWidth);
    // Viewport resizing and ResizeObserver delivery complete on different frames.
    await page.waitForFunction(() => {
      const pin = document.querySelector('.map-pin:not([hidden]) circle');
      return pin && Math.abs(2*Number(pin.getAttribute('r'))*pin.getScreenCTM().a - 28) <= 1;
    });
    const size = await page.locator('.map-pin:not([hidden]) circle').first().evaluate(el => {
      const b=el.getBoundingClientRect();return b.width;
    });
    // Firefox includes the non-scaling stroke in this rectangle; the filled
    // circle above is 28px in every engine, with a 2px (hover: 3px) border.
    assert.ok(size >= 27 && size <= 32, 'markers must remain usable on a narrow display; actual diameter: '+size);
    if (process.env.TRAILSTAMP_SCREENSHOTS) await page.screenshot({path: path.join(process.env.TRAILSTAMP_SCREENSHOTS, 'mobile.png'), fullPage: true});
    await open('same-position.html');
    assert.equal(await pins(), 1);
    await page.locator('.map-pin').focus();
    await page.keyboard.press('Enter');
    assert.equal(await visible(), 3, 'all photographs at one position remain accessible');
    assert.equal(await page.locator('#map-clear').isVisible(), true);
    assert.equal(await page.evaluate(() => document.activeElement.id), 'photo-0');
    await open('dateline.html');
    assert.equal(await pins(), 3);
    assert.ok(Number(await page.locator('#photo-map').getAttribute('data-longitude-span')) < 1,
      'the overview must stay near the date line');
    await open('pole.html');
    assert.equal(await pins(), 1);
    await open('nearby.html');
    assert.equal(await pins(), 2, 'overlapping positions must offer every photograph');
    const cluster = page.locator('.map-pin:not([hidden])').filter({has:page.locator('text', {hasText:'2'})});
    await cluster.click();
    assert.equal(await visible(), 2);
    assert.equal(await page.locator('#photo-0').isVisible(), true);
    assert.equal(await page.locator('#photo-1').isVisible(), true);
    await page.locator('#map-clear').click();
    await page.locator('#map-fit').click();
    const beforePinDrag = await view();
    const pinBounds = await cluster.boundingBox();
    await page.mouse.move(pinBounds.x+pinBounds.width/2,pinBounds.y+pinBounds.height/2);
    await page.mouse.down();
    await page.mouse.move(pinBounds.x+pinBounds.width/2+10,pinBounds.y+pinBounds.height/2+4,{steps:3});
    await page.mouse.up();
    assert.notDeepEqual(await view(),beforePinDrag,'dragging may start over a marker');
    assert.equal(await visible(),3,'dragging a marker must not select its photographs');
    await open('empty.html');
    assert.equal(await page.locator('#photo-map').count(), 0);
    assert.equal(await page.locator('#map-empty').isVisible(), true);
    const deliveries = JSON.parse(fs.readFileSync(path.join(root, 'portable.json'), 'utf8'));
    for (const portable of deliveries) {
    if (portable.cameras) {
      await open(portable.resume);
      assert.ok((await page.locator('header').innerText()).includes('5 张已复用 · 1 张已补齐 · 1 张待处理'));
      assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
      const buttonRows = await page.locator('.filters button').evaluateAll(nodes=>nodes.map(n=>n.offsetTop));
      assert.equal(buttonRows[0],buttonRows[1]);
      assert.equal(buttonRows[2],buttonRows[3]);
      assert.notEqual(buttonRows[1],buttonRows[2]);
      await page.locator('[data-filter="written"]').click();
      assert.equal(await visible(),1);
      assert.equal(await pins(),1);
      assert.equal(await page.locator('tbody tr:visible .status').innerText(),'已补齐');
      const target = await page.locator('tbody tr:visible a.preview').evaluate(a=>a.href);
      assert.equal(fs.realpathSync(fileURLToPath(target)),fs.realpathSync(path.join(root,portable.photos[0])));
      await page.locator('[data-filter="reused"]').click();
      assert.equal(await visible(),5);
      await page.locator('#search').fill('相机 B');
      assert.equal(await visible(),3);
      await page.locator('[data-filter="skipped"]').click();
      assert.equal(await visible(),1);
      assert.equal(await pins(),0);
      await open(portable.verify);
      assert.ok((await page.locator('header').innerText()).includes('6 张核验通过'));
      await page.locator('[data-filter="located"]').click();
      assert.equal(await visible(),6);
      assert.equal(await page.locator('tbody tr:visible [class="status located"]').first().innerText(),'核验通过');
      await open(portable.report);
      assert.equal(await page.locator('.camera-clock').count(),6);
      for(const [camera,count] of Object.entries(portable.cameras)){
        await page.locator('#search').fill(camera);
        assert.equal(await visible(),count);
      }
      await page.locator('#search').fill('');
      const details=page.locator('tbody details').first();
      await details.locator('summary').click();
      assert.equal(await details.getAttribute('open'),'');
      assert.ok((await details.innerText()).includes('2008-05-08T17:56:28.000Z'));
      assert.ok((await details.innerText()).includes('2008-05-08T17:54:28.000Z'));
    }
    for (let i=0; i<portable.photos.length; i++) {
      await open(portable.report);
      const preview = page.locator('.preview').nth(i), thumbnail = preview.locator('img');
      await thumbnail.scrollIntoViewIfNeeded();
      await page.waitForFunction(index => {
        const img=document.querySelectorAll('.preview img')[index];return img.complete&&img.naturalWidth>0;
      },i);
      assert.equal(await thumbnail.isVisible(),true,'a moved photo must still be displayed');
      await preview.click();
      await page.waitForFunction(() => document.contentType==='image/jpeg'&&document.querySelector('img')?.naturalWidth>0);
      const actual=fs.statSync(fileURLToPath(page.url()),{bigint:true});
      const expected=fs.statSync(path.join(root,portable.photos[i]),{bigint:true});
      assert.equal(actual.dev,expected.dev);assert.equal(actual.ino,expected.ino);
    }
    }
    const receipt=JSON.parse(fs.readFileSync(path.join(root,'receipt-test.json'),'utf8'));
    await open(receipt.page);
    const picker=page.locator('#folder');
    const choose = async (name,state) => {
      // Observe this specific input before clicking. The page replaces it when
      // verification finishes, including when selecting the same folder again.
      await picker.evaluate(el=>{
        el.dataset.used='yes';
        window.folderEvents=[];
        for(const type of ['input','change','cancel'])el.addEventListener(type,()=>{
          window.folderEvents.push([type,el.files.length]);
        },{capture:true,once:true});
      });
      const [chooser]=await Promise.all([page.waitForEvent('filechooser'),picker.click()]);
      try {
        await chooser.setFiles(path.join(root,name),{timeout:10000});
      } catch (error) {
        const events=await page.evaluate(()=>window.folderEvents);
        console.log(engine+' selection '+name+' received '+JSON.stringify(events));
        // WebKit can finish enumerating the directory before the driver
        // observes input. Require independent evidence from the real control.
        if(engine!=='webkit'||error.name!=='TimeoutError'||
           !events.some(([type,n])=>type==='input'&&n>0))throw error;
      }
      await page.waitForFunction(expected=>document.body.dataset.state===expected,state,{timeout:10000});
      const events=await page.evaluate(()=>window.folderEvents);
      assert.ok(events.some(([type,n])=>type==='change'&&n>0),JSON.stringify(events));
      assert.equal(await picker.getAttribute('data-used'),null);
      assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
    };
    assert.equal(await page.locator('body').getAttribute('data-state'),'ready');
    assert.equal(await page.locator('li[data-name]').count(),3);
    await choose(receipt.folder,'pass');
    assert.equal(await page.locator('[data-result="verified"]').count(),3);
    // Some engines dispatch cancel instead of change for an empty directory.
    await picker.evaluate(el=>el.addEventListener('cancel',()=>window.selectionCancelled=true,{once:true}));
    try {
      await picker.setInputFiles(path.join(root,'empty-folder'),{timeout:4500});
    } catch (error) {
      // Playwright waits for input, which never fires after native cancellation.
      if(error.name!=='TimeoutError'||!(await page.evaluate(()=>window.selectionCancelled)))throw error;
    }
    await page.waitForFunction(()=>['issues','ready'].includes(document.body.dataset.state),null,{timeout:2500});
    assert.equal(await page.locator('[data-result="verified"]').count(),0);
    assert.equal(await page.locator('[data-result="missing"],[data-result="pending"]').count(),3);
    await choose('incomplete','issues');
    const actual=await page.locator('li[data-name]').evaluateAll(items=>items.map(item=>({
      path:item.dataset.name,status:item.dataset.result
    })));
    assert.deepEqual(actual,receipt.expected);
    await page.locator('#show-differences').click({timeout:2500});
    const note=await page.locator('#differences').inputValue();
    assert.equal(note.split('\n').length,3);
    assert.ok(note.includes('缺失') && note.includes('内容不符') && note.includes("extra & 'photo'.XMP"));
    assert.ok(!note.includes(root) && !note.includes('海边.jpeg'));
    assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
    await page.locator('#problems').click();
    assert.equal(await page.locator('li[data-name]:visible').count(),3);
    await page.locator('#find').fill("extra & 'photo'");
    assert.equal(await page.locator('li[data-name]:visible').count(),1);
    await page.locator('#find').fill('');
    await page.locator('li[data-result="changed"] summary').click();
    assert.match(await page.locator('li[data-result="changed"] code').first().innerText(),/^[0-9a-f]{64}$/);
    await page.locator('#folder').dispatchEvent('cancel');
    assert.equal(await page.locator('body').getAttribute('data-state'),'ready');
    assert.equal(await page.locator('#differences').inputValue(),'');
    assert.equal(await page.locator('[data-result="pending"]').count(),3);
    await choose(receipt.folder,'pass');
    assert.equal(await page.locator('li[data-name]:visible').count(),3);
    assert.equal(await page.locator('[data-result="verified"]').count(),3);
    assert.equal(await page.locator('#differences').inputValue(),'');
    assert.equal(await page.locator('#show-differences').isVisible(),false);
    // Reproduce a transient WebKit file read without relying on timing.
    // Supply altered bytes on recovery: the digest must still be checked.
    const reads=await page.evaluate(async()=>{
      const entry=JSON.parse(document.getElementById('inventory').textContent).files[0];
      const check=async(name,failures,mtime)=>{
        let attempts=0;
        await window.verify([{
          webkitRelativePath:'delivery/'+entry.path,size:entry.bytes,lastModified:mtime,
          async arrayBuffer(){
            if(++attempts<=failures)throw new DOMException('test read',name);
            return new ArrayBuffer(entry.bytes);
          }
        }]);
        const row=[...document.querySelectorAll('li[data-name]')].find(n=>n.dataset.name===entry.path);
        return [row.dataset.result,attempts];
      };
      return [
        await check('NotFoundError',3,1704067200000),
        await check('NotFoundError',100,1704067200000),
        await check('NotFoundError',3,1704067200001),
        await check('NotAllowedError',3,1704067200000)
      ];
    });
    assert.deepEqual(reads[0],['changed',4]);
    assert.equal(reads[1][0],'unreadable');
    assert.equal(reads[1][1],20);
    assert.deepEqual(reads.slice(2),[['unreadable',1],['unreadable',1]]);
    assert.ok((await page.locator('#hint').innerText()).includes('重新选择目录'));
    await open('sidecars.html');
    await choose('xmp','pass');
    assert.equal(await page.locator('[data-result="verified"]').count(),3);
    assert.deepEqual(failures, []); assert.deepEqual(network, []);
    console.log(engine+': offline receipt and CLI agree on missing, changed and extra media. JPEG and XMP selections verified.');
    console.log(engine+' '+browser.version()+': selection, filters, zoom, keyboard, dragging, mobile, empty reports and relocated Unicode photo links passed; zero HTTP requests.');
  } finally {await browser.close();}
})().catch(error => {console.error(error);process.exitCode=1;});
