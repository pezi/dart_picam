// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

/// One self-contained page, including controls that work without Internet.
String panel(bool controls) =>
    '''
<!doctype html>
<html lang="en"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${controls ? 'IP camera' : 'Printer monitor'}</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#0d0e13;color:#fafbff;font:16px system-ui}
main{width:min(1120px,94%);margin:4vh auto}header,section,label{display:flex;align-items:center;justify-content:space-between;gap:12px}
h1{font-size:clamp(23px,4vw,36px)}h2{font-size:19px;margin:0 0 15px}
#connection,output{color:#52e0a6;font-variant-numeric:tabular-nums}
section{align-items:flex-start;gap:20px}article{flex:2;min-width:0}aside{flex:1;background:#1a1d27;padding:22px;border-radius:20px}
img{width:100%;display:block;border-radius:16px;background:#050609;aspect-ratio:4/3;object-fit:contain}
input{display:block;width:100%;accent-color:#ff7966;margin:10px 0 22px;min-height:25px}
a,button{display:inline-block;border:0;border-radius:30px;font:inherit;font-weight:600;background:#ff7966;color:#190d0c;padding:12px 18px;text-decoration:none;cursor:pointer}
button{background:#303647;color:white}footer{margin-top:16px}p{line-height:1.55;color:#c6ccdb}
#notice{color:#ffb792} @media(max-width:720px){section{display:block}aside{margin-top:20px}}
</style></head>
<body><main><header><h1>${controls ? 'IP camera' : '3D printer monitor'}</h1><span id="connection">Connecting…</span></header>
<section><article><img id="live" src="/stream.mjpg" alt="Live camera preview">
<footer><a href="/snapshot.jpg" download="snapshot.jpg">Save snapshot</a> <button id="restart">Reconnect</button></footer></article>
<aside><h2>${controls ? 'Camera controls' : 'Print session'}</h2>
${controls ? '''
<div id="controls"></div><button id="reset">Reset controls</button>
''' : '''
<p id="progress"></p><img id="latest" alt="Most recent progress photo" style="display:none">
'''}
<p id="streamError" role="status"></p><p id="notice" role="status"></p><p id="details"></p>
</aside></section></main>
<script>
const el=id=>document.getElementById(id);
const fields=[['brightness','Brightness',-1,1],['contrast','Contrast',0,2],['saturation','Saturation',0,2]];
let lastPhoto='';
async function update(){
 try{
  const response=await fetch('/status.json');
  if(!response.ok)throw Error();
  const data=await response.json();
  el('connection').textContent=data.viewers+' watching';
  el('details').textContent=data.camera+' · '+data.size+' · '+data.fps+' fps encoded';
  for(const [name] of fields){
    const s=el(name);
    if(s && document.activeElement!==s){s.value=data[name];el(name+'Val').value=Number(data[name]).toFixed(2)}
  }
  if(el('progress')){
    el('progress').textContent=data.session+' · '+data.frames+' photos · '+data.elapsed;
    if(!data.latest){
      lastPhoto='';el('latest').style.display='none';
    }else if(lastPhoto!==data.latest){
      lastPhoto=data.latest;el('latest').src='/progress.jpg?t='+encodeURIComponent(lastPhoto);
      el('latest').style.display='block';
    }
  }
 }catch(e){el('connection').textContent='Offline'}
}
async function setValue(name,value){
 try{
  const res=await fetch('/control?'+new URLSearchParams({name,value}),{method:'POST',headers:{'X-Picam-Control':'1'}});
  if(!res.ok)throw Error();
  el('notice').textContent='';
 }catch(e){el('notice').textContent='Control unavailable. Check the camera.'}
 await update();
}
if(el('controls')){
 for(const [name,title,min,max] of fields){
  const label=document.createElement('label'),out=document.createElement('output'),input=document.createElement('input');
  label.htmlFor=name;label.textContent=title;out.id=name+'Val';label.append(out);
  Object.assign(input,{id:name,type:'range',min,max,step:.05});
  input.oninput=()=>out.value=Number(input.value).toFixed(2);
  input.onchange=()=>setValue(name,input.value);
  el('controls').append(label,input);
 }
 el('reset').onclick=()=>{document.activeElement.blur();setValue('reset',0)};
}
el('restart').onclick=()=>el('live').src='/stream.mjpg?t='+Date.now();
el('live').onerror=()=>el('streamError').textContent='Stream interrupted. Select Reconnect.';
el('live').onload=()=>el('streamError').textContent='';
update();setInterval(update,2000);
</script></body></html>
''';
