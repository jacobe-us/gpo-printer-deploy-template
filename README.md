# Network Printer Deployment with Group Policy

Two PowerShell scripts that set up a direct-IP network printer on every computer in an Active Directory OU, using Group Policy. Tested with a Ricoh MP C4504ex using Ricoh's model-specific PCL 6 driver. The approach (an INF driver, an IP port, Add-Printer) is standard Windows printing, but other models and drivers haven't been tested yet.

## Start with a pilot

| Deployment | Evidence | Next check |
|---|---|---|
| Ricoh MP C4504ex with model-specific PCL 6 | Tested configuration reported in this project | Confirm the exact driver name and test a second sign-in |
| Hold Print | Depends on the driver's PrintTicket representation | Verify the held job and user ID at the device |
| Other models, including Canon | Unverified with this template | Validate the driver and queue in isolation before rollout |

Use the [pilot checklist and diagnostic guide](docs/pilot.md) before expanding the OU. For shared queues, compare the [staff printer GPO design](https://github.com/jacobe-us/k12-gpo-baseline/blob/main/gpos/GPO-U-Prn-Staff-Printers.md). Avoid assigning competing defaults to the same user.

## What this does, in plain English

When a computer starts up, it sets up the printer by itself. When someone signs in, that printer becomes their default. Nobody has to install anything by hand.

- **Printer:** Your printer (tested: Ricoh MP C4504ex)
- **Network address:** Your printer's IP address (example: `192.168.1.50`)
- **Prints in:** black and white by default (color is still available for a single print job)
- **Who gets it:** Every computer in the Active Directory folder (OU) you choose

## How it works

There are two small scripts, and each one runs at a different moment:

| Script | When it runs | What it does |
|---|---|---|
| `Install-NetworkPrinter.ps1` | When the computer starts | Installs the printer, keeps its settings correct, and sets black and white |
| `Set-DefaultPrinter.ps1` | When someone signs in | Makes this printer their default |

**Why two scripts?** Installing a printer needs administrator rights, and regular staff accounts don't have them. So the computer installs the printer by itself at startup, and the sign-in script only picks the default, which anyone is allowed to do.

**It checks its own work.** After each step, the startup script confirms the step really happened before moving on. If anything fails, it stops, writes the reason to its log, and leaves the computer's existing printers alone.

## What happens day to day

- **The first time a computer starts:** the printer gets installed. This adds about a minute to startup.
- **Every startup after that:** the computer checks that the printer is still there with the right settings, and fixes anything that drifted. This takes a second or two.
- **Black and white comes back at every startup.** Someone can choose color for one print job, but the default returns to black and white.
- **The printer becomes the default again at every sign-in.** If someone picks a different default, it switches back the next time they sign in.
- **Sign-in timing:** by default, Windows waits about 5 minutes after sign-in before running sign-in scripts, so the default printer may not switch right away. To make it immediate, see Step 5.

## Files in this repository

| File | What it is |
|---|---|
| `README.md` | This guide |
| `index.html` | The same guide as a web page, easier to read or print |
| `scripts/Install-NetworkPrinter.ps1` | The startup script |
| `scripts/Set-DefaultPrinter.ps1` | The sign-in script |
| `tools/Capture-HoldPrintTemplate.ps1` | One-time tool for setting up Hold Print (optional) |
| `tools/build_guide.py` | Rebuilds `index.html` from this README, so the two always match |
| `CHANGELOG.md` | What changed in each version |
| `LICENSE` | Permission for others to use and change the scripts (MIT) |

## Setting it up

*This section is for whoever manages the computers.*

### Step 1: Put the printer driver where computers can reach it

The driver is the software that lets Windows talk to the printer. Download the driver for your printer model from the manufacturer's website and unzip it onto a shared folder, for example `\\YOUR-SERVER\SoftwareDeploy\RicohPrinter\disk1`. Use the plain driver download, not the installer with a setup wizard. For Ricoh, the setup-wizard version (`RV_SETUP.exe`) won't work.

The computers need permission to read that folder: give **Domain Computers** Read access to it.

### Step 2: Fill in the settings

Open `scripts/Install-NetworkPrinter.ps1` in Notepad and change the lines at the top:

```powershell
$Mode           = "Install"                 # "Install", or "Remove" to retire the printer
$PrinterName    = "RICOH Printer"           # The name people will see
$PrinterIP      = "192.168.1.50"            # The printer's IP address
$DriverName     = "RICOH MP C4504ex PCL 6"  # Exact name from the driver file
$InfPath        = "\\YOUR-SERVER\SoftwareDeploy\RicohPrinter\disk1\MPC4504e.inf"
$OldPrinterName = ""                        # Optional: an older printer name to remove
$BlackAndWhite  = $true
```

Then open `scripts/Set-DefaultPrinter.ps1` and set `$PrinterName` to the same name.

To find the exact driver name, run this and copy the name in quotes for your model:

```powershell
Select-String -Path "\\YOUR-SERVER\SoftwareDeploy\RicohPrinter\disk1\MPC4504e.inf" -Pattern '"RICOH[^"]*"' | Select-Object -First 5
```

If your printer is a different brand, change `RICOH` in that command to the brand name.

### Step 3: Copy the startup script to the server

The server's `scripts` folder (also called NETLOGON) is a place every computer in the domain can already read. Open PowerShell **as administrator** and run:

```powershell
Copy-Item "C:\Users\<you>\Downloads\Install-NetworkPrinter.ps1" -Destination "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\Install-NetworkPrinter.ps1"
```

Check that it worked. This should say `True`:

```powershell
Test-Path "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\Install-NetworkPrinter.ps1"
```

**Then remove the "downloaded from the internet" mark.** Windows tags files that came from a browser or chat, and the tag stays on the file after you copy it. At startup there's nobody to answer the security warning it causes, so Windows quietly skips the script. Unblock it once on the server:

```powershell
Unblock-File "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\Install-NetworkPrinter.ps1"
```

> **Why this matters even with `-ExecutionPolicy Bypass`:** many school domains set a PowerShell execution policy through Group Policy, and that setting overrides `Bypass`. See "If Windows blocks the script" below for exactly which policies unblocking fixes and which it doesn't.

### Step 4: Point Group Policy at it

Group Policy is the Windows tool that pushes settings out to every computer.

1. Open **Group Policy Management**. Create a GPO and link it to the OU that holds the computers.
2. Right-click it and choose **Edit**.
3. Go to **Computer Configuration → Policies → Windows Settings → Scripts → Startup**.
4. On the **Scripts** tab, click **Add** and enter:
   - **Script Name:** `powershell.exe`
   - **Script Parameters:** `-NoProfile -ExecutionPolicy Bypass -File "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\Install-NetworkPrinter.ps1"`
5. Click **OK**, then **Apply** and **OK**.

### Step 5: Set up the sign-in script (default printer)

Copy `Set-DefaultPrinter.ps1` to the same server folder as in Step 3, and unblock it the same way:

```powershell
Unblock-File "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\Set-DefaultPrinter.ps1"
```

Then:

1. In the same GPO, go to **User Configuration → Policies → Windows Settings → Scripts → Logon**, and add it the same way: `powershell.exe` with `-NoProfile -ExecutionPolicy Bypass -File "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\Set-DefaultPrinter.ps1"`.
2. Go to **Computer Configuration → Policies → Administrative Templates → System → Group Policy**. Open **Configure user Group Policy loopback processing mode**, choose **Enabled**, set **Mode** to **Merge**, and click **OK**.
3. *(Optional, recommended)* In the same folder, open **Configure Logon Script Delay**, choose **Enabled**, set it to **0** minutes, and click **OK**. Otherwise Windows waits about 5 minutes after sign-in before running the script.

> **What's loopback for?** Normally, sign-in settings follow the person's account, which lives in a different folder in Active Directory. Loopback makes the computer hand its own sign-in settings to whoever signs in, so everyone who uses these computers gets the printer as their default.
>
> **Tip:** the list of settings is long. Click the **Setting** column header to sort it alphabetically.

### Step 6: Test on one computer (pilot)

1. On a test computer, open PowerShell as administrator and run `gpupdate /force`. This makes the computer pick up the policy right away.
2. **Restart the computer.** Startup scripts only run during a real restart.
3. Sign in and check:
   - The startup log at `C:\Windows\Temp\PrinterDeploy.log` ends with `==== Done (Install) ====`
   - The printer appears in **Settings → Bluetooth & devices → Printers & scanners**
   - It's the default printer (check `%LOCALAPPDATA%\PrinterDeploy\DefaultPrinter.log` if not)
   - It prints in black and white
4. Restart once more. The log should show "present" for each step and change nothing.

**Before rolling out widely,** also test a failure on purpose: put a wrong driver name in the settings on a computer that already has a working printer, and restart. The log should show `ERROR:` with the reason, and the existing printer should still work. Then put the right name back.

## Hold Print with each person's username (optional)

Hold Print keeps a job at the printer until the person releases it there. The printer finds their jobs by **User ID**, so this setup fills in each person's Windows username automatically.

Printer brands store these settings in their own way, so instead of guessing, you set it up by hand once and the scripts copy it:

1. On a computer that has the printer, sign in with your **normal account**.
2. Open the printer's **Printing Preferences**. Set **Job Type** to **Hold Print**, set the **User ID** to your own Windows username, and click **OK**.
3. Run the capture tool in PowerShell (not as administrator):
   `powershell -ExecutionPolicy Bypass -File .\tools\Capture-HoldPrintTemplate.ps1`
4. It saves `HoldPrintTemplate.xml` to your Desktop and tells you whether it found Hold Print and your username.
5. Copy the file to the server and unblock it (command below).
6. In `scripts/Set-DefaultPrinter.ps1`, set `$HoldPrintTemplate` to that path, then copy and unblock the sign-in script again (Step 5).

```powershell
Copy-Item "$env:USERPROFILE\Desktop\HoldPrintTemplate.xml" -Destination "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\HoldPrintTemplate.xml"
Unblock-File "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\HoldPrintTemplate.xml"
```

At each sign-in, the script puts in that person's username and applies the settings. The sign-in log shows `Hold Print applied with User ID ...`.

> **Driver compatibility.** Capture and sign-in require one named Hold, HoldPrint, JobHoldPrint or HoldJob option under a feature. For per-user assignment the template must contain one exact `{USERNAME}` Value element. Review the XML for fixed personal data before distributing it. Other driver encodings require manual review. Test release under two separate users before rollout.
>
> **Check your printer's User ID limits.** Some printers only accept short User IDs (for example, up to 8 characters). If your usernames are longer, test a long one before rolling out.

## Changing settings later

Edit the script, copy it to the server again, and unblock it (Step 3). Computers apply the change at their next restart. Here's what the startup script handles by itself:

| You change | What happens at the next restart |
|---|---|
| **The printer's IP address** | A new port is created for the new address, the printer is moved to it, and the old port is removed if nothing else uses it |
| **The driver name** | The new driver is installed and the printer is switched to it |
| **The printer's name** | Put the old name in `$OldPrinterName`. The new printer is created and checked first, and only then is the old one removed |
| **Black and white** | Set `$BlackAndWhite = $false` to stop forcing it |

If anything fails along the way, the script stops and leaves the existing printer as it was.

> **Version check:** the first line of each run in the log shows the script version, for example `Start v2.0.0`. That tells you which copy actually ran on a computer.

## Retiring the printer

Unlinking the GPO does **not** remove the printer from computers that already have it. To remove it:

1. In the startup script, set `$Mode = "Remove"`.
2. Copy it to the server and unblock it (Step 3).
3. After the computers have restarted, remove the startup and sign-in scripts from the GPO (or unlink it).

Remove mode deletes the printer and its port, if no other printer uses the port. It leaves the driver installed, since other printers may share it.

## If Windows blocks the script

Windows decides whether to run a script based on the PowerShell **execution policy**. Check which policy applies on a computer:

```powershell
Get-ExecutionPolicy -List
```

If **MachinePolicy** or **UserPolicy** shows anything other than `Undefined`, a Group Policy setting is in charge and overrides `-ExecutionPolicy Bypass`. What to do depends on the value:

| Policy | What it means | What to do |
|---|---|---|
| `Undefined`, `Bypass` or `Unrestricted` | Nothing in Group Policy is forcing a policy | `Bypass` in Step 4 is enough. Unblocking is still a good habit |
| `RemoteSigned` | Scripts from "the internet" need a signature | Unblock the file (Step 3). **Also** make sure Windows sees your server as local, not internet: see "Treat the domain's shares as trusted" below. Server addresses with a dot in them, like `\\YOUR-DOMAIN`, are often treated as internet addresses even after unblocking |
| `AllSigned` | Every script must be signed by a trusted publisher | Unblocking **doesn't** help. The scripts must be signed (see "Sign the scripts" below) |

### Treat the domain's shares as trusted

This tells every computer that files on your domain's shares are local, not from the internet.

1. In Group Policy Management, edit a GPO that applies to your computers.
2. Go to **Computer Configuration → Policies → Administrative Templates → Windows Components → Internet Explorer → Internet Control Panel → Security Page**.
3. Open **Site to Zone Assignment List**, choose **Enabled**, and click **Show**.
4. Add a row: **Value name** `file://YOUR-DOMAIN`, **Value** `1` (1 means Local Intranet). Click **OK** twice.

> This setting still works on Windows 10 and 11, even though it lives under Internet Explorer.

### Sign the scripts

If your organization has a code-signing certificate, sign each script with `Set-AuthenticodeSignature`, and deploy the certificate to Trusted Publishers on the computers. Signed scripts run under `RemoteSigned` and `AllSigned`. Re-sign the script every time you change it.

## If something goes wrong

There are two logs:

- **Startup log** (one per computer): `C:\Windows\Temp\PrinterDeploy.log`
- **Sign-in log** (one per person): `%LOCALAPPDATA%\PrinterDeploy\DefaultPrinter.log`

**No startup log at all?** The script never ran. Work through these in order:

1. **Is the policy reaching the computer?** Run `gpresult /scope computer /r` and look for the GPO under "Applied Group Policy Objects". If it's missing, the computer isn't in the OU that holds the computers, or the GPO isn't linked.
2. **Is the script really on the server?** Run the `Test-Path` command from Step 3. If it says `False`, copy the script again.
3. **Does the GPO point to the right file?** In Group Policy Management, click the GPO and open the **Settings** tab. Under Startup, the file path must match the file on the server exactly.
4. **Did you restart?** `gpupdate` alone doesn't run startup scripts.
5. **Is Windows blocking the script?** Run the GPO's command by hand in PowerShell as administrator (command below). If you get a **Security warning**, press **D** (Do not run) and see "If Windows blocks the script" above.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\Install-NetworkPrinter.ps1"
```

**The startup log ends with `ERROR:`.** The line before `==== Failed ====` says what went wrong:

| What the log says | What it means |
|---|---|
| `INF not found or not readable` | The computer can't open the driver folder. Check the path and that Domain Computers can read it. |
| `pnputil failed with exit code ...` | Windows refused the driver. The log includes pnputil's own output with the reason. |
| `Driver name '...' is not in the INF` | The driver name in the settings doesn't match the driver file. The log lists the names that are in it. |
| `Port '...' exists but points to ...` | A port with that name already exists for a different address. Remove that port on the computer, then restart. |
| `Printer uses driver/port ..., expected ...` | Windows didn't apply a change. Restart once more, and if it repeats, remove the printer by hand and restart. |

**The printer is there but isn't the default:** check the sign-in log. `Printer not found after 120 seconds` means the startup script hadn't finished yet. Sign out and back in. If there's no sign-in log, check that loopback (Step 5) is on.
