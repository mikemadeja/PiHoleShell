function Connect-PiHole {
    <#
.SYNOPSIS
Log in to a Pi-hole once and reuse that session

.DESCRIPTION
Logs in to your Pi-hole and keeps the session for every PiHoleShell command that follows, until
Disconnect-PiHole or the end of your PowerShell session. After it, you can leave out
-PiHoleServer and -Password on every command, and a script makes one login instead of one per
command.

If the session expires (by default after 30 minutes without use) or Pi-hole ends it, the next
command logs in again on its own and carries on. For that, the password is kept in memory as a
SecureString, never on disk. A password from $env:PIHOLESHELL_PASSWORD isn't kept: the variable
is read again when logging in again. Pass -NoAutoReconnect to keep no password at all; an
expired session then asks you to run Connect-PiHole again.

A command that is given its own -Password, or a different -PiHoleServer, logs in and out on its
own as before, without touching this session. Giving -Password for the connected server shows a
warning, once per Connect-PiHole, since it is easy to do by mistake. Running Connect-PiHole again
replaces the session.

Changing the Pi-hole password or app password (for example with Set-PiHoleConfig and
webserver.api.app_pwhash) ends every session, and logging in again with the kept password then
fails. Run Connect-PiHole again with the new password.

Sessions are per PowerShell session: jobs and ForEach-Object -Parallel don't see it, so pass
-PiHoleServer there.

.PARAMETER PiHoleServer
The URL to the PiHole Server, for example "http://pihole.domain.com:8080", or "http://192.168.1.100"

.PARAMETER Password
The API Password you generated from your PiHole server, as a SecureString, for example from
Read-Host -AsSecureString or Get-Secret. Optional if $env:PIHOLESHELL_PASSWORD is set. The other
commands still take -Password as plain text, as before.

.PARAMETER IgnoreSsl
Set to $true to skip SSL certificate validation. Every command using this session skips it too.

.PARAMETER NoAutoReconnect
Don't log in again when the session expires, and keep no password in memory.

.EXAMPLE
Connect-PiHole -PiHoleServer "http://pihole.domain.com:8080" -Password (Read-Host -AsSecureString -Prompt "Pi-hole password")
Get-PiHoleStatsSummary
Disconnect-PiHole

.EXAMPLE
Connect-PiHole -PiHoleServer "http://pihole.domain.com:8080" -Password (Get-Secret -Name PiHole)

Uses a password saved with Microsoft.PowerShell.SecretManagement.

.EXAMPLE
$env:PIHOLESHELL_PASSWORD = "your-app-password"
Connect-PiHole -PiHoleServer "https://pihole.domain.com" -IgnoreSsl $true -NoAutoReconnect
    #>
    [CmdletBinding(HelpUri = 'https://ftl.pi-hole.net/master/docs/#post-/auth')]
    param (
        [Parameter(Mandatory = $true)]
        [System.URI]$PiHoleServer,
        [SecureString]$Password,
        [bool]$IgnoreSsl = $false,
        [switch]$NoAutoReconnect
    )

    try {
        # Pi-hole's login takes the password as plain text, so it is turned back only for the
        # request itself. $null makes Request-PiHoleAuth read $env:PIHOLESHELL_PASSWORD.
        $PlainPassword = if ($Password -and $Password.Length -gt 0) {
            ConvertFrom-SecureString -SecureString $Password -AsPlainText
        }

        # Log in first, so a failed login leaves the current session as it was.
        $Sid = Request-PiHoleAuth -PiHoleServer $PiHoleServer -Password $PlainPassword -IgnoreSsl $IgnoreSsl -ErrorAction Stop

        if ($script:PiHoleSession) {
            Disconnect-PiHole
        }

        # A read-only copy, for logging in again when the session expires. A copy, so reconnecting
        # still works after the caller clears or disposes its own SecureString.
        $StoredPassword = if (-not $NoAutoReconnect -and $PlainPassword) {
            $Copy = $Password.Copy()
            $Copy.MakeReadOnly()
            $Copy
        }

        $script:PiHoleSession = @{
            PiHoleServer  = $PiHoleServer
            Sid           = $Sid
            IgnoreSsl     = $IgnoreSsl
            AutoReconnect = -not $NoAutoReconnect
            Password      = $StoredPassword
        }

        [PSCustomObject]@{
            PiHoleServer  = $PiHoleServer
            AutoReconnect = -not $NoAutoReconnect
        }
    }

    catch {
        Write-Error -Message (ConvertTo-PiHoleFriendlyErrorMessage -ErrorRecord $_)
    }
}
