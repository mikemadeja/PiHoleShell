# Requires -Module Pester
#
# Checks that every exported command with a -Password parameter logs in with:
#  - $env:PIHOLESHELL_PASSWORD when -Password is left out, and
#  - -Password when it is passed, even with the environment variable set.
# The HTTP layer is mocked, so this needs no Pi-hole. New commands are picked up automatically.

BeforeDiscovery {
    $env:PIHOLESHELL_SKIP_UPDATE_CHECK = 1
    Import-Module (Join-Path $PSScriptRoot '..\..\PiHoleShell\PiHoleShell.psm1') -Force
    $script:Commands = (Get-Module PiHoleShell).ExportedFunctions.Values |
        Where-Object { $_.Parameters.ContainsKey('Password') } |
        Sort-Object Name |
        ForEach-Object { @{ Name = $_.Name } }
}

Describe 'Password source for <Name>' -ForEach $script:Commands {
    BeforeAll {
        $env:PIHOLESHELL_SKIP_UPDATE_CHECK = 1
        Import-Module (Join-Path $PSScriptRoot '..\..\PiHoleShell\PiHoleShell.psm1') -Force

        $teleporterFile = Join-Path $TestDrive 'teleporter.zip'
        Set-Content -Path $teleporterFile -Value 'zip'

        # Values for commands whose own input checks run before they log in. A new command that
        # needs one fails "should log in" below with its error, which says what to add here.
        $overrides = @{
            'Add-PiHoleDnsRecord'          = @{ IPv4Address = '192.0.2.1' }
            'Remove-PiHoleDnsRecord'       = @{ IPv4Address = '192.0.2.1' }
            'Get-PiHoleTeleporterDownload' = @{ FolderPath = "$TestDrive"; FileName = 'teleporter.zip' }
            'Import-PiHoleTeleporter'      = @{ FilePath = $teleporterFile }
            'Update-PiHoleClient'          = @{ Comment = 'test' }
            'Update-PiHoleDomain'          = @{ Comment = 'test' }
            'Update-PiHoleList'            = @{ Comment = 'test' }
        }

        # Generic values for the command's other mandatory parameters, then any overrides.
        $command = Get-Command -Name $Name -Module PiHoleShell
        $set = @($command.ParameterSets | Where-Object IsDefault)[0]
        if (-not $set) { $set = $command.ParameterSets[0] }

        $script:Params = @{ PiHoleServer = 'http://pihole.local' }
        foreach ($param in $set.Parameters | Where-Object { $_.IsMandatory -and $_.Name -ne 'PiHoleServer' }) {
            $validSet = $command.Parameters[$param.Name].Attributes |
                Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] }
            $type = $param.ParameterType
            $script:Params[$param.Name] = if ($validSet) { $validSet.ValidValues[0] }
            elseif ($type -eq [string[]]) { @('test') }
            elseif ($type -in [int], [int64], [Nullable[int]]) { 1 }
            elseif ($type -eq [int[]]) { @(1) }
            elseif ($type -eq [bool]) { $true }
            elseif ($type -eq [hashtable]) { @{ test = 1 } }
            elseif ($type -eq [datetime]) { Get-Date }
            elseif ($type -eq [uri]) { [uri]'http://example.test' }
            else { 'test' }
        }
        if ($overrides.ContainsKey($Name)) {
            foreach ($key in $overrides[$Name].Keys) { $script:Params[$key] = $overrides[$Name][$key] }
        }
        if ($command.Parameters.ContainsKey('Confirm')) { $script:Params.Confirm = $false }
    }

    BeforeEach {
        $script:SavedEnvPassword = $env:PIHOLESHELL_PASSWORD
        $env:PIHOLESHELL_PASSWORD = 'env-password'

        Mock -CommandName Invoke-RestMethod -ModuleName PiHoleShell -MockWith {
            if ($Method -eq 'Post' -and "$Uri" -like '*/api/auth') {
                return @{ session = @{ sid = 'test-sid' } }
            }
        }

        # Only the login matters here, so errors from handling the mocked (empty) responses are
        # ignored, and kept in case the command never got as far as logging in.
        $script:RunErrors = @()
        $script:Invoke = {
            param([hashtable]$Extra = @{})
            $all = $script:Params + $Extra
            try {
                & $Name @all -ErrorAction SilentlyContinue -ErrorVariable runErrors *> $null
                $script:RunErrors = @($runErrors)
            }
            catch {
                $script:RunErrors = @($_)
            }
        }
    }

    AfterEach {
        $env:PIHOLESHELL_PASSWORD = $script:SavedEnvPassword
    }

    It 'logs in with $env:PIHOLESHELL_PASSWORD when -Password is left out' {
        & $script:Invoke

        Should -Invoke Invoke-RestMethod -ModuleName PiHoleShell -Scope It -ParameterFilter {
            $Method -eq 'Post' -and "$Uri" -like '*/api/auth' -and ($Body | ConvertFrom-Json).password -eq 'env-password'
        } -Because "$Name should log in with the environment variable (errors: $($script:RunErrors -join '; '))"
        Should -Invoke Invoke-RestMethod -ModuleName PiHoleShell -Scope It -Times 0 -Exactly -ParameterFilter {
            $Method -eq 'Post' -and "$Uri" -like '*/api/auth' -and ($Body | ConvertFrom-Json).password -ne 'env-password'
        } -Because "$Name should not log in with any other password"
    }

    It 'logs in with -Password when it is passed, over $env:PIHOLESHELL_PASSWORD' {
        # Connect-PiHole takes a SecureString; every other command takes plain text.
        $passwordType = (Get-Command -Name $Name -Module PiHoleShell).Parameters['Password'].ParameterType
        $password = if ($passwordType -eq [securestring]) {
            ConvertTo-SecureString -String 'param-password' -AsPlainText -Force
        }
        else {
            'param-password'
        }
        & $script:Invoke @{ Password = $password }

        Should -Invoke Invoke-RestMethod -ModuleName PiHoleShell -Scope It -ParameterFilter {
            $Method -eq 'Post' -and "$Uri" -like '*/api/auth' -and ($Body | ConvertFrom-Json).password -eq 'param-password'
        } -Because "$Name should log in with -Password (errors: $($script:RunErrors -join '; '))"
        Should -Invoke Invoke-RestMethod -ModuleName PiHoleShell -Scope It -Times 0 -Exactly -ParameterFilter {
            $Method -eq 'Post' -and "$Uri" -like '*/api/auth' -and ($Body | ConvertFrom-Json).password -ne 'param-password'
        } -Because "$Name should not log in with the environment variable when -Password is passed"
    }

    It 'takes -Password as plain text, as before (only Connect-PiHole takes a SecureString)' {
        $type = (Get-Command -Name $Name -Module PiHoleShell).Parameters['Password'].ParameterType

        if ($Name -eq 'Connect-PiHole') {
            $type | Should -Be ([securestring])
        }
        else {
            # [string], or untyped ([object]), which also accepts a plain string.
            $type | Should -BeIn @([string], [object])
        }
    }
}
