# Installs both mods into an existing UE4SS install for Grounded 2 and enables them:
#   HostTools        - HIVEMIND host menu (F7)
#   HivemindGraphics - HIVEMIND Graphics (F8)
# Each mod's settings.lua (favourites, spots, profiles, tweaks) is kept across updates.
param([string]$GameDir = "D:\Games\Steam\steamapps\common\Grounded2")
$mods = Join-Path $GameDir "Augusta\Binaries\Win64\ue4ss\Mods"
if (-not (Test-Path $mods)) { throw "UE4SS not found at $mods. Install UE4SS v4 first." }

function Install-Mod([string]$Name, [string[]]$SharedScripts) {
    $dest = Join-Path $mods $Name
    $settings = Join-Path $dest "settings.lua"
    $kept = $null
    if (Test-Path $settings) { $kept = Get-Content $settings -Raw }
    if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
    Copy-Item -Recurse (Join-Path $PSScriptRoot $Name) $dest
    # Scripts shared with HIVEMIND live in HostTools/Scripts; each mod needs its own copy.
    foreach ($s in $SharedScripts) {
        Copy-Item (Join-Path $PSScriptRoot "HostTools\Scripts\$s") (Join-Path $dest "Scripts\$s") -Force
    }
    if ($kept) { Set-Content -Path $settings -Value $kept -NoNewline }
    Write-Host "Installed $Name to $dest"
}

Install-Mod "HostTools" @()
Install-Mod "HivemindGraphics" @("util.lua", "store.lua", "ui.lua", "cvar.lua")

$list = Join-Path $mods "mods.txt"
$text = Get-Content $list -Raw
foreach ($name in @("HostTools", "HivemindGraphics")) {
    if ($text -notmatch "(?m)^$name\s*:") {
        $text = $text -replace "(?m)^; Built-in keybinds", "$name : 1`r`n`r`n; Built-in keybinds"
    }
}
Set-Content -Path $list -Value $text -Encoding utf8 -NoNewline
Write-Host "Enabled in mods.txt"
