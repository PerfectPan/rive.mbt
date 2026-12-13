// Mirrors tests/unit_tests/runtime/malformed_file_import_test.cpp, lines 179–218.
import assert from 'node:assert/strict';
import {Board} from '../../tools/artboards/format.mjs';
import {Movie} from '../../web/runtime.mjs';

export function verify(load){
  const original = load("nested_artboard_cycle.riv");
  const empty = new Movie(original);
  assert.deepEqual(empty.info.boards.map(b=>b.name),["Main","Widget"]);
  for (const board of [0,1]){
    empty.select(board);
    assert.equal(empty.picture().draws.length,0);
  }
  // The source has no painted paths. Add a fill to Widget to make its
  // reference observable through the public display list.
  const widget=new Board('Widget',50,50);
  widget.add(92,{5:0,197:0});
  const offset=widget.bytes().length;
  widget.paint(0,'FF5544');
  const data=Buffer.concat([original,widget.bytes().subarray(offset)]);
  const mutual=new Movie(data);
  mutual.select(0);
  assert.equal(mutual.picture().draws.length,0);
  mutual.select(1);
  assert.equal(mutual.picture().draws.length,1);

  const backEdge=data.indexOf(Buffer.from([92,197,1,0]));
  assert.ok(backEdge>=0);
  data[backEdge+3]=1;
  const self=new Movie(data);
  self.select(0);
  const draws=self.picture().draws;
  assert.equal(draws.length,1);
  assert.equal(draws[0].transform.x,10);
  assert.equal(draws[0].transform.y,10);
  self.select(1);
  assert.equal(self.picture().draws.length,1);
}
