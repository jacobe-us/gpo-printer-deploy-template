<#
    Set-DefaultPrinter.ps1
    GPO: User Configuration > Policies > Windows Settings > Scripts > Logon
    Link to: the computers OU with loopback processing (Merge) enabled,
             or link it to a users OU instead.

    Runs as the user. Turns off "Let Windows manage my default printer"
    and makes the deployed printer the default.
#>

$PrinterName = "RICOH Printer"

# Stop Windows from switching the default to the last printer used
Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Windows" `
                 -Name "LegacyDefaultPrinterMode" -Value 1 -Type DWord

# Wait up to 60 seconds in case the startup script is still finishing
$printer = $null
for ($i = 0; $i -lt 12 -and -not $printer; $i++) {
    $printer = Get-CimInstance -ClassName Win32_Printer -Filter "Name='$PrinterName'"
    if (-not $printer) { Start-Sleep -Seconds 5 }
}

if ($printer) {
    Invoke-CimMethod -InputObject $printer -MethodName SetDefaultPrinter | Out-Null
}
