# Requires -Module Pester
#
# Integration tests that call a REAL Pi-hole server. Configure tests/IntegrationConfig.local.ps1
# (copy it from IntegrationConfig.example.ps1) before running. Tests are skipped automatically
# if that file is missing.

$script:ConfigAvailable = Test-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'IntegrationConfig.local.ps1')

Describe 'Get-PiHoleNetworkInterface (Integration)' -Tag 'Integration' {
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

    It 'returns interfaces as formatted objects' -Skip:(-not $script:ConfigAvailable) {
        $result = Get-PiHoleNetworkInterface -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl
        $result | Select-Object -First 5 | Format-Table | Out-String | Write-Host

        $result | Should -Not -BeNullOrEmpty
    }

    It 'accepts -Detailed without error' -Skip:(-not $script:ConfigAvailable) {
        { Get-PiHoleNetworkInterface -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl -Detailed $true } | Should -Not -Throw
    }

    It 'returns the raw API response when RawOutput is set' -Skip:(-not $script:ConfigAvailable) {
        $result = Get-PiHoleNetworkInterface -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl -RawOutput $true
        $result | Format-List | Out-String | Write-Host

        $result | Should -Not -BeNullOrEmpty
    }

    It 'errors when given a bad password' -Skip:(-not $script:ConfigAvailable) {
        $result = Get-PiHoleNetworkInterface -PiHoleServer $script:PiHoleServer -Password 'definitely-not-the-real-token' -WarningAction SilentlyContinue -IgnoreSsl $script:PiHoleIgnoreSsl -ErrorVariable errOut -ErrorAction SilentlyContinue

        $errOut | Should -Not -BeNullOrEmpty
    }
}
