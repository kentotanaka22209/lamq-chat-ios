# LiveContainer+SideStore (3-app-limit patch)

Builds the upstream **LiveContainer+SideStore** combined IPA from the latest
nightly sources, with one SideStore patch: the 3-app-limit deactivation is
disabled by default (for use together with a 3-app-limit bypass such as
lara-f2's).

## Inputs (pinned, latest nightly as of 2026-12-27)

- LiveContainer: `LiveContainer/LiveContainer` main @ `527ea7ec64b4a2ac9de4016cc7d20969a32e81f1`
- SideStore: `LiveContainer/SideStore` branch `LiveContainerSupport` @
  `6c257acf15ef95a47759aaf4ff73819d5305d03a`
  (this is the SideStore nightly that upstream `LiveContainer+SideStore.ipa` embeds)

## Patch

`patches/disable-3app-limit.patch` (SideStore only):

1. Settings: always show the "Disable App Limit" toggle.
2. Settings: accept the toggle on all iOS versions.
3. `registerDefaults()`: don't force-reset `isAppLimitDisabled` to false on
   newer iOS; one-time migration sets it to true (and clears the stored
   `activeAppsLimit`) so existing installs get it too. The toggle can still
   turn it back off afterwards.

The deactivation logic itself already honours `isAppLimitDisabled`
(`AppManager.deactivateApps`, `MyAppsViewController`, sign-in limit handling),
so no other changes are needed. The 10 App IDs/week free-account limit and
7-day expiry still apply.

## Build

GitHub Actions (`.github/workflows/build.yml`) builds SideStore from source,
builds LiveContainer, then combines them with upstream's `build_github.sh`
(copied to `scripts/combine.sh`, only change: use the locally built
`SideStore.ipa` instead of downloading the upstream nightly).

Output: unsigned `LiveContainer+SideStore-patched.ipa` (same bundle ID /
structure as upstream, so it can overwrite-install with the same Apple ID),
published to the `patched-nightly` release.

## Sign-in fix (-20970)

Since 2026-12-25 Apple's GrandSlam endpoint requires client app identity
headers on the first auth request; without them sign-in fails with -20970
before the password is even checked. The patch therefore also includes the
fix from SideStore/SideSign PR #15 by yololippy
(https://github.com/SideStore/SideSign/pull/15), applied to the SideSign
submodule (`Dependencies/SideSign/...` paths in the same patch file): it adds
`X-Apple-I-Client-Bundle-Id` and `X-Apple-Client-App-Name` headers in
`SideSignHeaders.GrandSlam` / `DeveloperPortal.sendAuthenticationRequest`.
Credit to yololippy for the fix.
(Applied via `scripts/apply_sidesign_fix.py`, run from the SideStore
Makefile build target, because `git apply` in the superproject cannot patch
files inside a submodule.)
