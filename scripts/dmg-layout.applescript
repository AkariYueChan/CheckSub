on run argv
    set appFile to POSIX file ((item 1 of argv) & "/CheckSub.app") as alias
    set mode to item 2 of argv
    tell application "Finder"
        with timeout of 20 seconds
            set installer to disk of appFile
            open installer
            delay 0.7
            set win to container window of installer
            if mode is "write" then
                set current view of win to icon view
                set toolbar visible of win to false
                set statusbar visible of win to false
                set pathbar visible of win to false
                set bounds of win to {180, 180, 720, 440}
                set opts to icon view options of win
                set arrangement of opts to not arranged
                set icon size of opts to 96
                set text size of opts to 14
                set label position of opts to bottom
                set position of item "CheckSub.app" of installer to {132, 101}
                set position of item "Applications" of installer to {403, 101}
                update installer without registering applications
                delay 1
            end if
            set appPosition to position of item "CheckSub.app" of installer
            set destinationPosition to position of item "Applications" of installer
            set wBounds to bounds of win
            if current view of win is not icon view then error "Finder did not open in icon view"
            if (item 1 of destinationPosition) - (item 1 of appPosition) < 170 then error "Application and destination are not arranged left to right"
            if (item 2 of appPosition) is not (item 2 of destinationPosition) then error "Icons are not on the same row"
            set report to (item 1 of appPosition as string) & "," & (item 2 of appPosition as string) & " -> " & (item 1 of destinationPosition as string) & "," & (item 2 of destinationPosition as string)
            close win
            return report
        end timeout
    end tell
end run
