ID := kwin-window-grid
KWIN := qdbus-qt6 org.kde.KWin

.PHONY: build test install uninstall upgrade shortcuts

# The panel is a separate KWin effect (only effects get keyboard input). It
# shares the grid code with the script, so its package is assembled here.
build:
	rm -rf build
	mkdir -p build/effect/contents/code
	cp -r effect/metadata.json build/effect/
	cp -r effect/contents/ui build/effect/contents/
	cp package/contents/code/gridlogic.js build/effect/contents/code/
	cp package/contents/ui/Tiles.js build/effect/contents/ui/

test:
	node --test tests/*.test.js

# Installs the script, turns off KWin's own tile editor and lays out Meta+T
# and the Meta+arrow shortcuts as tools/shortcuts.sh describes.
install: build
	kpackagetool6 --type KWin/Script --install package 2>/dev/null \
		|| kpackagetool6 --type KWin/Script --upgrade package
	kpackagetool6 --type KWin/Effect --install build/effect 2>/dev/null \
		|| kpackagetool6 --type KWin/Effect --upgrade build/effect
	tools/shortcuts.sh take
	kwriteconfig6 --file kwinrc --group Plugins --key $(ID)Enabled true
	kwriteconfig6 --file kwinrc --group Plugins --key $(ID)-panelEnabled true
	kwriteconfig6 --file kwinrc --group Plugins --key tileseditorEnabled false
	$(KWIN) /KWin reconfigure
	-$(KWIN) /Effects unloadEffect tileseditor
	sleep 1
	tools/shortcuts.sh claim

# Puts everything back the way install found it.
uninstall:
	kwriteconfig6 --file kwinrc --group Plugins --key $(ID)Enabled --delete
	kwriteconfig6 --file kwinrc --group Plugins --key $(ID)-panelEnabled --delete
	tools/shortcuts.sh restore
	$(KWIN) /KWin reconfigure
	-$(KWIN) /Scripting unloadScript $(ID)
	-$(KWIN) /Effects unloadEffect $(ID)-panel
	@[ "$$(kreadconfig6 --file kwinrc --group Plugins --key tileseditorEnabled)" = false ] \
		|| $(KWIN) /Effects loadEffect tileseditor
	-kpackagetool6 --type KWin/Script --remove $(ID)
	-kpackagetool6 --type KWin/Effect --remove $(ID)-panel

# Lays the shortcuts out again, for an update that changed them. Takes effect at once.
shortcuts:
	tools/shortcuts.sh take
	tools/shortcuts.sh claim

# Copies changed files into place. KWin keeps the script it already loaded in
# memory, so the new version only runs after logging out and back in.
upgrade: build
	kpackagetool6 --type KWin/Script --upgrade package
	kpackagetool6 --type KWin/Effect --upgrade build/effect
	@echo "Log out and back in to run the new version."
