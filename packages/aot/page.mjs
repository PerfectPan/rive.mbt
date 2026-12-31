import { encodeBase64 } from "../host/asset.mjs";

const overlayStyle = `
.layout-stage{position:relative}
.layout-stage svg{position:absolute;inset:0;width:100%;height:100%;pointer-events:none}
.layout-stage rect{fill:none;stroke:#a5f7e4;stroke-width:1.5px;vector-effect:non-scaling-stroke;filter:drop-shadow(0 1px 1px #041731d9)}
.layout-stage rect:only-child{fill:#94e3d11a;stroke:#eefff7;stroke-width:2px}
.layout-only{background:linear-gradient(#a5f7e41c 1px,transparent 1px),linear-gradient(90deg,#a5f7e41c 1px,transparent 1px),#142440;background-size:20px 20px}
.layout-only rect{fill:#90e7dc20}
.layout-only rect:nth-child(2n){fill:#ffcc8224}
.layout-fields{display:flex;align-items:center;justify-content:center;flex-wrap:wrap;gap:10px 14px;min-width:0;max-width:100%}
.layout-fields select{max-width:100%;min-width:0;min-height:40px;background:#1b3151;color:#fff;border:1px solid #597396;border-radius:10px;padding:7px 12px;font:inherit;cursor:pointer}
.layout-fields select:hover{border-color:#9aebda}
.layout-fields select:focus-visible{outline:3px solid #ffe4ae;outline-offset:3px}
.layout-fields output{width:auto;font:14px/1.55 ui-monospace,monospace;color:#b7f2e3;overflow-wrap:anywhere;text-align:center}`;

const layoutControls = `
if (info.layouts?.length) {
  const boxes=info.layouts, ns="http://www.w3.org/2000/svg"
  const stage=document.createElement("div"), overlay=document.createElementNS(ns,"svg")
  stage.className=info.layoutOnly?"layout-stage layout-only":"layout-stage"
  overlay.setAttribute("viewBox","0 0 "+info.width+" "+info.height)
  overlay.setAttribute("aria-hidden","true")
  canvas.before(stage)
  stage.append(canvas,overlay)
  const row=document.createElement("div"), menu=document.createElement("select"), detail=document.createElement("output")
  row.className="layout-fields"
  menu.setAttribute("aria-label","查看布局")
  const add=title=>{
    const option=document.createElement("option")
    option.textContent=title
    menu.append(option)
  }
  add(info.layoutOnly?"隐藏布局框":"查看布局 ("+boxes.length+")")
  add("全部布局框")
  for(const box of boxes)add("#"+box.id+(box.name?" "+box.name:" 布局框"))
  detail.setAttribute("aria-live","polite")
  row.append(menu,detail)
  controls.append(row)
  function outline(box){
    const rect=document.createElementNS(ns,"rect")
    for(const key of ["x","y","width","height"])rect.setAttribute(key,String(box[key]))
    overlay.append(rect)
  }
  menu.onchange=()=>{
    overlay.replaceChildren()
    const choice=menu.selectedIndex, box=boxes[choice-2]
    if(choice===1)boxes.forEach(outline)
    else if(box)outline(box)
    const label=info.layoutOnly?"仅布局数据 · ":""
    detail.value=box?"x "+box.x+"   y "+box.y+"   "+box.width+" × "+box.height:
      label+"画板 "+info.width+" × "+info.height
    detail.hidden=choice===0&&!info.layoutOnly
  }
  menu.selectedIndex=info.layoutOnly?1:0
  menu.onchange()
}`;

// Embed the compiler's output as a module URL. Asset-controlled names
// stay inside the module and can never close a script or create markup.
export function standalonePage(bytes, info) {
  const source = encodeBase64(bytes);
  const hasBoolean = !info || info.boolean;
  const hasColor = !info || info.color;
  const hasNumber = !info || info.number;
  const hasLayouts = !info || info.layouts?.length;
  const cancel = "canvas.onpointercancel=()=>p.pointerExit(-1,-1)";
  const pointerMotion = !info || info.hover ? `if(info.hover){
    canvas.onpointermove=e=>{if(e.isPrimary&&p.pointerMove(...point(e)))render()}
    canvas.onpointerleave=canvas.onpointercancel=e=>{
      if(e.isPrimary&&p.pointerExit(-1,-1))render()
    }
  }else ${cancel}` : cancel;
  const booleanCode = hasBoolean ? `if (info.boolean) {
  const path=info.boolean.path
  const b=button(path,()=>{p.vmSetBoolean(path,!p.vmGet(path));p.advance(0)})
  states.push(()=>b.setAttribute("aria-pressed",String(Boolean(p.vmGet(path)))))
}` : "";
  const colorCode = hasColor ? `if (info.color) {
  const path=info.color.path
  const colorLabel=document.createElement("label"), alphaLabel=document.createElement("label")
  const field=document.createElement("input"), alpha=document.createElement("input"), out=document.createElement("output")
  field.type="color"
  field.setAttribute("aria-label",path+" 颜色")
  alpha.type="number"
  alpha.className="alpha"
  alpha.min=0
  alpha.max=255
  alpha.step=1
  alpha.setAttribute("aria-label",path+" 不透明度")
  colorLabel.append("颜色",field)
  colorLabel.title=alphaLabel.title=path
  alphaLabel.append("不透明度",alpha)
  controls.append(colorLabel,alphaLabel,out)
  const current=()=>p.vmGet(path)
  const update=value=>{
    p.vmSetColor(path,value>>>0)
    p.advance(0)
    render()
  }
  field.oninput=()=>update((current()&0xff000000)|Number.parseInt(field.value.slice(1),16))
  alpha.oninput=()=>{
    const a=alpha.valueAsNumber
    if(alpha.validity.valid&&Number.isInteger(a)&&a>=0&&a<=255)update((a<<24)|(current()&0xffffff))
  }
  alpha.onblur=()=>{alpha.value=String(current()>>>24)}
  let previous
  states.push(()=>{
    const value=current()
    if(value===previous)return
    previous=value
    const rgb="#"+(value&0xffffff).toString(16).padStart(6,"0")
    if(document.activeElement!==field)field.value=rgb
    if(document.activeElement!==alpha)alpha.value=String(value>>>24)
    out.value=rgb+(value>>>24).toString(16).padStart(2,"0")
  })
}` : "";
  const numberCode = hasNumber ? `if (info.number) {
  const path=info.number.path, options=info.number.options
  const label=document.createElement("label"), field=document.createElement("input")
  field.type="number"
  field.className="scalar"
  field.step=options===undefined?"any":1
  if(options!==undefined)field.min=0
  field.value=String(info.number.initial)
  const range=options===undefined?"":" (0-"+(options-1)+")"
  field.setAttribute("aria-label",path+range)
  label.append(path+range,field)
  controls.append(label)
  field.oninput=()=>{
    if(!field.validity.valid)return
    const value=field.valueAsNumber
    if(!Number.isFinite(value))return
    if(options!==undefined&&(!Number.isInteger(value)||value<0||value>2147483647))return
    if(!Number.isFinite(Math.fround(value)))return
    p.vmSetNumber(path,value)
    p.advance(0)
    render()
  }
  field.onblur=()=>{field.value=String(p.vmGet(path))}
  states.push(()=>{
    const value=String(p.vmGet(path))
    if(document.activeElement!==field&&field.value!==value)field.value=value
  })
}` : "";
  const scalarStyle = hasColor || hasNumber ? `
nav,label{max-width:100%;min-width:0;overflow-wrap:anywhere}
label{color:#d6e5f7;font-size:14px}
nav>output{width:auto;white-space:nowrap;font:14px ui-monospace,monospace;color:#9ddfd5}
input{border:1px solid #577294;background:#192d48;border-radius:8px;color:inherit;padding:6px 8px;height:36px;max-width:100%;min-width:0;font-size:16px;color-scheme:dark}
input[type=color]{width:48px;padding:2px;cursor:pointer}
input.alpha{width:76px}
input.scalar{width:110px}
input:hover{border-color:#b7cfe6}
input:focus-visible{outline:2px solid #9ddfd5;outline-offset:2px}
input:invalid{border-color:#ffa389}
@media(max-width:480px){main{width:100vw;padding:12px}footer,nav{gap:12px}label{gap:7px}input.scalar{width:95px}}` : "";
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
nav:empty{display:none}nav{justify-content:center}input{width:155px}output{width:56px;text-align:right}${scalarStyle}${hasLayouts ? overlayStyle : ""}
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
const states=[]${hasLayouts ? layoutControls : ""}
for (const node of p.semanticNodes?.() ?? []) {
  if (!node.actions.includes("tap")) continue
  const b=button(node.label,()=>p.semanticAction(node.key,"tap"))
  states.push((values,nodes)=>b.setAttribute("aria-pressed",String(Boolean(nodes.find(n=>n.key===node.key)?.stateFlags&2))))
}
${booleanCode}
${colorCode}
${numberCode}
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
  ${pointerMotion}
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
${hasLayouts ? "if(info.layouts?.length&&info.machine===undefined&&info.clip===undefined)play.hidden=true\nelse " : ""}frame=requestAnimationFrame(tick)
</script>
</html>`;
}
