# Requires -Module Pester
Describe 'Connect-PiHole and Disconnect-PiHole' {
    BeforeAll {
        $env:PIHOLESHELL_SKIP_UPDATE_CHECK = '1'
        Import-Module .\PiHoleShell\PiHoleShell.psm1 -Force

        $server = 'http://pihole.local'
        $securePw = ConvertTo-SecureString -String 'pw' -AsPlainText -Force
        $secureWrongPw = ConvertTo-SecureString -String 'wrong' -AsPlainText -Force

        function New-Http401 {
            [Microsoft.PowerShell.Commands.HttpResponseException]::new(
                'Response status code does not indicate success: 401 (Unauthorized).',
                [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Unauthorized))
        }
    }

    BeforeEach {
        # A fake Pi-hole: logins hand out sid-1, sid-2, ...; a request with a sid that isn't in
        # ValidSids gets a 401, like an expired session. Every call is recorded as
        # "<Method> <host>/<path> sid=<sid>", in order.
        $script:Calls = [System.Collections.Generic.List[string]]::new()
        $script:ValidSids = [System.Collections.Generic.List[string]]::new()
        $script:LoginCount = 0
        $script:LoginPasswords = [System.Collections.Generic.List[string]]::new()
        $script:LoginFails = $false
        $script:RequestStatus = $null

        $script:SavedEnvPassword = $env:PIHOLESHELL_PASSWORD
        $env:PIHOLESHELL_PASSWORD = $null

        InModuleScope PiHoleShell { $script:PiHoleSession = $null }

        Mock -CommandName Invoke-RestMethod -ModuleName PiHoleShell -MockWith {
            $Url = [uri]([string]$Uri)
            $Path = $Url.AbsolutePath -replace '^/api/', ''
            $script:Calls.Add("$Method $($Url.Host)/$Path sid=$($Headers.sid)")

            if ($Path -eq 'auth' -and $Method -eq 'Post') {
                $script:LoginPasswords.Add(($Body | ConvertFrom-Json).password)
                if ($script:LoginFails) { throw 'Unauthorized' }
                $script:LoginCount++
                $Sid = "sid-$($script:LoginCount)"
                $script:ValidSids.Add($Sid)
                return @{ session = @{ sid = $Sid; valid = $true } }
            }
            if ($Path -eq 'auth' -and $Method -eq 'Delete') {
                $null = $script:ValidSids.Remove($Headers.sid)
                return
            }
            if ($Path -in 'info/client', 'info/login') {
                return @{ remote_addr = '192.0.2.10' }
            }
            if ($Headers.sid -notin $script:ValidSids) {
                throw (New-Http401)
            }
            if ($script:RequestStatus -eq 500) { throw 'Internal Server Error' }
            if ($Path -eq 'auth') {
                return @{ session = @{ valid = $true; sid = $Headers.sid } }
            }
            return @{ version = @{ core = @{ local = @{ version = 'v6' } } } }
        }
    }

    AfterEach {
        $env:PIHOLESHELL_PASSWORD = $script:SavedEnvPassword
        InModuleScope PiHoleShell { $script:PiHoleSession = $null }
    }

    Context 'without Connect-PiHole (the older way)' {
        It 'logs in and out around every command, as before' {
            Get-PiHoleInfoVersion -PiHoleServer $server -Password 'pw' -RawOutput $true | Out-Null
            Get-PiHoleInfoVersion -PiHoleServer $server -Password 'pw' -RawOutput $true | Out-Null

            $script:Calls | Should -Be @(
                'Post pihole.local/auth sid='
                'Get pihole.local/info/version sid=sid-1'
                'Delete pihole.local/auth sid=sid-1'
                'Post pihole.local/auth sid='
                'Get pihole.local/info/version sid=sid-2'
                'Delete pihole.local/auth sid=sid-2'
            )
        }

        It 'reports a missing server without sending anything' {
            { Get-PiHoleInfoVersion -Password 'pw' -ErrorAction Stop } | Should -Throw '*No Pi-hole server given*Connect-PiHole*'

            $script:Calls | Should -BeNullOrEmpty
        }
    }

    Context 'with Connect-PiHole' {
        It 'logs in once and reuses the session, without -PiHoleServer or -Password' {
            $result = Connect-PiHole -PiHoleServer $server -Password $securePw
            Get-PiHoleInfoVersion -RawOutput $true | Out-Null
            Get-PiHoleInfoVersion -RawOutput $true | Out-Null

            $result.PiHoleServer | Should -Be ([uri]$server)
            $result.AutoReconnect | Should -BeTrue
            $script:Calls | Should -Be @(
                'Post pihole.local/auth sid='
                'Get pihole.local/info/version sid=sid-1'
                'Get pihole.local/info/version sid=sid-1'
            )
        }

        It 'reuses the session for the same server given as <Name>' -TestCases @(
            @{ Name = 'a trailing slash'; Value = 'http://pihole.local/' }
            @{ Name = 'different case'; Value = 'HTTP://PiHole.Local' }
        ) {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            Get-PiHoleInfoVersion -PiHoleServer $Value -RawOutput $true | Out-Null

            $script:Calls[-1] | Should -Be 'Get pihole.local/info/version sid=sid-1'
            $script:LoginCount | Should -Be 1
        }

        It 'logs in and out on its own for a different server, leaving the session alone' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            Get-PiHoleInfoVersion -PiHoleServer 'http://other.local' -Password 'pw2' -RawOutput $true | Out-Null

            $script:Calls | Select-Object -Skip 1 | Should -Be @(
                'Post other.local/auth sid='
                'Get other.local/info/version sid=sid-2'
                'Delete other.local/auth sid=sid-2'
            )
            InModuleScope PiHoleShell { $script:PiHoleSession.Sid } | Should -Be 'sid-1'
        }

        It 'logs in and out on its own when a command is given its own -Password' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            Get-PiHoleInfoVersion -Password 'other-pw' -RawOutput $true -WarningAction SilentlyContinue | Out-Null

            $script:LoginPasswords[-1] | Should -Be 'other-pw'
            $script:Calls[-1] | Should -Be 'Delete pihole.local/auth sid=sid-2'
            InModuleScope PiHoleShell { $script:PiHoleSession.Sid } | Should -Be 'sid-1'
        }

        It 'warns once per Connect-PiHole when a command is given -Password for the connected server' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            $output = @(1..3 | ForEach-Object { Get-PiHoleInfoVersion -Password 'pw' -RawOutput $true 3>&1 })
            $output += @(Get-PiHoleAuthStatus -Password 'pw' 3>&1)

            $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
            $warnings.Count | Should -Be 1
            $warnings[0].Message | Should -BeLike '*-Password was given while connected to*Leave out -Password to use the session*'
        }

        It 'warns again after a new Connect-PiHole' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            Get-PiHoleInfoVersion -Password 'pw' -RawOutput $true -WarningAction SilentlyContinue | Out-Null
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null

            $output = @(Get-PiHoleInfoVersion -Password 'pw' -RawOutput $true 3>&1)

            @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }).Count | Should -Be 1
        }

        It 'warns from Get-PiHoleAuthStatus -Password too' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null

            $output = @(Get-PiHoleAuthStatus -Password 'pw' 3>&1)

            @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }).Count | Should -Be 1
        }

        It 'does not warn about -Password for <Name>' -TestCases @(
            @{ Name = 'a different server while connected'; Connect = $true; Target = 'http://other.local' }
            @{ Name = 'the same server when not connected'; Connect = $false; Target = 'http://pihole.local' }
        ) {
            if ($Connect) { Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null }

            $output = @(Get-PiHoleInfoVersion -PiHoleServer $Target -Password 'pw' -RawOutput $true 3>&1)

            @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }).Count | Should -Be 0
        }

        It 'applies -IgnoreSsl from Connect-PiHole to every command' {
            Connect-PiHole -PiHoleServer $server -Password $securePw -IgnoreSsl $true | Out-Null
            Get-PiHoleInfoVersion -RawOutput $true | Out-Null
            Get-PiHoleInfoClient -RawOutput $true | Out-Null

            Should -Invoke Invoke-RestMethod -ModuleName PiHoleShell -Times 2 -Exactly -Scope It -ParameterFilter {
                $Method -eq 'Get' -and $SkipCertificateCheck
            }
        }

        It 'applies -IgnoreSsl from Connect-PiHole to a command with its own -Password too' {
            Connect-PiHole -PiHoleServer $server -Password $securePw -IgnoreSsl $true | Out-Null

            Get-PiHoleInfoVersion -Password 'pw' -RawOutput $true -WarningAction SilentlyContinue | Out-Null
            Get-PiHoleAuthStatus -Password 'pw' -WarningAction SilentlyContinue | Out-Null

            # Connect-PiHole's login, then login, request and logout for each of the two commands:
            # every one of the 7 skips the certificate check.
            $script:Calls.Count | Should -Be 7
            Should -Invoke Invoke-RestMethod -ModuleName PiHoleShell -Times 7 -Exactly -Scope It -ParameterFilter { $SkipCertificateCheck }
        }

        It 'reports the session from Get-PiHoleAuthStatus, without another login' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            $status = Get-PiHoleAuthStatus

            $status.Valid | Should -BeTrue
            $script:Calls | Should -Be @(
                'Post pihole.local/auth sid='
                'Get pihole.local/auth sid=sid-1'
            )
        }

        It 'leaves the open session''s Sid and Csrf out of Get-PiHoleAuthStatus output' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null

            $status = Get-PiHoleAuthStatus

            $status.Sid | Should -BeNullOrEmpty
            $status.Csrf | Should -BeNullOrEmpty
            ($status | Out-String) | Should -Not -BeLike '*sid-1*'
        }

        It 'takes -Password only as a SecureString, refusing plain text' {
            { Connect-PiHole -PiHoleServer $server -Password 'pw' -ErrorAction Stop } | Should -Throw -ErrorId 'ParameterArgumentTransformationError,Connect-PiHole'

            $script:Calls | Should -BeNullOrEmpty
        }

        It 'falls back to $env:PIHOLESHELL_PASSWORD for an empty SecureString' {
            $env:PIHOLESHELL_PASSWORD = 'env-pw'

            Connect-PiHole -PiHoleServer $server -Password ([securestring]::new()) | Out-Null

            $script:LoginPasswords | Should -Be @('env-pw')
            InModuleScope PiHoleShell { $script:PiHoleSession.Password } | Should -BeNullOrEmpty
        }

        It 'keeps the current session when a new Connect-PiHole fails to log in' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            $script:LoginFails = $true

            { Connect-PiHole -PiHoleServer $server -Password $secureWrongPw -ErrorAction Stop } | Should -Throw '*Unauthorized*'

            InModuleScope PiHoleShell { $script:PiHoleSession.Sid } | Should -Be 'sid-1'
            $script:Calls | Should -Not -Contain 'Delete pihole.local/auth sid=sid-1'
        }

        It 'replaces the session when run again, logging out of the old one' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null

            $script:Calls | Should -Be @(
                'Post pihole.local/auth sid='
                'Post pihole.local/auth sid='
                'Delete pihole.local/auth sid=sid-1'
            )
            InModuleScope PiHoleShell { $script:PiHoleSession.Sid } | Should -Be 'sid-2'
        }
    }

    Context 'when the session expires' {
        It 'logs in again with the Connect-PiHole password and retries once' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            $script:ValidSids.Clear()

            $result = Get-PiHoleInfoVersion -RawOutput $true
            Get-PiHoleInfoVersion -RawOutput $true | Out-Null

            $result | Should -Not -BeNullOrEmpty
            $script:LoginPasswords | Should -Be @('pw', 'pw')
            $script:Calls | Should -Be @(
                'Post pihole.local/auth sid='
                'Get pihole.local/info/version sid=sid-1'
                'Post pihole.local/auth sid='
                'Get pihole.local/info/version sid=sid-2'
                'Get pihole.local/info/version sid=sid-2'
            )
        }

        It 'keeps the password only as a read-only SecureString copy' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null

            $stored = InModuleScope PiHoleShell { $script:PiHoleSession.Password }
            $stored | Should -BeOfType [securestring]
            [object]::ReferenceEquals($stored, $securePw) | Should -BeFalse
            $stored.IsReadOnly() | Should -BeTrue
        }

        It 'still logs in again after the caller clears its SecureString' {
            $callerPw = ConvertTo-SecureString -String 'pw' -AsPlainText -Force
            Connect-PiHole -PiHoleServer $server -Password $callerPw | Out-Null
            $callerPw.Clear()
            $script:ValidSids.Clear()

            Get-PiHoleInfoVersion -RawOutput $true -ErrorAction Stop | Should -Not -BeNullOrEmpty
            $script:LoginPasswords | Should -Be @('pw', 'pw')
        }

        It 'still logs in again after the caller disposes its SecureString' {
            $callerPw = ConvertTo-SecureString -String 'pw' -AsPlainText -Force
            Connect-PiHole -PiHoleServer $server -Password $callerPw | Out-Null
            $callerPw.Dispose()
            $script:ValidSids.Clear()

            Get-PiHoleInfoVersion -RawOutput $true -ErrorAction Stop | Should -Not -BeNullOrEmpty
            $script:LoginPasswords | Should -Be @('pw', 'pw')
        }

        It 'reads $env:PIHOLESHELL_PASSWORD again instead of keeping a copy' {
            $env:PIHOLESHELL_PASSWORD = 'env-1'
            Connect-PiHole -PiHoleServer $server | Out-Null
            $env:PIHOLESHELL_PASSWORD = 'env-2'
            $script:ValidSids.Clear()

            Get-PiHoleInfoVersion -RawOutput $true | Out-Null

            InModuleScope PiHoleShell { $script:PiHoleSession.Password } | Should -BeNullOrEmpty
            $script:LoginPasswords | Should -Be @('env-1', 'env-2')
        }

        It 'asks to run Connect-PiHole again with -NoAutoReconnect, keeping no password' {
            $result = Connect-PiHole -PiHoleServer $server -Password $securePw -NoAutoReconnect
            $script:ValidSids.Clear()

            { Get-PiHoleInfoVersion -RawOutput $true -ErrorAction Stop } | Should -Throw '*session has expired. Run Connect-PiHole again*'

            $result.AutoReconnect | Should -BeFalse
            InModuleScope PiHoleShell { $script:PiHoleSession.Password } | Should -BeNullOrEmpty
            $script:LoginCount | Should -Be 1
        }

        It 'reports a failed login again clearly' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            $script:ValidSids.Clear()
            $script:LoginFails = $true

            { Get-PiHoleInfoVersion -RawOutput $true -ErrorAction Stop } | Should -Throw '*logging in again failed (Unauthorized). Run Connect-PiHole again*'
        }

        It 'retries only once when the new session is rejected too' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            $script:ValidSids.Clear()
            # Logins still succeed, but no sid is ever accepted.
            Mock -CommandName Invoke-RestMethod -ModuleName PiHoleShell -ParameterFilter { $Method -eq 'Get' } -MockWith {
                $script:Calls.Add("Get rejected sid=$($Headers.sid)")
                throw (New-Http401)
            }

            { Get-PiHoleInfoVersion -RawOutput $true -ErrorAction Stop } | Should -Throw

            $script:Calls | Where-Object { $_ -like 'Get rejected*' } | Should -Be @('Get rejected sid=sid-1', 'Get rejected sid=sid-2')
            $script:LoginCount | Should -Be 2
        }

        It 'does not retry an error other than 401' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            $script:RequestStatus = 500

            { Get-PiHoleInfoVersion -RawOutput $true -ErrorAction Stop } | Should -Throw '*Internal Server Error*'

            $script:LoginCount | Should -Be 1
            ($script:Calls | Where-Object { $_ -like 'Get *' }).Count | Should -Be 1
        }

        It 'reports an expired session from Get-PiHoleAuthStatus as Valid = False, without logging in again, <Name>' -TestCases @(
            @{ Name = 'with AutoReconnect'; NoAutoReconnect = $false }
            @{ Name = 'with -NoAutoReconnect'; NoAutoReconnect = $true }
        ) {
            Connect-PiHole -PiHoleServer $server -Password $securePw -NoAutoReconnect:$NoAutoReconnect | Out-Null
            $script:ValidSids.Clear()

            $status = Get-PiHoleAuthStatus -ErrorAction Stop

            $status.Valid | Should -BeFalse
            $script:LoginCount | Should -Be 1
        }

        It 'reports the new session from Get-PiHoleAuthStatus after another command logged in again' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            $script:ValidSids.Clear()
            Get-PiHoleInfoVersion -RawOutput $true | Out-Null

            $status = Get-PiHoleAuthStatus

            $status.Valid | Should -BeTrue
            $script:Calls[-1] | Should -Be 'Get pihole.local/auth sid=sid-2'
        }
    }

    Context 'Disconnect-PiHole' {
        It 'logs out, forgets the session and the password, and commands need -PiHoleServer again' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            Disconnect-PiHole

            $script:Calls[-1] | Should -Be 'Delete pihole.local/auth sid=sid-1'
            InModuleScope PiHoleShell { $script:PiHoleSession } | Should -BeNullOrEmpty
            { Get-PiHoleInfoVersion -ErrorAction Stop } | Should -Throw '*No Pi-hole server given*'
        }

        It 'does nothing when not connected' {
            { Disconnect-PiHole -ErrorAction Stop } | Should -Not -Throw

            $script:Calls | Should -BeNullOrEmpty
        }

        It 'forgets the session even when the logout request fails' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            Mock -CommandName Invoke-RestMethod -ModuleName PiHoleShell -ParameterFilter { $Method -eq 'Delete' } -MockWith { throw 'Connection refused' }

            $output = @(Disconnect-PiHole 3>&1)

            InModuleScope PiHoleShell { $script:PiHoleSession } | Should -BeNullOrEmpty
            @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }).Count | Should -Be 1 -Because 'a real failure to log out is still worth a warning'
        }

        It 'does not warn when Pi-hole has already ended the session' {
            Connect-PiHole -PiHoleServer $server -Password $securePw | Out-Null
            $script:ValidSids.Clear()
            Mock -CommandName Invoke-RestMethod -ModuleName PiHoleShell -ParameterFilter { $Method -eq 'Delete' } -MockWith { throw (New-Http401) }

            $output = @(Disconnect-PiHole 3>&1)

            InModuleScope PiHoleShell { $script:PiHoleSession } | Should -BeNullOrEmpty
            @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }) | Should -BeNullOrEmpty
        }
    }
}
