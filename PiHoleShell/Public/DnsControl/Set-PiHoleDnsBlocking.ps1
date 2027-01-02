function Set-PiHoleDnsBlocking {
    <#
.SYNOPSIS
Enable or disable Pi-hole's DNS blocking

.DESCRIPTION
Turns Pi-hole's DNS blocking on or off. Optionally pass -TimeInSeconds to have Pi-hole
automatically revert to the opposite setting after that many seconds - for example,
disabling blocking for 60 seconds to temporarily let all DNS queries through, after which
blocking resumes on its own.

.PARAMETER PiHoleServer
The URL to the PiHole Server, for example "http://pihole.domain.com:8080", or "http://192.168.1.100"
Optional after Connect-PiHole, which remembers the server.

.PARAMETER Password
The API Password you generated from your PiHole server. Optional if $env:PIHOLESHELL_PASSWORD is set, or after Connect-PiHole.

.PARAMETER Blocking
True or False, if you set it to False when Blocking was set to true, it will disable blocking

.PARAMETER TimeInSeconds
Optional. How long the new setting should last, in seconds, before Pi-hole reverts it. Must be 1 or more. Omit to make the change permanent; the result's
TimeInSeconds is then empty.

.PARAMETER IgnoreSsl
Set to $true to skip SSL certificate validation

.PARAMETER RawOutput
This will dump the response instead of the formatted object

.EXAMPLE
Set-PiHoleDnsBlocking -PiHoleServer "http://pihole.domain.com:8080" -Password "your-app-password" -Blocking $false -TimeInSeconds 60
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSAvoidUsingPlainTextForPassword", "Password")]
    param (
        [System.URI]$PiHoleServer = (Get-PiHoleConnectedServer),
        [string]$Password,
        [Parameter(Mandatory = $true)]
        [ValidateSet("True", "False")]
        $Blocking,
        # 0 or less would be sent as a timer Pi-hole can't use; leave it out for a permanent change.
        [ValidateRange(1, [int]::MaxValue)]
        [int]$TimeInSeconds,
        [bool]$IgnoreSsl = $false,
        [bool]$RawOutput = $false
    )

    try {
        if (-not $PSCmdlet.ShouldProcess("Pi-Hole server at $PiHoleServer", "Set DNS blocking to $Blocking")) {
            return
        }

        # Accepts True/False as a bare word, a string or a [bool]; the API needs a JSON boolean,
        # not the string "False".
        $Body = @{
            blocking = [System.Convert]::ToBoolean("$Blocking")
        }
        # No timer means the change is permanent.
        if ($PSBoundParameters.ContainsKey('TimeInSeconds')) {
            $Body.timer = $TimeInSeconds
        }

        $Params = @{
            PiHoleServer = $PiHoleServer
            Password     = $Password
            Endpoint     = 'dns/blocking'
            Method       = "Post"
            IgnoreSsl    = $IgnoreSsl
            Body         = $Body | ConvertTo-Json -Depth 10
        }

        $Response = Invoke-PiHoleApiRequest @Params

        if ($RawOutput) {
            Write-Output $Response
        }

        else {
            if ($Response) {
                # Pi-hole returns a null timer for a permanent change: report that as empty, not
                # as 0 seconds.
                [PSCustomObject]@{
                    Blocking      = $Response.blocking
                    TimeInSeconds = if ($null -ne $Response.timer) { (Format-PiHoleSecond -TimeInSeconds $Response.timer).TimeInSeconds } else { $null }
                }
            }
        }
    }

    catch {
        Write-Error -Message (ConvertTo-PiHoleFriendlyErrorMessage -ErrorRecord $_)
    }
}