# Install AV Remote on your iPhone from Windows (no Mac, free Apple ID)

There are two parts. First, GitHub builds the iPhone app file (`AVRemote.ipa`) on one of its Mac computers. Then Sideloadly on your Windows PC installs the file on your iPhone and signs it with your free Apple ID. The installed app works on its own; your PC doesn't need to stay on.

## Part 1: Get the .ipa

The project includes `.github/workflows/build-ios.yml`, which does the build.

1. The project goes into a GitHub repository (Claude can do this for you once GitHub is connected).
2. On GitHub, open the repository → **Actions** → **Build iPhone app** → **Run workflow**. It also runs on every push to `main`.
3. After about 5 to 10 minutes, open the finished run and download **AVRemote-ipa** under *Artifacts*. Unzip it to get `AVRemote.ipa`.

Mac build minutes are free on public repositories. On a private repository, GitHub's free plan covers roughly 8 to 10 builds a month.

## Part 2: Install it with Sideloadly

### One-time setup

1. Install **iTunes** and **iCloud** for Windows from Apple's website (apple.com/itunes and apple.com/icloud). Sideloadly needs the Apple website versions; the Microsoft Store versions may not work.
2. Install **Sideloadly** from https://sideloadly.io.
3. Plug the iPhone into the PC with a cable. Unlock it and tap **Trust This Computer**.

### Install

4. Open Sideloadly. Your iPhone appears at the top.
5. Drag `AVRemote.ipa` onto the Sideloadly window.
6. Enter your **Apple ID** email and click **Start**. Type your Apple ID password, and the two-factor code if asked. Sideloadly sends these only to Apple.
7. Wait for **Done**.

### On the iPhone (first time only)

8. **Settings → General → VPN & Device Management** → tap your Apple ID under *Developer App* → **Trust**.
9. **Settings → Privacy & Security → Developer Mode** → turn it on and restart. Confirm **Turn On** after the restart.
10. Open **AV Remote**. Tap **Allow** when it asks to find devices on your local network, then tap **Search for receivers** (or type the receiver's IP address).

## Every 7 days

Apps signed with a free Apple ID stop opening after 7 days. To renew, plug in the iPhone and run Sideloadly again with the same `.ipa`. Your saved receiver is kept. Sideloadly's *Auto-refresh* option can renew it over Wi-Fi while the PC is on.

A free Apple ID can have up to 3 sideloaded apps at a time.

## If something goes wrong

- **"Unable to Verify App" or the app won't open:** do step 8 again. After 7 days, re-sign it (see above).
- **Sideloadly can't see the iPhone:** reinstall iTunes from Apple's website, unlock the phone, and try another cable or USB port.
- **Developer Mode is missing:** it appears after the first sideload attempt. Run step 6 once, then look again.
- **Apple ID error mentioning maximum App IDs:** a free Apple ID can register 10 app IDs a week. Wait a few days, or reuse the same `.ipa`.
