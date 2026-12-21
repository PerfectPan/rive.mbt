import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createCanvas } from "@napi-rs/canvas";
import { Movie } from "../packages/host/runtime.mjs";
import { drawBones, drawFrame, hit } from "../packages/host/canvas.mjs";
import { Board, packBoards } from "../tools/artboards/format.mjs";
import { compare } from "./reference.mjs";

function example(id) {
  return readFileSync(new URL("../examples/" + id + ".riv",import.meta.url));
}

test("an imported flight has independent pose and lighting clocks",()=>{
  const m=new Movie(example("airship"));
  assert.equal(m.info.version,"7.0");
  m.select(0,-1,0);
  assert.deepEqual(m.board.timelines.map(c=>c.name),["Cruise","Day","Night"]);
  assert.deepEqual(m.board.warnings,[]);
  assert.deepEqual(m.picture().clips,[0,1]);
  const day=m.picture(1);
  m.input(0,1);
  const mid=m.picture(.325);
  const night=m.picture(.325);
  assert.deepEqual(night.clips,[0,2]);
  assert.deepEqual(night.inputs,[1]);
  assert.equal(Math.round(night.frames[0]),99);
  const sky=p=>p.draws[0].paints[0].stops[0].argb;
  assert.notEqual(sky(day),sky(mid));
  assert.notEqual(sky(mid),sky(night));
  assert.notEqual(sky(night),sky(day));
  assert.deepEqual(m.picture(4,true).clips,[0,2]);
  m.select(0,-1,0);
  assert.deepEqual(m.picture().inputs,[0]);
});

test("seek includes the final key, playback wraps, independent handles stay separate",()=>{
  const a=new Movie(example("orbit"));
  const b=new Movie(example("orbit"));
  a.select(0,0);b.select(0,0);
  assert.equal(a.picture(8,true).frames[0],480);
  assert.equal(b.picture(0).frames[0],0);
  assert.ok(Math.abs(a.picture(.25).frames[0]-15)<1e-6);
  const saved=b.picture(2,true);
  assert.notDeepEqual(saved.draws,a.picture(0,true).draws);
  assert.deepEqual(saved,a.picture(2,true));
});

test("hit tests select only listener geometry and a trigger fires exactly once",()=>{
  const m=new Movie(example("signal"));m.select(0,-1,0);
  const ctx=createCanvas(960,600).getContext("2d");
  const listener=m.machine.listeners[0];
  const targets=new Set([listener.target]);
  const start=m.picture();
  assert.equal(hit(ctx,start,targets,20,25),-1);
  assert.equal(hit(ctx,start,targets,480,300),listener.target);
  assert.equal(m.pointer(listener.target,2),false);
  assert.equal(m.pointer(listener.target,6),true);
  const halfway=m.picture(.16);
  assert.deepEqual(halfway.inputs,[0]);
  assert.deepEqual(halfway.clips,[1]);
  assert.notDeepEqual(halfway.draws,start.draws);
  const end=m.picture(.2);
  assert.deepEqual(m.picture(1).draws,end.draws);
  assert.notDeepEqual(end.draws,halfway.draws);
  m.input(0,1);
  assert.deepEqual(m.picture(.4).draws,start.draws);
});

test("invalid files, invalid selection and invalid time do not corrupt playback",()=>{
  const m=new Movie(example("airship"));m.select(0,0);
  const previous=m.picture(1,true);
  assert.throws(()=>new Movie(new Uint8Array([1,2,3])),/magic/);
  assert.throws(()=>new Movie(example("airship").subarray(0,-1)),/EOF/);
  assert.throws(()=>new Movie(new Uint8Array(16777217)),/16 MiB/);
  assert.throws(()=>m.select(7,0),/artboard/);
  assert.throws(()=>m.select(0,0,0),/either/);
  assert.throws(()=>m.input(0,1),/input/);
  assert.throws(()=>m.picture(-1),/time/);
  assert.throws(()=>m.picture(NaN,true),/seek/);
  assert.deepEqual(m.picture(),previous);
});

test("the JS adapter selects the last allowed artboard and rejects an extra board",()=>{
  // Exactly 512 artboards load; 513 (just over bound) is rejected.
  const boards512=Array.from({length:512},(_,i)=>new Board("B"+i,16,16));
  const ok512=new Movie(packBoards(boards512));
  assert.equal(ok512.info.boards.length,512);
  ok512.select(511);
  assert.ok(Array.isArray(ok512.picture(0).draws));

  const boards513=[...boards512,new Board("B512",16,16)];
  assert.throws(()=>new Movie(packBoards(boards513)),/artboard count/);
});

test("zero-sized artboards support nesting and canvas operations",()=>{
  // Zero-sized asset artboard (0x0) loads, nests cleanly and renders without NaN/div0.
  const host=new Board("Host",120,80);
  host.add(92,{5:0,13:10,14:10,197:1});
  const asset=new Board("AssetZero",0,0);
  asset.rect(0,5,5,20,20,0,"ff0000");
  const zm=new Movie(packBoards([host,asset]));
  assert.equal(zm.info.boards[1].width,0);
  assert.equal(zm.info.boards[1].height,0);
  zm.select(0);
  assert.equal(zm.picture(0).draws.length,1);
  zm.select(1);
  const zp=zm.picture(0);
  const canvas=createCanvas(64,64);
  const ctx=canvas.getContext("2d");
  drawFrame(ctx,zm.board,zp);
  drawBones(ctx,zm.board,zp.bones);
  assert.equal(hit(ctx,zp,new Set([1]),0,0),1);
  assert.equal(hit(ctx,zp,new Set([1]),100,100),-1);
  assert.equal(hit(ctx,zp,new Set([0,1]),NaN,0),-1);
});

test("cyclic parents and out-of-bounds animation IDs are rejected",()=>{
  // 10x10 artboard, then a shape in slot 1 which refers to itself.
  const header=[82,73,86,69,7,0,0,0,23,0,1,7,0,0,32,65,8,0,0,32,65,0];
  assert.throws(()=>new Movie(Uint8Array.from([...header,3,5,1,0])),/ancestry/);
  assert.throws(()=>new Movie(Uint8Array.from([...header,3,5,17,0])),/missing parent/);
  assert.throws(()=>new Movie(Uint8Array.from([...header,31,0,25,51,4,0,26,53,13,0,30,0])),/animation target/);
});

for(const name of ["airship","orbit","signal"]){
  test(name+" pixels match the pinned official runtime before and after transitions",async()=>{
    const input=name==="orbit"?undefined:[0,1];
    const steps=[{}, {dt:1/6}, {dt:.09,input}, {dt:.17}, {dt:.53},{dt:.41},{dt:.19,input:input?[0,name==="signal"?1:0]:undefined},{dt:.6}];
    const results=await compare(example(name),{machine:0,steps});
    for(const [i,r] of results.entries()){
      assert.ok(r.mean<.12 && r.fraction<.003,JSON.stringify({name,i,...r}));
    }
  });
}
