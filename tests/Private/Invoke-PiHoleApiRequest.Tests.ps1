# Requires -Module Pester
Describe 'Invoke-PiHoleApiRequest' {
    BeforeAll {
        # Dot-sourced directly with the real login (Request-PiHoleAuth) and logout
        # (Remove-PiHoleCurrentAuthSession, in Misc.ps1), so only the HTTP layer is mocked and the
        # tests see the actual order of login, request and logout.
        . .\PiHoleShell\Private\Invoke-PiHoleApiRequest.ps1
        . .\PiHoleShell\Private\Misc.ps1
        . .\PiHoleShell\Private\Session.ps1
        . .\PiHoleShell\Public\Authentication\Request-PiHoleAuth.ps1

        $server = [uri]'http://pihole.local'
    }

    BeforeEach {
        # Every HTTP call is recorded as "<Method> <path> sid=<sid>", in the order it was made.
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        $script:LoginFails = $false
        $script:RequestFails = $false
        $script:LoginPassword = $null

        # Each test sets the environment variable itself, so a value from the machine running
        # the tests can't leak in.
        $script:SavedEnvPassword = $env:PIHOLESHELL_PASSWORD
        $env:PIHOLESHELL_PASSWORD = $null

        Mock -CommandName Invoke-RestMethod -MockWith {
            $path = ([string]$Uri) -replace '^http://pihole\.local/api/', ''
            $script:Calls.Add("$Method $path sid=$($Headers.sid)")

            if ($path -eq 'auth' -and $Method -eq 'Post') {
                $script:LoginPassword = ($Body | ConvertFrom-Json).password
                if ($script:LoginFails) { throw 'Unauthorized' }
                return @{ session = @{ sid = 'test-sid' } }
            }
            if ($path -eq 'auth') {
                return
            }
            if ($script:RequestFails) { throw 'Request failed' }
            return @{ version = 'v6' }
        }
    }

    AfterEach {
        $env:PIHOLESHELL_PASSWORD = $script:SavedEnvPassword
    }

    It 'logs in, sends the request with that session, then logs out - in that order' {
        $result = Invoke-PiHoleApiRequest -PiHoleServer $server -Password 'pw' -Endpoint 'info/version'

        $result.version | Should -Be 'v6'
        $script:Calls | Should -Be @(
            'Post auth sid='
            'Get info/version sid=test-sid'
            'Delete auth sid=test-sid'
        )
    }

    It 'builds the same URLs when the server is given with a trailing slash' {
        Invoke-PiHoleApiRequest -PiHoleServer ([uri]'http://pihole.local/') -Password 'pw' -Endpoint '/info/version' | Out-Null

        Should -Invoke Invoke-RestMethod -Times 0 -Exactly -ParameterFilter { ([string]$Uri) -match '//api' }
        $script:Calls | Should -Be @(
            'Post auth sid='
            'Get info/version sid=test-sid'
            'Delete auth sid=test-sid'
        )
    }

    It 'still logs out when the request fails, and passes the error on' {
        $script:RequestFails = $true

        { Invoke-PiHoleApiRequest -PiHoleServer $server -Password 'pw' -Endpoint 'info/version' } | Should -Throw 'Request failed'

        $script:Calls | Should -Be @(
            'Post auth sid='
            'Get info/version sid=test-sid'
            'Delete auth sid=test-sid'
        )
    }

    It 'stops after a failed login, without sending the request or a logout' {
        $script:LoginFails = $true

        { Invoke-PiHoleApiRequest -PiHoleServer $server -Password 'wrong' -Endpoint 'info/version' } | Should -Throw 'Unauthorized'

        $script:Calls | Should -Be @('Post auth sid=')
    }

    It 'passes Method and Body through, and leaves ContentType off a Form upload' {
        Invoke-PiHoleApiRequest -PiHoleServer $server -Password 'pw' -Endpoint 'groups' -Method 'Post' -Body '{"name":"g"}' | Out-Null
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Post' -and $Body -eq '{"name":"g"}' -and $ContentType -eq 'application/json'
        }

        Invoke-PiHoleApiRequest -PiHoleServer $server -Password 'pw' -Endpoint 'teleporter' -Method 'Post' -Form @{ file = 'x' } | Out-Null
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Form.file -eq 'x' -and -not $ContentType
        }
    }

    It 'logs in with $env:PIHOLESHELL_PASSWORD when -Password is left out' {
        $env:PIHOLESHELL_PASSWORD = 'from-env'

        $result = Invoke-PiHoleApiRequest -PiHoleServer $server -Endpoint 'info/version'

        $result.version | Should -Be 'v6'
        $script:LoginPassword | Should -Be 'from-env'
    }

    It 'prefers -Password over $env:PIHOLESHELL_PASSWORD' {
        $env:PIHOLESHELL_PASSWORD = 'from-env'

        Invoke-PiHoleApiRequest -PiHoleServer $server -Password 'pw' -Endpoint 'info/version' | Out-Null

        $script:LoginPassword | Should -Be 'pw'
    }

    It 'errors without sending anything when there is no -Password and no environment variable' {
        { Invoke-PiHoleApiRequest -PiHoleServer $server -Endpoint 'info/version' } | Should -Throw '*PIHOLESHELL_PASSWORD*'

        $script:Calls | Should -BeNullOrEmpty
    }

    # On Windows, setting an environment variable to '' usually deletes it, so the empty case
    # may really test an unset variable. It's still the value people would type.
    It 'errors without sending anything when $env:PIHOLESHELL_PASSWORD is <Name>' -TestCases @(
        @{ Name = 'empty'; Value = '' }
        @{ Name = 'only spaces'; Value = '   ' }
        @{ Name = 'only a tab and a newline'; Value = "`t`n" }
    ) {
        $env:PIHOLESHELL_PASSWORD = $Value

        { Invoke-PiHoleApiRequest -PiHoleServer $server -Endpoint 'info/version' } | Should -Throw '*PIHOLESHELL_PASSWORD*'

        $script:Calls | Should -BeNullOrEmpty
    }

    It 'errors without sending anything when -Password is <Name> and there is no environment variable' -TestCases @(
        @{ Name = 'empty'; Value = '' }
        @{ Name = 'only spaces'; Value = '   ' }
    ) {
        { Invoke-PiHoleApiRequest -PiHoleServer $server -Password $Value -Endpoint 'info/version' } | Should -Throw '*PIHOLESHELL_PASSWORD*'

        $script:Calls | Should -BeNullOrEmpty
    }

    It 'falls back to $env:PIHOLESHELL_PASSWORD when -Password is <Name>' -TestCases @(
        @{ Name = 'empty'; Value = '' }
        @{ Name = 'only spaces'; Value = '   ' }
    ) {
        $env:PIHOLESHELL_PASSWORD = 'from-env'

        Invoke-PiHoleApiRequest -PiHoleServer $server -Password $Value -Endpoint 'info/version' | Out-Null

        $script:LoginPassword | Should -Be 'from-env'
    }

    It 'sends a password with spaces around it unchanged' {
        $env:PIHOLESHELL_PASSWORD = ' from-env '

        Invoke-PiHoleApiRequest -PiHoleServer $server -Endpoint 'info/version' | Out-Null

        $script:LoginPassword | Should -Be ' from-env '
    }
}
