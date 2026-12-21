<#
    Install-NetworkPrinter.ps1
    Version: 2.0.0

    GPO: Computer Configuration > Policies > Windows Settings > Scripts > Startup
         Script Name: powershell.exe
         Parameters:  -NoProfile -ExecutionPolicy Bypass -File "\\<domain>\SYSVOL\<domain>\scripts\<this file>"

    Runs as SYSTEM at startup. Brings the computer to the settings below:
      - installs the driver if it is missing
      - creates the IP port, or a new one if the printer's IP changed
      - adds the printer, or fixes its driver/port if they no longer match
      - sets black and white as the default
      - removes the old printer name ONLY after the new printer is verified
    Every step is checked, and the log at $LogFile records what really happened.

    Set $Mode = "Remove" to retire the printer (removes the printer and its unused port).
#>

# ---------- Settings: edit these ----------
$Mode           = "Install"                 # "Install" or "Remove"
$PrinterName    = "RICOH Printer"           # Name people will see
$PrinterIP      = "192.168.1.50"            # Printer's IP address
$DriverName     = "RICOH MP C4504ex PCL 6"  # Must match the name inside the INF exactly
$InfPath        = "\\YOUR-SERVER\SoftwareDeploy\RicohPrinter\disk1\MPC4504e.inf"
$OldPrinterName = ""                        # Optional: an older name to remove once the new printer works ("" = none)
$BlackAndWhite  = $true
$LogFile        = "C:\Windows\Temp\PrinterDeploy.log"
# ------------------------------------------

$ScriptVersion = "2.0.0"
$PortName      = "IP_$PrinterIP"   # Derived from the IP, so a new IP always gets a new port
$ErrorActionPreference = "Stop"

function Write-Log([string]$Message) {
    "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Message" | Out-File -FilePath $LogFile -Append -Encoding utf8
}

function Get-InfDriverNames {
    try {
        Select-String -Path $InfPath -Pattern '"([^"]+)"\s*=' -AllMatches |
            ForEach-Object { $_.Matches | ForEach-Object { $_.Groups[1].Value } } |
            Where-Object { $_ -match 'PCL|PS|Driver|RICOH' } | Sort-Object -Unique
    } catch { @() }
}

function Remove-PortIfUnused([string]$Name) {
    if (-not $Name) { return }
    $port = Get-PrinterPort -Name $Name -ErrorAction SilentlyContinue
    if (-not $port) { return }
    $users = @(Get-Printer -ErrorAction Stop | Where-Object { $_.PortName -eq $Name })
    if ($users.Count -eq 0) {
        Remove-PrinterPort -Name $Name
        Write-Log "Removed unused port: $Name"
    } else {
        Write-Log "Kept port $Name (still used by: $($users.Name -join ', '))"
    }
}

try {
    Write-Log "==== Start v$ScriptVersion on $env:COMPUTERNAME | Mode=$Mode | Printer='$PrinterName' IP=$PrinterIP Driver='$DriverName' ===="

    $spooler = Get-Service -Name Spooler -ErrorAction Stop
    if ($spooler.Status -ne 'Running') {
        throw "Print Spooler is $($spooler.Status). No printer changes made."
    }

    # ---------------- Remove mode ----------------
    if ($Mode -eq "Remove") {
        $existing = Get-Printer -Name $PrinterName -ErrorAction SilentlyContinue
        if ($existing) {
            $oldPort = $existing.PortName
            Remove-Printer -Name $PrinterName
            if (Get-Printer -Name $PrinterName -ErrorAction SilentlyContinue) { throw "Printer '$PrinterName' is still present after removal." }
            Write-Log "Removed printer: $PrinterName"
            Remove-PortIfUnused $oldPort
        } else {
            Write-Log "Printer '$PrinterName' not present; nothing to remove."
        }
        Write-Log "==== Done (Remove) ===="
        exit 0
    }
    if ($Mode -ne "Install") { throw "Unknown Mode '$Mode'. Use 'Install' or 'Remove'." }

    # ---------------- 1. Driver ----------------
    if (Get-PrinterDriver -Name $DriverName -ErrorAction SilentlyContinue) {
        Write-Log "Driver present: $DriverName"
    } else {
        if (-not (Test-Path -LiteralPath $InfPath)) {
            throw "INF not found or not readable at $InfPath. Check the path and that Domain Computers can read the share."
        }
        Write-Log "Staging driver from $InfPath"
        # Windows PowerShell 5.1 turns native stderr into errors under "Stop", so relax it just for pnputil
        $ErrorActionPreference = "Continue"
        $pnpOutput = & pnputil.exe /add-driver "$InfPath" /install 2>&1 | Out-String
        $pnpExit   = $LASTEXITCODE
        $ErrorActionPreference = "Stop"
        # 0 = added, 259 = already in the driver store / nothing to install, 3010 = added, reboot pending
        if ($pnpExit -notin 0, 259, 3010) {
            Write-Log "pnputil output:`r`n$pnpOutput"
            throw "pnputil failed with exit code $pnpExit."
        }
        Write-Log "pnputil exit code $pnpExit"

        try {
            Add-PrinterDriver -Name $DriverName
        } catch {
            $names = Get-InfDriverNames
            if ($names -and ($names -notcontains $DriverName)) {
                throw "Driver name '$DriverName' is not in the INF. Names found: $($names -join ', ')"
            }
            throw "Add-PrinterDriver failed: $($_.Exception.Message)"
        }
        if (-not (Get-PrinterDriver -Name $DriverName -ErrorAction SilentlyContinue)) {
            throw "Driver '$DriverName' still not installed after Add-PrinterDriver."
        }
        Write-Log "Driver installed: $DriverName"
    }

    # ---------------- 2. Port ----------------
    $port = Get-PrinterPort -Name $PortName -ErrorAction SilentlyContinue
    if ($port) {
        if ($port.PrinterHostAddress -and $port.PrinterHostAddress -ne $PrinterIP) {
            throw "Port '$PortName' exists but points to $($port.PrinterHostAddress), not $PrinterIP. Remove or rename that port, then restart."
        }
        Write-Log "Port present: $PortName -> $PrinterIP"
    } else {
        Add-PrinterPort -Name $PortName -PrinterHostAddress $PrinterIP
        if (-not (Get-PrinterPort -Name $PortName -ErrorAction SilentlyContinue)) { throw "Port '$PortName' was not created." }
        Write-Log "Port created: $PortName -> $PrinterIP"
    }

    # ---------------- 3. Printer (create or reconcile) ----------------
    $printer = Get-Printer -Name $PrinterName -ErrorAction SilentlyContinue
    $replacedPort = $null
    if (-not $printer) {
        Add-Printer -Name $PrinterName -DriverName $DriverName -PortName $PortName
        Write-Log "Printer added: $PrinterName"
    } else {
        if ($printer.PortName -ne $PortName) {
            $replacedPort = $printer.PortName
            Set-Printer -Name $PrinterName -PortName $PortName
            Write-Log "Printer port changed: $replacedPort -> $PortName"
        }
        if ($printer.DriverName -ne $DriverName) {
            Set-Printer -Name $PrinterName -DriverName $DriverName
            Write-Log "Printer driver changed: '$($printer.DriverName)' -> '$DriverName'"
        }
    }

    # Verify before touching anything else
    $printer = Get-Printer -Name $PrinterName -ErrorAction SilentlyContinue
    if (-not $printer)                      { throw "Printer '$PrinterName' does not exist after setup." }
    if ($printer.DriverName -ne $DriverName) { throw "Printer uses driver '$($printer.DriverName)', expected '$DriverName'." }
    if ($printer.PortName   -ne $PortName)   { throw "Printer uses port '$($printer.PortName)', expected '$PortName'." }
    Write-Log "Verified: '$PrinterName' uses driver '$DriverName' on port '$PortName'"

    if ($replacedPort) { Remove-PortIfUnused $replacedPort }

    # ---------------- 4. Black and white ----------------
    if ($BlackAndWhite) {
        Set-PrintConfiguration -PrinterName $PrinterName -Color $false
        if ((Get-PrintConfiguration -PrinterName $PrinterName).Color) {
            Write-Log "WARNING: printer still reports color as the default after setting black and white."
        } else {
            Write-Log "Default set to black and white"
        }
    }

    # ---------------- 5. Retire the old name (only now that the new one is verified) ----------------
    if ($OldPrinterName -and $OldPrinterName -ne $PrinterName) {
        $old = Get-Printer -Name $OldPrinterName -ErrorAction SilentlyContinue
        if ($old) {
            $oldPort = $old.PortName
            Remove-Printer -Name $OldPrinterName
            Write-Log "Removed old printer: $OldPrinterName"
            Remove-PortIfUnused $oldPort
        }
    }

    Write-Log "==== Done (Install) ===="
    exit 0
}
catch {
    Write-Log "ERROR: $($_.Exception.Message)"
    Write-Log "==== Failed ===="
    exit 1
}
