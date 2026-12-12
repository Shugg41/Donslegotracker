# TCL TV fix: get rid of the ads on a TCL Google TV

A TCL Google TV is full of ads: sponsored rows on the home screen, TCL's own "free channels"
and promo pop-ups, and Samba TV software that watches what's on screen to target ads. This repo
fixes that in three parts, and every change can be undone.

| Part | Where | Time | What you get |
|---|---|---|---|
| 1. New home screen | TV only | 10 min | No ad rows on the home screen. **The biggest win.** |
| 2. Switch off TCL's ad and tracking apps | TV + Mac | 20 min | No TCL promos, no Samba TV tracking, no sneaky app installs |
| 3. Close up | TV + Mac | 2 min | Developer mode off again |

Nothing is uninstalled, only **switched off**. One command switches it all back on, and a
factory reset also brings everything back.

---

## Part 1: a new home screen (TV only, no computer)

1. On the TV, open the **Google Play Store** app and install **Projectivy Launcher**.
2. Open Projectivy. It walks you through making it your home screen. When it asks for an
   **Accessibility** permission (that's how it takes over the Home button), allow it.
3. Press **Home** on the remote. You should land on Projectivy, with no ads.
4. While you're in the TV's settings:
   - **Settings > Privacy > Ads**: turn on "Opt out of Ads Personalization", and choose
     "Delete advertising ID".
   - **Settings > Privacy > Usage & Diagnostics**: off.
   - If you see anything about **Samba TV** or "Viewing information" in TCL's settings: turn it off.

The Google TV home screen is still there underneath (on purpose: voice search and casting need
it), it just isn't what the Home button opens any more.

> **Remote feels laggy afterwards?** On some TVs Projectivy's Accessibility permission slows the
> remote a little. Turn it off in **Settings > Accessibility**; Projectivy still works, it just
> can't grab the Home button as reliably.

---

## Part 2: switch off TCL's ad and tracking apps (TV + Mac)

### On the TV: turn on developer mode (one time)

1. **Settings > System > About**. Scroll down to **Android TV OS build** and press OK on it
   **7 times**. It says "You are now a developer".
2. Back to **Settings > System > Developer options**. Turn on **USB debugging**.
3. Find the TV's address: **Settings > Network & Internet**, choose your Wi-Fi. Write down the
   **IP address** (it looks like `192.168.1.23`).

The Mac must be on the **same Wi-Fi** as the TV.

### On the Mac: open Terminal

Press **Command-Space**, type **Terminal**, press Return. A window with text opens. Each step below
is one line: copy it, paste it into Terminal (Command-V), and press Return.

**Step 1: download the tool** (once)

```
mkdir -p ~/tv-fix && curl -fsSL https://raw.githubusercontent.com/Shugg41/Donslegotracker/main/tv.sh -o ~/tv-fix/tv.sh && bash ~/tv-fix/tv.sh setup
```

This downloads Google's official ADB tool (the standard way to talk to Android devices) into a
folder called `tv-fix` in your home folder. If the newest version doesn't run on an older Mac,
it picks an older one by itself.

**Step 2: connect to the TV**

```
bash ~/tv-fix/tv.sh connect
```

Type the TV's IP address when it asks. **Look at the TV**: it asks "Allow USB debugging?". Tick
"Always allow from this computer" and choose **Allow**. (If the quick way doesn't work, the tool
walks you through pairing with a code from the TV instead.)

**Step 3: scan the TV, and paste the result to Claude**

```
bash ~/tv-fix/tv.sh scan
```

This lists the apps on the TV and **copies the list**. Go to the Claude chat and paste it
(Command-V). The list only has app names and the TV model, nothing personal. Claude checks the
switch-off list against your exact TV and adjusts it if needed.

**Step 4: switch them off**

```
bash ~/tv-fix/tv.sh apply
```

It shows exactly which apps it will switch off and waits for you to type `yes`. Then
**restart the TV** (hold the remote's power button until it restarts) and check that HDMI inputs,
your streaming apps and casting all still work.

**Changed your mind? Undo everything:**

```
bash ~/tv-fix/tv.sh undo
```

---

## Part 3: close up

```
bash ~/tv-fix/tv.sh finish
```

Then on the TV: **Settings > System > Developer options**, turn **USB debugging off**. Leaving it
on lets other devices on your Wi-Fi try to connect to the TV. Your changes stay in place.

---

## After a TV software update

TCL updates can quietly undo things: switch some apps back on, block Projectivy from starting
by itself again, or reset the screensaver. Every so often, and always after an update:

1. On the TV: **Settings > System > Developer options**, turn **USB debugging on**.
2. On the Mac, in Terminal:
   ```
   bash ~/tv-fix/tv.sh connect
   bash ~/tv-fix/tv.sh check
   ```
   `check` lists anything that came back and asks before fixing each one. If it says the TV's
   software was updated, also run `bash ~/tv-fix/tv.sh apply` to catch any new TCL apps.
3. Close up as in Part 3.

---

## Extras

Set up by hand over the same connection. `check` notices if an update undoes any of them. To undo
one yourself, connect first, then paste its undo line into Terminal.

| Extra | What it does | Undo |
|---|---|---|
| **Projectivy auto-start** | Lets Projectivy start by itself after a restart. Without it, TCL's startup blocker turns the Home button override off at every restart | `~/tv-fix/platform-tools/adb shell "appops set com.spocky.projengmenu APP_AUTO_START default; appops write-settings"` |
| **Ad-blocking DNS** | Every app's internet lookups go through AdGuard DNS, which blocks ad and tracking servers | `~/tv-fix/platform-tools/adb shell settings put global private_dns_mode opportunistic` |
| **Faster animations** | Menu animations at half length | `~/tv-fix/platform-tools/adb shell "settings put global window_animation_scale 1; settings put global transition_animation_scale 1; settings put global animator_duration_scale 1"` |
| **Aerial Views screensaver** | Apple TV-style drone footage when idle ([Aerial Views](https://github.com/theothernt/AerialViews), open source) | `~/tv-fix/platform-tools/adb shell settings put secure screensaver_components com.google.android.apps.tv.dreamx/.service.Backdrop` |

Extra apps switched off on request (Play Games, YouTube Music, the Google movie store, TalkBack,
the USB player, the soundbar updater, printing, calendar sync) are in `disabled.txt`, so `undo`
brings them back with the rest.

---

## What gets switched off

The full list, with what each app does, is in [`packages/tcl-google-tv.txt`](packages/tcl-google-tv.txt).
In short: Samba TV and TCL tracking and analytics, TCL's ad-supported "free channels" and promo
messages, the apps that silently reinstall sponsored apps, store-demo mode, and a few preloaded
extras (e-manual, TCL's "cleaner", Alexa). Apps that aren't on your TV are skipped.

**Never touched** (the tool refuses them even if a list includes them): the Google TV home
screen, Google Play, the keyboard, the remote, the Google Assistant mic button, the TV's HDMI and
input apps, and core Android.

The list comes from [CleanYourTV](https://github.com/Gathin23/cleanyourtv) (MIT licence), a large
open-source project where TV owners share lists they've tested on their own sets. This one
combines its 51 TCL Google TV lists and keeps only the well-agreed entries.

## If something goes wrong

| Problem | Fix |
|---|---|
| "Can't reach the TV" | Is the TV on, and the Mac on the same Wi-Fi? Run `connect` again: the TV's address can change. |
| The TV never asked "Allow USB debugging?" | Make sure USB debugging is on, then run `connect` again. |
| Something on the TV stopped working | `bash ~/tv-fix/tv.sh undo`, then restart the TV. |
| A TV software update brought the ads back | See "After a TV software update" above: `connect`, then `check`. |
| The Home button goes to Google again | Settings > Accessibility > Projectivy Launcher: Enable off, Back, Enable on, Allow. Then run `check`. |
| Anything else | Copy what Terminal printed and paste it to Claude. |

## Files

- `tv.sh`: the tool (setup, connect, scan, apply, undo, check, finish). Runs on the bash every Mac has.
- `packages/tcl-google-tv.txt`: the list of apps to switch off.
- On your Mac, everything is in `~/tv-fix/`: ADB, a backup of the TV's original app list
  (`backup-original.txt`), and `disabled.txt`, the exact record `undo` uses.
