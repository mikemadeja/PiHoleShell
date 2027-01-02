function Update-PiHoleClient {
    <#
.SYNOPSIS
Update a client

.DESCRIPTION
Updates an existing client's Comment and/or Group(s). The underlying Pi-hole API replaces the
entire client entry on update, so any property you don't pass here is preserved by first
reading the client's current value and resending it - nothing is silently cleared just because
you only meant to change one property.

.PARAMETER PiHoleServer
The URL to the PiHole Server, for example "http://pihole.domain.com:8080", or "http://192.168.1.100"
Optional after Connect-PiHole, which remembers the server.

.PARAMETER Password
The API Password you generated from your PiHole server. Optional if $env:PIHOLESHELL_PASSWORD is set, or after Connect-PiHole.

.PARAMETER Client
The client to update - an IP address, IP subnet (CIDR), MAC address, hostname, or interface
(prefixed with a colon, e.g. ":eth0")

.PARAMETER Comment
The new comment for the client. Leave unset to keep the client's current comment

.PARAMETER Group
The group(s) this client should apply to. Leave unset to keep the client's current group(s)

.PARAMETER IgnoreSsl
Set to $true to skip SSL certificate validation

.PARAMETER RawOutput
This will dump the response instead of the formatted object

.EXAMPLE
Update-PiHoleClient -PiHoleServer "http://pihole.domain.com:8080" -Password "your-app-password" -Client "192.168.1.50" -Comment "Kid's tablet"
    #>
    [CmdletBinding(SupportsShouldProcess = $true, HelpUri = 'https://ftl.pi-hole.net/master/docs/#put-/clients/-client-')]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSAvoidUsingPlainTextForPassword", "Password")]
    param (
        [System.URI]$PiHoleServer = (Get-PiHoleConnectedServer),
        [string]$Password,
        [Parameter(Mandatory = $true)]
        [string]$Client,
        [string]$Comment,
        [string[]]$Group,
        [bool]$IgnoreSsl = $false,
        [bool]$RawOutput = $false
    )

    try {
        if (-not $PSCmdlet.ShouldProcess("Pi-Hole client $Client", "Update client")) {
            return
        }

        if (-not $PSBoundParameters.ContainsKey('Comment') -and -not $PSBoundParameters.ContainsKey('Group')) {
            throw "To update $Client, you must specify the Comment and/or Group parameter"
        }

        $ExistingClient = Get-PiHoleClient -PiHoleServer $PiHoleServer -Password $Password -IgnoreSsl $IgnoreSsl -Client $Client

        if (-not $ExistingClient) {
            throw "Cannot find $Client on $PiHoleServer! Please use New-PiHoleClient to create it"
        }

        $AllGroups = Get-PiHoleGroup -PiHoleServer $PiHoleServer -Password $Password -IgnoreSsl $IgnoreSsl

        $GroupNamesToResolve = if ($PSBoundParameters.ContainsKey('Group')) { $Group } else { $ExistingClient.Groups }

        $ResolvedGroups = Resolve-PiHoleGroupName -PiHoleServer $PiHoleServer -AllGroups $AllGroups -Name $GroupNamesToResolve
        $AllGroupsNames = $ResolvedGroups.Names
        $AllGroupsIds = $ResolvedGroups.Ids

        # The API replaces the whole client entry on update, so any property not explicitly
        # passed here is resent using the client's current value to avoid silently clearing it.
        $Body = @{
            comment = if ($PSBoundParameters.ContainsKey('Comment')) { $Comment } else { $ExistingClient.Comment }
            groups  = [Object[]]($AllGroupsIds)
        }

        $Params = @{
            PiHoleServer = $PiHoleServer
            Password     = $Password
            Endpoint     = "clients/$([System.Uri]::EscapeDataString($Client))"
            Method       = "Put"
            IgnoreSsl    = $IgnoreSsl
            Body         = $Body | ConvertTo-Json -Depth 10
        }

        $Response = Invoke-PiHoleApiRequest @Params

        if ($RawOutput) {
            Write-Output $Response
        }
        else {
            $ObjectFinal = ConvertTo-PiHoleClientObject -Client $Response.clients -Groups $AllGroupsNames
            Write-Output $ObjectFinal
        }
    }

    catch {
        Write-Error -Message (ConvertTo-PiHoleFriendlyErrorMessage -ErrorRecord $_)
    }
}
