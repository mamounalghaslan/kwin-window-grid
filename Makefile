ID := kwin-window-grid
KWIN := qdbus-qt6 org.kde.KWin

.PHONY: test install uninstall upgrade

test:
	node --test tests/*.test.js

# Installs the script, turns off KWin's own tile editor and moves Meta+T,
# Meta+arrows and Meta+Shift+arrows over to the grid.
install:
	kpackagetool6 --type KWin/Script --install package 2>/dev/null \
		|| kpackagetool6 --type KWin/Script --upgrade package
	tools/shortcuts.sh take
	kwriteconfig6 --file kwinrc --group Plugins --key $(ID)Enabled true
	kwriteconfig6 --file kwinrc --group Plugins --key tileseditorEnabled false
	$(KWIN) /KWin reconfigure
	-$(KWIN) /Effects unloadEffect tileseditor
	sleep 1
	tools/shortcuts.sh claim

# Puts everything back the way install found it.
uninstall:
	kwriteconfig6 --file kwinrc --group Plugins --key $(ID)Enabled --delete
	tools/shortcuts.sh restore
	$(KWIN) /KWin reconfigure
	-$(KWIN) /Scripting unloadScript $(ID)
	@[ "$$(kreadconfig6 --file kwinrc --group Plugins --key tileseditorEnabled)" = false ] \
		|| $(KWIN) /Effects loadEffect tileseditor
	-kpackagetool6 --type KWin/Script --remove $(ID)

# Copies changed files into place. KWin keeps the script it already loaded in
# memory, so the new version only runs after logging out and back in.
upgrade:
	kpackagetool6 --type KWin/Script --upgrade package
	@echo "Log out and back in to run the new version."
