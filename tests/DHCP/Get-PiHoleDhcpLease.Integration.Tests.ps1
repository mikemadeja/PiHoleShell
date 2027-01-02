# Requires -Module Pester
#
# Integration tests that call a REAL Pi-hole server. Configure tests/IntegrationConfig.local.ps1
# (copy it from IntegrationConfig.example.ps1) before running. Tests are skipped automatically
# if that file is missing.

$script:ConfigAvailable = Test-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'IntegrationConfig.local.ps1')

Describe 'Get-PiHoleDhcpLease (Integration)' -Tag 'Integration' {
    BeforeAll {
        Import-Module .\PiHoleShell\PiHoleShell.psm1 -Force

        $configPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'IntegrationConfig.local.ps1'
        if (Test-Path $configPath) {
            . $configPath
            $script:PiHoleServer = $PiHoleServer
            $script:PiHoleToken = $PiHoleToken
            $script:PiHoleIgnoreSsl = $PiHoleIgnoreSsl

            # One login for the whole file instead of one per command. Disconnected in AfterAll.
            Connect-PiHole -PiHoleServer $PiHoleServer -Password (ConvertTo-SecureString -String $PiHoleToken -AsPlainText -Force) -IgnoreSsl $PiHoleIgnoreSsl | Out-Null
        }
    }

    AfterAll {
        Disconnect-PiHole
    }

    # The test server's DHCP server may not be enabled or may have no active leases, so this only
    # confirms the call succeeds rather than asserting specific leases are present.
    It 'succeeds and returns without throwing, even with no leases active' -Skip:(-not $script:ConfigAvailable) {
        { Get-PiHoleDhcpLease -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl } | Should -Not -Throw
    }

    It 'returns the raw API response when RawOutput is set' -Skip:(-not $script:ConfigAvailable) {
        $result = Get-PiHoleDhcpLease -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl -RawOutput $true
        $result | Format-List | Out-String | Write-Host

        $result | Should -Not -BeNullOrEmpty
    }

    It 'errors when given a bad password' -Skip:(-not $script:ConfigAvailable) {
        $result = Get-PiHoleDhcpLease -PiHoleServer $script:PiHoleServer -Password 'definitely-not-the-real-token' -WarningAction SilentlyContinue -IgnoreSsl $script:PiHoleIgnoreSsl -ErrorVariable errOut -ErrorAction SilentlyContinue

        $errOut | Should -Not -BeNullOrEmpty
    }
}
