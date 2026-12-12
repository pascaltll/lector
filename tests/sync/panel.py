#!/usr/bin/env python3
"""Panel HTML (un solo archivo, sin servidor) con el resultado de la simulación de sincronización.

    python3 -I panel.py resultados.json panel.html

`resultados.json` lo escribe `simulacion.lua` cuando existe la variable PANEL_JSON.
Normalmente se usa a través de `tests/sync/panel.sh`.
"""
import html, json, sys, time

data = json.load(open(sys.argv[1]))
for i, r in enumerate(data):
    r["id"] = i
    r["kind"] = "azar" if r["name"].startswith("semilla") else "escenario"
payload = json.dumps(data, ensure_ascii=False).replace("</", "<\\/")
bad = sum(1 for r in data if not r["ok"])
page = """<!doctype html><html lang=es><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1">
<title>Simulación de sincronización</title>
<style>
:root{--bg:#111;--panel:#1b1b1b;--fg:#eee;--mut:#999;--ok:#3a3;--bad:#d33;--sel:#335}
@media (prefers-color-scheme:light){:root{--bg:#f4f4f4;--panel:#fff;--fg:#222;--mut:#666;--sel:#dde}}
body{font:15px system-ui;margin:0;background:var(--bg);color:var(--fg)}
header{padding:16px 20px;display:flex;flex-wrap:wrap;gap:16px;align-items:baseline;border-bottom:1px solid #8884}
h1{margin:0;font-size:20px}.pill{padding:3px 10px;border-radius:12px;font-weight:600}.pill.ok{background:var(--ok);color:#fff}.pill.bad{background:var(--bad);color:#fff}
.mut{color:var(--mut);font-size:13px}
main{display:grid;grid-template-columns:minmax(320px,1fr) minmax(320px,1fr);gap:20px;padding:20px}
@media (max-width:800px){main{grid-template-columns:1fr}}
section{background:var(--panel);padding:12px 14px;border-radius:8px}
h2{margin:0 0 8px;font-size:16px}
.row{padding:5px 8px;border-left:4px solid var(--ok);margin:3px 0;cursor:pointer;display:flex;justify-content:space-between;gap:10px}
.row.bad{border-color:var(--bad)}.row:hover,.row.sel{background:var(--sel)}
.row small{color:var(--mut);white-space:nowrap}
.grid{display:flex;flex-wrap:wrap;gap:3px;margin-bottom:10px}.cell{width:14px;height:14px;border-radius:3px;cursor:pointer;background:var(--ok)}
.cell.bad{background:var(--bad)}.cell.sel{outline:2px solid #fff}
ul.p{margin:6px 0;padding-left:20px;color:#f88;font-size:13px}
#log,#trace{background:#0003;padding:8px;max-height:300px;overflow:auto;font:13px monospace;border-radius:6px}
#log div.now{background:var(--sel)}#log div.done{color:var(--mut)}
button,input,select{background:var(--panel);color:var(--fg);border:1px solid #8886;padding:5px 10px;border-radius:5px;font:inherit}
button{cursor:pointer}.bar{display:flex;gap:8px;flex-wrap:wrap;margin:8px 0}
</style>
<header><h1>Simulación de sincronización</h1><span id=sum></span><span class=mut>generado %s</span></header>
<main>
<section><h2>Escenarios</h2><div class=bar><input id=q placeholder="buscar…"><label><input type=checkbox id=onlybad> solo fallos</label></div><div id=esc></div></section>
<section><h2>Recorridos al azar</h2><div class=mut>Cada cuadro es una semilla (clic para verla). Rojo = falló.</div><div class=grid id=grid></div>
<h2 id=title>—</h2><div id=probs></div>
<div class=bar><button id=prev>◀</button><button id=next>siguiente ▶</button><button id=auto>▶ reproducir</button><button id=reset>reiniciar</button>
<select id=speed><option value=700>lento</option><option value=350 selected>normal</option><option value=100>rápido</option></select></div>
<div id=log></div><h2 style="margin-top:12px">Últimas peticiones</h2><div id=trace></div>
<h2 style="margin-top:12px">Más lentas</h2><div id=slow></div></section>
</main>
<script>
const D=%s;const $=i=>document.getElementById(i);const esc=s=>String(s).replace(/[&<>]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]));
let cur=null,pos=0,timer=null;
const bad=D.filter(r=>!r.ok).length;
$('sum').innerHTML='<span class="pill '+(bad?'bad':'ok')+'">'+(bad?bad+' fallan':'todo bien')+'</span> <span class=mut>'+(D.length-bad)+' de '+D.length+' pasan · '+D.reduce((a,r)=>a+(r.requests||0),0)+' peticiones simuladas</span>';
function rows(){const q=$('q').value.toLowerCase(),ob=$('onlybad').checked;
$('esc').innerHTML=D.filter(r=>r.kind=='escenario'&&(!ob||!r.ok)&&r.name.toLowerCase().includes(q)).map(r=>'<div class="row '+(r.ok?'':'bad')+(cur&&cur.id==r.id?' sel':'')+'" onclick="show('+r.id+')"><span>'+esc(r.name)+'</span><small>'+(r.seconds||0).toFixed(2)+' s</small></div>').join('')||'<div class=mut>nada</div>';}
function cells(){$('grid').innerHTML=D.filter(r=>r.kind=='azar').map(r=>'<span class="cell '+(r.ok?'':'bad')+(cur&&cur.id==r.id?' sel':'')+'" title="'+esc(r.name)+'" onclick="show('+r.id+')"></span>').join('');}
function paint(){const l=cur.log||[];$('log').innerHTML=l.length?l.map((x,k)=>'<div id=l'+k+' class="'+(k<pos?'done':'')+(k==pos-1?' now':'')+'">'+(k+1)+'. '+esc(x)+'</div>').join(''):'<span class=mut>(este escenario no tiene lista de acciones: mira el código en sim/escenarios.lua)</span>';
const n=document.getElementById('l'+(pos-1));if(n)n.scrollIntoView({block:'nearest'});}
function show(id){cur=D[id];pos=0;clearInterval(timer);$('title').textContent=cur.name+(cur.ok?'  ✔':'  ✘');
$('probs').innerHTML=cur.problems&&cur.problems.length?'<ul class=p>'+cur.problems.map(p=>'<li>'+esc(p)+'</li>').join('')+'</ul>':'<span class=mut>sin problemas · '+(cur.requests||0)+' peticiones · '+(cur.seconds||0).toFixed(2)+' s</span>';
$('trace').innerHTML=(cur.trace||[]).map(esc).join('<br>')||'<span class=mut>—</span>';rows();cells();paint();}
function step(d){if(!cur||!cur.log)return;pos=Math.max(0,Math.min(cur.log.length,pos+d));paint();}
$('next').onclick=()=>step(1);$('prev').onclick=()=>step(-1);$('reset').onclick=()=>{pos=0;clearInterval(timer);paint();};
$('auto').onclick=()=>{clearInterval(timer);timer=setInterval(()=>{if(!cur||pos>=cur.log.length)return clearInterval(timer);step(1)},+$('speed').value);};
$('q').oninput=rows;$('onlybad').onchange=rows;
$('slow').innerHTML=[...D].sort((a,b)=>(b.seconds||0)-(a.seconds||0)).slice(0,5).map(r=>'<div class=row onclick="show('+r.id+')"><span>'+esc(r.name)+'</span><small>'+(r.seconds||0).toFixed(2)+' s</small></div>').join('');
const first=D.find(r=>!r.ok)||D.find(r=>r.kind=='azar')||D[0];rows();cells();if(first)show(first.id);
</script></html>""" % (html.escape(time.strftime("%Y-%m-%d %H:%M")), payload)
open(sys.argv[2], "w").write(page)
print("panel:", sys.argv[2], "(%d pruebas, %d fallan)" % (len(data), bad))
