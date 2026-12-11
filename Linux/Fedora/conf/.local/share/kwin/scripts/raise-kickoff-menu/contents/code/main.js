// Centre le popup du menu des applications (Kickoff) au milieu de l'écran
// (horizontalement et verticalement) sans modifier le panneau inférieur.

function isBottomLauncherPopup(window) {
    if (!window || !window.appletPopup) {
        return false;
    }
    if (window.resourceClass !== "org.kde.plasmashell") {
        return false;
    }

    var area = workspace.clientArea(KWin.MaximizeArea, window);
    var g = window.frameGeometry;

    // Le menu Kickoff est ancré sur le panneau inférieur : son bord bas est proche du bas
    // de la zone utile et ses dimensions correspondent au lanceur d'applications.
    var bottomEdge = g.y + g.height;
    var areaBottom = area.y + area.height;
    var nearBottom = bottomEdge >= areaBottom - 100 && g.y > area.y + 100;
    var largeEnough = g.width >= 400 && g.height >= 300;

    return nearBottom && largeEnough;
}

function centerOnScreen(window) {
    if (!window || !window.output) {
        return;
    }

    var area = workspace.clientArea(KWin.MaximizeArea, window);
    var g = window.frameGeometry;
    var targetX = Math.max(area.x, Math.round(area.x + (area.width - g.width) / 2));
    var targetY = Math.max(area.y, Math.round(area.y + (area.height - g.height) / 2));

    if (Math.abs(g.x - targetX) <= 1 && Math.abs(g.y - targetY) <= 1) {
        return;
    }

    window.frameGeometry = {
        x: targetX,
        y: targetY,
        width: g.width,
        height: g.height
    };
}

function handleWindow(window) {
    if (!isBottomLauncherPopup(window)) {
        return;
    }

    var adjusting = false;
    function applyPosition() {
        if (adjusting) {
            return;
        }
        adjusting = true;
        try {
            centerOnScreen(window);
        } finally {
            adjusting = false;
        }
    }

    applyPosition();
    window.frameGeometryChanged.connect(applyPosition);
}

workspace.windowAdded.connect(handleWindow);
