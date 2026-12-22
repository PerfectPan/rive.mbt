// Writer for the original sample artwork. It only emits the v7 records used
// below. The player accepts bytes, never this authoring representation.
import { mkdirSync, writeFileSync } from "node:fs";

const strings = new Set([4, 55, 138, 203, 246, 268, 280, 481, 482, 485, 486, 557, 561, 572, 578, 635, 662, 983, 984, 985, 1126]);
const bytesProps = new Set([212, 223, 588]);
const colors = new Set([37, 38, 88]);
const unsigned = new Set([5, 23, 32, 40, 41, 48, 49, 50, 51, 53, 56, 57, 59, 60, 61, 62, 67, 68, 69, 92, 93, 94, 95, 102, 103, 110, 111, 112, 113, 117, 125, 129, 141, 149, 151, 152, 155, 156, 158, 160, 164, 165, 167, 168, 171, 173, 174, 175, 181, 196, 197, 198, 201, 204, 206, 221, 224, 225, 227, 228, 236, 237, 238, 240, 272, 279, 281, 284, 287, 289, 296, 298, 301, 302, 312, 313, 316, 325, 326, 333, 335, 376, 377, 378, 389, 392, 393, 399, 405, 446, 451, 453, 454, 468, 494, 535, 536, 538, 541, 549, 550, 554, 560, 565, 566, 574, 577, 583, 586, 587, 589, 590, 591, 596, 597, 598, 599, 604, 605, 606, 607, 608, 609, 610, 611, 612, 613, 614, 615, 616, 617, 618, 619, 620, 621, 622, 623, 624, 625, 626, 627, 628, 629, 630, 631, 632, 634, 637, 639, 650, 653, 655, 656, 660, 665, 666, 667, 668, 679, 682, 683, 685, 703, 705, 725, 726, 727, 747, 748, 752, 764, 775, 776, 778, 779, 782, 816, 823, 824, 835, 850, 851, 856, 858, 861, 862, 863, 875, 895, 934, 935, 952, 965, 971, 972, 973, 974, 982, 986, 987, 1010, 1014, 1018, 1019, 1020, 1021, 1026, 1033, 1045, 1046, 1047, 1048, 1049, 1050, 1059, 1061, 1062, 1064, 1098, 1149]);
const boolProps = new Set([196, 201, 238, 333, 451, 541, 606, 634, 639, 703, 752, 779, 782, 850, 851, 895, 997, 1014, 1098]);

function putVaruint(out, n) {
  if (!Number.isSafeInteger(n) || n < 0 || n > 0xffffffff) throw Error("Invalid integer");
  do {
    const v = n & 127;
    n >>>= 7;
    out.push(n ? v | 128 : v);
  } while (n);
}

export const varuints = (values) => {
  const out = [];
  for (const n of values) putVaruint(out, n);
  return Uint8Array.from(out);
};

// `stored`(key) names how a property is written: string, bytes, list,
// uint, bool or color. Any other key is float32. A plain array is raw bytes,
// or varuints for a list property.
export function write(objects, stored) {
  const data = [82, 73, 86, 69, 7, 0, 0, 0];
  const uint = (n) => putVaruint(data, n);
  const buf = Buffer.alloc(4);
  for (const [kind, values] of objects) {
    uint(kind);
    for (const [k, value] of Object.entries(values)) {
      if (value === undefined) continue;
      const id = Number(k);
      uint(id);
      const field = stored(id);
      if (field === "string") {
        const s = new TextEncoder().encode(value);
        uint(s.length);
        data.push(...s);
      } else if (field === "bytes" || field === "list") {
        const raw = value instanceof Uint8Array ? value : field === "list" ? varuints(value) : Uint8Array.from(value);
        uint(raw.length);
        // Embedded fonts can exceed the argument limit of a spread call.
        for (const byte of raw) data.push(byte);
      } else if (field === "uint") uint(value);
      else if (field === "bool") uint(value ? 1 : 0);
      else {
        if (!Number.isFinite(value)) throw Error("Invalid property " + k);
        if (field === "color") buf.writeUInt32LE(value);
        else buf.writeFloatLE(value);
        data.push(...buf);
      }
    }
    uint(0);
  }
  return Uint8Array.from(data);
}

export const stored = (id) =>
  strings.has(id) ? "string"
  : bytesProps.has(id) ? "bytes"
  : unsigned.has(id) ? (boolProps.has(id) ? "bool" : "uint")
  : colors.has(id) ? "color"
  : "float";

function encode(objects) {
  return write(objects, stored);
}

export const rgb = (hex) => Number.parseInt(hex.length === 6 ? "ff" + hex : hex,16);

export class Board {
  records = [[23, {}]];
  constructor(name, width, height, props={}) {
    this.add(1, {4:name, 7:width, 8:height, 236:0, ...props});
  }
  add(type, props={}) {
    this.records.push([type, props]);
    return this.records.length - 2;
  }
  group(name,x=0,y=0,parent=0,props={}) {
    return this.add(2,{4:name,5:parent,13:x,14:y,...props});
  }
  paint(parent, paint, stroke=0) {
    const id = stroke ? this.add(24,{5:parent,47:stroke,48:1,49:1}) : this.add(20,{5:parent});
    if (typeof paint === "string") return this.add(18,{5:id,37:rgb(paint)});
    const [x,y,x2,y2,...colors] = paint;
    const gradient = this.add(22,{5:id,42:x,33:y,34:x2,35:y2});
    return colors.map((c,i)=>this.add(19,{5:gradient,38:rgb(c),39:i/(colors.length-1)}));
  }
  shape(parent,x,y,paint,type,props={},extra={}) {
    const id=this.add(3,{5:parent,13:x,14:y,...extra});
    const path=this.add(type,{5:id,...props});
    return {id,path,color:this.paint(id,paint)};
  }
  oval(parent,x,y,w,h,paint,extra={}) {
    return this.shape(parent,x,y,paint,4,{20:w,21:h},extra);
  }
  rect(parent,x,y,w,h,r,paint,extra={}) {
    return this.shape(parent,x,y,paint,7,{20:w,21:h,31:r},extra);
  }
  // Each vertex is an endpoint or a cubic segment [cx1,cy1,cx2,cy2,x,y].
  path(parent,paint,segments,stroke=0,extra={}) {
    const id=this.add(3,{5:parent,...extra});
    const path=this.add(16,{5:id,32:stroke?0:1});
    const points=[];
    for (let i=0;i<segments.length;i++){
      const s=segments[i];
      const [x,y]=s.slice(-2);
      const point={24:x,25:y,5:path};
      if (s.length===6){
        const previous=points.at(-1);
        previous[86]=Math.atan2(s[1]-previous[25],s[0]-previous[24]);
        previous[87]=Math.hypot(s[0]-previous[24],s[1]-previous[25]);
        point[84]=Math.atan2(s[3]-y,s[2]-x);
        point[85]=Math.hypot(s[2]-x,s[3]-y);
      }
      if(!stroke && i && i===segments.length-1 && x===points[0][24] && y===points[0][25]){
        Object.assign(points[0],point);
      }else points.push(point);
    }
    for(const v of points)this.add(84 in v||86 in v?6:5,v);
    return {id,path,color:this.paint(id,paint,stroke)};
  }
  trim(path, start, end, offset=0, mode=1) {
    const paint=this.records[path.color+1][1][5];
    return this.add(47,{5:paint,114:start,115:end,116:offset,117:mode});
  }
  clip(name, duration, tracks, loop=1, options={}) {
    this.add(31,{55:name,56:60,57:duration,59:loop,...options});
    const grouped = new Map();
    for (const [id,prop,keys] of tracks) {
      if(!grouped.has(id))grouped.set(id,[]);
      grouped.get(id).push([prop,keys]);
    }
    for(const [id,entries] of grouped){
      this.add(25,{51:id});
      for(const [prop,keys]of entries){
        this.add(26,{53:prop});
        const color=prop===37||prop===38;
        const flag=boolProps.has(prop);
        for(const [frame,value,mode=1,curve]of keys){
          if (strings.has(prop)) this.add(142,{67:frame,280:String(value)});
          else if (prop===1149) this.add(450,{67:frame,68:0,631:value});
          else if (flag) this.add(84,{67:frame,181:value?1:0});
          else this.add(color?37:30,{67:frame,68:mode,69:curve,[color?88:70]:value});
        }
      }
    }
  }
  bytes() { return encode(this.records); }
  save(name) {
    mkdirSync(new URL("../../examples/", import.meta.url), { recursive: true });
    writeFileSync(new URL("../../examples/"+name+".riv",import.meta.url),this.bytes());
  }
}

export function packBoards(boards, assets = []) {
  const combined = [[23, {}], ...assets];
  for (const board of boards) {
    combined.push(...board.records.slice(1));
  }
  return encode(combined);
}
