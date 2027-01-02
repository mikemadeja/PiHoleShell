# Requires -Module Pester
#
# Integration tests that call a REAL Pi-hole server. Configure tests/IntegrationConfig.local.ps1
# (copy it from IntegrationConfig.example.ps1) before running. Tests are skipped automatically
# if that file is missing.
#
# Connect-PiHole and Disconnect-PiHole against a real Pi-hole: reusing the session, logging in
# again once Pi-hole has ended it, and really ending it on Disconnect. Every session these tests
# end is one they opened themselves.

$script:ConfigAvailable = Test-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'IntegrationConfig.local.ps1')

Describe 'Connect-PiHole (Integration)' -Tag 'Integration' {
    BeforeAll {
        Import-Module .\PiHoleShell\PiHoleShell.psm1 -Force

        $configPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'IntegrationConfig.local.ps1'
        if (Test-Path $configPath) {
            . $configPath
            $script:PiHoleServer = $PiHoleServer
            $script:SecurePassword = ConvertTo-SecureString -String $PiHoleToken -AsPlainText -Force
            $script:PiHoleIgnoreSsl = $PiHoleIgnoreSsl
        }

        function Get-ConnectedSid {
            InModuleScope PiHoleShell { $script:PiHoleSession.Sid }
        }

        # Asks Pi-hole directly whether a sid is still a valid session.
        function Test-SidValid([string]$Sid) {
            $uri = '{0}/api/auth' -f $script:PiHoleServer.OriginalString.TrimEnd('/')
            $response = Invoke-RestMethod -Uri $uri -Method Get -Headers @{ sid = $Sid } -SkipCertificateCheck:$script:PiHoleIgnoreSsl -SkipHttpErrorCheck
            [bool]$response.session.valid
        }

        # Ends a session on the Pi-hole, as a timeout or the web interface would.
        function Stop-SidOnServer([string]$Sid) {
            $uri = '{0}/api/auth' -f $script:PiHoleServer.OriginalString.TrimEnd('/')
            Invoke-RestMethod -Uri $uri -Method Delete -Headers @{ sid = $Sid } -SkipCertificateCheck:$script:PiHoleIgnoreSsl | Out-Null
        }
    }

    AfterEach {
        Disconnect-PiHole
    }

    It 'logs in once, and commands then need neither -PiHoleServer nor -Password' -Skip:(-not $script:ConfigAvailable) {
        $result = Connect-PiHole -PiHoleServer $script:PiHoleServer -Password $script:SecurePassword -IgnoreSsl $script:PiHoleIgnoreSsl
        $sid = Get-ConnectedSid

        $version = Get-PiHoleInfoVersion
        $summary = Get-PiHoleStatsSummary

        $result.AutoReconnect | Should -BeTrue
        $version | Should -Not -BeNullOrEmpty
        $summary | Should -Not -BeNullOrEmpty
        Get-ConnectedSid | Should -Be $sid -Because 'every command should reuse the one session'
    }

    It 'reports the session from Get-PiHoleAuthStatus without showing its sid' -Skip:(-not $script:ConfigAvailable) {
        Connect-PiHole -PiHoleServer $script:PiHoleServer -Password $script:SecurePassword -IgnoreSsl $script:PiHoleIgnoreSsl | Out-Null

        $status = Get-PiHoleAuthStatus
        $status | Format-List | Out-String | Write-Host

        $status.Valid | Should -BeTrue
        $status.Sid | Should -BeNullOrEmpty
        $status.Csrf | Should -BeNullOrEmpty
    }

    It 'logs in again on its own once Pi-hole has ended the session' -Skip:(-not $script:ConfigAvailable) {
        Connect-PiHole -PiHoleServer $script:PiHoleServer -Password $script:SecurePassword -IgnoreSsl $script:PiHoleIgnoreSsl | Out-Null
        $oldSid = Get-ConnectedSid
        Stop-SidOnServer $oldSid

        (Get-PiHoleAuthStatus).Valid | Should -BeFalse -Because 'a status check reports the ended session, without logging in again'
        $version = Get-PiHoleInfoVersion -ErrorAction Stop

        $version | Should -Not -BeNullOrEmpty
        Get-ConnectedSid | Should -Not -Be $oldSid
        (Get-PiHoleAuthStatus).Valid | Should -BeTrue
    }

    It 'asks to run Connect-PiHole again with -NoAutoReconnect once Pi-hole has ended the session' -Skip:(-not $script:ConfigAvailable) {
        Connect-PiHole -PiHoleServer $script:PiHoleServer -Password $script:SecurePassword -IgnoreSsl $script:PiHoleIgnoreSsl -NoAutoReconnect | Out-Null
        $sid = Get-ConnectedSid
        Stop-SidOnServer $sid

        { Get-PiHoleInfoVersion -ErrorAction Stop } | Should -Throw '*session has expired. Run Connect-PiHole again*'
        Get-ConnectedSid | Should -Be $sid -Because 'it should not have logged in again'
    }

    It 'ends the session on the Pi-hole with Disconnect-PiHole' -Skip:(-not $script:ConfigAvailable) {
        Connect-PiHole -PiHoleServer $script:PiHoleServer -Password $script:SecurePassword -IgnoreSsl $script:PiHoleIgnoreSsl | Out-Null
        $sid = Get-ConnectedSid
        Test-SidValid $sid | Should -BeTrue

        Disconnect-PiHole

        Test-SidValid $sid | Should -BeFalse
        { Get-PiHoleInfoVersion -ErrorAction Stop } | Should -Throw '*No Pi-hole server given*'
    }

    It 'keeps no session when the login fails' -Skip:(-not $script:ConfigAvailable) {
        $bad = ConvertTo-SecureString -String 'definitely-not-the-real-token' -AsPlainText -Force

        Connect-PiHole -PiHoleServer $script:PiHoleServer -Password $bad -IgnoreSsl $script:PiHoleIgnoreSsl -ErrorVariable errOut -ErrorAction SilentlyContinue

        $errOut | Should -Not -BeNullOrEmpty
        Get-ConnectedSid | Should -BeNullOrEmpty
    }
}
