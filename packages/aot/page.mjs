import { encodeBase64 } from "../host/asset.mjs";

// Embed the compiler's output as a module URL. Asset-controlled names
// stay inside the module and can never close a script or create markup.
export function standalonePage(bytes) {
  const source = encodeBase64(bytes);
  return `<!doctype html>
<html lang="zh-CN">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline' data:; style-src 'unsafe-inline'">
<title>Rive · AOT</title>
<style>
*{box-sizing:border-box}
body{margin:0;background:#101a32;color:#f4f6ff;min-height:100vh;display:grid;place-items:center;font:16px/1.5 system-ui,sans-serif}
main{width:min(95vw,940px);padding:20px 0}
canvas{display:block;width:100%;max-height:74vh;object-fit:contain;touch-action:none}
footer,nav,label{display:flex;align-items:center;flex-wrap:wrap;gap:9px}
footer{justify-content:center;margin-top:18px}
button,input{font:inherit;accent-color:#ffcc82}
button{cursor:pointer;background:#223356;color:inherit;border:1px solid #526588;border-radius:10px;font-size:14px;padding:9px 15px}
button[aria-pressed=true]{background:#ffe4ae;color:#14213e;border-color:#ffe4ae}
button:hover{border-color:white}button:focus-visible{outline:3px solid white;outline-offset:3px}
nav:empty{display:none}nav{justify-content:center}input{width:155px}output{width:56px;text-align:right}
</style>
<main><canvas></canvas><footer><nav aria-label="操作"></nav><button id="play">暂停</button></footer></main>
<script type="module">
import {info,createPlayer} from "data:text/javascript;base64,${source}"
const p=createPlayer(), canvas=document.querySelector("canvas"), ctx=canvas.getContext("2d")
const controls=document.querySelector("nav"), play=document.querySelector("#play")
const s=Math.min(2,1920/Math.max(info.width,info.height))
canvas.width=Math.max(1,Math.round(s*info.width))
canvas.height=Math.max(1,Math.round(s*info.height))
document.title=info.name || "Rive · AOT"
canvas.setAttribute("aria-label",document.title)
function button(name,fn){
  const b=document.createElement("button")
  b.textContent=name
  b.onclick=()=>{fn();render()}
  controls.append(b)
  return b
}
const states=[]
for (const node of p.semanticNodes?.() ?? []) {
  if (!node.actions.includes("tap")) continue
  const b=button(node.label,()=>p.semanticAction(node.key,"tap"))
  states.push((values,nodes)=>b.setAttribute("aria-pressed",String(Boolean(nodes.find(n=>n.key===node.key)?.stateFlags&2))))
}
if (info.boolean) {
  const path=info.boolean.path
  const b=button(path,()=>{p.vmSetBoolean(path,!p.vmGet(path));p.advance(0)})
  states.push(()=>b.setAttribute("aria-pressed",String(Boolean(p.vmGet(path)))))
}
for (const [i,input] of info.inputs.entries()) {
  if(input.kind==="number"){
    const label=document.createElement("label"), field=document.createElement("input"), out=document.createElement("output")
    field.type=input.range?.length===2?"range":"number"
    if(field.type==="range")[field.min,field.max]=input.range
    field.step="any"
    field.value=input.initial
    field.oninput=()=>{if(Number.isFinite(field.valueAsNumber)){p.input(i,field.valueAsNumber);render()}}
    label.append(input.name,field,out)
    controls.append(label)
    states.push(v=>out.value=String(+v[i].toFixed(2)))
  }else{
    const trigger=input.kind==="trigger"
    const b=button(input.name,()=>p.input(i,trigger?1:1-p.current().inputs[i]))
    if(!trigger)states.push(v=>b.setAttribute("aria-pressed",String(Boolean(v[i]))))
  }
}
function render(){
  p.draw(ctx)
  if(states.length){
    const values=p.current().inputs,nodes=p.semanticNodes?.()
    for(const update of states)update(values,nodes)
  }
}
if(info.pointer){
  const mask=info.buttonMask??1
  const buttonOf=e=>e.button===0?0:e.button===2?1:e.button===1?2:-1
  const allowed=e=>{const b=buttonOf(e);return b>=0&&(mask&(1<<b))?b:-1}
  canvas.style.cursor="pointer"
  function point(e){
    const r=canvas.getBoundingClientRect(),k=Math.min(r.width/info.width,r.height/info.height)
    return [(e.clientX-r.left-r.width/2)/k+info.width/2,(e.clientY-r.top-r.height/2)/k+info.height/2]
  }
  canvas.onpointerdown=e=>{
    const button=allowed(e)
    if(!e.isPrimary||button<0)return
    if(button>0)e.preventDefault()
    canvas.setPointerCapture(e.pointerId)
    p.pointerDown(...point(e),button);render()
  }
  canvas.onpointerup=e=>{
    const button=allowed(e)
    if(e.isPrimary&&button>=0){if(button>0)e.preventDefault();p.pointerUp(...point(e),button);render()}
  }
  canvas.onpointercancel=()=>p.pointerExit(-1,-1)
  if(mask&2)canvas.oncontextmenu=e=>{if(buttonOf(e)===1)e.preventDefault()}
}
let last,frame=0
function tick(now){
  p.advance(Math.max(0,Math.min(.1,(now-(last??now))/1000)))
  last=now
  render()
  frame=requestAnimationFrame(tick)
}
play.onclick=()=>{
  if(frame){cancelAnimationFrame(frame);frame=0;play.textContent="播放"}
  else{last=undefined;frame=requestAnimationFrame(tick);play.textContent="暂停"}
}
render()
frame=requestAnimationFrame(tick)
</script>
</html>`;
}
