param(
    [Parameter(Mandatory)] [string] $GameDirectory,
    [Parameter(Mandatory)] [string] $OutputDirectory,
    [string] $IdentityName = $env:STORE_IDENTITY_NAME,
    [string] $Publisher = $env:STORE_PUBLISHER,
    [string] $PublisherDisplayName = $env:STORE_PUBLISHER_DISPLAY_NAME,
    [version] $Version = '1.0.0.0'
)

$ErrorActionPreference = 'Stop'
if ($Version.Major -lt 1 -or $Version.Revision -ne 0 -or
    $Version.Major -gt 65535 -or $Version.Minor -gt 65535 -or $Version.Build -gt 65535) {
    throw 'Store package version must be four numeric parts, begin above zero and end in .0.'
}
$specified = @($IdentityName, $Publisher, $PublisherDisplayName |
    Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
if ($specified.Count -ne 0 -and $specified.Count -ne 3) {
    throw 'Set all three Store identity fields, or leave them empty for a packaging preview.'
}

[xml] $manifest = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'AppxManifest.xml') -Raw -Encoding UTF8
$identity = $manifest.Package.Identity
$identity.SetAttribute('Version', $Version.ToString())
$label = 'Preview'
if ($specified.Count -eq 3) {
    $identity.SetAttribute('Name', $IdentityName)
    $identity.SetAttribute('Publisher', $Publisher)
    $manifest.Package.Properties.PublisherDisplayName = $PublisherDisplayName
    $label = 'Store'
}

$sdk = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10/bin'
$makeAppx = Get-ChildItem -Path (Join-Path $sdk '*/x64/makeappx.exe') -File |
    Where-Object { $_.Directory.Parent.Name -match '^\d+\.\d+\.\d+\.\d+$' } |
    Sort-Object { [version] $_.Directory.Parent.Name } -Descending |
    Select-Object -First 1
if (!$makeAppx) { throw 'MakeAppx.exe was not found in the Windows SDK.' }

$payloadFiles = @('Formula Hotlap.exe', 'Formula Hotlap.dll', 'core/GameCore.exe')
foreach ($file in $payloadFiles) {
    if (!(Test-Path -LiteralPath (Join-Path $GameDirectory $file) -PathType Leaf)) {
        throw "Missing game file: $file"
    }
}
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$destination = Join-Path $OutputDirectory "Formula-Hotlapt-Windows-x64-$label-$Version.msix"
$stage = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "hotlapt-msix-$([guid]::NewGuid())")
try {
    $payload = New-Item -ItemType Directory -Path (Join-Path $stage.FullName 'payload')
    Get-ChildItem -LiteralPath $GameDirectory | Copy-Item -Destination $payload.FullName -Recurse
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Assets') -Destination $payload.FullName -Recurse
    $manifest.Save((Join-Path $payload.FullName 'AppxManifest.xml'))

    & $makeAppx.FullName pack /d $payload.FullName /p $destination /o
    if ($LASTEXITCODE -ne 0) { throw "MakeAppx pack failed: $LASTEXITCODE" }

    $unpacked = Join-Path $stage.FullName 'unpacked'
    & $makeAppx.FullName unpack /p $destination /d $unpacked /o
    if ($LASTEXITCODE -ne 0) { throw "MakeAppx unpack failed: $LASTEXITCODE" }
    $checks = $payloadFiles + @('AppxManifest.xml', 'Assets/StoreLogo.png',
        'Assets/Square150x150Logo.png', 'Assets/Square44x44Logo.png')
    foreach ($file in $checks) {
        $before = (Get-FileHash -LiteralPath (Join-Path $payload.FullName $file)).Hash
        $after = (Get-FileHash -LiteralPath (Join-Path $unpacked $file)).Hash
        if ($before -ne $after) { throw "Package verification failed: $file" }
    }
    Write-Host "Verified $label package: $destination"
}
finally {
    Remove-Item -LiteralPath $stage.FullName -Recurse -Force
}
