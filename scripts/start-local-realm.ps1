# Start the full local realm from the compiled bundle. Keep the fixture out of play.
[CmdletBinding()]
param([switch]$CheckOnly)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$server = Join-Path $root 'build/bin/mini-legend-server.exe'
$bundle = Join-Path $root 'build/server-content/maps.json'
$maps = (Get-Content -LiteralPath $bundle -Raw -Encoding UTF8 | ConvertFrom-Json).maps
$ids = @($maps.PSObject.Properties.Name | Where-Object { $_ -ne 'map.phase0_fixture' })
if ($ids -notcontains 'map.embermoon_city' -or !(Test-Path -LiteralPath $server)) {
    throw 'Build the client content and local server first.'
}
if ($CheckOnly) {
    $ids
    return
}
if (!$env:DATABASE_URL) {
    throw 'Set DATABASE_URL for the local PostgreSQL realm before starting.'
}
& $server -addr '127.0.0.1:8080' -content $bundle -map 'map.embermoon_city' -maps ($ids -join ',')
exit $LASTEXITCODE
