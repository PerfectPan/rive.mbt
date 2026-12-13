// Original vector artwork. The static backdrop, flight curves and day/night
// switch are all stored in the .riv, not supplied by the preview page.
import { Board, rgb } from "./format.mjs";
const b=new Board("Skyport",960,600);
const day=[],night=[],motion=[];
const oval=b.oval.bind(b), rect=b.rect.bind(b), path=b.path.bind(b);
const tint=(id,p,one,two)=>{day.push([id,p,[[0,one]]]);night.push([id,p,[[0,two]]]);};
function lit(shape,c){const colors=b.records[shape.color+1][1]; tint(shape.color,37,colors[37],rgb(c)); return shape;}
const ink="202D54", paper="FFF5D9";
function wave(id,prop,base,amp,cycles=1,phase=0,count=24){
  const keys=Array.from({length:count+1},(_,i)=>[Math.round(360*i/count),base+amp*Math.sin(Math.PI*2*(i/count*cycles+phase))]);
  motion.push([id,prop,keys]);
}
function cloud(x,y,scale,c,c2,alpha=1,speed=1) {
  const g=b.group("Cloud",x,y,0,{16:scale,17:scale,18:alpha});
  lit(path(g,c,[[-150,13],[-146,-6,-119,-19,-84,-17],[-77,-36,-59,-52,-32,-49],
    [-11,-109,87,-107,94,-36],[134,-42,159,-12,162,13]]),c2);
  lit(rect(g,-60,27,168,5,3,c),c2);
  lit(rect(g,54,27,35,5,3,c),c2);
  wave(g,13,x,speed*22,1,x/600);
}
// Foreground cloud banks frame the aircraft.
cloud(912,535,1.58,"FFF9DF","8F8DBD",.94,1.4);
cloud(-12,549,1.62,"FFF9E6","9CA0CD",1,1.8);
const ship=b.group("Airship",464,273);
wave(ship,14,273,14,2);
wave(ship,13,464,14,1,-.17);
wave(ship,15,-.042,.028,1,.46);
// Propeller, lamp and passenger gondola.
const prop=b.group("Propeller",-135,111,ship);
oval(prop,0,0,13,13,"203353");
oval(prop,0,0,5,54,"30436E");
wave(prop,17,.57,.43,18,0,120);
rect(ship,-121,111,26,8,3,ink);
oval(ship,88,122,11,11,paper);
for (let i=0;i<5;i++){
  const x=-77+32*i;
  lit(oval(ship,x-1,111,14,17,"5BD1D9"),"FFE585");
  oval(ship,x,112,20,22,"12264A");
}
path(ship,ink,[[-117,86],[102,86],[99,111,86,135,63,135],[-74,135],[-95,135,-112,125,-117,86]]);
rect(ship,0,86,240,10,5,"F39D36");
for(const x of [-110,-45,20,90])path(ship,"24345A",[[x,87],[x-32,26]],3);
path(ship,"263859",[[111,87],[148,27]],3);
// Tail rudder, stabilizer and embroidered insignia.
path(ship,"FFEDBA",[[-211,-99],[-195,-97],[-163,-61],[-183,-58]]);
path(ship,"D94625",[[-237,-112],[-200,-108,-183,-107,-163,-91],[-91,-36],[-213,-9]]);
path(ship,"FF8551",[[-242,-34],[-157,-22],[-127,-5],[-228,-4]]);
path(ship,"EF582A",[[-227,-4],[-132,-6],[-174,13],[-245,17]]);
path(ship,"A83428",[[-215,14],[-111,43],[-185,91],[-227,97]]);
path(ship,"FFDE9E",[[-220,84],[-201,82],[-182,60],[-206,47]]);
path(ship,paper,[[42,0],[72,-29],[77,-25],[69,-4],[105,-12],[107,-7],[60,12],[50,25],[44,25],[51,8],[28,5],[26,1]]);
path(ship,paper,[[26,-8],[5,-11],[6,-14],[34,-12]]);
path(ship,paper,[[28,10],[11,14],[11,11],[25,7]]);
// Fine seams across the air envelope.
path(ship,"95FFF5CA",[[-185,-40],[-99,-99,144,-98,213,-28]],2.5);
path(ship,"66A32F24",[[-185,34],[-107,72,128,89,215,28]],2);
path(ship,"FFF8DB",[[88,-82],[139,-75,169,-57,179,-47],[179,-43],[151,-60,122,-67,88,-70]]);
path(ship,"FFB547",[[-173,-41],[-156,-58,-113,-82,-88,-84],[-122,-30,-117,28,-81,76],[-115,72,-151,47,-173,37],[-189,5,-187,-12,-173,-41]]);
path(ship,"FFF0C8",[[-155,-53],[-145,-61,-127,-69,-116,-74],[-145,-25,-140,27,-109,65],[-122,61,-143,51,-151,49],[-170,6,-172,-14,-155,-53]]);
path(ship,"FF8437",[[-212,-8],[-165,-61,80,-81,192,-39],[213,-30,228,-10,222,3],[169,-20,-107,-26,-212,4]]);
path(ship,"E44928",[[-213,13],[-115,24,173,53,226,2],[205,55,103,96,-3,91],[-100,86,-153,51,-213,13]]);
path(ship,"AB3527",[[-146,55],[-65,88,100,95,190,48],[144,88,32,105,-57,87],[-96,81,-124,66,-146,55]]);
path(ship,"FFA34A",[[-206,-28],[-115,-103,96,-154,198,-55],[228,-16,223,-18,229,-5],[165,-64,-41,-84,-206,-28]]);
const hull=path(ship,"FE6732",[[-221,-1],[-195,-49,-62,-110,42,-108],[153,-107,225,-59,230,-4],[229,54,155,102,50,102],[-75,102,-203,41,-221,-1]]);
// The three wind streams are individual tracks.
for (let j=0;j<3;j++){
 const line=rect(0,153,240+j*48,84-j*12,3,2,"FCFFFA",{18:.76});
 wave(line.id,13,154,30,2,j*.21);
 wave(line.id,18,.46,.43,2,j*.21);
}
const lamp=oval(ship,20,-113,11,11,"FF9F32");wave(lamp.id,18,.62,.38,4,0,40);
rect(ship,20,-107,17,10,3,ink);
// Wisps, far clouds and a stretch of mountains.
cloud(827,374,.72,"FFF7E4","8E8FC0",.9,.63);
cloud(28,369,.9,"FFFCEA","8087B9",.98,.74);
cloud(212,135,.56,"FFFCED","848ABC",.88,.55);
cloud(978,193,.75,"FFFFFF","5B629E",.85,.55);
function ridge(color,dark,points){
  return lit(path(0,color,[[0,600],...points,[960,600]]),dark);
}
ridge("4188AC","171E4D",[[0,501],[59,492],[103,526],[246,507],[345,558],[479,544],[622,581],[792,498],[929,462],[960,462]]);
ridge("63ABBE","303764",[[0,486],[102,423],[241,485],[350,470],[396,490],[540,508],[644,486],[701,493],[809,430],[908,466],[960,469]]);
ridge("97CFD0","50548C",[[0,461],[150,430],[252,461],[357,415],[486,475],[584,425],[627,437],[785,404],[841,436],[946,389],[960,390]]);
ridge("B1DAD1","62679B",[[0,459],[125,409],[243,441],[407,393],[520,441],[580,404],[658,433],[781,364],[882,401],[960,386]]);
const stars=b.group("Starlight",0,0,0,{18:0});
tint(stars,18,0,1);
for (const [x,y,r] of [[80,142,4],[127,220,3],[48,296,2],[315,85,3],[382,118,7],[631,107,3],[697,55,4],[266,185,2],[872,66,5],[892,303,3],[747,259,6],[542,66,3],[172,64,7],[821,223,2],[676,189,2],[293,49,3]]){
 if(r<5) oval(stars,x,y,r*1.3,r*1.3,"FFF1BB");
 else path(stars,"FFF9DE",[[x,y-r],[x+1.5,y-1.5],[x+r,y],[x+1.5,y+1.5],[x,y+r],[x-1.5,y+1.5],[x-r,y],[x-1.5,y-1.5]]);
}
for (const [x,y,s] of [[183,317,1],[152,337,.7],[121,323,.6],[740,374,.78],[778,360,.69]]){
 const gull=path(0,"335C76",[[x-s*14,y-s*4],[x-s*9,y-s*6,x-s*4,y,x,y+s*2],[x+s*4,y-s*3,x+s*9,y-s*5,x+s*14,y-s*4]],2.3*s);
 wave(gull.id,14,0,4,2,x/150);
}
const shade=oval(0,793,113,102,102,"273D82",{18:0});
tint(shade.id,18,0,1);
lit(oval(0,771,139,118,118,"FFF0A4"),"FFF7C5");
lit(oval(0,771,139,146,146,"45FFFFCD"),"25B2BBFA");
lit(oval(0,771,139,181,181,"25FFFECE"),"18A3B9FC");
const sky=rect(0,480,300,960,600,0,[0,-300,0,300,"3798C9","7DCCDA","FFDEA7"]);
for (const [i,c]of ["172054","435DA0","DD8B98"].entries())tint(sky.color[i],38,b.records[sky.color[i]+1][1][38],rgb(c));
b.clip("Cruise",360,motion);
b.clip("Day",60,day,0);
b.clip("Night",60,night,0);
b.add(53,{55:"Sky"});
b.add(59,{138:"Night",141:0});
b.add(57,{138:"Flight"});
b.add(61,{149:0});b.add(62);b.add(63);b.add(65,{151:0});b.add(64);
b.add(57,{138:"Light"});
b.add(61,{149:1});b.add(65,{151:1,158:650});b.add(71,{155:0,156:0});
b.add(61,{149:2});b.add(65,{151:0,158:650});b.add(71,{155:0,156:1});
b.add(62);b.add(63);b.add(65,{151:0});b.add(64);
b.add(114,{224:hull.id,225:6}); b.add(117,{227:0,228:2});
b.save("airship");
