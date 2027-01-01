function Get-PiHoleInfoLogin {
    <#
.SYNOPSIS
Get login page information

.DESCRIPTION
Returns information used on Pi-hole's login page (the HTTPS port, and whether the DNS server
is currently running). This endpoint does not require authentication, since it's meant to be
usable before logging in.

.PARAMETER PiHoleServer
The URL to the PiHole Server, for example "http://pihole.domain.com:8080", or "http://192.168.1.100"
Optional after Connect-PiHole, which remembers the server.

.PARAMETER IgnoreSsl
Set to $true to skip SSL certificate validation

.PARAMETER RawOutput
This will dump the response instead of the formatted object

.EXAMPLE
Get-PiHoleInfoLogin -PiHoleServer "http://pihole.domain.com:8080"
    #>
    [CmdletBinding(HelpUri = 'https://ftl.pi-hole.net/master/docs/#get-/info/login')]
    param (
        [System.URI]$PiHoleServer = (Get-PiHoleConnectedServer),
        [bool]$IgnoreSsl = $false,
        [bool]$RawOutput = $false
    )

    try {
        # No login needed here, but a Connect-PiHole -IgnoreSsl $true applies to this server too.
        $Session = Get-PiHoleConnectedSession -PiHoleServer $PiHoleServer
        $IgnoreSsl = $IgnoreSsl -or ($Session -and $Session.IgnoreSsl)

        $Params = @{
            Uri                  = Get-PiHoleApiUri -PiHoleServer $PiHoleServer -Endpoint 'info/login'
            Method               = "Get"
            SkipCertificateCheck = $IgnoreSsl
            ContentType          = "application/json"
        }

        $Response = Invoke-RestMethod @Params

        if ($RawOutput) {
            Write-Output $Response
        }
        else {
            $Object = [PSCustomObject]@{
                HttpsPort = $Response.https_port
                Dns       = $Response.dns
            }
            Write-Output $Object
        }
    }

    catch {
        Write-Error -Message (ConvertTo-PiHoleFriendlyErrorMessage -ErrorRecord $_)
    }
}
