import { Board } from "./format.mjs";

const b = new Board("Planetarium",960,600);
const ink = "171830", gold = "FFE09E", tracks = [];
const rotate=(group,cycles)=>tracks.push([group,15,[[0,0],[480,cycles*Math.PI*2]]]);
const point=(parent,x,y,d,c)=>b.oval(parent,x,y,d,d,c);

const far=b.group("Outer orbit",480,300);
rotate(far,1);
const moon=b.group("Satellite",0,-239,far);
rotate(moon,3);
point(moon,47,0,16,"FFF9EB");
point(moon,0,0,51,[-23,-25,23,25,"87FFF4","41ABC0","346DBA"]);
const near=b.group("Inner orbit",480,300);
rotate(near,-2);
point(near,147,51,24,gold);
b.oval(near,147,51,38,38,"32FCE8C1");

// Ribbon in front, planet, then the far side of the ring.
const belt=b.group("Planet",480,300,0,{15:-.37});
b.path(belt,"D7D4FF",[[-183,0],[-183,63,182,63,182,0]],13);
b.path(belt,"9082C9",[[-203,0],[-203,83,204,83,204,0]],2);
point(belt,43,-42,19,"50FFC276");
point(belt,-8,-37,27,"38FFDC91");
b.path(belt,"FFD176",[[-95,-45],[-91,-72,-64,-96,-41,-98],[-50,-93,-84,-64,-95,-45]]);
b.path(belt,"FFCF78",[[-100,-29],[-103,-24]],5);
point(belt,0,0,225,[-55,-95,41,115,"FFD07B","FF704C","BD4274","603D86"]);
b.path(belt,"8A86CA",[[-183,0],[-183,-63,182,-63,182,0]],13);
b.path(belt,"9082C9",[[-203,0],[-203,-83,204,-83,204,0]],2);

for(const radius of [156,239,340,430]){
  const s=b.add(3,{5:0,13:480,14:300});
  b.add(4,{5:s,20:2*radius,21:2*radius});
  b.paint(s,"415F70BE",1.3);
}
for (let i=0;i<79;i++){
  const x=(i*317+50)%960, y=(i*313+370)%600;
  if(Math.hypot(x-480,y-300)<139)continue;
  const star=b.shape(0,x,y,i%2===0?gold:"EDEFFB",52,{20:i%4===0?13:4,21:i%4===0?20:5,125:4,127:0.28},{18:.74});
  if(i%4===0)tracks.push([star.id,18,[[0,.45],[160-i,1],[270+i,.4],[400+i,.88],[480,.45]]]);
}
b.rect(0,480,300,960,600,0,[240,-320,-280,330,ink,"262459","48448B"]);
b.clip("Orbit",480,tracks);
b.add(53,{55:"Clockwork"});b.add(57,{138:"Orbit"});
b.add(61,{149:0});b.add(62);b.add(63);b.add(65,{151:0});b.add(64);
b.save("orbit");
