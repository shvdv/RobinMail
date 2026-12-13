<p align="center">
  <img src="Robin1024.png" alt="RobinMail" width="128">
</p>

<h1 align="center">RobinMail</h1>

<p align="center">
  Turn the emails on your Mac into a clean contact list. Free, with no limits and no in-app purchases.
</p>

<p align="center">
  <a href="https://paypal.me/robinmail546"><img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-PayPal-0070BA?logo=paypal&logoColor=white" alt="Buy me a coffee via PayPal"></a>
</p>

## What it does

Drop in `.eml`, `.emlx` or `.mbox` files, or a whole Apple Mail export, and RobinMail finds the people in them: names, companies, job titles, phone numbers and LinkedIn profiles from email headers and signatures.

- Imports thousands of emails in seconds
- Finds and merges duplicates, and flags conflicting names and companies for review
- Watches a folder and imports new mail automatically
- Exports to CSV (including a version made for Excel), vCard, or straight to your clipboard
- Everything stays on your Mac: no account, no cloud, no tracking

Requires macOS 14 or later.

## Support RobinMail

RobinMail is free. If it saves you time, you can [buy me a coffee via PayPal](https://paypal.me/robinmail546). Thank you!

## Building from source

```bash
swift build        # build
swift test         # run the tests
xcodegen generate  # regenerate the Xcode project after adding or removing files
```

Open `RobinMail.xcodeproj` and run the **RobinMail** scheme to build the app in Xcode.

## Licence

RobinMail is released under the [MIT License](LICENSE).
