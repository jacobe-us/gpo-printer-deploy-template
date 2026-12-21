# Changelog

## Unreleased
- Check the named User ID field and try to restore the previous PrintTicket if verification fails.

- Check Hold Print before changing the default queue. Required mode stops on missing templates. Optional mode logs the skip.


## 2.0.0 (2026-12-08)

Startup script:
- The old printer is removed only after the new printer is created and verified. A failed install no longer takes away a working printer.
- Every step is checked, and the log only says "Done" when everything succeeded. pnputil's exit code and output are captured.
- Driver errors now say whether the name is missing from the INF (and list the names that are there) or something else failed.
- The port name comes from the IP address. Changing the IP creates a new port, moves the printer to it, and removes the old port if it's unused.
- If the driver name changes, the printer is switched to the new driver.
- New `$Mode = "Remove"` setting to retire the printer.
- The log records the script version and the settings each time it runs.

Sign-in script:
- Waits for the printer before changing anything, and changes nothing if it never appears.
- Checks that setting the default actually worked.
- Writes a log for each person under `%LOCALAPPDATA%\PrinterDeploy`.
- Optional Hold Print: applies a template captured with `tools/Capture-HoldPrintTemplate.ps1`, filling in each person's Windows username as the User ID, and checks that it took effect.

Guide:
- More accurate wording about which printers are tested.
- Explains which execution policies unblocking does and doesn't fix (RemoteSigned vs AllSigned).
- New sections: Hold Print, changing settings later, retiring the printer, a pilot checklist with a deliberate failure test, the logon script delay setting.
- `index.html` is now built from the README by `tools/build_guide.py`.

## 1.0.0 (2026-12-08)

- First version: startup script installs the driver, port and printer and sets black and white; sign-in script sets the default printer.
