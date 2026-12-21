# Verify a printer deployment

Choose a pilot computer and two test users. Record the current queue, port, driver, default and old printer name privately. Leave retirement of the previous queue out of the first pilot.

| Checkpoint | What to observe | If it fails |
|---|---|---|
| Startup | One queue with the expected driver and IP port | Read `C:\Windows\Temp\PrinterDeploy.log`. Confirm Spooler status and computer access to driver files. |
| Sign-in | The intended default for the current user | Read `%LOCALAPPDATA%\PrinterDeploy\DefaultPrinter.log` in that user's session. Check user policy scope and queue arrival time. |
| Second restart | Same queue and port, no duplicates | Compare configured names and existing port address. Review shared dependencies before removing a port. |
| Second user | Correct default and separate preferences | Check user context and conflicting default-printer policies. |
| Optional Hold Print | A harmless test page waits for release under the correct user ID | If it prints immediately or appears under another ID, stop the rollout and review the driver template. |

## Interpreting a successful log

Illustrative messages from the sign-in script can appear together.

```text
Optional Hold Print template unavailable. Skipped.
Set as default printer.
==== Done ====
```

With `$HoldPrintMode = "Required"`, try a missing template first. Expect exit 1 before any change to the default. Then supply the template and test each user. Disabled skips the template entirely. Neither setting clears existing preferences or prevents a user from printing to a queue that was already installed.

In the Optional example above, the default succeeded while Hold Print was skipped. Even when the template applies, the script can only verify a recognized feature/option pair and an exact XML value. An exact value alone cannot establish what a proprietary field means. Confirm the selected job type and actual behavior on the device for each test user.

> **Driver compatibility.** Capture and sign-in require one named Hold, HoldPrint, JobHoldPrint or HoldJob option under a feature. For per-user assignment the template must contain one exact `{USERNAME}` Value element. Review the XML for fixed personal data before distributing it. Other driver encodings require manual review. Test release under two separate users before rollout.

## Rollback

Remove the pilot from the new assignment and restore the previous default and queue as needed. Removing policy scope alone may leave installed objects behind. Confirm printing on the original path after another restart and sign-in. Record the driver version, observed results and decision before expanding scope.

[Return to installation](../README.md)

If the driver rejects a change or the readback fails, the script tries to put back the previous PrintTicket and reads it again. A driver can rewrite the XML. Treat a mismatch as unverified and inspect the preferences manually. Even a matching old ticket can contain a previous user's ID. Stop printing until you confirm the job type and ID on the device, especially if the queue was already the default.
