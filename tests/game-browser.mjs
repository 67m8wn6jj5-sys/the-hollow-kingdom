import { chromium, webkit } from 'playwright';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';

const base = process.env.GAME_URL || 'http://127.0.0.1:8000';
await fs.mkdir('qa-artifacts', { recursive: true });
const errors = [];
for (const [name, engine, mobile] of [
  ['desktop-chromium', chromium, false],
  ['iphone-webkit', webkit, true],
]) {
  const browser = await engine.launch({ headless: true });
  const context = await browser.newContext(mobile ? {
    viewport: { width: 393, height: 852 }, deviceScaleFactor: 3,
    isMobile: true, hasTouch: true,
  } : { viewport: { width: 1280, height: 800 } });
  const page = await context.newPage();
  const problems = [];
  page.on('pageerror', error => problems.push(error.message));
  try {
    await page.goto(base + '/index.html#test');
    await page.waitForFunction(() => {
      const canvas=document.querySelector('canvas');
      return window.__hollow && canvas.getContext('2d').getImageData(8,8,1,1).data[3]===255;
    });
    async function snapshot(label) {
      const stats = await page.locator('canvas').evaluate(c => {
        const d = c.getContext('2d').getImageData(0, 0, c.width, c.height).data;
        const colors = new Set();
        let visible = 0, count = 0;
        for(let i=0;i<d.length;i+=64){
          const [r,g,b,a]=[d[i],d[i+1],d[i+2],d[i+3]];
          colors.add((r<<16)|(g<<8)|b);
          if(a>200 && r+g+b>90) visible++;
          count++;
        }
        return {colors:colors.size,visible:visible/count};
      });
      assert.ok(stats.colors>50 && stats.visible>.3, 'Canvas is blank or nearly uniform: '+JSON.stringify(stats));
      await page.screenshot({path:'qa-artifacts/'+name+'-'+label+'.png'});
    }
    const state = () => page.evaluate(() => ({
      room:window.__hollow.state.S.room,x:window.__hollow.state.p.x,
      y:window.__hollow.state.p.y,key:window.__hollow.state.S.hasKey,
      switches:window.__hollow.state.S.switches,won:window.__hollow.state.S.won,
      hp:window.__hollow.state.p.hp
    }));
    await snapshot('01-village');
    if(mobile) {
      for(const key of ['up','down','left','right','attack','interact','roll']){
        const box=await page.locator('[data-key='+key+']').boundingBox();
        assert.ok(box && box.width>=32 && box.height>=30 && box.x>=0 && box.y>=0 &&
          box.x+box.width<=393 && box.y+box.height<=852, 'Touch button outside viewport: '+key);
      }
      // Actual touch input in a mobile WebKit context.
      await page.locator('[data-key=attack]').tap();
      // The sword cooldown persists long enough to verify the input event reached the engine.
      await page.waitForFunction(()=>window.__hollow.state.p.cd>0, null, {timeout:1000});
    }
    const pad=await page.locator('.dpad').boundingBox();
    assert.ok(pad);
    const beforeSlide=await state();
    const startX=pad.x+pad.width*.83, startY=pad.y+pad.height*.5;
    await page.mouse.move(startX,startY);
    await page.mouse.down();
    await page.waitForFunction(x=>window.__hollow.state.p.x>x+4,beforeSlide.x,{timeout:1500});
    const beforeCorner=await state();
    await page.mouse.move(startX,pad.y+pad.height*.17,{steps:4});
    await page.waitForFunction(({x,y})=>{
      const p=window.__hollow.state.p;
      return p.x>x+4 && p.y<y-4;
    },beforeCorner,{timeout:1500});
    await page.mouse.up();
    const afterSlide=await state();
    await page.waitForTimeout(80);
    const afterRelease=await state();
    assert.ok(Math.abs(afterRelease.x-afterSlide.x)<2 && Math.abs(afterRelease.y-afterSlide.y)<2,
      'Movement should stop when the pointer is released');
    const x0=(await state()).x;
    const right=page.locator('[data-key=right]');
    await right.hover();
    await page.mouse.down();
    await page.waitForTimeout(500);
    await page.mouse.up();
    assert.ok((await state()).x>x0+10,'On-screen movement failed');
    await page.keyboard.down('ArrowRight');
    await page.waitForFunction(()=>window.__hollow.state.S.room===1,{},{timeout:10000});
    await page.keyboard.up('ArrowRight');
    await snapshot('02-forest');
    // A boulder between the wolf and the hero forces a route around a corner.
    await page.evaluate(()=>{
      const {p,enemies}=window.__hollow.state;
      Object.assign(p,{x:253,y:177,inv:8});
      Object.assign(enemies[0],{x:193,y:177});
      for(const enemy of enemies.slice(1))enemy.hp=0;
    });
    await page.waitForFunction(()=>{
      const wolf=window.__hollow.state.enemies[0];
      return wolf.x>225 && Math.abs(wolf.y-177)>16;
    },null,{timeout:6500});
    await page.evaluate(()=>window.__hollow.load(1));
    // Controlled positions isolate the interaction/combat logic from pathfinding.
    await page.evaluate(()=>{let p=window.__hollow.state.p;p.x=180;p.y=64;});
    if(mobile) await page.locator('[data-key=interact]').tap();
    else await page.keyboard.press('e');
    await page.waitForFunction(()=>window.__hollow.state.S.hasKey);
    await page.evaluate(()=>{const a=window.__hollow;a.state.p.x=372;a.state.p.y=136;});
    await page.keyboard.down('ArrowRight');
    await page.waitForFunction(()=>window.__hollow.state.S.room===2,{},{timeout:3000});
    await page.keyboard.up('ArrowRight');
    await snapshot('03-crypt');
    for(const y of [48,208]){
      await page.evaluate(y=>{let p=window.__hollow.state.p;p.x=112;p.y=y;},y);
      for(let turn=0;turn<(y===208?2:1);turn++){
        if(mobile) await page.locator('[data-key=interact]').tap();
        else await page.keyboard.press('e');
        await page.waitForTimeout(100);
      }
    }
    assert.deepEqual((await state()).switches,[true,true]);
    await snapshot('04-open-ward');
    // Exercise the sword phases and boss hurtbox separately from navigation.
    const sword = await page.evaluate(()=>{
      const a=window.__hollow, {p,enemies}=a.state;
      const boss=enemies.find(enemy=>enemy.type==='boss');
      for(const enemy of enemies)if(enemy!==boss)enemy.hp=0;
      Object.assign(p,{x:boss.x-22,y:boss.y,dx:1,dy:0,cd:0,inv:999});
      a.slash();
      const duringWindup=boss.hp;
      a.update(.03);
      const beforeContact=boss.hp;
      a.update(.03);
      const afterContact=boss.hp;
      for(let i=0;i<8;i++)a.update(.04);
      return {duringWindup,beforeContact,afterContact,afterRecovery:boss.hp};
    });
    assert.deepEqual(sword,{duringWindup:10,beforeContact:10,afterContact:9,afterRecovery:9});
    await page.evaluate(()=>{
      const a=window.__hollow, {p,enemies}=a.state;
      const boss=enemies.find(enemy=>enemy.type==='boss');
      for(let i=0;i<9;i++){
        Object.assign(p,{x:boss.x-22,y:boss.y,dx:1,dy:0,cd:0});
        a.slash();
        for(let j=0;j<8;j++)a.update(.04);
      }
    });
    assert.equal((await state()).won,true);
    await snapshot('05-victory');
    await page.reload();
    await page.waitForFunction(()=>window.__hollow?.state.S.won);
    assert.equal((await state()).key,true,'Save not restored');
    if(mobile){
      await page.setViewportSize({width:852,height:393});
      await page.waitForTimeout(250);
      await snapshot('06-landscape');
      for(const selector of ['[data-key=left]','[data-key=right]','[data-key=attack]','[data-key=interact]','[data-key=roll]','#sound','#reset']){
        const b=await page.locator(selector).boundingBox();
        assert.ok(b && b.x>=0 && b.y>=0 && b.x+b.width<=852 && b.y+b.height<=393,
          'Landscape control clipped: '+selector);
      }
    }
    const legacy = await browser.newContext();
    try {
      await legacy.addInitScript(() => localStorage.setItem('hollow-kingdom-v1', JSON.stringify({
        room:2,hp:3,hasKey:true,chest:true,switches:[true,false],won:false,dead:['1-0']
      })));
      const returning = await legacy.newPage();
      await returning.goto(base + '/index.html#test');
      const saved = await returning.evaluate(() => {
        const {S,p}=window.__hollow.state;
        return {room:S.room,hp:p.hp,key:S.hasKey,chest:S.chest,switches:S.switches,
          dead:S.dead,votive:S.votive,bells:S.chapelBells,ashsteel:S.ashsteel};
      });
      assert.deepEqual(saved,{room:2,hp:3,key:true,chest:true,switches:[true,false],
        dead:['1-0'],votive:false,bells:0,ashsteel:false});
    } finally {
      await legacy.close();
    }
    // Same-origin preview must neither read nor overwrite the live save.
    const liveKey='hollow-kingdom-v1', previewKey='hollow-kingdom-preview-v1';
    const liveSave=await page.evaluate(k=>localStorage.getItem(k),liveKey);
    assert.ok(JSON.parse(liveSave).won);
    await page.goto(base+'/index.html?preview=1#test');
    await page.waitForFunction(()=>window.__hollow?.state.S.room===0);
    assert.equal((await state()).won,false,'Preview loaded live victory');
    assert.match(await page.title(),/Preview/);
    await page.evaluate(()=>{const p=window.__hollow.state.p;p.x=123;p.y=120;});
    if(mobile) await page.locator('[data-key=interact]').tap();
    else await page.keyboard.press('e');
    await page.waitForFunction(k=>JSON.parse(localStorage.getItem(k))?.metKeeper,previewKey);
    const previewSave=await page.evaluate(k=>localStorage.getItem(k),previewKey);
    assert.equal(await page.evaluate(k=>localStorage.getItem(k),liveKey),liveSave);
    await page.reload();
    await page.waitForFunction(()=>window.__hollow?.state.S.metKeeper);
    assert.equal((await state()).won,false);
    await page.goto(base+'/index.html#test');
    await page.waitForFunction(()=>window.__hollow?.state.S.won);
    assert.equal(await page.evaluate(k=>localStorage.getItem(k),previewKey),previewSave);
    console.log(name+': preview save isolation PASS');
    assert.deepEqual(problems,[],'Browser runtime errors');
    console.log(name+': PASS');
  } catch(error) {
    errors.push(name+': '+error.stack);
    await page.screenshot({path:'qa-artifacts/'+name+'-failure.png'}).catch(()=>{});
  } finally { await browser.close(); }
}
if(errors.length) { console.error(errors.join('\n')); process.exitCode=1; }
