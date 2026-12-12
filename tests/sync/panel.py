#!/usr/bin/env python3
"""Genera un panel HTML (sin servidor) con el resultado de la simulación: python3 -I panel.py resultados.json salida.html"""
import json, sys, html
data = json.load(open(sys.argv[1]))
esc = [r for r in data if not r["name"].startswith("semilla")]
azar = [r for r in data if r["name"].startswith("semilla")]
bad = sum(1 for r in data if not r["ok"])
def card(r):
    c = "ok" if r["ok"] else "bad"
    det = "".join("<li>%s</li>" % html.escape(p) for p in r["problems"][:6])
    return '<div class="row %s"><span class="dot"></span>%s%s</div>' % (c, html.escape(r["name"]), ("<ul>%s</ul>" % det) if det else "")
cells = "".join('<span class="cell %s" title="%s" onclick="play(%d)"></span>' % ("ok" if r["ok"] else "bad", html.escape(r["name"]), i) for i, r in enumerate(azar))
logs = json.dumps([{"name": r["name"], "ok": r["ok"], "log": r.get("log") or []} for r in azar])
page = """<!doctype html><meta charset=utf-8><title>Simulación de sincronización</title>
<style>
body{font:15px system-ui;margin:0;background:#111;color:#eee;display:grid;grid-template-columns:1fr 1fr;gap:20px;padding:20px}
h1{grid-column:1/3;margin:0}.sum{font-size:20px}.good{color:#5c5}.err{color:#f66}
.row{padding:4px 8px;border-left:4px solid #444;margin:3px 0;background:#1b1b1b}.row.ok{border-color:#3a3}.row.bad{border-color:#d33}
.dot{display:inline-block;width:9px;height:9px;border-radius:50%%;margin-right:8px;background:#3a3}.bad .dot{background:#d33}
ul{margin:4px 0 0 20px;color:#f99;font-size:13px}
.grid{display:flex;flex-wrap:wrap;gap:3px}.cell{width:14px;height:14px;border-radius:3px;cursor:pointer}.cell.ok{background:#3a3}.cell.bad{background:#d33}
#log{background:#1b1b1b;padding:10px;height:340px;overflow:auto;font:13px monospace}#log div.now{background:#335;color:#fff}
button{background:#333;color:#eee;border:0;padding:6px 12px;border-radius:5px;cursor:pointer}
</style>
<h1>Simulación de sincronización <span class=sum>— <span class=good>%d pasan</span>, <span class=err>%d fallan</span> de %d</span></h1>
<section><h2>Escenarios (%d)</h2>%s</section>
<section><h2>Recorridos al azar (%d semillas) — clic en un cuadro para verlo paso a paso</h2><div class=grid>%s</div>
<h3 id=t>—</h3><button onclick="step()">siguiente</button> <button onclick="auto()">reproducir</button>
<div id=log></div></section>
<script>
const L=%s;let cur=null,i=0,timer=null;
function play(n){cur=L[n];i=0;clearInterval(timer);document.getElementById('t').textContent=cur.name+(cur.ok?' ✔':' ✘');
document.getElementById('log').innerHTML=cur.log.map((x,k)=>'<div id=l'+k+'>'+(k+1)+'. '+x.replace(/</g,'&lt;')+'</div>').join('');}
function step(){if(!cur||i>=cur.log.length)return;const e=document.getElementById('l'+i);document.querySelectorAll('.now').forEach(x=>x.classList.remove('now'));e.classList.add('now');e.scrollIntoView({block:'nearest'});i++;}
function auto(){clearInterval(timer);timer=setInterval(step,350);}
if(L.length)play(0);
</script>""" % (len(data) - bad, bad, len(data), len(esc), "".join(card(r) for r in esc), len(azar), cells, logs)
open(sys.argv[2], "w").write(page)
