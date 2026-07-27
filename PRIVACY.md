# Privacy Policy — Picture Manager Server

**Last updated:** [TODO: insert date before publishing]
**Operator / Data controller:** PJAZCORP (individual, unregistered) — pjazcorp@gmail.com

> This document is a draft. It has not been reviewed by a lawyer and must be reviewed against the laws of every country where this software is distributed before publication.

---

## 1. What this software is

Picture Manager Server ("the Software") is software that you install and run **on your own computer**. It lets your phone(s) back up photos to that computer over your local network. This is a self-hosted tool, not a cloud service: we (the developer) do not operate any central server that receives, stores, or has access to your photos.

## 2. What data is processed, and where it goes

| Data | Where it is processed | Sent to the developer? |
|---|---|---|
| Your photos | Uploaded from your phone directly to the Software running on your own computer | No |
| Pairing PIN | Generated temporarily in memory on your computer during setup; not written to disk | No |
| Device authentication token (JWT) | Stored on your phone; used only to authenticate to your own server | No |
| Wi-Fi network name (SSID) | Displayed on the local setup page / embedded in the local pairing QR code, to help you confirm your phone is on the correct network | No |
| Local IP address | Used so your phone and your computer can find each other on your home network | No |

By design, none of the data above leaves your local network through the Software's normal operation.

## 3. Optional error reporting (if enabled by you)

A future version of the Software may offer an optional feature to send crash/error reports to our support inbox so we can fix bugs. If this feature exists in your version:

- It is **off by default**. You must explicitly turn it on in settings.
- Before sending, the report is stripped of personal information where feasible (no photos, no file names, no Wi-Fi network name, no authentication tokens/PINs, no full file paths containing your username).
- A report typically contains only: app/software version, operating system, an error type/message, and a timestamp.
- You can turn this feature off at any time.
- If our support inbox is hosted by a provider located outside your country, sending a report may involve an international transfer of the limited data described above.

## 4. Data we do not have access to

Because the Software is self-hosted, we cannot see, access, or retrieve your photos or other personal files at any time, under any circumstances, unless you voluntarily send them to us (for example, by attaching a photo to a support email yourself).

## 5. Data retention

Photos and pairing data are stored only on your own computer, for as long as you choose to keep them. You control deletion directly by deleting files or uninstalling the Software — we have no separate copy to delete.

## 6. Your rights

Because your data stays on your own device, you already have full, direct control over access, export, and deletion at all times. If you opted into error reporting, you may contact us to request deletion of any report you sent us.

## 7. Children's data

The Software is a general-purpose personal/family photo tool and is not directed specifically at children. Because it is likely to be used to store family photos that include images of children, please note: where applicable law requires the consent of a parent or legal representative before processing a child's personal information (for example, Korea's Personal Information Protection Act, which requires such consent for children under the age of 14, or Japan's Act on the Protection of Personal Information), the account holder is solely responsible for obtaining and maintaining any consent required by law before using the Software to store such data. The developer does not independently verify age, collect such consent, or have access to any data processed by the Software (see Section 4).

## 8. Changes to this policy

We may update this policy as the Software changes (for example, when new features are added). Material changes will be noted in the release notes.

## 9. Contact

pjazcorp@gmail.com
