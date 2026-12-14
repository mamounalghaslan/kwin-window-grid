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

// A window that cannot shrink to its span: Chrome's 500 px minimum width on a
// 4 x 8 grid of a 1920 x 1080 area, where one cell is 236 px wide after padding.
const fineRoot = { x: 0, y: 0, width: 1920, height: 1080 };
const fine = () => G.gridRects(fineRoot, 4, 8);
const chrome = { width: 500, height: 87 };

test("fitSpan grows a too-narrow span until the window's minimum width fits", () => {
    assert.deepEqual(G.fitSpan(fine(), { anchor: 11, end: 11 }, chrome, 4, fineRoot), { anchor: 11, end: 13 });
});

test("fitSpan grows the other way at the edge of the grid", () => {
    assert.deepEqual(G.fitSpan(fine(), { anchor: 15, end: 15 }, chrome, 4, fineRoot), { anchor: 15, end: 13 });
});

test("fitSpan keeps growing in the direction the span already points", () => {
    assert.deepEqual(G.fitSpan(fine(), { anchor: 13, end: 12 }, chrome, 4, fineRoot), { anchor: 13, end: 11 });
});

test("fitSpan grows downwards for a minimum height", () => {
    assert.deepEqual(G.fitSpan(fine(), { anchor: 0, end: 0 }, { width: 0, height: 600 }, 4, fineRoot), { anchor: 0, end: 16 });
});

test("fitSpan leaves a span that is already big enough alone", () => {
    assert.deepEqual(G.fitSpan(fine(), { anchor: 11, end: 13 }, chrome, 4, fineRoot), { anchor: 11, end: 13 });
    assert.deepEqual(G.fitSpan(fine(), { anchor: 3, end: 3 }, { width: 0, height: 0 }, 4, fineRoot), { anchor: 3, end: 3 });
    assert.deepEqual(G.fitSpan(fine(), { anchor: 3, end: 3 }, undefined, 4, fineRoot), { anchor: 3, end: 3 });
});

test("fitSpan stops at the whole row when the minimum can never fit", () => {
    assert.deepEqual(G.fitSpan(fine(), { anchor: 11, end: 11 }, { width: 5000, height: 0 }, 4, fineRoot), { anchor: 8, end: 15 });
});

// At the grid's edge, an arrow towards the edge pulls the far side in.
test("shrinkSpan pulls the trailing side one cell towards the edge", () => {
    const c = cells();
    assert.deepEqual(G.shrinkSpan(c, { anchor: 0, end: 2 }, "right"), { anchor: 1, end: 2 });
    assert.deepEqual(G.shrinkSpan(c, { anchor: 1, end: 2 }, "right"), { anchor: 2, end: 2 });
    assert.deepEqual(G.shrinkSpan(c, { anchor: 0, end: 2 }, "left"), { anchor: 0, end: 1 });
});

test("shrinkSpan moves whichever corner trails, anchor or end", () => {
    const c = cells();
    assert.deepEqual(G.shrinkSpan(c, { anchor: 2, end: 0 }, "right"), { anchor: 2, end: 1 });
    assert.deepEqual(G.shrinkSpan(c, { anchor: 3, end: 2 }, "right"), { anchor: 4, end: 2 });
});

test("shrinkSpan works vertically and keeps the other axis", () => {
    const c = cells();
    assert.deepEqual(G.shrinkSpan(c, { anchor: 0, end: 3 }, "down"), { anchor: 3, end: 3 });
    assert.deepEqual(G.shrinkSpan(c, { anchor: 0, end: 3 }, "up"), { anchor: 0, end: 0 });
    assert.deepEqual(G.shrinkSpan(c, { anchor: 0, end: 5 }, "right"), { anchor: 1, end: 5 });
});

test("shrinkSpan returns null when the span is one cell deep in that direction", () => {
    const c = cells();
    assert.equal(G.shrinkSpan(c, { anchor: 2, end: 2 }, "right"), null);
    assert.equal(G.shrinkSpan(c, { anchor: 0, end: 3 }, "right"), null);
    assert.equal(G.shrinkSpan(c, { anchor: 0, end: 2 }, "down"), null);
});

// ---- one grid per monitor -------------------------------------------

const g9 = { name: "HDMI-A-1", manufacturer: "Samsung Electric Company", model: "Odyssey G95SD", serialNumber: "H1AK500000" };
const laptop = { name: "eDP-1", manufacturer: "BOE", model: "NE180QAM-NZ2", serialNumber: "113" };

test("screenKey names a monitor by maker and model, whatever port it is on", () => {
    assert.equal(G.screenKey(g9), "Samsung Electric Company|Odyssey G95SD");
    assert.equal(G.screenKey({ ...g9, name: "DP-2" }), "Samsung Electric Company|Odyssey G95SD");
});

test("screenKey falls back to the port for a monitor that reports no model", () => {
    assert.equal(G.screenKey({ name: "Virtual-0", manufacturer: "", model: "" }), "Virtual-0");
});

test("findGrid returns the grid saved for the monitor", () => {
    const saved = { "Samsung Electric Company|Odyssey G95SD": { rows: 6, cols: 20, padding: 20 } };
    assert.deepEqual(G.findGrid(saved, {}, { ...g9, name: "DP-2" }), { rows: 6, cols: 20, padding: 20 });
    assert.equal(G.findGrid(saved, {}, laptop), null);
});

test("findGrid falls back to the per-desktop grid that was set last on that port", () => {
    const old = {
        "eDP-1|desk-a": { rows: 8, cols: 12, padding: 25 },
        "HDMI-A-1|desk-b": { rows: 4, cols: 20, padding: 10 },
        "eDP-1|desk-c": { rows: 6, cols: 10, padding: 20 }
    };
    assert.deepEqual(G.findGrid({}, old, laptop), { rows: 6, cols: 10, padding: 20 });
    assert.deepEqual(G.findGrid({}, old, g9), { rows: 4, cols: 20, padding: 10 });
});

test("findGrid prefers the monitor's own grid over an old per-desktop one", () => {
    const saved = { "BOE|NE180QAM-NZ2": { rows: 2, cols: 2, padding: 0 } };
    const old = { "eDP-1|desk-a": { rows: 8, cols: 12, padding: 25 } };
    assert.deepEqual(G.findGrid(saved, old, laptop), { rows: 2, cols: 2, padding: 0 });
});

test("findGrid does not confuse ports whose names end alike", () => {
    const old = { "eDP-1|desk-a": { rows: 8, cols: 12, padding: 25 } };
    assert.equal(G.findGrid({}, old, { name: "DP-1", manufacturer: "", model: "" }), null);
});

test("findGrid ignores an entry that is not a usable grid", () => {
    assert.equal(G.findGrid({ "BOE|NE180QAM-NZ2": { rows: 0, cols: 3 } }, {}, laptop), null);
    assert.equal(G.findGrid({ "BOE|NE180QAM-NZ2": "8x12" }, null, laptop), null);
});

// ---- putting a window that is not on the grid onto it -----------------

test("spanForRect gives back the span a window already fills", () => {
    // cells 1..5 with padding 10: the right two columns, both rows
    assert.deepEqual(G.spanForRect(cells(), r(805, 40, 1585, 1480), 10, root), { anchor: 1, end: 5 });
});

test("spanForRect snaps each edge of a free window to the nearest cell edge", () => {
    assert.deepEqual(G.spanForRect(cells(), r(700, 100, 900, 600), 10, root), { anchor: 1, end: 1 });
    assert.deepEqual(G.spanForRect(cells(), r(100, 100, 1500, 1300), 10, root), { anchor: 0, end: 4 });
});

test("spanForRect never ends before it starts, however small the window", () => {
    assert.deepEqual(G.spanForRect(cells(), r(1000, 900, 50, 50), 10, root), { anchor: 4, end: 4 });
});

test("spanForRect works on uneven layouts and returns null without cells", () => {
    assert.deepEqual(G.spanForRect(uneven, r(650, 100, 1100, 1000), 0, root), { anchor: 1, end: 1 });
    assert.equal(G.spanForRect([], r(0, 0, 10, 10), 0, root), null);
});

test("sitsIn accepts a window that fills its cells, or falls a little short of them", () => {
    const target = r(805, 40, 1585, 1480);
    assert.equal(G.sitsIn(r(805, 40, 1585, 1480), target), true);
    assert.equal(G.sitsIn(r(805, 40, 1580, 1462), target), true);   // a terminal rounding down to whole lines
});

test("sitsIn rejects a window that was moved or is clearly another size", () => {
    const target = r(805, 40, 1585, 1480);
    assert.equal(G.sitsIn(r(830, 40, 1585, 1480), target), false);
    assert.equal(G.sitsIn(r(805, 40, 900, 700), target), false);
});

// ---- carrying a window to the next screen ------------------------------

test("entryRect puts the window at the edge it comes in through, at the same size and height", () => {
    assert.deepEqual(G.entryRect(r(1800, 200, 500, 400), r(2400, 0, 1000, 800), "right"), r(2400, 200, 500, 400));
    assert.deepEqual(G.entryRect(r(100, 200, 500, 400), r(-1000, 0, 1000, 800), "left"), r(-500, 200, 500, 400));
    assert.deepEqual(G.entryRect(r(300, 900, 500, 400), r(0, 1530, 2400, 600), "down"), r(300, 1530, 500, 400));
    assert.deepEqual(G.entryRect(r(300, 900, 500, 400), r(0, -600, 2400, 600), "up"), r(300, -400, 500, 400));
});

test("entryRect keeps the window inside a screen that is smaller or offset", () => {
    assert.deepEqual(G.entryRect(r(1800, 900, 1500, 1000), r(2400, 0, 1000, 800), "right"), r(2400, 0, 1000, 800));
    assert.deepEqual(G.entryRect(r(1800, 900, 500, 400), r(2400, 0, 1000, 800), "right"), r(2400, 400, 500, 400));
});
