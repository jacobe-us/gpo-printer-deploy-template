<#
    Capture-HoldPrintTemplate.ps1
    Version: 2.0.0

    One-time tool. Captures the printer's Hold Print settings from a computer where
    you've set them up by hand, and saves them as a template the sign-in script can
    apply for everyone, with each person's own Windows username as the User ID.

    How to use (as your normal user account, NOT "Run as administrator"):
      1. On a computer that has the printer, open its Printing Preferences.
      2. Set Job Type to Hold Print, and set the User ID to your own Windows username.
      3. Click OK, then run this script.
      4. Copy the template it creates to the server's scripts folder (it tells you where).
#>

param(
    [string]$PrinterName = "RICOH Printer",
    [string]$OutFile     = (Join-Path ([Environment]::GetFolderPath("Desktop")) "HoldPrintTemplate.xml")
)

$ErrorActionPreference = "Stop"
$user = $env:USERNAME

function Get-HoldSelection {
    param([xml]$Ticket)
    $options = $Ticket.SelectNodes("//*[local-name()='Feature']/*[local-name()='Option']")
    foreach ($option in $options) {
        $choice = $option.GetAttribute('name').Split(':')[-1]
        if ($choice -in @('Hold','HoldPrint','JobHoldPrint','HoldJob')) {
            $feature = $option.ParentNode.GetAttribute('name').Split(':')[-1]
            if ($feature) { "$feature/$choice" }
        }
    }
}

try {
    if (-not (Get-Printer -Name $PrinterName -ErrorAction SilentlyContinue)) {
        throw "Printer '$PrinterName' isn't installed on this computer."
    }
    $xml = (Get-PrintConfiguration -PrinterName $PrinterName).PrintTicketXML
    if (-not $xml) { throw "Couldn't read the printer's settings." }

    [xml]$ticket = $xml
    $hasHold = @(Get-HoldSelection $ticket).Count -eq 1
    if (!$hasHold) { throw 'No unique supported Hold Print option found. Review the selected driver option.' }
    $fields = @($ticket.SelectNodes("//*[local-name()='Value']") | Where-Object { $_.InnerText -eq $user })
    $userHits = $fields.Count
    if ($userHits -gt 1) { throw 'Multiple matching values. Review the driver XML before distributing a template.' }
    if ($userHits -eq 1) {
        $fields[0].InnerText = '{USERNAME}'
    } else {
        Write-Warning 'No exact username value. Verify the ticket contains no fixed personal identifiers before distribution.'
    }
    $xml = $ticket.OuterXml
    Set-Content -Path $OutFile -Value $xml -Encoding UTF8
    Write-Host ""
    Write-Host "Saved: $OutFile"
    Write-Host ("Hold Print found:      {0}" -f $(if ($hasHold) { "yes" } else { "NO" }))
    Write-Host ("Username placeholders: {0}" -f $userHits)
    Write-Host ""
    Write-Host "Next: copy it to the server's scripts folder, unblock it, and set `$HoldPrintTemplate"
    Write-Host "in the sign-in script to that path. For example:"
    Write-Host "  Copy-Item `"$OutFile`" -Destination `"\\<domain>\SYSVOL\<domain>\scripts\HoldPrintTemplate.xml`""
}
catch {
    Write-Error $_.Exception.Message
    exit 1
}
