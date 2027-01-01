function Invoke-PiHoleApiRequest {
    #INTERNAL FUNCTION
    #
    # Calls one API endpoint. After Connect-PiHole, and unless the caller passes its own
    # -Password or a different server, it reuses that session (see Invoke-PiHoleSessionRequest).
    # Otherwise it logs in, calls the endpoint and always logs out again, the older way. Errors
    # are left to propagate, so callers keep their own catch block (and its
    # ConvertTo-PiHoleFriendlyErrorMessage call) unchanged.
    #
    # Body is passed through as-is: callers serialize JSON bodies themselves (array bodies need
    # ConvertTo-Json -InputObject or a leading comma to survive), and a hashtable Body on a Get
    # becomes the query string. Form (multipart upload) and OutFile (binary download) are passed
    # through the same way, and a Form request gets no ContentType so the multipart one is used.
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSAvoidUsingPlainTextForPassword", "Password")]
    param (
        [System.URI]$PiHoleServer = (Get-PiHoleConnectedServer),
        [string]$Password,
        [Parameter(Mandatory = $true)]
        [string]$Endpoint,
        [string]$Method = "Get",
        $Body,
        [hashtable]$Form,
        [string]$OutFile,
        [bool]$IgnoreSsl = $false
    )

    # Built first, so a missing server is reported before anything else.
    $Uri = Get-PiHoleApiUri -PiHoleServer $PiHoleServer -Endpoint $Endpoint

    # Every public function passes its -Password on, empty when it was left out, so an explicit
    # password is told apart by its value, not by whether it was bound.
    $Connected = Get-PiHoleConnectedSession -PiHoleServer $PiHoleServer
    $Session = $null
    if ($Connected) {
        # A Connect-PiHole -IgnoreSsl $true covers every request to that server, including one
        # that logs in on its own below.
        $IgnoreSsl = $IgnoreSsl -or $Connected.IgnoreSsl
        if ([string]::IsNullOrWhiteSpace($Password)) {
            $Session = $Connected
        }
        else {
            Write-PiHolePasswordOverrideWarning -Session $Connected
        }
    }

    $Params = @{
        Uri                  = $Uri
        Method               = $Method
        SkipCertificateCheck = $IgnoreSsl
    }
    if ($PSBoundParameters.ContainsKey('Form')) {
        $Params.Form = $Form
    }
    else {
        $Params.ContentType = "application/json"
    }
    if ($PSBoundParameters.ContainsKey('Body')) {
        $Params.Body = $Body
    }
    if ($OutFile) {
        $Params.OutFile = $OutFile
    }

    if ($Session) {
        return Invoke-PiHoleSessionRequest -Session $Session -Params $Params
    }

    # The older way, one login per command: planned for deprecation in a later version.
    try {
        # -ErrorAction Stop so a failed login (wrong password, server unreachable) ends here with
        # its one error, instead of also sending the request without a session and reporting a
        # second, less useful 401.
        $Sid = Request-PiHoleAuth -PiHoleServer $PiHoleServer -Password $Password -IgnoreSsl $IgnoreSsl -ErrorAction Stop

        $Params.Headers = @{sid = $($Sid) }
        Invoke-RestMethod @Params -ErrorAction Stop
    }

    finally {
        if ($Sid) {
            Remove-PiHoleCurrentAuthSession -PiHoleServer $PiHoleServer -Sid $Sid -IgnoreSsl $IgnoreSsl
        }
    }
}
