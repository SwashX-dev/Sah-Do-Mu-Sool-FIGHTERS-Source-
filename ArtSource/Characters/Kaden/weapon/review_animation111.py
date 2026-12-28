"""Write a local, self-contained pixel/timing review without a game launch."""
from pathlib import Path
import json
import base64

HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[3]
DEST=ROOT/"Source/Characters/Kaden/sprites"
data=json.loads((DEST/"weapon.json").read_text())
image="data:image/webp;base64,"+base64.b64encode((DEST/"weapon.webp").read_bytes()).decode()
html='''<!doctype html><html><head><meta charset="utf-8"><style>
body{margin:0;font:14px var(--font-sans);color:var(--foreground)}
.tools{display:flex;gap:8px;align-items:center;flex-wrap:wrap;margin-bottom:12px}
button,select{font:inherit;border:1px solid var(--border);border-radius:var(--radius);padding:8px 11px;background:var(--secondary);color:var(--foreground)}
.stage{background:var(--card);border-radius:var(--radius);padding:16px}
canvas{width:100%;height:340px;display:block}input[type=range]{width:100%;accent-color:var(--primary)}
.caption{display:flex;justify-content:space-between;gap:10px;color:var(--muted-foreground);font-size:12px;margin-top:9px}
</style></head><body>
<div class="tools"><select id="clip" aria-label="Animation"><option value="weapon_light1">Lead blade</option><option value="weapon_light2">Off-hand cut</option><option value="weapon_light3">Crossed finish</option><option value="weapon_heavy_side">Cross breaker</option><option value="weapon_air_f">Flying crosscut</option><option value="weapon_air_d">Descending blades</option><option value="armed_jump">Jump transition</option><option value="armed_land">Landing</option><option value="armed_run">Armed run</option><option value="armed_block">Cross guard</option></select><button id="play">Pause</button><button id="mirror">Face left</button><label><input id="grips" type="checkbox"> Grips</label></div>
<div class="stage"><canvas id="c" width="720" height="340" aria-label="Painted Kaden animation"></canvas><input id="seek" type="range" min="0" max="60" value="0" aria-label="Animation tick"><div class="caption"><span id="status"></span><span>Painted atlas preview · game integration checked separately</span></div></div>
<img id="atlas" hidden src="IMAGE_DATA"><script>
const data=ATLAS_DATA;
const moves={weapon_light1:{total:22,hits:[[5,7]]},weapon_light2:{total:27,hits:[[7,10]]},weapon_light3:{total:44,hits:[[11,15]]},weapon_heavy_side:{total:60,hits:[[19,20],[21,23]]},weapon_air_f:{total:44,hits:[[10,14]]},weapon_air_d:{total:48,hits:[[10,19]]}};
const clip=document.querySelector('#clip'),canvas=document.querySelector('#c'),ctx=canvas.getContext('2d'),atlas=document.querySelector('#atlas'),seek=document.querySelector('#seek'),status=document.querySelector('#status');
let playing=true,face=1,t=0,last=0;
function duration(){return moves[clip.value]?.total??(clip.value==='armed_run'?36:24)}
function frameIndex(){const m=moves[clip.value];if(!m)return Math.min(data.anims[clip.value].length-1,Math.floor(t/duration()*data.anims[clip.value].length));const hits=m.hits;if(t<hits[0][0])return t>=Math.max(1,hits[0][0]-3)?6:0;for(let i=0;i<hits.length;i++){if(t>=hits[i][0]&&t<=hits[i][1])return i?4:1;if(t<hits[i][0])return 5;}const end=hits.at(-1)[1];return t<end+Math.max(2,Math.round((m.total-end)*.4))?2:3;}
function draw(){ctx.clearRect(0,0,canvas.width,canvas.height);const f=data.anims[clip.value][frameIndex()];const theme=getComputedStyle(document.documentElement);ctx.strokeStyle=theme.getPropertyValue('--border').trim()||'#505866';ctx.beginPath();ctx.moveTo(50,310);ctx.lineTo(670,310);ctx.stroke();ctx.save();ctx.translate(face===1?310:410,310);ctx.scale(face*.72,.72);ctx.drawImage(atlas,...f.rect,-f.pivot[0],-f.pivot[1],f.rect[2],f.rect[3]);if(document.querySelector('#grips').checked){f.weapon_grips.forEach((p,i)=>{ctx.strokeStyle=i?'#f5ba5c':'#69d6ee';ctx.lineWidth=2;ctx.beginPath();ctx.arc(p[0]-f.pivot[0],p[1]-f.pivot[1],7,0,Math.PI*2);ctx.stroke();});}ctx.restore();seek.max=duration()-1;seek.value=Math.floor(t);status.textContent='Tick '+Math.floor(t)+' / '+duration()+' · painted frame '+frameIndex();}
function loop(now){if(last&&playing)t=(t+Math.min(now-last,100)*.045)%duration();last=now;if(atlas.complete&&atlas.naturalWidth)draw();requestAnimationFrame(loop)}
clip.onchange=()=>{t=0;draw()};seek.oninput=()=>{playing=false;document.querySelector('#play').textContent='Play';t=Number(seek.value);draw()};document.querySelector('#play').onclick=e=>{playing=!playing;e.target.textContent=playing?'Pause':'Play'};document.querySelector('#mirror').onclick=e=>{face*=-1;e.target.textContent=face===1?'Face left':'Face right';draw()};document.querySelector('#grips').onchange=draw;requestAnimationFrame(loop);
</script></body></html>'''.replace('IMAGE_DATA',image).replace('ATLAS_DATA',json.dumps(data,separators=(',',':')))
out=ROOT.parent/'kaden111-review.html'
out.write_text(html,encoding='utf-8')
print(out)
