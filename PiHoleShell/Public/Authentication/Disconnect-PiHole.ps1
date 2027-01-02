function Disconnect-PiHole {
    <#
.SYNOPSIS
Log out of the session Connect-PiHole opened

.DESCRIPTION
Logs out of the Pi-hole session from Connect-PiHole and forgets it, including any password kept
for logging in again. Commands then need -PiHoleServer again, and log in and out on their own.

Pi-hole allows a limited number of sessions at once (16 by default), and an unused one stays
open until it times out, so call this at the end of a script. Does nothing when not connected.

.EXAMPLE
Disconnect-PiHole
    #>
    [CmdletBinding(HelpUri = 'https://ftl.pi-hole.net/master/docs/#delete-/auth')]
    param ()

    if (-not $script:PiHoleSession) {
        Write-Verbose -Message "Not connected to a Pi-hole"
        return
    }

    try {
        # Best effort, like every other logout: it only warns if the server can't be reached.
        Remove-PiHoleCurrentAuthSession -PiHoleServer $script:PiHoleSession.PiHoleServer -Sid $script:PiHoleSession.Sid -IgnoreSsl $script:PiHoleSession.IgnoreSsl
    }
    finally {
        $script:PiHoleSession = $null
    }
}
