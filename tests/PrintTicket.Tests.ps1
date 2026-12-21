BeforeAll {
    # Import only named function bodies. Never run deployment entry points.
    $source = Join-Path $PSScriptRoot '../scripts/Set-DefaultPrinter.ps1'
    $tokens = $null
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$errors)
    if ($errors.Count) { throw $errors[0].Message }
    foreach ($name in @('Get-HoldSelection', 'Test-HoldTicket', 'Test-HoldTemplateAvailable')) {
        $fn = $ast.Find({ param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
        }, $true)
        if (!$fn) { throw "Missing function $name" }
        . ([scriptblock]::Create($fn.Extent.Text))
    }
}

Describe 'PrintTicket verification' {
    BeforeEach {
        $ticket = '<PrintTicket><Feature name="v:JobType"><Option name="v:HoldPrint"/></Feature><Value>alex</Value></PrintTicket>'
    }
    It 'requires the selected feature and exact user value' {
        Test-HoldTicket $ticket 'JobType/HoldPrint' 'alex' | Should -BeTrue
        Test-HoldTicket $ticket 'JobType/HoldPrint' 'al' | Should -BeFalse
        Test-HoldTicket $ticket 'Other/HoldPrint' 'alex' | Should -BeFalse
    }
    It 'rejects mentions of hold outside the selected option' {
        $normal = $ticket.Replace('v:HoldPrint','v:Normal').Replace('alex','HoldPrint')
        Test-HoldTicket $normal 'JobType/HoldPrint' '' | Should -BeFalse
    }
    It 'rejects an ambiguous template' {
        $duplicate = $ticket.Replace('</Feature>','<Option name="v:Hold"/></Feature>')
        Test-HoldTicket $duplicate 'JobType/HoldPrint' '' | Should -BeFalse
    }
}

Describe 'Template availability at sign-in' {
    It 'fails required mode for empty and missing paths' {
        { Test-HoldTemplateAvailable Required '' } | Should -Throw
        { Test-HoldTemplateAvailable Required (Join-Path $TestDrive 'missing.xml') } | Should -Throw
    }
    It 'does not treat a directory as a template' {
        { Test-HoldTemplateAvailable Required $TestDrive } | Should -Throw
    }
    It 'preserves optional behavior when a template is missing' {
        Test-HoldTemplateAvailable Optional '' | Should -BeFalse
    }
    It 'uses an existing file unless explicitly disabled' {
        $path = Join-Path $TestDrive 'sample.xml'
        Set-Content -LiteralPath $path -Value '<PrintTicket/>'
        Test-HoldTemplateAvailable Disabled $path | Should -BeFalse
        Test-HoldTemplateAvailable Required $path | Should -BeTrue
        Test-HoldTemplateAvailable Optional $path | Should -BeTrue
    }
    It 'rejects misspelled modes' {
        { Test-HoldTemplateAvailable Require '' } | Should -Throw
    }
}
