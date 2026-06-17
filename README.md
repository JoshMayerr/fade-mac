# Fade

Fade is a small macOS menu bar app that blocks distracting websites on a schedule. It works across browsers by managing a marked section of `/etc/hosts`, so it does not need a browser extension.

## Features

- Daily or weekly blocking schedules
- Menu bar status and quick actions
- Streak counter for enabled schedules
- iCloud Drive schedule sync between Macs
- Automatic DNS cache flushing after changes

## Current Schedule

Fade ships with two personal schedules:

- Instagram: `instagram.com`, every day, 7:00 AM to 10:00 PM
- Social and video: `x.com`, `youtube.com`, `linkedin.com`, every day, 7:00 AM to 7:00 PM

## Run

```sh
./script/build_and_run.sh
```

Fade runs from `dist/Fade.app` as a menu bar app. It does not appear in the Dock.

## Passwordless Hosts Helper

By default, Fade falls back to macOS administrator approval when it needs to edit `/etc/hosts`. For a from-source personal install, you can install a narrow helper so schedule changes do not ask for your password every time:

```sh
./script/install_hosts_helper.sh
```

The installer builds `fade-hosts-helper`, installs it at `/usr/local/bin/fade-hosts-helper`, and adds a sudoers rule at `/etc/sudoers.d/fade-hosts-helper` that allows your user to run only that helper without a password. You will need to enter your password once during installation.

To remove it:

```sh
./script/uninstall_hosts_helper.sh
```

## How Blocking Works

When a schedule is active, Fade first tries the passwordless helper. If the helper is not installed, Fade asks for administrator approval and writes its entries between:

```text
# BEGIN FADE BLOCKS
# END FADE BLOCKS
```

Only that marked section is changed. When no schedule is active, Fade removes the section.

## Sync

Schedules are stored in:

```text
iCloud Drive/Fade/schedules.json
```

If iCloud Drive is unavailable, Fade falls back to local Application Support storage. Sync only shares schedules; each Mac still applies its own local `/etc/hosts` block.

## Browser Notes

Browsers that use DNS-over-HTTPS can bypass `/etc/hosts`. For Firefox, disable DNS-over-HTTPS so it uses system DNS and respects Fade.

## Limits

Fade is intentionally simple and source-friendly. It blocks listed hostnames and common `www` variants, but it is not a full network filter. Existing connections may stay open briefly, uncommon subdomains may need to be added explicitly, and a future signed release would need a Network Extension for stronger enforcement.
