# Network Printer Deployment with Group Policy

A ready-to-use template for setting up a network printer on every computer in a school or office, automatically, using Windows Group Policy. Built and tested with a Ricoh MP C4504ex, but it works with most printers.

## What this does, in plain English

When a computer starts up, it sets up the printer by itself. When someone signs in, that printer becomes their default. Nobody has to install anything by hand.

- **Printer:** Your printer (example: a Ricoh MP C4504ex)
- **Network address:** Your printer's IP address (example: `192.168.1.50`)
- **Prints in:** black and white by default (color is still available for a single print job)
- **Who gets it:** Every computer in the folder (OU) you choose in Active Directory

## How it works

There are two small scripts, and each one runs at a different moment:

| Script | When it runs | What it does |
|---|---|---|
| `Install-NetworkPrinter.ps1` | When the computer starts | Installs the printer and sets it to black and white |
| `Set-DefaultPrinter.ps1` | When someone signs in | Makes this printer their default |

**Why two scripts?** Installing a printer needs administrator rights, and regular staff accounts don't have them. So the computer installs the printer by itself at startup, and the sign-in script only picks the default, which anyone is allowed to do.

## What happens day to day

- **The first time a computer starts:** the printer gets installed. This adds about a minute to startup.
- **Every startup after that:** the computer checks that the printer is still there and skips the install. This takes a second or two.
- **Black and white comes back at every startup.** Someone can choose color for one print job, but the default returns to black and white.
- **The printer becomes the default again at every sign-in.** If someone picks a different default, it switches back the next time they sign in.

## Files in this repository

| File | What it is |
|---|---|
| `README.md` | This guide |
| `index.html` | The same guide as a web page, easier to read or print |
| `scripts/Install-NetworkPrinter.ps1` | The startup script |
| `scripts/Set-DefaultPrinter.ps1` | The sign-in script |
| `LICENSE` | Permission for others to use and change the scripts (MIT) |

## Setting it up

*This section is for whoever manages the computers.*

### Step 1: Put the printer driver where computers can reach it

The driver is the software that lets Windows talk to the printer. Download the driver for your printer model from the manufacturer's website and unzip it onto a shared folder, for example `\\YOUR-SERVER\SoftwareDeploy\RicohPrinter\disk1`. Use the plain driver download, not the installer with a setup wizard. For Ricoh, the setup-wizard version (`RV_SETUP.exe`) won't work.

The computers need permission to read that folder: give **Domain Computers** Read access to it.

### Step 2: Fill in the settings

Open `scripts/Install-NetworkPrinter.ps1` in Notepad and change the lines at the top:

```powershell
$PrinterName = "RICOH Printer"             # The name people will see
$PrinterIP   = "192.168.1.50"              # The printer's IP address
$PortName    = "IP_192.168.1.50"
$DriverName  = "RICOH MP C4504ex PCL 6"    # Exact name from the driver file
$InfPath     = "\\YOUR-SERVER\SoftwareDeploy\RicohPrinter\disk1\MPC4504e.inf"
```

Then open `scripts/Set-DefaultPrinter.ps1` and set `$PrinterName` to the same name.

To find the exact driver name, run this and copy the name in quotes for your model:

```powershell
Select-String -Path "\\YOUR-SERVER\SoftwareDeploy\RicohPrinter\disk1\MPC4504e.inf" -Pattern '"RICOH[^"]*"' | Select-Object -First 5
```

### Step 3: Copy the startup script to the server

The server's `scripts` folder (also called NETLOGON) is a place every computer in the domain can already read. Open PowerShell **as administrator** and run:

```powershell
Copy-Item "C:\Users\<you>\Downloads\Install-NetworkPrinter.ps1" -Destination "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\Install-NetworkPrinter.ps1"
```

Check that it worked. This should say `True`:

```powershell
Test-Path "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\Install-NetworkPrinter.ps1"
```

### Step 4: Point Group Policy at it

Group Policy is the Windows tool that pushes settings out to every computer.

1. Open **Group Policy Management**. Create a GPO and link it to the OU that holds the computers.
2. Right-click it and choose **Edit**.
3. Go to **Computer Configuration → Policies → Windows Settings → Scripts → Startup**.
4. On the **Scripts** tab, click **Add** and enter:
   - **Script Name:** `powershell.exe`
   - **Script Parameters:** `-NoProfile -ExecutionPolicy Bypass -File "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\Install-NetworkPrinter.ps1"`
5. Click **OK**, then **Apply** and **OK**.

> **Why this way?** Running it through `powershell.exe` with `-ExecutionPolicy Bypass` stops Windows from blocking the script because it was downloaded from the internet.

### Step 5: Set up the sign-in script (default printer)

1. Copy `Set-DefaultPrinter.ps1` to the same server folder as in Step 3.
2. In the same GPO, go to **User Configuration → Policies → Windows Settings → Scripts → Logon**, and add it the same way: `powershell.exe` with `-NoProfile -ExecutionPolicy Bypass -File "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\Set-DefaultPrinter.ps1"`.
3. Go to **Computer Configuration → Policies → Administrative Templates → System → Group Policy**. Open **Configure user Group Policy loopback processing mode**, choose **Enabled**, set **Mode** to **Merge**, and click **OK**.

> **What's loopback for?** Normally, sign-in settings follow the person's account, which lives in a different folder in Active Directory. Loopback makes the computer hand its own sign-in settings to whoever signs in, so everyone who uses these computers gets the printer as their default.
>
> **Tip:** the list of settings is long. Click the **Setting** column header to sort it, and the loopback setting appears among the entries starting with "Configure".

### Step 6: Test on one computer

1. On a test computer, open PowerShell as administrator and run `gpupdate /force`. This makes the computer pick up the policy right away.
2. **Restart the computer.** Startup scripts only run during a real restart.
3. Sign in and check:
   - The printer appears in **Settings → Bluetooth & devices → Printers & scanners**
   - It's the default printer
   - It prints in black and white

## Updating the script later

Edit the script in this repository, then copy it to the server again with the command from Step 3. Computers pick up the new version at their next restart.

## If something goes wrong

Each computer keeps a log of what the startup script did:

`C:\Windows\Temp\PrinterDeploy.log`

**No log file at all?** The script never ran. Work through these in order:

1. **Is the policy reaching the computer?** Run `gpresult /scope computer /r` and look for the GPO under "Applied Group Policy Objects". If it's missing, the computer isn't in the OU that holds the computers, or the GPO isn't linked.
2. **Is the script really on the server?** Run the `Test-Path` command from Step 3. If it says `False`, copy the script again.
3. **Does the GPO point to the right file?** In Group Policy Management, click the GPO and open the **Settings** tab. Under Startup, the file path must match the file on the server exactly.
4. **Did you restart?** `gpupdate` alone doesn't run startup scripts.

**There's a log, but it shows an error:**

| What the log says | What it means |
|---|---|
| `INF not found` | The computer can't open the driver folder. Check the path and that Domain Computers can read it. |
| `Driver name not found` | The driver name in the script doesn't match the driver file. The log lists the correct names. |

**The printer is there but isn't the default:** sign out and back in. If it's still not the default, check that loopback (Step 5) is turned on.
