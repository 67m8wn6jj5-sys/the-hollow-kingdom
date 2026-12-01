import { chromium } from 'playwright';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
const base=process.env.GAME_URL||'http://127.0.0.1:8000';
await fs.mkdir('qa-artifacts',{recursive:true});
const browser=await chromium.launch({headless:true});
const page=await browser.newPage({viewport:{width:393,height:852},deviceScaleFactor:2,isMobile:true,hasTouch:true});
const errors=[];page.on('pageerror',e=>errors.push(e.message));
let held=new Set();
const state=()=>page.evaluate(()=>{
  const {S,p,enemies,dead}=window.__hollow.state;
  return {room:S.room,key:S.hasKey,switches:S.switches,won:S.won,carryingEmber:S.carryingEmber,rekindled:S.rekindled,votive:S.votive,bells:S.chapelBells,echo:S.chapelEcho,ashsteel:S.ashsteel,dead,p:{...p},enemies:enemies.filter(e=>e.hp>0).map(e=>({...e}))};
});
// Optional real Chromium touch input via CDP. Navigation still uses engine
// state, so this is regression coverage, not a blind human playthrough.
const touchMode=process.env.PLAYTHROUGH_TOUCH!=='0';
const cdp=touchMode?await page.context().newCDPSession(page):null;
const keyToAction={ArrowUp:'up',ArrowDown:'down',ArrowLeft:'left',ArrowRight:'right',Space:'attack',e:'interact',Shift:'roll'};
let activeTouches=[];
async function touchControls(next){
  const actions=[...next].map(k=>keyToAction[k]);
  const points=await page.evaluate(actions=>{
    const dirs=actions.filter(a=>['up','down','left','right'].includes(a));
    const center=a=>{const r=document.querySelector('[data-key="'+a+'"]').getBoundingClientRect();return {x:r.x+r.width/2,y:r.y+r.height/2};};
    const out=[];
    if(dirs.length){
      const h=dirs.find(a=>a==='left'||a==='right'),v=dirs.find(a=>a==='up'||a==='down');
      const p=center(h||v);if(h&&v)p.y=center(v).y;
      out.push({...p,id:1});
    }
    for(const [a,id] of [['attack',2],['interact',3],['roll',4]])if(actions.includes(a))out.push({...center(a),id});
    return out;
  },actions);
  // CDP touchEnd ends all contacts; restart only when the contact set changes.
  const same=activeTouches.length===points.length&&activeTouches.every(p=>points.some(q=>q.id===p.id));
  if(!same&&activeTouches.length)await cdp.send('Input.dispatchTouchEvent',{type:'touchEnd',touchPoints:[]});
  if(points.length)await cdp.send('Input.dispatchTouchEvent',{type:same?'touchMove':'touchStart',touchPoints:points});
  activeTouches=points;
}
const controls=async (wanted=[])=>{
  const next=new Set(wanted);
  if(touchMode){await touchControls(next);held=next;return;}
  for(const k of held)if(!next.has(k))await page.keyboard.up(k);
  for(const k of next)if(!held.has(k))await page.keyboard.down(k);
  held=next;
};
const advance=ms=>page.clock.runFor(ms);
const press=async k=>{await controls([]);if(touchMode){await advance(32);await page.locator('[data-key="'+keyToAction[k]+'"]').tap();await advance(96);}else{await page.keyboard.press(k);await advance(65);}};
function dirs(dx,dy,threshold=4){
  return [...(Math.abs(dx)>threshold?[dx>0?'ArrowRight':'ArrowLeft']:[]),...(Math.abs(dy)>threshold?[dy>0?'ArrowDown':'ArrowUp']:[])];
}
let ticks=0,rolls=0,attacks=0;
async function step(target,opts={}){
  const s=await state(),p=s.p;
  if(s.dead)throw new Error('Player defeated at '+JSON.stringify(s));
  let dx=target[0]-p.x,dy=target[1]-p.y;
  const nearby=s.enemies.filter(e=>e.type!=='boss').sort((a,b)=>Math.hypot(a.x-p.x,a.y-p.y)-Math.hypot(b.x-p.x,b.y-p.y))[0];
  let attack=false;
  if(nearby){
    const ex=nearby.x-p.x,ey=nearby.y-p.y,d=Math.hypot(ex,ey);
    if(d<35 && p.cd<.035 && !opts.noFight){
      // Aim at nearby threats with ordinary directional input, then swing.
      dx=ex;dy=ey;attack=true;attacks++;
    }
  }
  await controls([...dirs(dx,dy,attack?1:4),...(attack?['Space']:[])]);
  await advance(80);ticks++;
}
async function walk(x,y,room,limit=180){
  for(let i=0;i<limit;i++){
    const s=await state();
    if(s.room!==room){await controls([]);return s;}
    if(Math.hypot(s.p.x-x,s.p.y-y)<7){await controls([]);return s;}
    await step([x,y],{noFight:room===2});
  }
  throw new Error('Could not reach '+[x,y]+' '+JSON.stringify(await state()));
}
async function leaveEast(room){
  for(let i=0;i<160;i++){
    const s=await state();if(s.room!==room){await controls([]);return s;}
    await step([390,136]);
  }throw new Error('East exit blocked '+JSON.stringify(await state()));
}
async function snap(n){await controls([]);await page.screenshot({path:'qa-artifacts/playthrough-'+(touchMode?'touch-':'keyboard-')+n+'.png'});}
try{
  await page.clock.install();
  await page.goto(base+'/index.html#test');
  await page.waitForFunction(()=>!!window.__hollow);
  await advance(750);await snap('01-start');
  await walk(123,120,0);await press('e');
  await walk(150,136,0);await leaveEast(0);assert.equal((await state()).room,1);
  await walk(180,136,1);await walk(180,82,1);await press('e');
  assert.equal((await state()).key,true,'Iron key not collected through gameplay');await snap('02-key');
  await walk(176,16,1);
  await walk(176,0,1);
  assert.equal((await state()).room,3,'The north road should lead to the chapel');
  await walk(176,72,3);await press('e');
  assert.equal((await state()).votive,false,'The altar should start sealed');
  await walk(176,122,3);await walk(106,122,3);await press('e');
  assert.equal((await state()).bells,0,'Ringing the great bell first should leave the altar sealed');
  await walk(246,122,3);await press('e');assert.equal((await state()).echo,1,JSON.stringify(await state()));
  await walk(106,122,3);await press('e');assert.equal((await state()).echo,2,JSON.stringify(await state()));
  await walk(246,122,3);await press('e');assert.equal((await state()).echo,3,JSON.stringify(await state()));
  await walk(176,122,3);await walk(176,72,3);await press('e');
  assert.equal((await state()).votive,true,'The votive should grant a permanent heart');
  assert.equal((await state()).p.hp,6);
  await snap('chapel');
  await page.reload();
  await page.waitForFunction(()=>window.__hollow?.state.S.votive);
  assert.equal((await state()).p.hp,6,'The extra heart should survive a reload');
  await walk(176,255,3);
  assert.equal((await state()).room,1,'The chapel should return to the north road');
  await walk(180,136,1);await leaveEast(1);assert.equal((await state()).room,2);
  await walk(66,136,2);await press('e');
  await walk(48,136,2);await walk(48,32,2);await walk(64,16,2);await walk(64,0,2);
  assert.equal((await state()).room,4);
  await walk(176,63,4);
  for(let i=0;i<180;i++){
    const s=await state();
    const closest=s.enemies.sort((a,b)=>Math.hypot(a.x-s.p.x,a.y-s.p.y)-Math.hypot(b.x-s.p.x,b.y-s.p.y))[0];
    if(!closest)break;
    await step([closest.x,closest.y]);
  }
  assert.equal((await state()).enemies.length,0,'Defeat the forge guard through player input');
  await walk(176,62,4);await press('e');
  assert.equal((await state()).ashsteel,true,'Claim the forge upgrade');
  await snap('forge');
  await page.reload();
  await page.waitForFunction(()=>window.__hollow?.state.S.ashsteel);
  await walk(176,0,4);
  assert.equal((await state()).room,1,'Ashsteel opens the forge spillway into the wood');
  await page.reload();
  await page.waitForFunction(()=>window.__hollow?.state.S.entrySide==='spillway');
  assert.ok((await state()).p.x>300,'The spillway landing survives a reload');
  await walk(324,136,1);await leaveEast(1);assert.equal((await state()).room,2);
  await walk(66,136,2);await press('e');
  await walk(147,127,2);await press('e');
  await page.getByRole('button',{name:'Journal'}).tap();
  await page.getByText('Crypt relief · Crescent in the north lamp, full sun in the south.',{exact:true}).waitFor();
  await page.getByRole('button',{name:'Close',exact:true}).tap();
  await walk(112,136,2);await walk(112,56,2);await press('e');
  await walk(112,136,2);await walk(112,208,2);await press('e');
  assert.deepEqual((await state()).switches,[true,false],'A southern crescent leaves the ward shut');
  await press('e');
  assert.deepEqual((await state()).switches,[true,true]);await snap('03-ward');
  // Restore at the crypt refuge before facing the boss.
  await walk(112,136,2);await walk(66,136,2);await press('e');
  await walk(112,136,2);await walk(235,136,2);
  for(let i=0;i<650;i++){
    const s=await state(),p=s.p,b=s.enemies.find(e=>e.type==='boss');
    if(s.won)break;if(s.dead)throw new Error('Boss defeated player: '+JSON.stringify(s));if(!b)throw new Error('Missing boss');
    let dx=b.x-p.x,dy=b.y-p.y,d=Math.hypot(dx,dy);
    let safeX=p.x-dx/(d||1)*32,safeY=p.y-dy/(d||1)*32;
    // Retreat or dodge telegraphed attacks, reposition inside the arena.
    if(b.mode==='windup'||b.mode==='strike'){
      if(safeX<215||safeX>361){safeX=p.x;safeY=p.y+(p.y>128?-36:36);}
      if(safeY<29||safeY>225){safeY=p.y;safeX=p.x+(p.x>287?-36:36);}
      let k=dirs(safeX-p.x,safeY-p.y);
      if(p.rollCd<.04 && (b.mode==='strike'||b.timer<.20) && d<48){await controls(k);if(touchMode){await controls([...k,'Shift']);await advance(16);await controls(k);}else await page.keyboard.press('Shift');rolls++;}
      else await controls(k);
    }else if(d>34)await controls(dirs(dx,dy));
    else if(p.cd<.08 && p.roll<=0){await controls([...dirs(dx,dy,2),'Space']);attacks++;}
    else if(d<19)await controls(dirs(-dx,-dy));
    else await controls([]);
    await advance(80);ticks++;
    if(i===100)await snap('04-boss');
  }
  assert.equal((await state()).won,true,'Boss not defeated using player inputs');
  await snap('05-victory');
  await walk(268,136,2);await walk(337,136,2);await press('e');
  assert.equal((await state()).carryingEmber,true);
  await walk(-6,136,2);assert.equal((await state()).room,1);
  await page.reload();
  await page.waitForFunction(()=>window.__hollow?.state.S.carryingEmber);
  assert.ok((await state()).p.x>300,'Returning from the crypt resumes at the east forest entrance');
  await walk(-6,136,1);assert.equal((await state()).room,0);
  await walk(123,136,0);await press('e');
  assert.equal((await state()).rekindled,true);
  assert.equal((await state()).carryingEmber,false);
  await snap('06-ashwick-rekindled');
  await page.reload();
  await page.waitForFunction(()=>window.__hollow?.state.S.rekindled);
  assert.deepEqual(errors,[]);
  console.log('PLAYTHROUGH PASS',JSON.stringify({touchMode,ticks,rolls,attacks,state:await state()}));
}catch(e){await controls([]);await page.screenshot({path:'qa-artifacts/playthrough-failure.png'});console.error('PLAYTHROUGH FAIL',e);process.exitCode=1;}
finally{await browser.close();}
