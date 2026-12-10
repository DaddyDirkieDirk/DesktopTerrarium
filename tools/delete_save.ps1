# Deletes the game's save so the next launch starts a new game.
# Run from the project folder:  powershell -File tools\delete_save.ps1
# Close the game first: it autosaves every 30 s and saves again when it closes, which would bring the file back.
# Only terrarium_save.json is removed. Backups (*.bak.json) and settings.cfg stay. Add -Backups to remove the backups too.
param([switch]$Backups)

$dir = Join-Path $env:APPDATA "Godot\app_userdata\DesktopTerrarium"
$save = Join-Path $dir "terrarium_save.json"

if (Test-Path $save) {
    Remove-Item $save -Force
    Write-Host "Deleted $save"
} else {
    Write-Host "No save found at $save (nothing to delete)."
}
if ($Backups) {
    Get-ChildItem $dir -Filter "terrarium_save*.bak.json" -ErrorAction SilentlyContinue | ForEach-Object {
        Remove-Item $_.FullName -Force
        Write-Host "Deleted backup $($_.Name)"
    }
}
if (Get-Process | Where-Object { $_.ProcessName -like "Godot*" }) {
    Write-Host "Note: a Godot process is running. If the game is open it will write the save again; close it and run this again."
}
