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

## Publish a signed build

The owner first pushes the same commit to dev and main and waits for both builds to pass. Use the official SDK profiles and leave Connect IQ Simulator open with no other app running. Check the version in the manifest and prepare a short public Markdown release note.

```sh
python3 scripts/release.py stage /path/to/notes.md
```

This runs both sizes in the simulator, builds the watch and store files, then uploads only the signed PRG files and SHA256SUMS to a draft. The owner-only release workflow on main checks the branch builds, tag, author, exact asset list, downloaded bytes and checksum supplied by the Mac. Only then does it publish. Store packages and the private signing key stay on the Mac.

For an interrupted publish, inspect the draft before retrying the same release ID and original checksum from Actions. The key is required for updates to the same app. Keep an encrypted offline backup.

## Artwork

The launcher and vector mark are original. Gabarito provides labels and Anybody supplies the display figures where used. The font sources come from [Google Fonts](https://github.com/google/fonts/tree/main/ofl) under the SIL Open Font License. See [licenses](../licenses). The two asset folders hold native-resolution glyph atlases and icons. The product images use captures from the Garmin simulator.
