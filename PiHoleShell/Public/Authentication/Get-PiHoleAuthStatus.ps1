function Get-PiHoleAuthStatus {
    <#
.SYNOPSIS
Check if authentication is required

.DESCRIPTION
Checks whether your Pi-hole requires a login for the calling client. Some Pi-hole
configurations skip authentication entirely for trusted local clients, in which case this
reports a valid session without needing a password at all. Pass -Password, or set
$env:PIHOLESHELL_PASSWORD, to instead check the status of a real login with that password.
After Connect-PiHole, and without -Password, it reports the status of that session.

.PARAMETER PiHoleServer
The URL to the PiHole Server, for example "http://pihole.domain.com:8080", or "http://192.168.1.100"
Optional after Connect-PiHole, which remembers the server.

.PARAMETER Password
The API Password you generated from your PiHole server. Optional if $env:PIHOLESHELL_PASSWORD
is set. With neither, this checks whether your Pi-hole requires a login at all for this client,
without authenticating.

.PARAMETER IgnoreSsl
Set to $true to skip SSL certificate validation

.PARAMETER RawOutput
This will dump the response instead of the formatted object

.EXAMPLE
Get-PiHoleAuthStatus -PiHoleServer "http://pihole.domain.com:8080"

.EXAMPLE
Get-PiHoleAuthStatus -PiHoleServer "http://pihole.domain.com:8080" -Password "your-app-password"
    #>
    [CmdletBinding(HelpUri = 'https://ftl.pi-hole.net/master/docs/#get-/auth')]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSAvoidUsingPlainTextForPassword", "Password")]
    param (
        [System.URI]$PiHoleServer = (Get-PiHoleConnectedServer),
        [string]$Password,
        [bool]$IgnoreSsl = $false,
        [bool]$RawOutput = $false
    )
    try {
        # After Connect-PiHole, and without a -Password of its own, report that session. Otherwise
        # log in when a password is passed or the environment variable is set, like every other
        # function. Request-PiHoleAuth does the actual fallback. Only with neither is this the
        # anonymous "is a login required?" check.
        $Connected = Get-PiHoleConnectedSession -PiHoleServer $PiHoleServer
        $Session = $null
        if ($Connected) {
            # A Connect-PiHole -IgnoreSsl $true covers every request to that server.
            $IgnoreSsl = $IgnoreSsl -or $Connected.IgnoreSsl
            if ([string]::IsNullOrWhiteSpace($Password)) {
                $Session = $Connected
            }
            else {
                Write-PiHolePasswordOverrideWarning -Session $Connected
            }
        }
        # With a session, the session request below sends its sid instead.
        if (-not $Session -and ($PSBoundParameters.ContainsKey('Password') -or -not [string]::IsNullOrWhiteSpace($env:PIHOLESHELL_PASSWORD))) {
            # -ErrorAction Stop so a failed login ends here with its one error, instead of going on
            # to the anonymous check and also reporting Valid = false.
            $Sid = Request-PiHoleAuth -PiHoleServer $PiHoleServer -Password $Password -IgnoreSsl $IgnoreSsl -ErrorAction Stop
        }

        $Params = @{
            Uri                  = Get-PiHoleApiUri -PiHoleServer $PiHoleServer -Endpoint 'auth'
            Method               = "Get"
            SkipCertificateCheck = $IgnoreSsl
            ContentType          = "application/json"
        }
        if ($Sid) {
            $Params.Headers = @{sid = $($Sid) }
        }

        # The session request sets its own sid header, and logs in again if the session expired.
        $Response = if ($Session) { Invoke-PiHoleSessionRequest -Session $Session -Params $Params } else { Invoke-RestMethod @Params }

        if ($RawOutput) {
            Write-Output $Response
        }
        else {
            $Object = [PSCustomObject]@{
                Valid    = $Response.session.valid
                Totp     = $Response.session.totp
                Sid      = $Response.session.sid
                Csrf     = $Response.session.csrf
                Validity = $Response.session.validity
                Message  = $Response.session.message
            }
            Write-Output $Object
        }
    }

    catch {
        Write-Error -Message (ConvertTo-PiHoleFriendlyErrorMessage -ErrorRecord $_)
    }

    finally {
        if ($Sid) {
            Remove-PiHoleCurrentAuthSession -PiHoleServer $PiHoleServer -Sid $Sid -IgnoreSsl $IgnoreSsl
        }
    }
}
