<#
    Install-NetworkPrinter.ps1
    GPO: Computer Configuration > Policies > Windows Settings > Scripts > Startup
    Link to: the OU that holds the target computers

    Runs as SYSTEM at startup. Installs the printer driver, creates the IP port,
    adds the printer for every user on the machine, and sets it to black and white.
#>

# ---------- Settings: edit these ----------
$PrinterName = "RICOH Printer"
# Optional: an older name to remove so machines don't end up with two copies
$OldPrinterName = "Old Printer Name"
$PrinterIP   = "192.168.1.50"
$PortName    = "IP_192.168.1.50"
# Must match the driver name inside the INF exactly (open the INF and check the [Models] section)
$DriverName  = "RICOH MP C4504ex PCL 6"
# Extracted driver folder on a share that Domain Computers can read
$InfPath     = "\\YOUR-SERVER\SoftwareDeploy\RicohPrinter\disk1\MPC4504e.inf"
$LogFile     = "C:\Windows\Temp\PrinterDeploy.log"
# ------------------------------------------

function Write-Log($Message) {
    "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Message" | Out-File -FilePath $LogFile -Append
}

try {
    Write-Log "---- Starting deployment ----"

    # 1. Driver: stage into the driver store, then install
    if (-not (Get-PrinterDriver -Name $DriverName -ErrorAction SilentlyContinue)) {
        if (-not (Test-Path $InfPath)) { throw "INF not found at $InfPath" }
        Write-Log "Staging driver from $InfPath"
        pnputil.exe /add-driver "$InfPath" /install | Out-Null
        try {
            Add-PrinterDriver -Name $DriverName -ErrorAction Stop
        } catch {
            # Log the names the INF actually offers, to fix $DriverName
            $names = Select-String -Path $InfPath -Pattern '"RICOH [^"]+"' -AllMatches |
                     ForEach-Object { $_.Matches.Value } | Sort-Object -Unique
            Write-Log "Driver name not found. Names in INF: $($names -join ', ')"
            throw
        }
        Write-Log "Driver installed: $DriverName"
    } else {
        Write-Log "Driver already present"
    }

    # 2. TCP/IP port
    if (-not (Get-PrinterPort -Name $PortName -ErrorAction SilentlyContinue)) {
        Add-PrinterPort -Name $PortName -PrinterHostAddress $PrinterIP
        Write-Log "Port created: $PortName -> $PrinterIP"
    } else {
        Write-Log "Port already present"
    }

    # 3. Remove the old name if present, then add the printer
    if (Get-Printer -Name $OldPrinterName -ErrorAction SilentlyContinue) {
        Remove-Printer -Name $OldPrinterName
        Write-Log "Removed old printer: $OldPrinterName"
    }
    if (-not (Get-Printer -Name $PrinterName -ErrorAction SilentlyContinue)) {
        Add-Printer -Name $PrinterName -DriverName $DriverName -PortName $PortName
        Write-Log "Printer added: $PrinterName"
    } else {
        Write-Log "Printer already present"
    }

    # 4. Default to black and white
    Set-PrintConfiguration -PrinterName $PrinterName -Color $false
    Write-Log "Set to black and white"

    Write-Log "---- Done ----"
}
catch {
    Write-Log "ERROR: $($_.Exception.Message)"
    exit 1
}
