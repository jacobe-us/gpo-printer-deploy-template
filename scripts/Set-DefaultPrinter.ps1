<#
    Set-DefaultPrinter.ps1
    Version: 2.0.0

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
# Optional: Hold Print template made with tools/Capture-HoldPrintTemplate.ps1 ("" = off).
# If the file doesn't exist yet, this step is skipped and logged.
$HoldPrintTemplate = ""
# ------------------------------

$ScriptVersion = "2.0.0"
$LogDir  = Join-Path $env:LOCALAPPDATA "PrinterDeploy"
$LogFile = Join-Path $LogDir "DefaultPrinter.log"

function Write-Log([string]$Message) {
    try {
        if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
        "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Message" | Out-File -FilePath $LogFile -Append -Encoding utf8
    } catch { }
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

    # 5. Optional: Hold Print with this person's username as the User ID
    if ($HoldPrintTemplate) {
        if (-not (Test-Path -LiteralPath $HoldPrintTemplate)) {
            Write-Log "Hold Print template not found at $HoldPrintTemplate. Skipped."
        } else {
            $template = Get-Content -LiteralPath $HoldPrintTemplate -Raw
            $ticket   = $template.Replace('{USERNAME}', $env:USERNAME)
            $current  = (Get-PrintConfiguration -PrinterName $PrinterName -ErrorAction Stop).PrintTicketXML
            $wantsUser = $template.Contains('{USERNAME}')
            $alreadySet = ($current -match '(?i)hold') -and ((-not $wantsUser) -or $current.Contains($env:USERNAME))
            if ($alreadySet) {
                Write-Log "Hold Print already set for $env:USERNAME."
            } else {
                Set-PrintConfiguration -PrinterName $PrinterName -PrintTicketXml $ticket -ErrorAction Stop
                $after = (Get-PrintConfiguration -PrinterName $PrinterName -ErrorAction Stop).PrintTicketXML
                if ($wantsUser -and -not $after.Contains($env:USERNAME)) {
                    Write-Log "ERROR: applied the Hold Print template, but the User ID didn't change to $env:USERNAME."
                    exit 1
                }
                Write-Log ("Hold Print applied" + $(if ($wantsUser) { " with User ID $env:USERNAME." } else { " (template has no User ID placeholder)." }))
            }
        }
    }
    Write-Log "==== Done ===="
    exit 0
}
catch {
    Write-Log "ERROR: $($_.Exception.Message)"
    exit 1
}
