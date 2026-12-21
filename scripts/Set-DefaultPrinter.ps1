<#
    Set-DefaultPrinter.ps1
    Version: 2.1.0-rc1

    GPO: User Configuration > Policies > Windows Settings > Scripts > Logon
         Script Name: powershell.exe
         Parameters:  -NoProfile -ExecutionPolicy Bypass -File "\\<domain>\SYSVOL\<domain>\scripts\<this file>"
    Link to the computers OU with loopback processing (Merge), or to a users OU.

    Runs as the signed-in user. Waits for the printer, then makes it the default
    and turns off "Let Windows manage my default printer". Optionally applies a
    Hold Print template with the person's Windows username as the User ID (see
    tools/Capture-HoldPrintTemplate.ps1). Nothing is changed if the printer never
    appears. Each user gets a log at:
      %LOCALAPPDATA%\PrinterDeploy\DefaultPrinter.log
#>

# ---------- Settings ----------
$PrinterName = "RICOH Printer"   # Must match the startup script
$WaitSeconds = 120               # How long to wait for the startup script to finish
# Optional: Hold Print template made with tools/Capture-HoldPrintTemplate.ps1.
$HoldPrintMode = "Optional"  # Disabled, Optional or Required
$HoldPrintTemplate = ""
# ------------------------------

$ScriptVersion = "2.1.0-rc1"
$LogDir  = Join-Path $env:LOCALAPPDATA "PrinterDeploy"
$LogFile = Join-Path $LogDir "DefaultPrinter.log"

function Write-Log([string]$Message) {
    try {
        if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
        "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Message" | Out-File -FilePath $LogFile -Append -Encoding utf8
    } catch { }
}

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

function Test-HoldTicket {
    param([xml]$Ticket, [string]$Selection, [string]$UserId)
    $matchesFound = @(Get-HoldSelection $Ticket)
    if ($matchesFound.Count -ne 1 -or $matchesFound[0] -cne $Selection) { return $false }
    if (!$UserId) { return $true }
    $values = $Ticket.SelectNodes("//*[local-name()='Value']")
    foreach ($value in $values) {
        if ($value.InnerText -ceq $UserId) { return $true }
    }
    return $false
}

function Test-HoldTemplateAvailable {
    param([string]$Mode, [string]$Path)
    if ($Mode -eq 'Disabled') { return $false }
    if ($Mode -notin @('Optional','Required')) { throw 'Unknown HoldPrintMode.' }
    if (![string]::IsNullOrWhiteSpace($Path) -and (Test-Path -LiteralPath $Path -PathType Leaf -ErrorAction Stop)) { return $true }
    if ($Mode -eq 'Required') { throw 'Hold Print requires a readable template. Check the path and user permissions.' }
    return $false
}

try {
    Write-Log "==== Start v$ScriptVersion for $env:USERNAME on $env:COMPUTERNAME | Printer='$PrinterName' ===="

    # 1. Wait for the printer before changing anything
    $printer = $null
    $deadline = (Get-Date).AddSeconds($WaitSeconds)
    while (-not $printer -and (Get-Date) -lt $deadline) {
        $printer = Get-CimInstance -ClassName Win32_Printer -Filter "Name='$($PrinterName -replace "'", "''")'" -ErrorAction SilentlyContinue
        if (-not $printer) { Start-Sleep -Seconds 5 }
    }
    if (-not $printer) {
        Write-Log "Printer not found after $WaitSeconds seconds. No changes made. Check the startup log at C:\Windows\Temp."
        exit 1
    }

    # Check required settings before changing the user's default.
    if (Test-HoldTemplateAvailable $HoldPrintMode $HoldPrintTemplate) {
        $template = Get-Content -LiteralPath $HoldPrintTemplate -Raw -ErrorAction Stop
        [xml]$desired = $template
        $selected = @(Get-HoldSelection $desired)
        if ($selected.Count -ne 1) { throw 'Cannot identify one supported Hold Print option. Review the driver XML.' }
        $fields = @($desired.SelectNodes("//*[local-name()='Value' and text()='{USERNAME}']"))
        $wantsUser = $template.Contains('{USERNAME}')
        $userId = ''
        if ($wantsUser) {
            if ($fields.Count -ne 1 -or !$env:USERNAME) { throw 'Expected one explicit User ID value and a signed-in user.' }
            $userId = $env:USERNAME
            $fields[0].InnerText = $userId
        }
        $ticket = $desired.OuterXml
        if ($ticket.Contains('{USERNAME}')) { throw 'Unresolved User ID placeholder.' }
        $current = (Get-PrintConfiguration -PrinterName $PrinterName -ErrorAction Stop).PrintTicketXML
        if (Test-HoldTicket $current $selected[0] $userId) {
            Write-Log "Hold Print already set for $env:USERNAME."
        } else {
            Set-PrintConfiguration -PrinterName $PrinterName -PrintTicketXml $ticket -ErrorAction Stop
            $after = (Get-PrintConfiguration -PrinterName $PrinterName -ErrorAction Stop).PrintTicketXML
            if (!(Test-HoldTicket $after $selected[0] $userId)) {
                Write-Log "ERROR: applied the Hold Print template, but the selected option or expected user value could not be verified."
                exit 1
            }
            Write-Log ("Hold Print applied" + $(if ($wantsUser) { " with User ID $env:USERNAME." } else { " (template has no User ID placeholder)." }))
        }
    } elseif ($HoldPrintMode -eq 'Optional' -and $HoldPrintTemplate) {
        Write-Log "Optional Hold Print template unavailable. Skipped."
    }

    # 2. Printer found: stop Windows from switching the default to the last printer used
    Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Windows" `
                     -Name "LegacyDefaultPrinterMode" -Value 1 -Type DWord -ErrorAction Stop

    if ($printer.Default) {
        Write-Log "Already the default printer."
    } else {
        # 3. Set the default and check the result (0 = success)
        $result = Invoke-CimMethod -InputObject $printer -MethodName SetDefaultPrinter -ErrorAction Stop
        if ($result.ReturnValue -ne 0) {
            Write-Log "ERROR: SetDefaultPrinter returned $($result.ReturnValue)."
            exit 1
        }

        # 4. Verify
        $check = Get-CimInstance -ClassName Win32_Printer -Filter "Name='$($PrinterName -replace "'", "''")'"
        if (-not $check.Default) {
            Write-Log "ERROR: SetDefaultPrinter reported success, but the printer is not the default."
            exit 1
        }
        Write-Log "Set as default printer."
    }

    Write-Log "==== Done ===="
    exit 0
}
catch {
    Write-Log "ERROR: $($_.Exception.Message)"
    exit 1
}
