[CmdletBinding()]
param
(
    [Parameter(Mandatory = $true)]
    [string]$ShareRoot,

    [Parameter(Mandatory = $false)]
    [int]$Port = 8787
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function Read-JsonFile
{
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf))
    {
        throw "JSON file not found: $Path"
    }

    Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
}

function Write-JsonFile
{
    param(
        [Parameter(Mandatory = $true)]$InputObject,
        [Parameter(Mandatory = $true)][string]$Path
    )

    $backupPath = "$Path.$((Get-Date).ToString('yyyyMMddHHmmss')).bak"
    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent -PathType Container))
    {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }

    if (Test-Path -LiteralPath $Path -PathType Leaf)
    {
        Copy-Item -LiteralPath $Path -Destination $backupPath -Force
    }

    $InputObject | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $Path -Encoding UTF8
}

function Get-PropertyValue
{
    param(
        [Parameter(Mandatory = $true)]$Object,
        [Parameter(Mandatory = $true)][string]$Name,
        $Default = $null
    )

    if ($null -ne $Object -and $Object.PSObject.Properties.Name -contains $Name)
    {
        return $Object.$Name
    }

    return $Default
}

function ConvertTo-Hashtable
{
    param($Object)

    if ($null -eq $Object)
    {
        return $null
    }

    if ($Object -is [System.Collections.IEnumerable] -and $Object -isnot [string] -and $Object -isnot [pscustomobject])
    {
        return @($Object | ForEach-Object { ConvertTo-Hashtable -Object $_ })
    }

    if ($Object -is [pscustomobject])
    {
        $hash = [ordered]@{}
        foreach ($property in $Object.PSObject.Properties)
        {
            $hash[$property.Name] = ConvertTo-Hashtable -Object $property.Value
        }
        return $hash
    }

    return $Object
}

function Send-Json
{
    param(
        [Parameter(Mandatory = $true)]$Response,
        [Parameter(Mandatory = $true)]$Body,
        [Parameter(Mandatory = $false)][int]$StatusCode = 200
    )

    $json = $Body | ConvertTo-Json -Depth 30
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    $Response.StatusCode = $StatusCode
    $Response.ContentType = 'application/json; charset=utf-8'
    $Response.OutputStream.Write($bytes, 0, $bytes.Length)
    $Response.Close()
}

function Read-RequestJson
{
    param([Parameter(Mandatory = $true)]$Request)

    $reader = New-Object System.IO.StreamReader($Request.InputStream, $Request.ContentEncoding)
    $text = $reader.ReadToEnd()
    if ([string]::IsNullOrWhiteSpace($text))
    {
        return [pscustomobject]@{}
    }

    $text | ConvertFrom-Json
}

function Get-CatalogPath
{
    Join-Path -Path $ShareRoot -ChildPath 'Framework\Config\catalog.json'
}

function Get-ClientConfigPath
{
    param([Parameter(Mandatory = $true)][string]$ClientId)

    Join-Path -Path $ShareRoot -ChildPath (Join-Path -Path 'Framework\Clients' -ChildPath "$ClientId.json")
}

function Get-CatalogPackage
{
    param(
        [Parameter(Mandatory = $true)]$Catalog,
        [Parameter(Mandatory = $true)][string]$PackageId
    )

    @($Catalog.packages) | Where-Object { [string]$_.id -eq $PackageId } | Select-Object -First 1
}

function Add-StringValue
{
    param(
        [Parameter(Mandatory = $true)]$Object,
        [Parameter(Mandatory = $true)][string]$PropertyName,
        [Parameter(Mandatory = $true)][string]$Value
    )

    $values = @()
    if ($Object.PSObject.Properties.Name -contains $PropertyName)
    {
        $values = @($Object.$PropertyName)
    }
    else
    {
        $Object | Add-Member -MemberType NoteProperty -Name $PropertyName -Value @()
    }

    if ($values -notcontains $Value)
    {
        $Object.$PropertyName = @($values + $Value)
    }
}

function Remove-StringValue
{
    param(
        [Parameter(Mandatory = $true)]$Object,
        [Parameter(Mandatory = $true)][string]$PropertyName,
        [Parameter(Mandatory = $true)][string]$Value
    )

    if ($Object.PSObject.Properties.Name -contains $PropertyName)
    {
        $Object.$PropertyName = @($Object.$PropertyName | Where-Object { [string]$_ -ne $Value })
    }
}

function Get-StateSummary
{
    $statePath = Join-Path -Path $ShareRoot -ChildPath 'Framework\State'
    $files = @(Get-ChildItem -LiteralPath $statePath -Filter '*.json' -File -ErrorAction SilentlyContinue)
    foreach ($file in $files)
    {
        $state = Read-JsonFile -Path $file.FullName
        $failed = @($state.packages | Where-Object { $_.status -match '^failed' }).Count
        $deferred = @($state.packages | Where-Object { $_.status -match '^deferred' }).Count
        $ok = @($state.packages | Where-Object { $_.status -match '^installed' -or $_.status -eq 'detected' }).Count
        [ordered]@{
            clientId = $state.clientId
            ring = $state.ring
            lastRun = $state.lastRun
            ok = $ok
            deferred = $deferred
            failed = $failed
            pendingReboot = Get-PropertyValue -Object $state -Name 'pendingReboot' -Default $false
            inventory = Get-PropertyValue -Object $state -Name 'inventory' -Default ([pscustomobject]@{})
            packages = @($state.packages)
        }
    }
}

function Invoke-Validation
{
    $tool = Join-Path -Path $ShareRoot -ChildPath 'Framework\Tools\Validate-Catalog.ps1'
    $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $tool -ShareRoot $ShareRoot 2>&1
    [ordered]@{
        success = ($LASTEXITCODE -eq 0)
        exitCode = $LASTEXITCODE
        output = @($output | ForEach-Object { [string]$_ })
    }
}

function Handle-Request
{
    param(
        [Parameter(Mandatory = $true)]$Context
    )

    $request = $Context.Request
    $response = $Context.Response
    $path = $request.Url.AbsolutePath
    $method = $request.HttpMethod.ToUpperInvariant()

    try
    {
        if ($method -eq 'GET' -and $path -eq '/api/summary')
        {
            $catalog = Read-JsonFile -Path (Get-CatalogPath)
            Send-Json -Response $response -Body ([ordered]@{
                shareRoot = $ShareRoot
                catalog = $catalog
                states = @(Get-StateSummary)
            })
            return
        }

        if ($method -eq 'POST' -and $path -eq '/api/catalog/ring')
        {
            $body = Read-RequestJson -Request $request
            $catalog = Read-JsonFile -Path (Get-CatalogPath)
            $package = Get-CatalogPackage -Catalog $catalog -PackageId ([string]$body.packageId)
            if ($null -eq $package) { throw "Package not found: $($body.packageId)" }
            if ($package.PSObject.Properties.Name -notcontains 'rings') { $package | Add-Member -MemberType NoteProperty -Name 'rings' -Value ([pscustomobject]@{}) }
            $ringName = [string]$body.ring
            if ($package.rings.PSObject.Properties.Name -contains $ringName)
            {
                $package.rings.$ringName = [string]$body.version
            }
            else
            {
                $package.rings | Add-Member -MemberType NoteProperty -Name $ringName -Value ([string]$body.version)
            }
            Write-JsonFile -InputObject $catalog -Path (Get-CatalogPath)
            Send-Json -Response $response -Body ([ordered]@{ success = $true })
            return
        }

        if ($method -eq 'POST' -and $path -eq '/api/catalog/block-version')
        {
            $body = Read-RequestJson -Request $request
            $catalog = Read-JsonFile -Path (Get-CatalogPath)
            $package = Get-CatalogPackage -Catalog $catalog -PackageId ([string]$body.packageId)
            if ($null -eq $package) { throw "Package not found: $($body.packageId)" }
            Add-StringValue -Object $package -PropertyName 'blockedVersions' -Value ([string]$body.version)
            if (-not [string]::IsNullOrWhiteSpace([string]$body.rollbackVersion))
            {
                if ($package.PSObject.Properties.Name -contains 'rollbackVersion')
                {
                    $package.rollbackVersion = [string]$body.rollbackVersion
                }
                else
                {
                    $package | Add-Member -MemberType NoteProperty -Name 'rollbackVersion' -Value ([string]$body.rollbackVersion)
                }
            }
            Write-JsonFile -InputObject $catalog -Path (Get-CatalogPath)
            Send-Json -Response $response -Body ([ordered]@{ success = $true })
            return
        }

        if ($method -eq 'POST' -and $path -eq '/api/catalog/unblock-version')
        {
            $body = Read-RequestJson -Request $request
            $catalog = Read-JsonFile -Path (Get-CatalogPath)
            $package = Get-CatalogPackage -Catalog $catalog -PackageId ([string]$body.packageId)
            if ($null -eq $package) { throw "Package not found: $($body.packageId)" }
            Remove-StringValue -Object $package -PropertyName 'blockedVersions' -Value ([string]$body.version)
            Write-JsonFile -InputObject $catalog -Path (Get-CatalogPath)
            Send-Json -Response $response -Body ([ordered]@{ success = $true })
            return
        }

        if ($method -eq 'POST' -and $path -eq '/api/client/pin')
        {
            $body = Read-RequestJson -Request $request
            $clientPath = Get-ClientConfigPath -ClientId ([string]$body.clientId)
            $client = if (Test-Path -LiteralPath $clientPath -PathType Leaf) { Read-JsonFile -Path $clientPath } else { [pscustomobject]@{ clientId = [string]$body.clientId; packagePins = [pscustomobject]@{}; blockedPackages = @() } }
            if ($client.PSObject.Properties.Name -notcontains 'packagePins') { $client | Add-Member -MemberType NoteProperty -Name 'packagePins' -Value ([pscustomobject]@{}) }
            $packageId = [string]$body.packageId
            if ($client.packagePins.PSObject.Properties.Name -contains $packageId)
            {
                $client.packagePins.$packageId = [string]$body.version
            }
            else
            {
                $client.packagePins | Add-Member -MemberType NoteProperty -Name $packageId -Value ([string]$body.version)
            }
            Write-JsonFile -InputObject $client -Path $clientPath
            Send-Json -Response $response -Body ([ordered]@{ success = $true; clientPath = $clientPath })
            return
        }

        if ($method -eq 'POST' -and $path -eq '/api/client/block')
        {
            $body = Read-RequestJson -Request $request
            $clientPath = Get-ClientConfigPath -ClientId ([string]$body.clientId)
            $client = if (Test-Path -LiteralPath $clientPath -PathType Leaf) { Read-JsonFile -Path $clientPath } else { [pscustomobject]@{ clientId = [string]$body.clientId; packagePins = [pscustomobject]@{}; blockedPackages = @() } }
            Add-StringValue -Object $client -PropertyName 'blockedPackages' -Value ([string]$body.packageId)
            Write-JsonFile -InputObject $client -Path $clientPath
            Send-Json -Response $response -Body ([ordered]@{ success = $true; clientPath = $clientPath })
            return
        }

        if ($method -eq 'POST' -and $path -eq '/api/validate')
        {
            Send-Json -Response $response -Body (Invoke-Validation)
            return
        }

        Send-Json -Response $response -StatusCode 404 -Body ([ordered]@{ success = $false; error = 'Not found' })
    }
    catch
    {
        Send-Json -Response $response -StatusCode 500 -Body ([ordered]@{ success = $false; error = [string]$_ })
    }
}

$prefix = "http://127.0.0.1:$Port/"
$listener = [System.Net.HttpListener]::new()
$listener.Prefixes.Add($prefix)
$listener.Start()
Write-Host "Tierheim Admin API listening on $prefix"

try
{
    while ($listener.IsListening)
    {
        $context = $listener.GetContext()
        Handle-Request -Context $context
    }
}
finally
{
    $listener.Stop()
    $listener.Close()
}
