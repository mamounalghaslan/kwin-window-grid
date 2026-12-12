const test = require("node:test");
const assert = require("node:assert/strict");
const G = require("../package/contents/code/gridlogic.js");

const root = { x: 0, y: 30, width: 2400, height: 1500 };
const r = (x, y, width, height) => ({ x, y, width, height });
const cells = () => G.gridRects(root, 2, 3);
const uneven = [r(0, 30, 600, 1500), r(600, 30, 1200, 1500), r(1800, 30, 600, 1500)];

test("gridRects makes row-major equal cells", () => {
    const c = cells();
    assert.equal(c.length, 6);
    assert.deepEqual(c[0], r(0, 30, 800, 750));
    assert.deepEqual(c[5], r(1600, 780, 800, 750));
});

test("detectGrid recognises a uniform grid", () => {
    assert.deepEqual(G.detectGrid(cells(), root), { rows: 2, cols: 3 });
});

test("detectGrid rejects uneven columns", () => {
    assert.equal(G.detectGrid(uneven, root), null);
});

test("detectGrid treats a single root-sized cell as 1x1", () => {
    assert.deepEqual(G.detectGrid([r(0, 30, 2400, 1500)], root), { rows: 1, cols: 1 });
});

test("clampGrid lowers rows and columns until cells reach the minimum size", () => {
    assert.deepEqual(G.clampGrid(100, 100, 4, root, 60), { rows: 25, cols: 40, padding: 4 });
});

test("clampGrid enforces the 1-100 and 0-100 limits", () => {
    assert.deepEqual(G.clampGrid(0, -3, 500, root, 60), { rows: 1, cols: 1, padding: 100 });
    assert.deepEqual(G.clampGrid(2, 3, -5, root, 60), { rows: 2, cols: 3, padding: 0 });
});

test("clampGrid falls back to 1 for non-numeric input", () => {
    assert.deepEqual(G.clampGrid(NaN, undefined, NaN, root, 60), { rows: 1, cols: 1, padding: 0 });
});

test("cellAt finds the cell under a point", () => {
    assert.equal(G.cellAt(cells(), { x: 10, y: 40 }), 0);
    assert.equal(G.cellAt(cells(), { x: 2399, y: 1529 }), 5);
});

test("cellAt gives a shared border to the cell on the right or below", () => {
    assert.equal(G.cellAt(cells(), { x: 800, y: 40 }), 1);
    assert.equal(G.cellAt(cells(), { x: 10, y: 780 }), 3);
});

test("cellAt returns -1 outside every cell and for no cells", () => {
    assert.equal(G.cellAt(cells(), { x: -5, y: 40 }), -1);
    assert.equal(G.cellAt(cells(), { x: 2400, y: 40 }), -1);
    assert.equal(G.cellAt([], { x: 1, y: 1 }), -1);
});

test("nearestCell picks the closest cell centre", () => {
    assert.equal(G.nearestCell(cells(), { x: -500, y: -500 }), 0);
    assert.equal(G.nearestCell(cells(), { x: 5000, y: 5000 }), 5);
    assert.equal(G.nearestCell([], { x: 1, y: 1 }), -1);
});

test("neighbor steps one cell and stops at the edge", () => {
    assert.equal(G.neighbor(cells(), 0, "right"), 1);
    assert.equal(G.neighbor(cells(), 2, "right"), -1);
    assert.equal(G.neighbor(cells(), 1, "down"), 4);
    assert.equal(G.neighbor(cells(), 4, "up"), 1);
    assert.equal(G.neighbor(cells(), 3, "left"), -1);
});

test("neighbor works on uneven layouts", () => {
    assert.equal(G.neighbor(uneven, 0, "right"), 1);
    assert.equal(G.neighbor(uneven, 1, "right"), 2);
    assert.equal(G.neighbor(uneven, 1, "down"), -1);
});

test("spanRect: the owner's example fills 2 rows x 3 columns", () => {
    assert.deepEqual(G.spanRect(cells(), { anchor: 0, end: 5 }, 4, root), r(4, 34, 2392, 1492));
});

test("spanRect is the same whichever corner is the anchor", () => {
    assert.deepEqual(G.spanRect(cells(), { anchor: 5, end: 0 }, 4, root), r(4, 34, 2392, 1492));
    assert.deepEqual(G.spanRect(cells(), { anchor: 2, end: 3 }, 4, root), r(4, 34, 2392, 1492));
});

test("spanRect insets inner edges by half the padding", () => {
    assert.deepEqual(G.spanRect(cells(), { anchor: 1, end: 1 }, 4, root), r(802, 34, 796, 744));
});

test("spanRect on an uneven layout is the inset bounding box", () => {
    assert.deepEqual(G.spanRect(uneven, { anchor: 0, end: 1 }, 4, root), r(4, 34, 1794, 1492));
});

test("extendSpan grows, shrinks back, and stops at the edge", () => {
    const c = cells();
    let s = { anchor: 0, end: 0 };
    s = G.extendSpan(c, s, "right");
    s = G.extendSpan(c, s, "right");
    assert.deepEqual(s, { anchor: 0, end: 2 });
    s = G.extendSpan(c, s, "right");
    assert.deepEqual(s, { anchor: 0, end: 2 });
    s = G.extendSpan(c, s, "left");
    assert.deepEqual(s, { anchor: 0, end: 1 });
    s = G.extendSpan(c, s, "left");
    assert.deepEqual(s, { anchor: 0, end: 0 });
    s = G.extendSpan(c, s, "left");
    assert.deepEqual(s, { anchor: 0, end: 0 });
});

test("extendSpan past the anchor grows on the other side", () => {
    assert.deepEqual(G.extendSpan(cells(), { anchor: 1, end: 1 }, "left"), { anchor: 1, end: 0 });
});

test("moveSpan shifts the whole block and returns null at the edge", () => {
    const c = cells();
    const s = G.moveSpan(c, { anchor: 0, end: 4 }, "right");
    assert.deepEqual(s, { anchor: 1, end: 5 });
    assert.equal(G.moveSpan(c, s, "right"), null);
});
