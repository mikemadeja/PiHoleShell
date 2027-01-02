function Request-PiHoleAuth {
    #INTERNAL FUNCTION
    [CmdletBinding()]
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSAvoidUsingPlainTextForPassword", "Password")]
    param (
        [System.URI]$PiHoleServer,
        [string]$Password,
        [bool]$IgnoreSsl = $false
    )

    try {
        # Built first, so a missing server is reported before a missing password.
        $Uri = Get-PiHoleApiUri -PiHoleServer $PiHoleServer -Endpoint 'auth'

        # Every login comes through here, so this is the one place the environment variable
        # fallback lives. An explicit -Password always wins. A password of only spaces counts as
        # missing, so it gets the clear error below instead of a 401 from the server.
        if ([string]::IsNullOrWhiteSpace($Password)) {
            $Password = $env:PIHOLESHELL_PASSWORD
        }
        if ([string]::IsNullOrWhiteSpace($Password)) {
            throw "No password given. Pass -Password or set `$env:PIHOLESHELL_PASSWORD."
        }

        $Params = @{
            Uri                  = $Uri
            Method               = "Post"
            ContentType          = "application/json"
            SkipCertificateCheck = $IgnoreSsl
            Body                 = @{password = $Password } | ConvertTo-Json
        }

        $Response = Invoke-RestMethod @Params -Verbose: $false
        Write-Verbose -Message "Request-PiHoleAuth Successful!"

        Write-Output $Response.session.sid
    }

    catch {
        Write-Error -Message (ConvertTo-PiHoleFriendlyErrorMessage -ErrorRecord $_)
    }
}