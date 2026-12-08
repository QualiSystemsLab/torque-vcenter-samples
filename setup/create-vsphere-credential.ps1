<#
.SYNOPSIS
  Create a vSphere credential in Torque (same as Credentials > Add > vSphere in the UI).
.EXAMPLE
  ./create-vsphere-credential.ps1 -TorqueToken $env:TORQUE_TOKEN -VCenterUrl https://vcenter.example.com `
      -VCenterUser svc-torque@vsphere.local -Spaces vCenter-Samples
#>
param(
  [Parameter(Mandatory)] [string] $TorqueToken,
  [Parameter(Mandatory)] [string] $VCenterUrl,
  [Parameter(Mandatory)] [string] $VCenterUser,
  [securestring] $VCenterPassword = (Read-Host "vCenter password for $VCenterUser" -AsSecureString),
  [string] $TorqueUrl = "https://portal.qtorque.io",
  [string] $CredentialName = "vcenter",
  [string[]] $Spaces = @(),          # empty = all spaces
  [switch] $ValidateCertificate      # omit to accept a self-signed vCenter certificate
)
$ErrorActionPreference = "Stop"
if ($VCenterUrl -notmatch '^https?://') { $VCenterUrl = "https://$VCenterUrl" }   # keep the scheme
$plain = [System.Net.NetworkCredential]::new("", $VCenterPassword).Password

$body = @{
  name                = $CredentialName
  description         = "vCenter $VCenterUrl"
  cloud_type          = "vsphere"
  cloud_identifier    = $VCenterUrl
  credential_data     = @{
    type                 = "vsphere__basic"
    server               = $VCenterUrl
    user                 = $VCenterUser
    password             = $plain
    validate_certificate = [bool]$ValidateCertificate
  }
  allowed_space_names = @($Spaces)
  all_spaces_allowed  = ($Spaces.Count -eq 0)
} | ConvertTo-Json -Depth 5

Invoke-RestMethod -Method Post -Uri "$TorqueUrl/api/settings/credentialstore" `
  -Headers @{ Authorization = "Bearer $TorqueToken" } -ContentType "application/json" -Body $body | Out-Null
Write-Host "Created vSphere credential '$CredentialName'."
