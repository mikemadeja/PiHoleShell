# Requires -Module Pester
#
# Commands that first look something up with another PiHoleShell command (the groups, or whether
# the item already exists) must stop when that lookup fails. Otherwise they carry on with an
# empty result, try to log in again, and report a misleading error such as
# "Cannot find Default on ...! Please use Get-PiHoleGroup to list all groups" for what was really
# a wrong password. The HTTP layer is mocked, so this needs no Pi-hole.

Describe 'Nested lookups stop on a failed login: <Name>' -ForEach @(
    @{ Name = 'Get-PiHoleClient'; Params = @{} }
    @{ Name = 'New-PiHoleClient'; Params = @{ Client = '192.0.2.1' } }
    @{ Name = 'Update-PiHoleClient'; Params = @{ Client = '192.0.2.1'; Comment = 'test' } }
    @{ Name = 'Get-PiHoleDomain'; Params = @{} }
    @{ Name = 'New-PiHoleDomain'; Params = @{ Domain = 'test.example.com'; Type = 'Allow'; Kind = 'Exact' } }
    @{ Name = 'Update-PiHoleDomain'; Params = @{ Domain = 'test.example.com'; Type = 'Allow'; Kind = 'Exact'; Comment = 'test' } }
    @{ Name = 'New-PiHoleGroup'; Params = @{ GroupName = 'test' } }
    @{ Name = 'Update-PiHoleGroup'; Params = @{ GroupName = 'test'; Comment = 'test' } }
    @{ Name = 'Remove-PiHoleGroup'; Params = @{ GroupName = 'test' } }
    @{ Name = 'Get-PiHoleList'; Params = @{} }
    @{ Name = 'Add-PiHoleList'; Params = @{ Address = 'https://example.com/list.txt'; Type = 'Block' } }
    @{ Name = 'Update-PiHoleList'; Params = @{ Address = 'https://example.com/list.txt'; Type = 'Block'; Comment = 'test' } }
) {
    BeforeAll {
        $env:PIHOLESHELL_SKIP_UPDATE_CHECK = 1
        Import-Module (Join-Path $PSScriptRoot '..\..\PiHoleShell\PiHoleShell.psm1') -Force

        $script:AllParams = @{ PiHoleServer = 'http://pihole.local'; Password = 'wrong' } + $Params
        if ((Get-Command -Name $Name -Module PiHoleShell).Parameters.ContainsKey('Confirm')) {
            $script:AllParams.Confirm = $false
        }
    }

    BeforeEach {
        # Every login is refused with a 401, like a wrong password.
        Mock -CommandName Invoke-RestMethod -ModuleName PiHoleShell -MockWith {
            throw [Microsoft.PowerShell.Commands.HttpResponseException]::new(
                'Response status code does not indicate success: 401 (Unauthorized).',
                [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Unauthorized))
        }
    }

    It 'tries to log in once and reports the failed login, not a missing item' {
        # 2>&1 with -ErrorAction Continue: the errors the caller actually sees (-ErrorVariable
        # would also collect the nested ones).
        $output = & $Name @script:AllParams -ErrorAction Continue -WarningAction SilentlyContinue 2>&1
        $errors = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })

        Should -Invoke Invoke-RestMethod -ModuleName PiHoleShell -Times 1 -Exactly -Scope It -ParameterFilter {
            $Method -eq 'Post' -and "$Uri" -like '*/api/auth'
        } -Because 'a failed lookup should stop the command before it logs in again'
        $errors.Count | Should -Be 1
        $errors[0].Exception.Message | Should -BeLike '*401*'
        $errors[0].Exception.Message | Should -Not -BeLike '*Cannot find*'
    }
}

Describe 'Group existence checks do not warn about a group that does not exist yet' {
    BeforeAll {
        $env:PIHOLESHELL_SKIP_UPDATE_CHECK = 1
        Import-Module (Join-Path $PSScriptRoot '..\..\PiHoleShell\PiHoleShell.psm1') -Force
    }

    BeforeEach {
        Mock -CommandName Invoke-RestMethod -ModuleName PiHoleShell -MockWith {
            if ($Method -eq 'Post' -and "$Uri" -like '*/api/auth') { return @{ session = @{ sid = 'test-sid' } } }
            if ($Method -eq 'Get' -and "$Uri" -like '*/api/groups*') { return @{ groups = @() } }
            return @{ groups = @(@{ name = 'NewGroup'; comment = $null; enabled = $true; id = 1; date_added = 0; date_modified = 0 }) }
        }
    }

    It 'New-PiHoleGroup creates a new group without a "Did not find" warning' {
        $output = New-PiHoleGroup -PiHoleServer 'http://pihole.local' -Password 'pw' -GroupName 'NewGroup' -Confirm:$false 3>&1

        @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }) | Should -BeNullOrEmpty
        Should -Invoke Invoke-RestMethod -ModuleName PiHoleShell -Times 1 -Exactly -Scope It -ParameterFilter {
            $Method -eq 'Post' -and "$Uri" -like '*/api/groups'
        }
    }

    It 'Update-PiHoleGroup reports a missing group once, as an error, without a warning as well' {
        $output = Update-PiHoleGroup -PiHoleServer 'http://pihole.local' -Password 'pw' -GroupName 'Missing' -Comment 'x' -Confirm:$false -ErrorAction Continue 3>&1 2>&1

        @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }) | Should -BeNullOrEmpty
        @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }).Count | Should -Be 1
    }
}
