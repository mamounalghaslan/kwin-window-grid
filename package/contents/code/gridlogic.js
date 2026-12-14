// Pure grid geometry. No KWin access, so it loads in both QML and Node.
// Rect: {x, y, width, height}. Span: {anchor, end} (indices into a cells array).

var MAX_CELLS = 100;
var MAX_PADDING = 100;

function _int(value, fallback) {
    var n = Math.round(Number(value));
    return isFinite(n) ? n : fallback;
}

function _clamp(n, lo, hi) {
    return Math.min(hi, Math.max(lo, n));
}

function gridRects(rootRect, rows, cols) {
    var out = [];
    for (var row = 0; row < rows; row++) {
        var y0 = rootRect.y + Math.round(row * rootRect.height / rows);
        var y1 = rootRect.y + Math.round((row + 1) * rootRect.height / rows);
        for (var col = 0; col < cols; col++) {
            var x0 = rootRect.x + Math.round(col * rootRect.width / cols);
            var x1 = rootRect.x + Math.round((col + 1) * rootRect.width / cols);
            out.push({ x: x0, y: y0, width: x1 - x0, height: y1 - y0 });
        }
    }
    return out;
}

function _distinct(values) {
    var sorted = values.slice().sort(function (a, b) { return a - b; });
    var out = [];
    for (var i = 0; i < sorted.length; i++) {
        if (!out.length || sorted[i] - out[out.length - 1] > 1) {
            out.push(sorted[i]);
        }
    }
    return out;
}

function sortCells(cells) {
    return cells.slice().sort(function (a, b) {
        return Math.abs(a.y - b.y) > 1 ? a.y - b.y : a.x - b.x;
    });
}

function detectGrid(cells, rootRect) {
    if (!cells.length) {
        return null;
    }
    var cols = _distinct(cells.map(function (c) { return c.x; })).length;
    var rows = _distinct(cells.map(function (c) { return c.y; })).length;
    if (rows * cols !== cells.length) {
        return null;
    }
    var want = gridRects(rootRect, rows, cols);
    var have = sortCells(cells);
    for (var i = 0; i < want.length; i++) {
        if (Math.abs(want[i].x - have[i].x) > 1 || Math.abs(want[i].y - have[i].y) > 1
                || Math.abs(want[i].width - have[i].width) > 1
                || Math.abs(want[i].height - have[i].height) > 1) {
            return null;
        }
    }
    return { rows: rows, cols: cols };
}

function clampGrid(rows, cols, padding, rootRect, minCell) {
    var maxRows = Math.max(1, Math.floor(rootRect.height / minCell));
    var maxCols = Math.max(1, Math.floor(rootRect.width / minCell));
    return {
        rows: _clamp(_int(rows, 1), 1, Math.min(MAX_CELLS, maxRows)),
        cols: _clamp(_int(cols, 1), 1, Math.min(MAX_CELLS, maxCols)),
        padding: _clamp(_int(padding, 0), 0, MAX_PADDING)
    };
}

function cellAt(cells, point) {
    for (var i = 0; i < cells.length; i++) {
        var c = cells[i];
        if (point.x >= c.x && point.x < c.x + c.width && point.y >= c.y && point.y < c.y + c.height) {
            return i;
        }
    }
    return -1;
}

function nearestCell(cells, point) {
    var best = -1;
    var bestDist = Infinity;
    for (var i = 0; i < cells.length; i++) {
        var dx = cells[i].x + cells[i].width / 2 - point.x;
        var dy = cells[i].y + cells[i].height / 2 - point.y;
        var dist = dx * dx + dy * dy;
        if (dist < bestDist) {
            bestDist = dist;
            best = i;
        }
    }
    return best;
}

// Nearest cell in the given direction that overlaps `index` on the other axis.
function neighbor(cells, index, dir) {
    var from = cells[index];
    if (!from) {
        return -1;
    }
    var horizontal = dir === "left" || dir === "right";
    var forward = dir === "right" || dir === "down";
    var pos = horizontal ? "x" : "y", len = horizontal ? "width" : "height";
    var crossPos = horizontal ? "y" : "x", crossLen = horizontal ? "height" : "width";
    var best = -1;
    var bestGap = Infinity;
    var bestOffset = Infinity;
    for (var i = 0; i < cells.length; i++) {
        var c = cells[i];
        if (i === index) {
            continue;
        }
        var gap = forward ? c[pos] - (from[pos] + from[len]) : from[pos] - (c[pos] + c[len]);
        if (gap < -1) {
            continue;
        }
        var overlap = Math.min(from[crossPos] + from[crossLen], c[crossPos] + c[crossLen])
            - Math.max(from[crossPos], c[crossPos]);
        if (overlap <= 1) {
            continue;
        }
        var offset = Math.abs((c[crossPos] + c[crossLen] / 2) - (from[crossPos] + from[crossLen] / 2));
        if (gap < bestGap - 1 || (Math.abs(gap - bestGap) <= 1 && offset < bestOffset)) {
            best = i;
            bestGap = gap;
            bestOffset = offset;
        }
    }
    return best;
}

function spanRect(cells, span, padding, rootRect) {
    var a = cells[span.anchor], e = cells[span.end];
    var left = Math.min(a.x, e.x), top = Math.min(a.y, e.y);
    var right = Math.max(a.x + a.width, e.x + e.width);
    var bottom = Math.max(a.y + a.height, e.y + e.height);
    function inset(edge, rootEdge) {
        return Math.abs(edge - rootEdge) <= 1 ? padding : padding / 2;
    }
    var x0 = Math.round(left + inset(left, rootRect.x));
    var y0 = Math.round(top + inset(top, rootRect.y));
    var x1 = Math.round(right - inset(right, rootRect.x + rootRect.width));
    var y1 = Math.round(bottom - inset(bottom, rootRect.y + rootRect.height));
    return { x: x0, y: y0, width: Math.max(1, x1 - x0), height: Math.max(1, y1 - y0) };
}

function moveSpan(cells, span, dir) {
    var anchor = neighbor(cells, span.anchor, dir);
    var end = neighbor(cells, span.end, dir);
    return anchor < 0 || end < 0 ? null : { anchor: anchor, end: end };
}

function extendSpan(cells, span, dir) {
    var end = neighbor(cells, span.end, dir);
    return { anchor: span.anchor, end: end < 0 ? span.end : end };
}

// Pulls the side of the span that trails in `dir` one cell towards `dir`, so
// the span gets one cell shallower and keeps its leading side. Returns null
// when the span is already one cell deep in that direction.
function shrinkSpan(cells, span, dir) {
    var a = cells[span.anchor], e = cells[span.end];
    if (!a || !e) {
        return null;
    }
    var pos = dir === "left" || dir === "right" ? "x" : "y";
    var forward = dir === "right" || dir === "down";
    if (Math.abs(a[pos] - e[pos]) <= 1) {
        return null;
    }
    var anchorTrails = forward ? a[pos] < e[pos] : a[pos] > e[pos];
    var next = neighbor(cells, anchorTrails ? span.anchor : span.end, dir);
    if (next < 0) {
        return null;
    }
    return anchorTrails ? { anchor: next, end: span.end } : { anchor: span.anchor, end: next };
}

// Grows a span until a window with the given minimum size fits in it. It grows
// first in the direction the span already points (right and down by default)
// and the other way once the grid runs out; it never shrinks.
function fitSpan(cells, span, minSize, padding, rootRect) {
    var out = { anchor: span.anchor, end: span.end };
    if (!minSize || !cells[out.anchor] || !cells[out.end]) {
        return out;
    }
    // Moves the corner lying furthest in `dir` one cell further.
    function grow(dir) {
        var horizontal = dir === "left" || dir === "right";
        var forward = dir === "right" || dir === "down";
        var a = cells[out.anchor], e = cells[out.end];
        var aEdge = horizontal ? a.x + (forward ? a.width : 0) : a.y + (forward ? a.height : 0);
        var eEdge = horizontal ? e.x + (forward ? e.width : 0) : e.y + (forward ? e.height : 0);
        var anchorLeads = forward ? aEdge > eEdge : aEdge < eEdge;
        var next = neighbor(cells, anchorLeads ? out.anchor : out.end, dir);
        if (next < 0) {
            return false;
        }
        if (anchorLeads) {
            out.anchor = next;
        } else {
            out.end = next;
        }
        return true;
    }
    function fitAxis(size, need, towardsStart, towardsEnd) {
        var a = cells[out.anchor], e = cells[out.end];
        var pointsBack = towardsStart === "left" ? e.x < a.x : e.y < a.y;
        var first = pointsBack ? towardsStart : towardsEnd;
        var second = pointsBack ? towardsEnd : towardsStart;
        for (var guard = cells.length; guard > 0 && spanRect(cells, out, padding, rootRect)[size] < need; guard--) {
            if (!grow(first) && !grow(second)) {
                break;
            }
        }
    }
    fitAxis("width", Number(minSize.width) || 0, "left", "right");
    fitAxis("height", Number(minSize.height) || 0, "up", "down");
    return out;
}

// ---- one grid per monitor ----

// Names a monitor by what it is, not by the port it is plugged into, so its
// grid follows it across ports and graphics modes. Monitors that report no
// model (virtual outputs) fall back to the port name.
function screenKey(output) {
    var model = String(output.model || "").trim();
    if (!model) {
        return String(output.name);
    }
    return String(output.manufacturer || "").trim() + "|" + model;
}

function _grid(entry) {
    if (!entry || typeof entry !== "object") {
        return null;
    }
    var rows = _int(entry.rows, 0), cols = _int(entry.cols, 0);
    if (rows < 1 || cols < 1) {
        return null;
    }
    return { rows: rows, cols: cols, padding: Math.max(0, _int(entry.padding, 0)) };
}

// The grid to use on a monitor: the one saved for it, else the per-desktop
// grid ("port|desktop", the old format) that was set last on its port.
function findGrid(saved, legacy, output) {
    var own = _grid(saved && saved[screenKey(output)]);
    if (own) {
        return own;
    }
    var found = null;
    var prefix = output.name + "|";
    for (var key in (legacy || {})) {
        if (key.indexOf(prefix) === 0) {
            found = _grid(legacy[key]) || found;
        }
    }
    return found;
}

// ---- windows that are not on the grid yet ----

// The span whose rectangle is closest to `rect`: its first cell is the one
// whose top-left corner is nearest the rect's, its last cell the one whose
// bottom-right corner is nearest, never above or left of the first.
function spanForRect(cells, rect, padding, rootRect) {
    function corner(i) {
        return spanRect(cells, { anchor: i, end: i }, padding, rootRect);
    }
    var anchor = -1, end = -1, best = Infinity, i, c, dist;
    for (i = 0; i < cells.length; i++) {
        c = corner(i);
        dist = Math.abs(c.x - rect.x) + Math.abs(c.y - rect.y);
        if (dist < best) {
            best = dist;
            anchor = i;
        }
    }
    if (anchor < 0) {
        return null;
    }
    best = Infinity;
    for (i = 0; i < cells.length; i++) {
        if (cells[i].x < cells[anchor].x - 1 || cells[i].y < cells[anchor].y - 1) {
            continue;
        }
        c = corner(i);
        dist = Math.abs(c.x + c.width - rect.x - rect.width) + Math.abs(c.y + c.height - rect.y - rect.height);
        if (dist < best) {
            best = dist;
            end = i;
        }
    }
    return { anchor: anchor, end: end };
}

// True when a window at `rect` is where the grid would put it for `target`:
// same corner, and the same size or a little short of it (windows that size
// in steps, like terminals, stop short of the cells they were given).
function sitsIn(rect, target) {
    var SLACK = 2, SHORT = 40;
    function fits(have, want) {
        return want - have >= -SLACK && want - have <= SHORT;
    }
    return Math.abs(rect.x - target.x) <= SLACK && Math.abs(rect.y - target.y) <= SLACK
        && fits(rect.width, target.width) && fits(rect.height, target.height);
}

// Where a window lands when it is carried in `dir` onto the screen at
// `screenRect`: against the edge it comes in through, same size, same place
// along that edge, pulled inside the screen where it would stick out.
function entryRect(rect, screenRect, dir) {
    var width = Math.min(rect.width, screenRect.width);
    var height = Math.min(rect.height, screenRect.height);
    var x = _clamp(rect.x, screenRect.x, screenRect.x + screenRect.width - width);
    var y = _clamp(rect.y, screenRect.y, screenRect.y + screenRect.height - height);
    if (dir === "right") {
        x = screenRect.x;
    } else if (dir === "left") {
        x = screenRect.x + screenRect.width - width;
    } else if (dir === "down") {
        y = screenRect.y;
    } else if (dir === "up") {
        y = screenRect.y + screenRect.height - height;
    }
    return { x: x, y: y, width: width, height: height };
}

if (typeof module !== "undefined") {
    module.exports = {
        gridRects: gridRects, sortCells: sortCells, detectGrid: detectGrid, clampGrid: clampGrid,
        cellAt: cellAt, nearestCell: nearestCell, neighbor: neighbor, spanRect: spanRect,
        moveSpan: moveSpan, extendSpan: extendSpan, shrinkSpan: shrinkSpan, fitSpan: fitSpan,
        screenKey: screenKey, findGrid: findGrid, spanForRect: spanForRect, sitsIn: sitsIn,
        entryRect: entryRect
    };
}
