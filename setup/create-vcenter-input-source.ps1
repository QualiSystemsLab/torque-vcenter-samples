<#
.SYNOPSIS
  Create the "vcenter" input source in Torque. Blueprint inputs use it for live
  dropdowns of datacenters, clusters, datastores, networks, templates, folders and
  datastore files. Each blueprint input passes agent, credential and resource type
  as overrides, so the source itself stores nothing.
.EXAMPLE
  ./create-vcenter-input-source.ps1 -TorqueToken $env:TORQUE_TOKEN -Spaces vCenter-Samples
#>
param(
  [Parameter(Mandatory)] [string] $TorqueToken,
  [string] $TorqueUrl = "https://portal.qtorque.io",
  [string] $SourceName = "vcenter",   # the blueprints in this repo use "vcenter"
  [string[]] $Spaces = @()            # empty = all spaces
)
$ErrorActionPreference = "Stop"

$details = [ordered]@{ type = "vcenter"; credential_name = $null; agent_name = $null }
foreach ($f in "resource_type", "filter_datacenter", "filter_cluster", "filter_pattern",
               "datastore_name", "datacenter_name", "browse_path", "preliminary_wildcard_filter",
               "show_full_path", "show_datastore_space", "show_default_option",
               "default_option_text", "sort_by", "sort_order") {
  $details[$f] = @{ value = $null; overridable = $true }
}

$body = @{
  name           = $SourceName
  description    = "vCenter inventory. Blueprints pass agent_name, credential_name and resource_type as overrides."
  details        = $details
  allowed_spaces = @{ all_spaces = ($Spaces.Count -eq 0); specific_spaces = @($Spaces) }
} | ConvertTo-Json -Depth 5

Invoke-RestMethod -Method Post -Uri "$TorqueUrl/api/input_sources" `
  -Headers @{ Authorization = "Bearer $TorqueToken" } -ContentType "application/json" -Body $body | Out-Null
Write-Host "Created input source '$SourceName'."
