function Search-PiHoleListDomain {
    <#
.SYNOPSIS
Search domains in Pi-hole's lists

.DESCRIPTION
Searches Pi-hole's allow/deny lists for a domain, returning which list(s) it was found in.

.PARAMETER PiHoleServer
The URL to the PiHole Server, for example "http://pihole.domain.com:8080", or "http://192.168.1.100"
Optional after Connect-PiHole, which remembers the server.

.PARAMETER Password
The API Password you generated from your PiHole server. Optional if $env:PIHOLESHELL_PASSWORD is set, or after Connect-PiHole.

.PARAMETER Domain
The domain to search for in Pi-hole's lists

.PARAMETER PartialMatch
Set to $true to include partial matches, defaults to $false (exact matches only)

.PARAMETER MaxResults
Maximum number of results to return, defaults to 20

.PARAMETER IgnoreSsl
Set to $true to skip SSL certificate validation

.PARAMETER RawOutput
This will dump the response instead of the formatted object

.EXAMPLE
Search-PiHoleListDomain -PiHoleServer "http://pihole.domain.com:8080" -Password "your-app-password" -Domain "doubleclick.net"
    #>
    [CmdletBinding(HelpUri = 'https://ftl.pi-hole.net/master/docs/#get-/search/-domain-')]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSAvoidUsingPlainTextForPassword", "Password")]
    param (
        [System.URI]$PiHoleServer = (Get-PiHoleConnectedServer),
        [string]$Password,
        [Parameter(Mandatory = $true)]
        [System.URI]$Domain,
        [bool]$PartialMatch = $false,
        [int]$MaxResults = 20,
        [bool]$IgnoreSsl = $false,
        [bool]$RawOutput = $false
    )
    try {
        $Body = @{
            n       = $MaxResults
            partial = $PartialMatch
        }

        $Params = @{
            PiHoleServer = $PiHoleServer
            Password     = $Password
            Endpoint     = "search/$Domain"
            IgnoreSsl    = $IgnoreSsl
            Body         = $Body
        }

        $Response = Invoke-PiHoleApiRequest @Params

        if ($RawOutput) {
            Write-Output $Response
        }

        else {
            $ObjectFinal = @()
            foreach ($Item in $Response.search.gravity) {
                $Object = [PSCustomObject]@{
                    Domain         = $Item.domain
                    Address        = $Item.address
                    Comment        = $Item.comment
                    Enabled        = $Item.enabled
                    Id             = $Item.id
                    Type           = $Item.type
                    Groups         = $Item.groups
                    DateAdded      = (Convert-PiHoleUnixTimeToLocalTime -UnixTime $Item.date_added).LocalTime
                    DateModified   = (Convert-PiHoleUnixTimeToLocalTime -UnixTime $Item.date_modified).LocalTime
                    DateUpdated    = (Convert-PiHoleUnixTimeToLocalTime -UnixTime $Item.date_updated).LocalTime
                    Number         = $Item.number
                    InvalidDomains = $Item.invalid_domains
                    AbpEntries     = $Item.abp_entries
                    Status         = $Item.status
                }
                $ObjectFinal += $Object
            }
            foreach ($Item in $Response.search.domains) {
                $Object = [PSCustomObject]@{
                    Domain         = $Item.domain
                    Address        = $null
                    Comment        = $Item.comment
                    Enabled        = $Item.enabled
                    Id             = $Item.id
                    Type           = $Item.type
                    Groups         = $Item.groups
                    DateAdded      = (Convert-PiHoleUnixTimeToLocalTime -UnixTime $Item.date_added).LocalTime
                    DateModified   = (Convert-PiHoleUnixTimeToLocalTime -UnixTime $Item.date_modified).LocalTime
                    DateUpdated    = $null
                    Number         = $null
                    InvalidDomains = $null
                    AbpEntries     = $null
                    Status         = $Item.status
                }
                $ObjectFinal += $Object
            }
            Write-Output $ObjectFinal
        }
    }

    catch {
        Write-Error -Message (ConvertTo-PiHoleFriendlyErrorMessage -ErrorRecord $_)
        break
    }
}