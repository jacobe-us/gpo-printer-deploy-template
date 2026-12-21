BeforeAll {
    # Import only named function bodies. Never run deployment entry points.
    $source = Join-Path $PSScriptRoot '../scripts/Set-DefaultPrinter.ps1'
    $tokens = $null
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$errors)
    if ($errors.Count) { throw $errors[0].Message }
    foreach ($name in @('Set-VerifiedHoldTicket', 'Get-ValueOwner', 'Get-HoldSelection', 'Test-HoldTicket', 'Test-HoldTemplateAvailable')) {
        $fn = $ast.Find({ param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
        }, $true)
        if (!$fn) { throw "Missing function $name" }
        . ([scriptblock]::Create($fn.Extent.Text))
    }
}

Describe 'PrintTicket verification' {
    BeforeEach {
        $ticket = '<PrintTicket><Feature name="v:JobType"><Option name="v:HoldPrint"/></Feature><ParameterInit name="v:JobUserID"><Value>alex</Value></ParameterInit></PrintTicket>'
    }
    It 'requires the selected feature and exact user value' {
        Test-HoldTicket $ticket 'JobType/HoldPrint' 'alex' 'JobUserID' | Should -BeTrue
        Test-HoldTicket $ticket 'JobType/HoldPrint' 'al' 'JobUserID' | Should -BeFalse
        Test-HoldTicket $ticket 'Other/HoldPrint' 'alex' 'JobUserID' | Should -BeFalse
    }
    It 'ignores the username in an unrelated value' {
        $other = $ticket.Replace('v:JobUserID','v:JobOwnerName')
        Test-HoldTicket $other 'JobType/HoldPrint' 'alex' 'JobUserID' | Should -BeFalse
        $blank = $ticket.Replace('<Value>alex</Value>','<Value></Value>').Replace('</PrintTicket>','<ParameterInit name="v:JobOwnerName"><Value>alex</Value></ParameterInit></PrintTicket>')
        Test-HoldTicket $blank 'JobType/HoldPrint' 'alex' 'JobUserID' | Should -BeFalse
    }
    It 'requires the user field name when a user ID is expected' {
        Test-HoldTicket $ticket 'JobType/HoldPrint' 'alex' '' | Should -BeFalse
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

Describe 'Preferences after a failed change' {
    BeforeAll {
        function Write-Log { param($Message) $script:lastLog = $Message }
        function Set-PrintConfiguration {
            param($PrinterName, $PrintTicketXml)
            if ($PrinterName -ne 'Test') { throw 'Unexpected queue' }
            $script:writes += $PrintTicketXml
        }
        function Get-PrintConfiguration {
            param($PrinterName)
            if ($PrinterName -ne 'Test') { throw 'Unexpected queue' }
            if ($script:writes.Count -eq 1 -and $script:lostReply) { throw 'Read failed' }
            [pscustomobject]@{ PrintTicketXML = $script:readback }
        }
    }
    BeforeEach {
        $script:writes = @()
        $script:lostReply = $false
        $script:readback = '<PrintTicket />'
    }
    It 'puts the original ticket back on a mismatch' {
        { Set-VerifiedHoldTicket Test '<PrintTicket />' '<new />' 'JobType/HoldPrint' } | Should -Throw 'Hold Print failed*'
        $script:writes.Count | Should -Be 2
        $script:writes[-1] | Should -BeExactly '<PrintTicket />'
    }
    It 'restores the ticket if the first readback throws' {
        $script:lostReply = $true
        { Set-VerifiedHoldTicket Test '<PrintTicket />' '<new />' 'JobType/HoldPrint' } | Should -Throw 'Hold Print failed*'
        $script:lastLog | Should -Match 'Readback matches'
    }
    It 'reports an unverified rollback when the old preferences do not come back' {
        $script:readback = '<Different />'
        { Set-VerifiedHoldTicket Test '<PrintTicket />' '<new />' 'JobType/HoldPrint' } | Should -Throw 'Rollback could not be verified*'
    }
}
