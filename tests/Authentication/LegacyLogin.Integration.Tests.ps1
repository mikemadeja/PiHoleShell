# Requires -Module Pester
#
# Integration tests that call a REAL Pi-hole server. Configure tests/IntegrationConfig.local.ps1
# (copy it from IntegrationConfig.example.ps1) before running. Tests are skipped automatically
# if that file is missing.
#
# The older way, without Connect-PiHole: every command is given -PiHoleServer and -Password (or
# $env:PIHOLESHELL_PASSWORD) and logs in and out on its own. The other integration tests use
# Connect-PiHole, so this file is what keeps the older way covered until it is deprecated, along
# with Get-PiHoleAuthStatus.Integration.Tests.ps1 and every "errors when given a bad password"
# test.

$script:ConfigAvailable = Test-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'IntegrationConfig.local.ps1')

Describe 'Logging in on every command, without Connect-PiHole (Integration)' -Tag 'Integration' {
    BeforeAll {
        Import-Module .\PiHoleShell\PiHoleShell.psm1 -Force

        $configPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'IntegrationConfig.local.ps1'
        if (Test-Path $configPath) {
            . $configPath
            $script:PiHoleServer = $PiHoleServer
            $script:PiHoleToken = $PiHoleToken
            $script:PiHoleIgnoreSsl = $PiHoleIgnoreSsl
        }

        $script:TestGroupName = 'PesterLegacyLoginGroup'
        $script:Login = @{ PiHoleServer = $script:PiHoleServer; Password = $script:PiHoleToken; IgnoreSsl = $script:PiHoleIgnoreSsl }

        if ($script:PiHoleServer) {
            # Defensive cleanup in case a previous failed run left the test group behind
            Remove-PiHoleGroup @script:Login -GroupName $script:TestGroupName -Confirm:$false -ErrorAction SilentlyContinue -WarningAction SilentlyContinue | Out-Null
        }
    }

    AfterAll {
        if ($script:PiHoleServer) {
            Remove-PiHoleGroup @script:Login -GroupName $script:TestGroupName -Confirm:$false -ErrorAction SilentlyContinue -WarningAction SilentlyContinue | Out-Null
        }
    }

    It 'is not connected' -Skip:(-not $script:ConfigAvailable) {
        InModuleScope PiHoleShell { $script:PiHoleSession } | Should -BeNullOrEmpty
    }

    It 'reads with -Password on each command' -Skip:(-not $script:ConfigAvailable) {
        Get-PiHoleInfoVersion @script:Login | Should -Not -BeNullOrEmpty
        Get-PiHoleStatsSummary @script:Login | Should -Not -BeNullOrEmpty
        Get-PiHoleDnsBlockingStatus @script:Login | Should -Not -BeNullOrEmpty
    }

    It 'creates, updates and removes a group with -Password on each command' -Skip:(-not $script:ConfigAvailable) {
        $created = New-PiHoleGroup @script:Login -GroupName $script:TestGroupName -Comment 'Pester legacy login test group' -Confirm:$false
        $updated = Update-PiHoleGroup @script:Login -GroupName $script:TestGroupName -Comment 'updated' -Confirm:$false
        $removed = Remove-PiHoleGroup @script:Login -GroupName $script:TestGroupName -Confirm:$false

        $created.Name | Should -Be $script:TestGroupName
        $updated.Comment | Should -Be 'updated'
        $removed | Should -Not -BeNullOrEmpty
        Get-PiHoleGroup @script:Login -GroupName $script:TestGroupName -WarningAction SilentlyContinue | Should -BeNullOrEmpty
    }

    It 'logs in with $env:PIHOLESHELL_PASSWORD when -Password is left out' -Skip:(-not $script:ConfigAvailable) {
        $savedEnvPassword = $env:PIHOLESHELL_PASSWORD
        $env:PIHOLESHELL_PASSWORD = $script:PiHoleToken
        try {
            $result = Get-PiHoleInfoVersion -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl
        }
        finally {
            $env:PIHOLESHELL_PASSWORD = $savedEnvPassword
        }

        $result | Should -Not -BeNullOrEmpty
    }

    It 'still keeps no session afterwards' -Skip:(-not $script:ConfigAvailable) {
        InModuleScope PiHoleShell { $script:PiHoleSession } | Should -BeNullOrEmpty
    }
}
