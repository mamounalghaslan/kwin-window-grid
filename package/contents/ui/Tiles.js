// Reads and rewrites KWin's native tile tree. Needs QML (uses Qt.rect / Qt.size).
//
// How KWin's tiles behave (KWin 6.x, src/tiles/customtile.cpp):
// - split(dir) on a tile whose parent already lays out in `dir` halves the tile and
//   adds a sibling after it; otherwise the tile becomes a layout with two children.
//   The root always gets children.
// - Assigning relativeGeometry moves the shared edge of the neighbouring tile too,
//   and is refused if that would push a tile below minimumSize.
// - minimumSize defaults to 15 % of the screen and is copied from the parent when a
//   tile is created, so it has to be lowered on the root before building.
// So a line of n equal tiles is built left to right: split the last tile, then move
// its leading edge to k/n. Every tile stays at least 1/n wide the whole time.
.import "../code/gridlogic.js" as Logic

var HORIZONTAL = 1;
var VERTICAL = 2;
var MIN_RELATIVE_SIZE = 0.001;

function plainRect(r) {
    return { x: r.x, y: r.y, width: r.width, height: r.height };
}

function rootRect(rootTile) {
    return plainRect(rootTile.absoluteGeometry);
}

function leafCells(rootTile) {
    var out = [];
    function walk(tile) {
        if (tile.tiles.length === 0) {
            out.push(plainRect(tile.absoluteGeometry));
            return;
        }
        for (var i = 0; i < tile.tiles.length; i++) {
            walk(tile.tiles[i]);
        }
    }
    walk(rootTile);
    return Logic.sortCells(out);
}

function clear(rootTile) {
    var guard = 100000;
    while (rootTile.tiles.length > 0 && guard-- > 0) {
        rootTile.tiles[0].remove();
    }
}

// Turns `parent` (no children yet) into a line of n equal tiles along `dir`.
function fillLine(parent, n, dir, isRoot) {
    if (n <= 1) {
        if (isRoot) {
            // The root needs one child, or there is no tile for KWin to offer.
            parent.split(HORIZONTAL);
            parent.tiles[1].remove();
        }
        return;
    }
    var area = parent.relativeGeometry;
    parent.split(dir);
    for (var k = 1; k < n; k++) {
        var last = parent.tiles[k];
        var g = last.relativeGeometry;
        if (dir === HORIZONTAL) {
            var left = area.x + area.width * k / n;
            last.relativeGeometry = Qt.rect(left, g.y, g.x + g.width - left, g.height);
        } else {
            var top = area.y + area.height * k / n;
            last.relativeGeometry = Qt.rect(g.x, top, g.width, g.y + g.height - top);
        }
        if (k < n - 1) {
            last.split(dir);
        }
    }
}

function applyGrid(rootTile, rows, cols, padding) {
    clear(rootTile);
    rootTile.minimumSize = Qt.size(MIN_RELATIVE_SIZE, MIN_RELATIVE_SIZE);
    if (rows <= 1) {
        fillLine(rootTile, cols, HORIZONTAL, true);
    } else {
        fillLine(rootTile, rows, VERTICAL, true);
        for (var r = 0; r < rows; r++) {
            fillLine(rootTile.tiles[r], cols, HORIZONTAL, false);
        }
    }
    rootTile.padding = padding;
}
