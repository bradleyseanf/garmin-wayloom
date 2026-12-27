# Development

Install [Garmin's SDK Manager](https://developer.garmin.com/connect-iq/sdk/) and download Connect IQ 9.3.1 with both [41 mm](https://developer.garmin.com/connect-iq/articles/device-reference/venu441mm.html) and [45 mm](https://developer.garmin.com/connect-iq/articles/device-reference/venu445mm.html) Venu 4 devices. Put the SDK's bin folder on PATH and use Java 17. Follow [Garmin's signing instructions](https://developer.garmin.com/connect-iq/connect-iq-basics/getting-started/) to create your own key outside the checkout. Keep it private and back it up.

```sh
export GARMIN_KEY="/path/outside/the/repository/developer_key.der"
scripts/build.sh release
connectiq
scripts/build.sh test
scripts/build.sh run 41 app
scripts/build.sh run 45 field
```

Keep the simulator open and idle when starting tests. Run `scripts/build.sh run 45 app` for the larger watch. The default test, release and package actions include the standalone app and the Run data field. The release command writes four watch binaries to `bin/`. Use `scripts/build.sh package` to prepare `Wayloom.iq` and `WayloomWorkout.iq` for separate store submissions.

GitHub Actions compiles both app sizes and the unit tests with minimal compile profiles built from the public specifications. Development artifacts use a new disposable signing key per run. Simulator tests run locally against Garmin's full profiles. Published release binaries use those official profiles and a private, offline signing key.

## Offline labels

An area request with `i = 2` accepts WM1 or WM2. A missing capability selects WM1. A WM2 package retains the WM1 geometry, changes the format byte to 2 and appends a name count, one index per feature and length-prefixed UTF-8 names. A zero index means unnamed. Water has no label. The name table has at most 255 entries of up to 48 bytes each. Geometry stays within 18,000 bytes. The entire package fits in 27 chunks of 900 bytes. Route transfers retain their original limits.

A live fix must lie within 16 meters of the best named line. Another road with a different or missing name within seven meters of that distance suppresses the label. The watch looks up nearby segments in a small cache of bounding boxes. Exceeding the search budget hides the caption. Panning never changes the location used for matching.

## Publish a signed build

Use Garmin’s official device profiles and your private key on your Mac. Set the new version in the manifest and keep the simulator open with no app running.

1. Run `python3 scripts/release.py prepare`. Review and commit `release/SHA256SUMS` with the changes. Push `dev` and wait for a passing build.
2. Run `python3 scripts/release.py stage /path/to/notes.md --before-main`. Both sizes run through the simulator tests. The signed programs are rebuilt and compared to the committed hashes. Only the PRGs and their checksums go to a GitHub draft.
3. Fast-forward `main` to that same commit. A successful owner push publishes the signed draft automatically after the build passes. Existing tags are left alone.

The release job checks the owner, both branch heads, build records, version, draft author, uploaders, expected filenames and every downloaded byte against the committed checksums. Pull requests have no publishing rights. Store packages and the signing key stay on the Mac. Keep a secure offline backup of the key.

If you promoted first, run the same stage command without `--before-main` after both branch builds pass. If a draft already exists, check it before retrying **Publish watch release** on `main` with the saved draft ID and checksum. The workflow never replaces an existing release.

## Ongoing checks

Dependabot groups GitHub Actions updates on Mondays. GitHub scans the workflow and Python tools with CodeQL. Garmin’s compiler checks Monkey C, which CodeQL does not analyze. Gitleaks scans the current tree and Git history. Automation uses short-lived job tokens. No publisher key is stored in GitHub.

## Artwork

The launcher and vector mark are original. Gabarito provides labels and Anybody supplies the display figures where used. The font sources come from [Google Fonts](https://github.com/google/fonts/tree/main/ofl) under the SIL Open Font License. See [licenses](../licenses). The two asset folders hold native-resolution glyph atlases and icons. The product images use captures from the Garmin simulator.
