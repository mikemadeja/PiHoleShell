# The session Connect-PiHole opens, shared by every command until Disconnect-PiHole. $null when
# not connected: every command then logs in and out on its own, the older way, which stays
# supported for now and is planned for deprecation in a later version.
#
# Keys: PiHoleServer ([uri]), Sid, IgnoreSsl, AutoReconnect, Password (a SecureString, or $null
# when the password came from $env:PIHOLESHELL_PASSWORD, which is read again on reconnect, or
# when AutoReconnect is off). Kept in memory only, never written to disk.
$script:PiHoleSession = $null

function Get-PiHoleConnectedServer {
    #INTERNAL FUNCTION
    #
    # The default for every command's -PiHoleServer, so it can be left out after Connect-PiHole.
    # $null when not connected; Get-PiHoleApiUri then reports the missing server.
    if ($script:PiHoleSession) {
        $script:PiHoleSession.PiHoleServer
    }
}

function Get-PiHoleConnectedSession {
    #INTERNAL FUNCTION
    #
    # Returns the session from Connect-PiHole when it is for the given server, else $null. A
    # command pointed at a different server logs in to that one the older way.
    param (
        [System.URI]$PiHoleServer
    )

    if (-not $script:PiHoleSession) {
        return $null
    }
    if ($PiHoleServer -and -not (Test-PiHoleSameServer -First $PiHoleServer -Second $script:PiHoleSession.PiHoleServer)) {
        return $null
    }
    $script:PiHoleSession
}

function Write-PiHolePasswordOverrideWarning {
    #INTERNAL FUNCTION
    #
    # Called when a command is given its own -Password for the server Connect-PiHole is connected
    # to. The command then logs in on its own, which is easy to do by mistake (a script that
    # connects but still passes -Password everywhere gets none of the benefit). Shown once per
    # Connect-PiHole, so a loop or a command making several requests doesn't repeat it.
    param (
        [Parameter(Mandatory = $true)]
        [hashtable]$Session
    )

    if ($Session.PasswordWarningShown) {
        return
    }
    $Session.PasswordWarningShown = $true
    Write-Warning -Message "-Password was given while connected to $($Session.PiHoleServer) with Connect-PiHole, so this command logs in on its own instead of using that session. Leave out -Password to use the session. This is shown once per Connect-PiHole."
}

function Test-PiHoleSameServer {
    #INTERNAL FUNCTION
    #
    # "http://pihole/" and "HTTP://PiHole" are the same server.
    param (
        [System.URI]$First,
        [System.URI]$Second
    )

    $First.OriginalString.TrimEnd('/') -eq $Second.OriginalString.TrimEnd('/')
}

function Test-PiHoleUnauthorized {
    #INTERNAL FUNCTION
    #
    # True when a request failed with 401 Unauthorized, which is what Pi-hole answers once a
    # session has expired or been logged out.
    param (
        [Parameter(Mandatory = $true)]
        $ErrorRecord
    )

    $Response = $ErrorRecord.Exception.Response
    [bool]($Response -and [int]$Response.StatusCode -eq 401)
}

function Invoke-PiHoleSessionRequest {
    #INTERNAL FUNCTION
    #
    # Sends one request with the Connect-PiHole session. On a 401 it logs in again once and
    # retries, if AutoReconnect is on. Pi-hole rejects a 401 request before acting on it, so the
    # retry can't run a change twice. It never logs out: the session stays open for the next
    # command, until Disconnect-PiHole.
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSAvoidUsingPlainTextForPassword", "Password")]
    param (
        [Parameter(Mandatory = $true)]
        [hashtable]$Session,
        [Parameter(Mandatory = $true)]
        [hashtable]$Params
    )

    $Params.Headers = @{ sid = $Session.Sid }
    try {
        return Invoke-RestMethod @Params -ErrorAction Stop
    }
    catch {
        if (-not (Test-PiHoleUnauthorized -ErrorRecord $_)) {
            throw
        }
        if (-not $Session.AutoReconnect) {
            throw "Your Pi-hole session has expired. Run Connect-PiHole again."
        }
    }

    Write-Verbose -Message "Pi-hole session expired, logging in again"
    # A $null password makes Request-PiHoleAuth read $env:PIHOLESHELL_PASSWORD again.
    $Password = if ($Session.Password) { ConvertFrom-SecureString -SecureString $Session.Password -AsPlainText } else { $null }
    try {
        $Session.Sid = Request-PiHoleAuth -PiHoleServer $Session.PiHoleServer -Password $Password -IgnoreSsl $Session.IgnoreSsl -ErrorAction Stop
    }
    catch {
        throw "Your Pi-hole session has expired and logging in again failed ($($_.Exception.Message)). Run Connect-PiHole again."
    }

    $Params.Headers = @{ sid = $Session.Sid }
    Invoke-RestMethod @Params -ErrorAction Stop
}
