$ErrorActionPreference = 'Stop'
$addonSource = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\ForeverProfit'))
$addonDestination = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ForeverProfit'
$workspace = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$manifest = Get-Content -LiteralPath (Join-Path $addonSource 'ForeverProfit.toc')
$versionLine = $manifest | Where-Object { $_ -like '## Version:*' }
$version = $versionLine.Substring(12).Trim()
$archive = Join-Path $workspace ('outputs\ForeverProfit-' + $version + '.zip')
if (-not (Test-Path -LiteralPath $archive)) { throw 'Build the verified archive before installing.' }
if (-not (Test-Path -LiteralPath (Split-Path $addonDestination -Parent))) { throw 'WoW Forever AddOns folder not found.' }
if (Test-Path -LiteralPath $addonDestination) {
    $existing = Get-Item -LiteralPath $addonDestination
    if ($existing.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Refusing to update a redirected addon folder.' }
    $backup = Join-Path $workspace ('outputs\ForeverProfit-backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.zip')
    Compress-Archive -LiteralPath $addonDestination -DestinationPath $backup
    Write-Output ('Backup: ' + $backup)
} else {
    New-Item -ItemType Directory -Path $addonDestination | Out-Null
}
$files = @('ForeverProfit.toc') + @($manifest | Where-Object { $_ -like '*.lua' -or $_ -like '*.xml' })
foreach ($name in $files) {
    if ($name -notmatch '^[A-Za-z]+\.(lua|xml|toc)$') { throw ('Unexpected manifest filename: ' + $name) }
    $targetFile = Join-Path $addonDestination $name
    if ((Test-Path -LiteralPath $targetFile) -and ((Get-Item -LiteralPath $targetFile).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw ('Refusing to overwrite a redirected file: ' + $name)
    }
    Copy-Item -LiteralPath (Join-Path $addonSource $name) -Destination $targetFile -Force
    if ((Get-FileHash -LiteralPath (Join-Path $addonSource $name)).Hash -ne (Get-FileHash -LiteralPath $targetFile).Hash) {
        throw ('Installed hash mismatch: ' + $name)
    }
}
Write-Output ('Installed and verified Forever Profit ' + $version + ': ' + $files.Count + ' files. Restart WoW to load the new manifest.')
