$ErrorActionPreference = 'Stop'
$questSource = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\ForeverPartyQuest'))
$questDestination = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ForeverPartyQuest'
$questWorkspace = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$manifest = Get-Content -LiteralPath (Join-Path $questSource 'ForeverPartyQuest.toc')
$version = ($manifest | Where-Object { $_ -like '## Version:*' }).Substring(12).Trim()
$archive = Join-Path $questWorkspace ('outputs\ForeverPartyQuest-' + $version + '.zip')
if (-not (Test-Path -LiteralPath $archive)) { throw 'Build the verified archive before installing.' }
if (-not (Test-Path -LiteralPath (Split-Path $questDestination -Parent))) { throw 'WoW Forever AddOns folder not found.' }
if (Test-Path -LiteralPath $questDestination) {
    if ((Get-Item -LiteralPath $questDestination).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Refusing a redirected addon folder.' }
    $backup = Join-Path $questWorkspace ('outputs\ForeverPartyQuest-backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.zip')
    Compress-Archive -LiteralPath $questDestination -DestinationPath $backup
    Write-Output ('Backup: ' + $backup)
} else {
    New-Item -ItemType Directory -Path $questDestination | Out-Null
}
$files = @('ForeverPartyQuest.toc', 'README.md') + @($manifest | Where-Object { $_ -like '*.lua' })
foreach ($name in $files) {
    if ($name -notmatch '^[A-Za-z]+\.(lua|toc|md)$') { throw ('Unexpected addon filename: ' + $name) }
    $targetFile = Join-Path $questDestination $name
    if ((Test-Path -LiteralPath $targetFile) -and ((Get-Item -LiteralPath $targetFile).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw ('Refusing redirected file: ' + $name)
    }
    Copy-Item -LiteralPath (Join-Path $questSource $name) -Destination $targetFile -Force
    if ((Get-FileHash -LiteralPath (Join-Path $questSource $name)).Hash -ne (Get-FileHash -LiteralPath $targetFile).Hash) {
        throw ('Installed hash mismatch: ' + $name)
    }
}
Write-Output ('Installed and verified Forever Party Quest ' + $version + ': ' + $files.Count + ' files. Fully restart WoW, then /fpq.')
