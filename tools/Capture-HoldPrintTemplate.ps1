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

try {
    if (-not (Get-Printer -Name $PrinterName -ErrorAction SilentlyContinue)) {
        throw "Printer '$PrinterName' isn't installed on this computer."
    }
    $xml = (Get-PrintConfiguration -PrinterName $PrinterName).PrintTicketXML
    if (-not $xml) { throw "Couldn't read the printer's settings." }

    # Look for Hold Print and for the username in the captured settings
    $hasHold  = $xml -match '(?i)hold'
    $userHits = ([regex]::Matches($xml, [regex]::Escape($user), 'IgnoreCase')).Count

    if (-not $hasHold) {
        Write-Warning "These settings don't mention Hold Print. Check that Job Type is set to Hold Print in Printing Preferences, click OK, and run this again."
    }

    if ($userHits -eq 0) {
        Write-Warning "Your username '$user' wasn't found in the printer's settings."
        Write-Warning "Either the User ID isn't set to your username, or this driver stores the User ID somewhere Windows can't read."
        Write-Warning "The template will still turn on Hold Print, but it can't fill in each person's User ID."
    } else {
        # Replace the username with a placeholder the sign-in script fills in
        $xml = [regex]::Replace($xml, [regex]::Escape($user), '{USERNAME}', 'IgnoreCase')
    }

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
