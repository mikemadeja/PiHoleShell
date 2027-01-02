# Requires -Module Pester
Describe 'PiHoleShell module' {
    BeforeAll {
        $script:ModulePath = Resolve-Path (Join-Path $PSScriptRoot '..\PiHoleShell\PiHoleShell.psm1')
        $script:PublicPath = Resolve-Path (Join-Path $PSScriptRoot '..\PiHoleShell\Public')
        $script:PrivatePath = Resolve-Path (Join-Path $PSScriptRoot '..\PiHoleShell\Private')
    }

    It 'imports without error' {
        { Import-Module $script:ModulePath -Force } | Should -Not -Throw
    }

    It 'exports at least one function' {
        Import-Module $script:ModulePath -Force
        (Get-Module PiHoleShell).ExportedFunctions.Count | Should -BeGreaterThan 0
    }

    It 'has no duplicate names in the exported function list' {
        Import-Module $script:ModulePath -Force
        $names = (Get-Module PiHoleShell).ExportedFunctions.Keys
        ($names | Group-Object | Where-Object Count -gt 1).Count | Should -Be 0
    }

    It 'resolves every exported function name to a real, loadable command' {
        Import-Module $script:ModulePath -Force
        $names = (Get-Module PiHoleShell).ExportedFunctions.Keys

        foreach ($name in $names) {
            $command = Get-Command -Name $name -Module PiHoleShell -ErrorAction SilentlyContinue
            $command | Should -Not -BeNullOrEmpty -Because "exported function '$name' should be a real, loadable command (catches a typo in PiHoleShell.psm1's export list)"
        }
    }

    It 'exports every Public function, except ones explicitly marked internal or work-in-progress' {
        Import-Module $script:ModulePath -Force
        $exported = (Get-Module PiHoleShell).ExportedFunctions.Keys

        $publicFiles = Get-ChildItem -Path $script:PublicPath -Filter '*.ps1' -Recurse
        foreach ($file in $publicFiles) {
            $content = Get-Content -Path $file.FullName -Raw
            if ($content -match '#\s*INTERNAL FUNCTION' -or $content -match '#\s*Work In Progress') {
                continue
            }

            $exported | Should -Contain $file.BaseName -Because "$($file.Name) defines a public function that should be exported from PiHoleShell.psm1"
        }
    }

    It 'does not export a function with no matching definition under Public or Private' {
        Import-Module $script:ModulePath -Force
        $exported = (Get-Module PiHoleShell).ExportedFunctions.Keys

        # Matched by content (function <name>) rather than file name: most Public files define
        # exactly one same-named function, but Private/Misc.ps1 defines several per file (e.g.
        # Remove-PiHoleCurrentAuthSession, which is still deliberately exported).
        $allSource = Get-ChildItem -Path $script:PublicPath, $script:PrivatePath -Filter '*.ps1' -Recurse |
            Get-Content -Raw |
            Out-String

        foreach ($name in $exported) {
            $allSource | Should -Match "function\s+$name\b" -Because "exported function '$name' should have a matching definition under PiHoleShell/Public or PiHoleShell/Private (catches a stale export left behind after a rename/delete)"
        }
    }

    It 'does not make -Password mandatory on any function, so $env:PIHOLESHELL_PASSWORD can stand in for it' {
        # A public function passes its (possibly empty) -Password on to a helper. If any function
        # along the way marks it mandatory, PowerShell rejects the empty string before
        # Request-PiHoleAuth can fall back to the environment variable.
        $files = Get-ChildItem -Path $script:PublicPath, $script:PrivatePath -Filter '*.ps1' -Recurse
        foreach ($file in $files) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
            $functions = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
            foreach ($function in $functions) {
                $password = $function.Body.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'Password' }
                $mandatory = $password.Attributes | Where-Object { $_.Extent.Text -match 'Mandatory\s*=\s*\$true' }
                $mandatory | Should -BeNullOrEmpty -Because "$($function.Name) in $($file.Name) would reject an empty -Password before the PIHOLESHELL_PASSWORD fallback runs"
            }
        }
    }

    It 'defaults -PiHoleServer to the Connect-PiHole server on every function that takes it, except Connect-PiHole' {
        # After Connect-PiHole, -PiHoleServer can be left out, and the default fills it in early,
        # so error and -WhatIf messages that mention it still name the server. Connect-PiHole
        # itself needs one, and the internal helpers listed here are always given one explicitly.
        $exempt = @('Connect-PiHole', 'Remove-PiHoleCurrentAuthSession', 'Request-PiHoleAuth', 'Get-PiHoleApiUri', 'Get-PiHoleConnectedSession')
        $files = Get-ChildItem -Path $script:PublicPath, $script:PrivatePath -Filter '*.ps1' -Recurse
        foreach ($file in $files) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
            $functions = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
            foreach ($function in $functions) {
                if ($function.Name -in $exempt) { continue }
                $server = $function.Body.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq 'PiHoleServer' }
                if (-not $server) { continue }

                $server.DefaultValue.Extent.Text | Should -Be '(Get-PiHoleConnectedServer)' -Because "$($function.Name) in $($file.Name) should let -PiHoleServer be left out after Connect-PiHole"
                $server.Attributes | Where-Object { $_.Extent.Text -match 'Mandatory\s*=\s*\$true' } | Should -BeNullOrEmpty -Because "$($function.Name) in $($file.Name) should not require -PiHoleServer"
            }
        }
    }

    It 'makes every exported function an advanced function, so -ErrorAction, -ErrorVariable and -Verbose work' {
        # A function is advanced only with [CmdletBinding()] or a [Parameter()] attribute. Without
        # either, PowerShell silently ignores -ErrorAction and the other common parameters.
        foreach ($function in (Get-Module PiHoleShell).ExportedFunctions.Values) {
            $function.CmdletBinding | Should -BeTrue -Because "$($function.Name) needs [CmdletBinding()] to support the common parameters"
        }
    }
}
