# Packaging Cydia

The app in this repository is the package manager itself: sources, indexes,
search, dependency resolution and a queue. Installing a package needs two things
a sandboxed copy cannot do on its own:

- **the app installed at `/var/jb/Applications/Cydia.app`**, so it runs with the
  jailbreak's entitlements and can reach dpkg's files, and
- **`cydia-helper`**, a small root daemon that runs `dpkg` for it.

Both ship in the `.deb` this folder builds. The bundle identifier is
`com.saurik.Cydia` and the URL scheme is `cydia://`, and the package provides
`cydia`, `sileo` and `zebra` (and replaces them), so tweaks and packages built
for any of those installers see Cydia as their package manager.

## Build the .deb

1. Build the app for a device: in Xcode choose Product › Archive, then
   Distribute › Copy App to get `Cydia.app`.
2. Build the helper on a Mac with the iPhoneOS SDK (the scripts are run
   through `bash` because they may not carry the executable bit):

   ```
   bash Packaging/build-helper.sh
   ```

3. Make the package (`brew install dpkg` first if `dpkg-deb` is missing):

   ```
   bash Packaging/build-deb.sh /path/to/Cydia.app build/cydia-helper
   ```

This writes `build/Cydia_1.0.2_iphoneos-arm64.deb`.

## Install it inside Dopamine

Dopamine is a rootless jailbreak (iOS 15–16, ellekit). Its bootstrap installs
Sileo by default. To make Cydia that package manager instead:

1. Jailbreak with Dopamine first, so `/var/jb` and dpkg exist.
2. Put the `.deb` on the device (AirDrop it, or `scp` it to the phone).
3. Install it from a root shell, for example in NewTerm over SSH:

   ```
   dpkg -i Cydia_1.0.2_iphoneos-arm64.deb
   ```

   Cydia installs alongside Sileo and Zebra rather than conflicting with
   them, so nothing else is touched. Once Cydia is installed, remove either
   one on its own if you don't want it:

   ```
   dpkg -r sileo zebra
   ```

   `uicache` runs from the postinst, so the app appears on the Home Screen
   straight away.
4. Open Cydia once: it detects `/var/jb`, reads dpkg's database and starts the
   helper. Sources, changes, search and installed packages work from then on,
   and the queue installs through the helper.

To have Dopamine ship Cydia from the start, its own bootstrap has to carry the
`.deb` instead of Sileo's: fork Dopamine, swap the package in the bootstrap
archive it unpacks, and keep the same identifiers this control file already
provides. That fork is Dopamine's code, not this repository's.

## The rootless layout

The package ships `iphoneos-arm64` and stages every path one level down, under
`var/jb`: `var/jb/Applications/Cydia.app`, its helper at
`var/jb/usr/libexec/cydia-helper` and the launch daemon in
`var/jb/Library/LaunchDaemons`. A rootless jailbreak mounts the root
filesystem read-only, so a package with the paths at the root (`Applications`,
`usr`, `Library`) cannot be unpacked and its install fails; its conflict with
Sileo and Zebra then shows up as an attempted removal instead of an install.

The app itself still checks both prefixes (`/var/jb` and `/`) at runtime, but this
`.deb` is rootless only: a rootful jailbreak would need the same tree without
the `var/jb` prefix.

## The iOS it runs on

The app is built for **iOS 15.0 and newer**, so it launches on iOS 15.2.1 as well
as on the newer jailbreaks. It decompresses a repository's index with the system's
zlib (gzip), and the stack falls back to `NavigationView` on iOS 15 where
`NavigationStack` does not exist. An index that is only published as `.xz`,
`.bz2`, `.lzma` or `.zst` is reported as a format Cydia cannot read; the bundled
repositories publish a plain or `.gz` index.


## Permissions

Cydia needs the same reach Sileo and Zebra have to be a package manager:

- `Packaging/app.entitlements.plist` carries the app's `platform-application`,
  no-sandbox and container-required entitlements, so it can read the package
  database and write the helper's queue outside its own container.
- `Packaging/helper/entitlements.plist` carries the same for the root daemon.
- `build-deb.sh` re-signs both with `ldid -S` after staging, since Xcode's own
  signature does not include them.
- `postinst` makes the app readable and executable for every user and hands it to
  root, and opens the Cydia library folder to `mobile` so the queue and the
  saved packages can be written from the app.

A plain IPA installed with a signing service keeps its sandbox: it can browse,
resolve and download, but it cannot install packages. Only the `.deb` installed
inside a rootless jailbreak (Dopamine and the like) carries these entitlements.


## Publishing the .deb

`.github/workflows/deb.yml` builds the same package on a macOS runner: it builds
the app for a device, builds and signs the helper, packages the `.deb` and publishes
it to this repository's **Releases** on the rolling `latest` tag. That gives one
permanent link:

```
https://github.com/Johnnyb1862/Cydia/releases/latest/download/Cydia.deb
```

The jailbreakme build downloads exactly that file into
`Application/Dopamine/Resources/cydia.deb`, which its Makefile bundles into the
jailbreak app, so the package manager picker can offer Cydia next to Sileo and
Zebra.
