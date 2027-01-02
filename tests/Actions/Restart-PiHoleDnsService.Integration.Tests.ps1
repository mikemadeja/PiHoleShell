# Requires -Module Pester
#
# Integration tests that call a REAL Pi-hole server. Configure tests/IntegrationConfig.local.ps1
# (copy it from IntegrationConfig.example.ps1) before running. Tests are skipped automatically
# if that file is missing.
#
# NOTE: this actually restarts the pihole-FTL service on the target server, causing a brief
# DNS resolution interruption on that server.

# Config availability must be known at discovery time so the -Skip parameter on each It block
# (evaluated during discovery, before BeforeAll runs) sees the correct value.
$script:ConfigAvailable = Test-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'IntegrationConfig.local.ps1')

Describe 'Restart-PiHoleDnsService (Integration)' -Tag 'Integration' {
    BeforeAll {
        Import-Module .\PiHoleShell\PiHoleShell.psm1 -Force

        # Recomputed here (not read from the discovery-time $script:ConfigAvailable above) because
        # Pester runs discovery and run in separate scopes, so BeforeAll cannot see that value.
        $configPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'IntegrationConfig.local.ps1'
        if (Test-Path $configPath) {
            . $configPath
            $script:PiHoleServer = $PiHoleServer
            $script:PiHoleToken = $PiHoleToken
            $script:PiHoleIgnoreSsl = $PiHoleIgnoreSsl

            # One login for the whole file instead of one per command. Disconnected in AfterAll.
            Connect-PiHole -PiHoleServer $PiHoleServer -Password (ConvertTo-SecureString -String $PiHoleToken -AsPlainText -Force) -IgnoreSsl $PiHoleIgnoreSsl | Out-Null
        }

        # A restart takes pihole-FTL, and with it the API, down for a few seconds. The restart
        # request returns before that happens, so first wait (briefly) for the API to go away,
        # then wait for it to answer again. Any HTTP response, even a 401, means it's back.
        # Tests set $script:RestartPending after restarting, so this only waits when needed.
        $script:RestartPending = $false
        function Wait-PiHoleApiRestart {
            param([uri]$Server, [bool]$IgnoreSsl, [int]$DownTimeoutSeconds = 10, [int]$UpTimeoutSeconds = 90)

            if (-not $script:RestartPending) {
                return
            }
            $script:RestartPending = $false

            $uri = "$($Server.OriginalString)/api/auth"
            $test = {
                try {
                    $null = Invoke-WebRequest -Uri $uri -SkipCertificateCheck:$IgnoreSsl -SkipHttpErrorCheck -TimeoutSec 3
                    $true
                }
                catch {
                    $false
                }
            }

            # If the restart was too quick to catch it going down, carry on to the "up" check.
            $deadline = (Get-Date).AddSeconds($DownTimeoutSeconds)
            while ((& $test) -and (Get-Date) -lt $deadline) {
                Start-Sleep -Milliseconds 500
            }

            $deadline = (Get-Date).AddSeconds($UpTimeoutSeconds)
            while (-not (& $test)) {
                if ((Get-Date) -gt $deadline) {
                    throw "Pi-hole API at $uri did not come back within $UpTimeoutSeconds seconds of restarting pihole-FTL"
                }
                Start-Sleep -Seconds 1
            }
        }
    }

    AfterAll {
        # Later test files (e.g. Update-PiHoleActionsGravity, next alphabetically) need the API up.
        Wait-PiHoleApiRestart -Server $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl
        # Last, after the cleanup above, which uses the session.
        Disconnect-PiHole
    }

    It 'restarts the DNS service and returns a formatted status' -Skip:(-not $script:ConfigAvailable) {
        $script:RestartPending = $true
        $result = Restart-PiHoleDnsService -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl
        $result | Format-List | Out-String | Write-Host

        $result | Should -Not -BeNullOrEmpty
        $result.Status | Should -Be 'Restarted'
    }

    It 'returns the raw API response when RawOutput is set' -Skip:(-not $script:ConfigAvailable) {
        # The previous test just restarted pihole-FTL; wait for it to come back before
        # restarting it again.
        Wait-PiHoleApiRestart -Server $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl

        $script:RestartPending = $true
        $result = Restart-PiHoleDnsService -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl -RawOutput $true
        Write-Host "RawOutput: [$result]"
    }

    It 'errors when given a bad password' -Skip:(-not $script:ConfigAvailable) {
        # The previous test just restarted pihole-FTL. Without this wait, this test would pass
        # for the wrong reason: a refused connection is an error too.
        Wait-PiHoleApiRestart -Server $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl

        $result = Restart-PiHoleDnsService -PiHoleServer $script:PiHoleServer -Password 'definitely-not-the-real-token' -WarningAction SilentlyContinue -IgnoreSsl $script:PiHoleIgnoreSsl -ErrorVariable errOut -ErrorAction SilentlyContinue

        $errOut | Should -Not -BeNullOrEmpty
    }
}
