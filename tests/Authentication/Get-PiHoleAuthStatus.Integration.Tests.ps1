# Requires -Module Pester
#
# Integration tests that call a REAL Pi-hole server. Configure tests/IntegrationConfig.local.ps1
# (copy it from IntegrationConfig.example.ps1) before running. Tests are skipped automatically
# if that file is missing.

$script:ConfigAvailable = Test-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'IntegrationConfig.local.ps1')

Describe 'Get-PiHoleAuthStatus (Integration)' -Tag 'Integration' {
    BeforeAll {
        Import-Module .\PiHoleShell\PiHoleShell.psm1 -Force

        $configPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'IntegrationConfig.local.ps1'
        if (Test-Path $configPath) {
            . $configPath
            $script:PiHoleServer = $PiHoleServer
            $script:PiHoleToken = $PiHoleToken
            $script:PiHoleIgnoreSsl = $PiHoleIgnoreSsl
        }
    }

    It 'returns a valid session when given a real password' -Skip:(-not $script:ConfigAvailable) {
        $result = Get-PiHoleAuthStatus -PiHoleServer $script:PiHoleServer -Password $script:PiHoleToken -IgnoreSsl $script:PiHoleIgnoreSsl
        $result | Format-List | Out-String | Write-Host

        $result | Should -Not -BeNullOrEmpty
        $result.Valid | Should -BeTrue
    }

    # This test server requires a login for API clients, so calling with no password at all is
    # expected to fail - this still exercises the real anonymous-check code path. A Pi-hole
    # configured to skip auth for trusted local clients would instead return a valid session here.
    It 'errors when called with no password and the server requires login' -Skip:(-not $script:ConfigAvailable) {
        # The anonymous check only happens when the environment variable is unset too.
        $savedEnvPassword = $env:PIHOLESHELL_PASSWORD
        $env:PIHOLESHELL_PASSWORD = $null
        try {
            $result = Get-PiHoleAuthStatus -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl -ErrorVariable errOut -ErrorAction SilentlyContinue
        }
        finally {
            $env:PIHOLESHELL_PASSWORD = $savedEnvPassword
        }

        $errOut | Should -Not -BeNullOrEmpty
    }

    It 'logs in with $env:PIHOLESHELL_PASSWORD when -Password is left out' -Skip:(-not $script:ConfigAvailable) {
        $savedEnvPassword = $env:PIHOLESHELL_PASSWORD
        $env:PIHOLESHELL_PASSWORD = $script:PiHoleToken
        try {
            $result = Get-PiHoleAuthStatus -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl
        }
        finally {
            $env:PIHOLESHELL_PASSWORD = $savedEnvPassword
        }

        $result.Valid | Should -BeTrue
    }

    It 'returns the raw API response when RawOutput is set' -Skip:(-not $script:ConfigAvailable) {
        $result = Get-PiHoleAuthStatus -PiHoleServer $script:PiHoleServer -Password $script:PiHoleToken -IgnoreSsl $script:PiHoleIgnoreSsl -RawOutput $true
        $result | Format-List | Out-String | Write-Host

        $result.PSObject.Properties.Name | Should -Contain 'session'
    }

    It 'errors when given a bad password' -Skip:(-not $script:ConfigAvailable) {
        $result = Get-PiHoleAuthStatus -PiHoleServer $script:PiHoleServer -Password 'definitely-not-the-real-token' -IgnoreSsl $script:PiHoleIgnoreSsl -ErrorVariable errOut -ErrorAction SilentlyContinue

        $errOut | Should -Not -BeNullOrEmpty
    }
}
