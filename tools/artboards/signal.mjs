import { Board, rgb } from "./format.mjs";

// A tactile two-state switch. Each pulse moves the same trigger in both
// directions. The state machine owns the crossfade, not the viewer.
const b=new Board("Pulse",960,600);
const knob=b.group("Knob",360,300);
const glyph=b.group("Indicator",0,0,knob);
const accent=b.rect(glyph,0,0,46,9,5,"525173").color;
b.oval(knob,0,0,172,172,[0,-86,0,86,"FFFEF6","E4E2EA"]);
b.oval(knob,0,8,174,174,"C6BEDC");
b.oval(knob,0,13,185,185,"41221A55");
const lamp=b.oval(0,480,466,18,18,"ABA5C6");
b.oval(0,480,468,24,24,"ECE8FF");
const plate=b.rect(0,480,300,438,198,99,"7B779D");
b.rect(0,480,298,438,207,103,"565071");
b.rect(0,480,307,460,226,113,"FFFAFF");
b.rect(0,480,300,466,230,115,"AEA7CB");
b.rect(0,480,300,960,600,0,[-180,-280,200,250,"F8F4FF","D7D2EE"]);
for(const on of [false,true]){
  b.clip(on?"On":"Off",60,[
    [knob,13,[[0,on?600:360]]],
    [glyph,15,[[0,on?Math.PI/2:0]]],
    [accent,37,[[0,rgb(on?"008967":"525173")]]],
    [plate.color,37,[[0,rgb(on?"19BE8B":"7B779D")]]],
    [lamp.color,37,[[0,rgb(on?"19BE8B":"ABA5C6")]]],
  ],0);
}
b.add(53,{55:"Switch"});
b.add(58,{138:"Toggle"});
b.add(57,{138:"Power"});
for(const [from,to] of [[0,1],[1,0]]){
 b.add(61,{149:from});b.add(65,{151:to,158:320});b.add(68,{155:0});
}
b.add(62);b.add(63);b.add(65,{151:0});b.add(64);
b.add(114,{224:plate.id,225:6}); b.add(115,{227:0});
b.save("signal");
