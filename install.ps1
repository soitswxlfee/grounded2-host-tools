# Copies HostTools into an existing UE4SS install for Grounded 2 and enables it.
param([string]$GameDir = "D:\Games\Steam\steamapps\common\Grounded2")
$mods = Join-Path $GameDir "Augusta\Binaries\Win64\ue4ss\Mods"
if (-not (Test-Path $mods)) { throw "UE4SS not found at $mods. Install UE4SS v4 first." }
$dest = Join-Path $mods "HostTools"
# Keep the player's saved settings (favourites, spots, profiles, tweaks) across updates.
$settings = Join-Path $dest "settings.lua"
$kept = $null
if (Test-Path $settings) { $kept = Get-Content $settings -Raw }
if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
Copy-Item -Recurse (Join-Path $PSScriptRoot "HostTools") $dest
if ($kept) { Set-Content -Path $settings -Value $kept -NoNewline }
$list = Join-Path $mods "mods.txt"
$text = Get-Content $list -Raw
if ($text -notmatch "(?m)^HostTools\s*:") {
    $text = $text -replace "(?m)^; Built-in keybinds", "HostTools : 1`r`n`r`n; Built-in keybinds"
    Set-Content -Path $list -Value $text -Encoding utf8 -NoNewline
}
Write-Host "Installed HostTools to $dest"
