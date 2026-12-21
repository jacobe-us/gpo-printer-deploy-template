# Network Printer Deployment with Group Policy

I split this into two scripts because installing a printer and making it someone's default happen under different accounts. The computer installs the printer at startup. The user logon script waits for the queue and sets the default.

The tested setup uses a Ricoh MP C4504ex with Ricoh's model-specific PCL 6 driver. If you're using a different model, check the driver name in the INF and test the printer preferences before deploying it to the rest of the OU.

## Start with a pilot

| Deployment | Evidence | Next check |
|---|---|---|
| Ricoh MP C4504ex with model-specific PCL 6 | Tested configuration reported in this project | Confirm the exact driver name and test a second sign-in |
| Hold Print | Depends on the driver's PrintTicket representation | Verify the held job and user ID at the device |
| Other models, including Canon | Unverified with this template | Validate the driver and queue in isolation before rollout |

Use the [pilot checklist and diagnostic guide](docs/pilot.md) before expanding the OU. For shared queues, compare the [staff printer GPO design](https://github.com/jacobe-us/k12-gpo-baseline/blob/main/gpos/GPO-U-Prn-Staff-Printers.md). Avoid assigning competing defaults to the same user.

## What happens at startup and sign-in?

| Script | Runs as | What to check |
|---|---|---|
| `Install-NetworkPrinter.ps1` | SYSTEM at startup | Driver, port, printer name and black-and-white preference |
| `Set-DefaultPrinter.ps1` | Signed-in user | Default queue and optional Hold Print settings |

On the next startup the installer checks the queue's driver and port again. If you've set `$BlackAndWhite` to `$true`, check the startup log for a warning if the driver still reports color. A failed run can leave some changes in place, so check the log before retrying.

If the printer shows up but isn't the default, I check the logon script first. Did it run for that user? Was the queue there yet? If you're linking the user settings to the computer OU, check [Group Policy loopback processing](https://learn.microsoft.com/en-us/troubleshoot/windows-server/group-policy/loopback-processing-of-group-policy) and the logon delay in Step 5.

For the PowerShell parameters, see Microsoft's [Add-Printer](https://learn.microsoft.com/en-us/powershell/module/printmanagement/add-printer) and [Set-PrintConfiguration](https://learn.microsoft.com/en-us/powershell/module/printmanagement/set-printconfiguration) documentation. Test the job at the printer as well, especially if you're using Hold Print.

## Files in this repository

| File | What it is |
|---|---|
| `README.md` | This guide |
| `index.html` | The same guide as a web page, easier to read or print |
| `scripts/Install-NetworkPrinter.ps1` | The startup script |
| `scripts/Set-DefaultPrinter.ps1` | The sign-in script |
| `tools/Capture-HoldPrintTemplate.ps1` | One-time tool for setting up Hold Print (optional) |
| `tools/build_guide.py` | Rebuilds `index.html` from this README, after edits |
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
3. *(Optional, recommended)* In the same folder, open **Configure Logon Script Delay**, choose **Enabled**, set it to **0** minutes, and click **OK**. Check the effective logon delay if the default takes several minutes to change.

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

Hold Print keeps a job at the printer until the person releases it there. The printer finds their jobs by **User ID**, so check that the template contains the `{USERNAME}` placeholder if you want the script to supply the signed-in user's name.

Printer brands store these settings in their own way, so instead of guessing, you set it up by hand once and the scripts copy it:

1. On a computer that has the printer, sign in with your **normal account**.
2. Open the printer's **Printing Preferences**. Set **Job Type** to **Hold Print**, set the **User ID** to your own Windows username, and click **OK**.
3. Run the capture tool in PowerShell (not as administrator):
   `powershell -ExecutionPolicy Bypass -File .\tools\Capture-HoldPrintTemplate.ps1`
4. It saves `HoldPrintTemplate.xml` to your Desktop and tells you whether it found Hold Print and your username.
5. Copy the file to the server and unblock it (command below).
6. In `scripts/Set-DefaultPrinter.ps1`, set `$HoldPrintTemplate` to that path. Set `$HoldPrintMode` to `Required` if a missing template should stop the default change. `Optional` allows a missing file and `Disabled` skips the check. In either `Optional` or `Required`, a template that exists but can't be read, parsed or verified stops the script before the default changes. Then copy and unblock the sign-in script again (Step 5).

```powershell
Copy-Item "$env:USERPROFILE\Desktop\HoldPrintTemplate.xml" -Destination "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\HoldPrintTemplate.xml"
Unblock-File "\\YOUR-DOMAIN\SYSVOL\YOUR-DOMAIN\scripts\HoldPrintTemplate.xml"
```

If the template includes `{USERNAME}`, check the sign-in log for the user ID and send a test page. Confirm it waits for release under the right account.

> **Check the driver before distributing the template.** If the capture tool can't find your username, don't assume the printer will fill it in for you. Check the XML for fixed personal information. Sign in as two different users and confirm that each job waits for release under the correct ID.
>
> **Check your printer's User ID limits.** Some printers only accept short User IDs (for example, up to 8 characters). If your usernames are longer, test a long one before rolling out.

## Changing settings later

Edit the script, copy it to the server again, and unblock it (Step 3). Computers apply the change at their next restart. Here's what the startup script handles by itself:

| You change | What happens at the next restart |
|---|---|
| **The printer's IP address** | A new port is created for the new address, the printer is moved to it, and the old port is removed if nothing else uses it |
| **The driver name** | The new driver is installed and the printer is switched to it |
| **The printer's name** | Put the old name in `$OldPrinterName`. The new printer is created and checked first, and only then is the old one removed |
| **Black and white** | Set `$BlackAndWhite = $false` to leave the color preference alone |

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

## Why did the page come out right away?

If the printer installs but jobs print right away, check the sign-in log. Setting a default printer and holding a job are separate steps. [Run the pilot](docs/pilot.md) with two accounts before relying on this for confidential printing.
