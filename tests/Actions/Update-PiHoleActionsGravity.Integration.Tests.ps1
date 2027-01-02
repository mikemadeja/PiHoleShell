# Requires -Module Pester
#
# Integration tests that call a REAL Pi-hole server. Configure tests/IntegrationConfig.local.ps1
# (copy it from IntegrationConfig.example.ps1) before running. Tests are skipped automatically
# if that file is missing.
#
# NOTE: this actually runs `pihole -g` on the target server (rebuilds the gravity/adlists),
# which can take anywhere from several seconds to a few minutes depending on adlist size.

# Config availability must be known at discovery time so the -Skip parameter on each It block
# (evaluated during discovery, before BeforeAll runs) sees the correct value.
$script:ConfigAvailable = Test-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'IntegrationConfig.local.ps1')

Describe 'Update-PiHoleActionsGravity (Integration)' -Tag 'Integration' {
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
    }

    AfterAll {
        Disconnect-PiHole
    }

    It 'runs a gravity update and returns a formatted object' -Skip:(-not $script:ConfigAvailable) {
        $result = Update-PiHoleActionsGravity -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl -Confirm:$false
        $result | Format-List | Out-String | Write-Host

        $result | Should -Not -BeNullOrEmpty
        $result.Status | Should -Be "Completed"
    }

    It 'runs a gravity update and returns the raw API response' -Skip:(-not $script:ConfigAvailable) {
        $result = Update-PiHoleActionsGravity -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl -RawOutput $true -Confirm:$false
        Write-Host "RawOutput: [$result]"

        $result | Should -Not -BeNullOrEmpty
    }

    It 'reports a clear error when a gravity update is already running' -Skip:(-not $script:ConfigAvailable) {
        # FTL v6.8+ refuses a second concurrent run with 409. Start one in the background, give it
        # a moment to get going, then try another.
        $moduleRoot = (Resolve-Path .\PiHoleShell\PiHoleShell.psm1).Path
        $job = Start-ThreadJob -ArgumentList $moduleRoot, $script:PiHoleServer, $script:PiHoleToken, $script:PiHoleIgnoreSsl -ScriptBlock {
            param($ModulePath, $Server, $Token, $IgnoreSsl)
            Import-Module $ModulePath -Force
            Update-PiHoleActionsGravity -PiHoleServer $Server -Password $Token -IgnoreSsl $IgnoreSsl -Confirm:$false
        }
        try {
            Start-Sleep -Seconds 2
            $result = Update-PiHoleActionsGravity -PiHoleServer $script:PiHoleServer -IgnoreSsl $script:PiHoleIgnoreSsl -Confirm:$false -ErrorVariable errOut -ErrorAction SilentlyContinue
            Write-Host "Error: [$($errOut[-1])]"

            $result | Should -BeNullOrEmpty
            "$($errOut[-1])" | Should -Be 'Gravity is already running'
        }
        finally {
            # Let the background run finish so it doesn't collide with later tests
            $job | Wait-Job -Timeout 600 | Receive-Job -ErrorAction SilentlyContinue | Out-Null
            $job | Remove-Job -Force
        }
    }

    It 'errors when given a bad password' -Skip:(-not $script:ConfigAvailable) {
        $result = Update-PiHoleActionsGravity -PiHoleServer $script:PiHoleServer -Password 'definitely-not-the-real-token' -WarningAction SilentlyContinue -IgnoreSsl $script:PiHoleIgnoreSsl -Confirm:$false -ErrorVariable errOut -ErrorAction SilentlyContinue
        Write-Host "Error ($($errOut.Count) entries, showing last): [$($errOut[-1])]"

        $errOut | Should -Not -BeNullOrEmpty
    }
}
