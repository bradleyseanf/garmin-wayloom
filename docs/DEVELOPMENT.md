# Development

Install [Garmin’s SDK Manager](https://developer.garmin.com/connect-iq/sdk/) and Connect IQ 9.3.1. Download both Venu 4 profiles for quick local checks and every [listed watch](../devices.csv) for releases. Put the SDK's bin folder on PATH and use Java 17. Follow [Garmin's signing instructions](https://developer.garmin.com/connect-iq/connect-iq-basics/getting-started/) to create your own key outside the checkout. Keep it private and back it up.

```sh
export GARMIN_KEY="/path/outside/the/repository/developer_key.der"
scripts/build.sh release
connectiq
scripts/build.sh test
scripts/build.sh run 41 app
scripts/build.sh run 45 field
```

Keep the simulator open and idle when starting tests. Run `scripts/build.sh run 45 app` for the larger watch. The default test, release and package actions include the standalone Wayloom watch app and the Wayloom Workout data field for native Garmin activities. The release command writes four watch binaries to `bin/`. Use `scripts/build.sh package` to prepare `Wayloom.iq` and `WayloomWorkout.iq` for separate store submissions. Garmin permits one application type per manifest: `manifest.xml` declares the `watch-app`, and `field.xml` declares the `datafield`. They use separate application IDs and private storage; the shared map transfer protocol does not merge their install state. See the [standalone user guide](MAPS.md) and [Workout user guide](WORKOUT.md).

GitHub Actions checks the index against the manifests and compiles every listed model with minimal profiles based on [Garmin’s device reference](https://developer.garmin.com/connect-iq/articles/device-reference/). Test binaries and short-lived development downloads cover the two Venu 4 sizes. The runner creates a disposable key. Shipping builds use SDK Manager’s official profiles and an offline signing key.

For another model, use the device ID from `devices.csv` in place of `fr255s`. Run `monkeyc -f monkey.jungle -d fr255s -y "$GARMIN_KEY" -o bin/fr255s.prg -r -O 2z -l 3 -w` after creating `bin/`. Check the minimum API level, controls, memory limit and icon size when adding a target. Run the simulator on a small screen and a device with similar hardware.

The per-model ZIP is made from the signed programs inside the IQ package. It contains installation instructions, licenses and a checksum list. Debug information and the signing key stay off GitHub.

## Offline labels

An area request with `i = 2` accepts WM1 or WM2. A missing capability selects WM1. A WM2 package retains the WM1 geometry, changes the format byte to 2 and appends a name count, one index per feature and length-prefixed UTF-8 names. A zero index means unnamed. Water has no label. The name table has at most 255 entries of up to 48 bytes each. Geometry stays within 18,000 bytes. The entire package fits in 27 chunks of 900 bytes. Route transfers retain their original limits.

A live fix must lie within 16 meters of the best named line. Another road with a different or missing name within seven meters of that distance suppresses the label. The watch looks up nearby segments in a small cache of bounding boxes. Exceeding the search budget hides the caption. Panning never changes the location used for matching.

The [route fixture](../test-resources/course.json) and [source geometry](https://github.com/bradleyseanf/fieldpin-ios/tree/main/docs/example) support the Central Park test walk. Map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), [ODbL 1.0](../licenses/ODbL-1.0.txt).

## Release to Connect IQ

The owner starts a release by pushing a higher three-part version and short public notes in [release/connect-iq.json](../release/connect-iq.json) to `dev`. Write a separate note for Wayloom and WayloomWorkout. Both listings use the same version and can finish independently. This is the **publish switch**. Update it after testing the watch changes. Leave the version unchanged for work in progress. Keep the branch stable until the release finishes.

1. GitHub Actions applies that version to a temporary build, runs safety tests, compiles every supported model and produces a release request bound to the exact commit. Pull requests cannot publish. A manual run of **Garmin watches** is a preview.
2. The owner's Mac checks the latest successful owner push, CodeQL, repository identity and CI artifact. It uses a fresh checkout, official profiles, both Venu 4 simulator sizes and the existing local signing key. It commits only the manifest versions and signed checksums to `dev`. A second passing build allows the matching draft to advance to `main`.
3. The main workflow checks the draft and publishes the GitHub release. The Mac compares the signed store files with that release. The scheduled Codex task opens the existing Garmin listing, checks the previous version, submits the verified IQ file and enters the matching notes. It records each listing only after Garmin confirms the new version. The store can take longer to display it.

The Mac must be awake with Codex available, the SDK installed and Garmin signed in. GitHub has no Garmin password, session or production signing key. A changed workflow, compiler settings, permissions or device list requires review of the local trust policy. An expired login needs a fresh sign-in. Check the [Garmin dashboard](https://apps.garmin.com/developer/dashboard) before retrying an interrupted upload.

### Verification and recovery

Run `python3 -B scripts/store_test.py` to exercise release safety without credentials. The installed, reviewed copy of `scripts/store_mac.py` runs outside the source tree. Its private directory contains a policy with the approved tool hashes and public key fingerprint, plus a separate per-listing delivery record. A clean probe can rebuild a previously signed revision without publishing. Never seed that record from a proposed version.

If a signed draft needs recovery, first verify its owner, exact revision and checksum inventory. The existing **Publish watch release** workflow on `main` can retry a verified draft after both branch builds pass. It leaves published tags intact. The Mac needs a matching published release before it can submit to Garmin.

## Ongoing checks

Dependabot groups GitHub Actions updates on Mondays. GitHub scans the workflow and Python tools with CodeQL. Garmin’s compiler checks Monkey C, which CodeQL does not analyze. Gitleaks scans the current tree and Git history. Automation uses short-lived job tokens. No publisher key is stored in GitHub.

## Artwork

The launcher and vector mark are original. Gabarito provides labels and Anybody supplies the display figures where used. The font sources come from [Google Fonts](https://github.com/google/fonts/tree/main/ofl) under the SIL Open Font License. See [licenses](../licenses). The asset folders hold native-resolution glyph atlases and icons. The product images use captures from the Garmin simulator.
