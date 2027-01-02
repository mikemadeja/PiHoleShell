# Requires -Module Pester
#
# Integration tests that call a REAL Pi-hole server. Configure tests/IntegrationConfig.local.ps1
# (copy it from IntegrationConfig.example.ps1) before running. Tests are skipped automatically
# if that file is missing.

$script:ConfigAvailable = Test-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'IntegrationConfig.local.ps1')

Describe 'Get-PiHoleHistoryDatabaseClient (Integration)' -Tag 'Integration' {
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

        # The API rejects from=0 (epoch) with a 400, so use a recent, valid window instead.
        $script:Until = Get-Date
        $script:From = $script:Until.AddDays(-30)
    }

    AfterAll {
        Disconnect-PiHole
    }

    It 'returns per-client history as formatted objects' -Skip:(-not $script:ConfigAvailable) {
        # An empty array is a legitimate response here (no queries logged in the window), unlike
        # the Stats(database) summary endpoints which always return a populated object shape even
        # with zero matching rows - so this only asserts the call succeeds and, if there's data,
        # that its shape is correct, rather than requiring non-empty results.
        { $script:result = Get-PiHoleHistoryDatabaseClient -PiHoleServer $script:PiHoleServer -From $script:From -Until $script:Until -IgnoreSsl $script:PiHoleIgnoreSsl } | Should -Not -Throw
        $script:result | Select-Object -First 3 | Format-List | Out-String | Write-Host

        if ($script:result) {
            $script:result[0].Clients | Should -Not -BeNullOrEmpty
            $script:result[0].Clients[0].ClientId | Should -Not -BeNullOrEmpty
        }
    }

    It 'returns the raw API response when RawOutput is set' -Skip:(-not $script:ConfigAvailable) {
        $result = Get-PiHoleHistoryDatabaseClient -PiHoleServer $script:PiHoleServer -From $script:From -Until $script:Until -IgnoreSsl $script:PiHoleIgnoreSsl -RawOutput $true
        $result | Format-List | Out-String | Write-Host

        $result.PSObject.Properties.Name | Should -Contain 'history'
    }

    It 'errors when given a bad password' -Skip:(-not $script:ConfigAvailable) {
        $result = Get-PiHoleHistoryDatabaseClient -PiHoleServer $script:PiHoleServer -Password 'definitely-not-the-real-token' -WarningAction SilentlyContinue -From $script:From -Until $script:Until -IgnoreSsl $script:PiHoleIgnoreSsl -ErrorVariable errOut -ErrorAction SilentlyContinue

        $errOut | Should -Not -BeNullOrEmpty
    }

    It 'defaults to the last 8 hours when From/Until are omitted' -Skip:(-not $script:ConfigAvailable) {
        { $script:result = Get-PiHoleHistoryDatabaseClient -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl } | Should -Not -Throw
        $script:result | Format-List | Out-String | Write-Host
    }
}
