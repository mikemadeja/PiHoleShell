function New-PiHoleDomain {
    <#
.SYNOPSIS
Add a new domain

.DESCRIPTION
Adds a domain to Pi-hole's per-domain allow/deny list (the newer domain-based API, distinct
from the Lists functions which manage whole allow/block list subscriptions). Use -Kind Regex
to add a regular expression instead of an exact domain match.

.PARAMETER PiHoleServer
The URL to the PiHole Server, for example "http://pihole.domain.com:8080", or "http://192.168.1.100"
Optional after Connect-PiHole, which remembers the server.

.PARAMETER Password
The API Password you generated from your PiHole server. Optional if $env:PIHOLESHELL_PASSWORD is set, or after Connect-PiHole.

.PARAMETER Domain
The domain (or regular expression, if -Kind is Regex) to add

.PARAMETER Type
Whether this is an allowed or denied domain

.PARAMETER Kind
Whether -Domain is an exact match or a regular expression

.PARAMETER Comment
An optional comment to store alongside the domain

.PARAMETER Group
The group(s) this domain applies to. Defaults to "Default"

.PARAMETER Enabled
Whether the domain is enabled immediately. Defaults to $true

.PARAMETER IgnoreSsl
Set to $true to skip SSL certificate validation

.PARAMETER RawOutput
This will dump the response instead of the formatted object

.EXAMPLE
New-PiHoleDomain -PiHoleServer "http://pihole.domain.com:8080" -Password "your-app-password" -Domain "example.com" -Type Allow -Kind Exact
    #>
    [CmdletBinding(SupportsShouldProcess = $true, HelpUri = 'https://ftl.pi-hole.net/master/docs/#post-/domains/-type-/-kind-')]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSAvoidUsingPlainTextForPassword", "Password")]
    param (
        [System.URI]$PiHoleServer = (Get-PiHoleConnectedServer),
        [string]$Password,
        [Parameter(Mandatory = $true)]
        [string]$Domain,
        [Parameter(Mandatory = $true)]
        [ValidateSet("Allow", "Deny")]
        [string]$Type,
        [Parameter(Mandatory = $true)]
        [ValidateSet("Exact", "Regex")]
        [string]$Kind,
        [string]$Comment = $null,
        [string[]]$Group = "Default",
        [bool]$Enabled = $true,
        [bool]$IgnoreSsl = $false,
        [bool]$RawOutput = $false
    )
    try {
        if (-not $PSCmdlet.ShouldProcess("Pi-Hole domain $Domain ($Type/$Kind)", "Create domain")) {
            return
        }

        $FindMatchingDomain = Get-PiHoleDomain -PiHoleServer $PiHoleServer -Password $Password -IgnoreSsl $IgnoreSsl -Type $Type -Kind $Kind -Domain $Domain

        if ($FindMatchingDomain) {
            throw "Domain $Domain ($Type/$Kind) already exists on $PiHoleServer! Please use Update-PiHoleDomain to update it"
        }

        $AllGroups = Get-PiHoleGroup -PiHoleServer $PiHoleServer -Password $Password -IgnoreSsl $IgnoreSsl
        $ResolvedGroups = Resolve-PiHoleGroupName -PiHoleServer $PiHoleServer -AllGroups $AllGroups -Name $Group
        $AllGroupsNames = $ResolvedGroups.Names
        $AllGroupsIds = $ResolvedGroups.Ids

        $Body = @{
            domain  = $Domain
            comment = $Comment
            groups  = [Object[]]($AllGroupsIds)
            enabled = $Enabled
        }

        $Params = @{
            PiHoleServer = $PiHoleServer
            Password     = $Password
            Endpoint     = "domains/$($Type.ToLower())/$($Kind.ToLower())"
            Method       = "Post"
            IgnoreSsl    = $IgnoreSsl
            Body         = $Body | ConvertTo-Json -Depth 10
        }

        $Response = Invoke-PiHoleApiRequest @Params

        if ($RawOutput) {
            Write-Output $Response
        }

        else {
            $ObjectFinal = ConvertTo-PiHoleDomainObject -Domain $Response.domains -Groups $AllGroupsNames
            Write-Output $ObjectFinal
        }
    }

    catch {
        Write-Error -Message (ConvertTo-PiHoleFriendlyErrorMessage -ErrorRecord $_)
    }
}
