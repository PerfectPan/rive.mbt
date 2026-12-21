import assert from "node:assert/strict";
import { Movie } from "../../packages/host/runtime.mjs";

// The pinned data_binding_images_test.cpp records image corners in draw order.
// Here the listener and stateful tests substitute a different file slot for
// the external JPEG, so those corners use the actual replacement dimensions.
const slots = picture => picture.draws.filter(d => d.image).map(d => d.image.asset);

function checkOutlines(picture, expected) {
  const images = picture.draws.filter(d => d.image);
  assert.equal(images.length, expected.length);
  for (const [i, { image, transform }] of images.entries()) {
    const { a, b, c, d, x, y } = transform;
    const dx = image.width * image.origin_x;
    const dy = image.height * image.origin_y;
    const matrix = [a, b, c, d, x - a * dx - c * dy, y - b * dx - d * dy];
    const [asset, ...want] = expected[i];
    assert.equal(image.asset, asset);
    assert.ok(matrix.every((n, j) => Math.abs(n - want[j]) < 0.001),
      `image ${i}: expected ${want}, got ${matrix}`);
  }
}

export function verifyFileImages(load) {
  const m = new Movie(load("data_binding_images_test.riv"));
  try {
    m.select(0, -1, -1);
    assert.equal(m.board.name, "main");
    assert.deepEqual(m.info.view_models[0].properties.map(p => p.kind),
      ["image", "number", "viewModel", "viewModel"]);
    const original = m.picture();
    assert.deepEqual(slots(original), [5, 2, 1, 8]);
    assert.deepEqual([
      m.componentProp("root_img", 206), m.componentProp("sub_1_img", 206, "sub_1"),
      m.componentProp("sub_2_img", 206, "sub_2"), m.componentProp("static_img", 206, "static"),
    ], [8, 5, 2, 1]);
    assert.equal(m.vmProperties("sub_2").find(p => p.name === "sub_2_im").value.image, 2);

    m.vmSetImage("main_im", 2);
    m.vmSetImage("sub_1/sub_1_im", 6);
    assert.equal(m.vmGet("main_im").image, 2);
    assert.equal(m.vmGet("sub_1/sub_1_im").image, 6);
    assert.deepEqual(m.picture(), original);
    assert.deepEqual(slots(m.picture(0)), [6, 2, 1, 2]);

    assert.throws(() => m.vmSetImage("missing", 1), /unknown view model property/);
    assert.throws(() => m.vmSetImage("main_im", m.info.assets.length));
    assert.equal(m.vmGet("main_im").image, 2);
    m.vmSetImage("sub_2/sub_2_im", null);
    assert.deepEqual(slots(m.picture(0)), [6, 1, 2]);
    assert.equal("image" in m.vmGet("sub_2/sub_2_im"), false);
    m.resetViewModel({ blank: true });
    assert.deepEqual(slots(m.picture(0)), [1]);
    m.resetViewModel();
    assert.deepEqual(slots(m.picture(0)), [5, 2, 1, 8]);
  } finally {
    m.dispose();
  }
}

export function verifyClearedImage(load) {
  const m = new Movie(load("viewmodel_image_reset.riv"));
  try {
    m.select(0, -1, 0);
    const drawn = [[1, 1, 0, 0, 1, 158, 135]];
    checkOutlines(m.picture(0.1), drawn);
    assert.equal(m.vmGet("img").image, 1);
    m.vmSetImage("img", null);
    assert.deepEqual(slots(m.picture(0.1)), []);
    assert.equal("image" in m.vmGet("img"), false);
    m.vmSetImage("img", 1);
    checkOutlines(m.picture(0.1), drawn);
  } finally {
    m.dispose();
  }
}

function tap(movie) {
  movie.pointerDown(650, 650);
  movie.pointerUp(650, 650);
  return movie.picture(0.1);
}

export function verifyImageListener(load) {
  const m = new Movie(load("image_binding_with_listener.riv"));
  try {
    m.select(0, -1, 0);
    checkOutlines(m.picture(0.1), [[0, 1, 0, 0, 1, 72.5, 137], [1, 1, 0, 0, 1, 362, 143.5]]);
    assert.deepEqual([m.vmGet("image1").image, m.vmGet("image2").image], [0, 1]);

    // A click copies image1 into image2: the node then draws the 250 × 253
    // image, so its top edge moves from 143.5 to 142.
    checkOutlines(tap(m), [[0, 1, 0, 0, 1, 72.5, 137], [0, 1, 0, 0, 1, 362, 142]]);
    assert.deepEqual([m.vmGet("image1").image, m.vmGet("image2").image], [0, 0]);

    m.vmSetImage("image1", 1);
    checkOutlines(m.picture(0.1), [[1, 1, 0, 0, 1, 72.5, 138.5], [0, 1, 0, 0, 1, 362, 142]]);
    assert.equal(m.vmGet("image2").image, 0);

    checkOutlines(tap(m), [[1, 1, 0, 0, 1, 72.5, 138.5], [1, 1, 0, 0, 1, 362, 143.5]]);
    assert.deepEqual([m.vmGet("image1").image, m.vmGet("image2").image], [1, 1]);

    m.vmSetImage("image1", null);
    checkOutlines(m.picture(0.1), [[1, 1, 0, 0, 1, 362, 143.5]]);
    assert.equal("image" in m.vmGet("image1"), false);
    assert.deepEqual(slots(tap(m)), []);
    assert.equal("image" in m.vmGet("image2"), false);
  } finally {
    m.dispose();
  }
}

export function verifyStatefulImage(load) {
  const m = new Movie(load("stateful_component_image_test.riv"));
  try {
    const first = [
      [1, 180 / 460, 0, 0, 180 / 307, 317.589844, 8.5],
      [1, 0.413341, 0, 0, 0.372875, 49.931642, 26.263673],
    ];
    // The component's own image and the one in the nested board read the local
    // model, which follows the parent's img.
    assert.deepEqual(m.info.boards[0].warnings, []);
    m.select(0, -1, 0);
    checkOutlines(m.picture(0.1), first);
    checkOutlines(m.picture(0.1), first);
    assert.equal(m.vmGet("img").image, 1);

    // The nested image fills its 180 × 180 box while the loose one shrinks.
    m.vmSetImage("img", 0);
    checkOutlines(m.picture(0.1), [
      [0, 180 / 128, 0, 0, 180 / 128, 317.589844, 8.5],
      [0, 0.413341, 0, 0, 0.372875, 118.546, 59.636],
    ]);
    assert.equal(m.vmGet("img").image, 0);
    m.vmSetImage("img", null);
    assert.deepEqual(slots(m.picture(0.1)), []);
  } finally {
    m.dispose();
  }
}

export function verifyImageConditions(load) {
  const m = new Movie(load("viewmodel_based_condition.riv"));
  try {
    m.select(0, -1, 0);
    // Timeline listeners write slots 1 and 2. First the image matches a
    // literal, then it matches the other property.
    function check(slot, clips, color) {
      const frame = m.picture(0.1);
      assert.equal(m.vmGet("img_condition").image, slot);
      assert.deepEqual(frame.clips, clips);
      const rectangle = frame.draws.find(d => d.id === 6);
      assert.equal(rectangle.paints[0].stops[0].argb, color);
    }
    check(0, [8, 1, 10, 11, 12], 0xff008b14);
    check(0, [8, 1, 10, 11, 12], 0xff008b14);
    m.picture(1.1);
    check(1, [8, 4, 6, 5, 7], 0xff1f008b);
    m.picture(1.1);
    check(2, [8, 9, 0, 2, 3], 0xffa3a700);
    assert.equal(m.vmGet("second_image").image, 2);
  } finally {
    m.dispose();
  }
}

export function verifyFitSelection(load) {
  const m = new Movie(load("image_fit_alignment.riv"));
  try {
    m.select(0, -1, 0);
    // The initial picture corresponds to frame zero of the native recording.
    // Switch assets between samples and check the first frame after each edit.
    const advance = count => {
      for (let i = 0; i < count; i++) m.picture(0.016);
    };
    advance(20);
    assert.equal(m.vmGet("imageProperty").image, 0);
    m.vmSetImage("imageProperty", 1);
    assert.deepEqual(slots(m.picture(0)), [1, 1, 1]);
    checkOutlines(m.picture(0.016), [
      [1, 1, 0, 0, 1, -159.664, -775.308],
      [1, 0.146987, 0, 0, 0.146987, 336.08725, 248.308],
      [1, 0.198254, 0, 0, 0.146987, 159.664, 248.308],
    ]);
    advance(19);
    m.vmSetImage("imageProperty", 2);
    assert.deepEqual(slots(m.picture(0)), [2, 2, 2]);
    checkOutlines(m.picture(0.016), [
      [2, 1, 0, 0, 1, 151.04, 164.9],
      [2, 0.350312, 0, 0, 0.350312, 304.32, 291.66],
      [2, 0.350312, 0, 0, 0.659375, 124.96, 252.1],
    ]);
    advance(19);
    checkOutlines(m.picture(), [
      [2, 1, 0, 0, 1, 178.4, 134.5],
      [2, 0.385937, 0, 0, 0.385937, 295.2, 287.1],
      [2, 0.385937, 0, 0, 0.421876, 97.6, 282.5],
    ]);
    m.vmSetImage("imageProperty", null);
    assert.deepEqual(slots(m.picture(0)), []);
  } finally {
    m.dispose();
  }
}
