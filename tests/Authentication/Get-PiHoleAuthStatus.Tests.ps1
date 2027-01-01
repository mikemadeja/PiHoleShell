# Requires -Module Pester
Describe 'Get-PiHoleAuthStatus' {
    BeforeAll {
        # Dot-sourced with the real Request-PiHoleAuth, so only the HTTP layer is mocked and the
        # environment variable fallback is exercised for real.
        . .\PiHoleShell\Public\Authentication\Get-PiHoleAuthStatus.ps1
        . .\PiHoleShell\Public\Authentication\Request-PiHoleAuth.ps1
        . .\PiHoleShell\Private\Misc.ps1
        . .\PiHoleShell\Private\Session.ps1

        $server = [uri]'http://pihole.local'
    }

    BeforeEach {
        $script:LoginPassword = $null
        $script:StatusSid = $null

        # Each test sets the environment variable itself, so a value from the machine running
        # the tests can't leak in.
        $script:SavedEnvPassword = $env:PIHOLESHELL_PASSWORD
        $env:PIHOLESHELL_PASSWORD = $null

        $script:LoginFails = $false

        Mock -CommandName Invoke-RestMethod -MockWith {
            if ($Method -eq 'Post') {
                if ($script:LoginFails) { throw 'Unauthorized' }
                $script:LoginPassword = ($Body | ConvertFrom-Json).password
                return @{ session = @{ sid = 'test-sid' } }
            }
            if ($Method -eq 'Get') {
                $script:StatusSid = $Headers.sid
                return @{ session = @{ valid = $true } }
            }
        }
    }

    AfterEach {
        $env:PIHOLESHELL_PASSWORD = $script:SavedEnvPassword
    }

    It 'checks anonymously when there is no -Password and no environment variable' {
        $result = Get-PiHoleAuthStatus -PiHoleServer $server

        $script:LoginPassword | Should -BeNullOrEmpty
        $script:StatusSid | Should -BeNullOrEmpty
        $result.Valid | Should -BeTrue
    }

    It 'logs in with $env:PIHOLESHELL_PASSWORD when -Password is left out' {
        $env:PIHOLESHELL_PASSWORD = 'env-password'

        Get-PiHoleAuthStatus -PiHoleServer $server | Out-Null

        $script:LoginPassword | Should -Be 'env-password'
        $script:StatusSid | Should -Be 'test-sid'
    }

    It 'prefers -Password over $env:PIHOLESHELL_PASSWORD' {
        $env:PIHOLESHELL_PASSWORD = 'env-password'

        Get-PiHoleAuthStatus -PiHoleServer $server -Password 'param-password' | Out-Null

        $script:LoginPassword | Should -Be 'param-password'
    }

    It 'checks anonymously when $env:PIHOLESHELL_PASSWORD is only spaces' {
        $env:PIHOLESHELL_PASSWORD = '   '

        Get-PiHoleAuthStatus -PiHoleServer $server | Out-Null

        $script:LoginPassword | Should -BeNullOrEmpty
        $script:StatusSid | Should -BeNullOrEmpty
    }

    It 'reports a failed login once, without going on to the anonymous check' {
        $script:LoginFails = $true

        # 2>&1 rather than -ErrorVariable: -ErrorVariable also collects the error records of the
        # calls nested inside the function, while this is what the user sees - one error, no object.
        # -ErrorAction Continue because Azure Pipelines runs with $ErrorActionPreference = 'Stop',
        # which would turn that one error into an exception before 2>&1 can capture it.
        $output = @(Get-PiHoleAuthStatus -PiHoleServer $server -Password 'wrong' -ErrorAction Continue 2>&1)

        $output.Count | Should -Be 1
        $output[0] | Should -BeOfType [System.Management.Automation.ErrorRecord]
        $output[0].Exception.Message | Should -Be 'Unauthorized'
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly -ParameterFilter { $Method -eq 'Get' }
    }

    It 'calls /api/auth without a double slash when the server has a trailing slash' {
        Get-PiHoleAuthStatus -PiHoleServer ([uri]'http://pihole.local/') | Out-Null

        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { ([string]$Uri) -eq 'http://pihole.local/api/auth' }
    }

    It 'logs out of the session it opened' {
        $env:PIHOLESHELL_PASSWORD = 'env-password'

        Get-PiHoleAuthStatus -PiHoleServer $server | Out-Null

        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Method -eq 'Delete' -and $Headers.sid -eq 'test-sid' }
    }
}
