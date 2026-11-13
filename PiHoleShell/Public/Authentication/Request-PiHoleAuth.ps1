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
        # Every login comes through here, so this is the one place the environment variable
        # fallback lives. An explicit -Password always wins.
        if (-not $Password) {
            $Password = $env:PIHOLESHELL_PASSWORD
        }
        if (-not $Password) {
            throw "No password given. Pass -Password or set `$env:PIHOLESHELL_PASSWORD."
        }

        $Params = @{
            Uri                  = "$($PiHoleServer.OriginalString)/api/auth"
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