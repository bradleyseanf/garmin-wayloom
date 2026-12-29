# Automatic store IQ packages (private signer)

The public `Garmin watches` checks still run in GitHub's Ubuntu runner with disposable development keys and generated minimal profiles. Those builds are **not** for the Connect IQ Store. This workflow prepares manual store uploads without requiring your Mac for every release. It is inactive until you complete the one-time private signer setup below.

A push by the repository owner to `main` that increments the version of every listing records a public `Garmin store release intent`. Documentation-only main pushes do not sign. A separate private GitHub Actions workflow polls the four allowlisted repos, checks the exact owner push and both passing dev/main compiler jobs, and queues the qualified revision. If a newer documentation commit has advanced main, it still uses the qualified source commit only while its version is current. It checks again after building. Existing GitHub release/draft upload and checksum rules are unchanged. If the optional public GitHub release lacks its locally signed draft, its publication job can still fail; only the store artifact is independent of that failure. A failing compiler job never qualifies.

## One-time owner setup

1. Create an empty **private** repository named `bradleyseanf/garmin-store-signing`, with `main` protected and only your own trusted workflows. Do not register a self-hosted runner with any of the public app repositories. Enable Actions only in the private repo and restrict the `garmin-store` environment to its `main` branch. Copy these reviewed files from any one of the four app repos:
   - [private workflow template](signing/workflow.yml) to `.github/workflows/store.yml`
   - [signer queue](signing/signer_queue.py) to `signer_queue.py`

   The template uses the private workflow's read-only GitHub token, not a PAT in a public repo. The queue reads public GitHub Actions metadata. If GitHub denies those reads, resolve that separately with a narrowly scoped read-only token or keep signing disabled. Never give the workflow a broad account token.

2. Provision a **dedicated, isolated owner-controlled Ubuntu x86-64 VM or host**, with no production services or other signing workloads. Register its non-root runner only to the private repo with the `garmin-signing` label, and no untrusted/public jobs. Install Java 17, OpenSSL, Python 3.10+, Git and GitHub CLI. Use the official [Garmin SDK Manager](https://developer.garmin.com/connect-iq/sdk/) interactively to accept the terms yourself, sign in and install SDK 9.3.1 and the full official profiles for all live manifests, including regional entries. The runner account's `~/.Garmin/ConnectIQ/Devices` must contain them, and its service environment's `GARMIN_SDK_BIN` must be the absolute SDK 9.3.1 bin directory. Download the tools and profiles directly through Garmin. Do not copy SDK materials into GitHub, release assets, caches or artifacts; Garmin's agreement restricts hosting and redistribution. No Garmin account passwords are required in GitHub.

3. From your original signing Mac, securely provision the existing private developer key for each repo into the dedicated runner account's `~/.config/garmin-store/<repo>.der` (mode 600; directory mode 700). Use your original per-listing RSA4096 key, never generate a replacement. Wayloom and Wayloom Workout currently share their repository's key; verify both were originally signed with it. Keep the original offline backup. Do not put the key into any GitHub repository or artifact. Derive the SHA-256 of the public key on the Mac (this doesn't expose the private key):

   ```sh
   openssl pkey -inform DER -in "$GARMIN_KEY" -pubout -outform DER | openssl dgst -sha256
   ```

   Add the resulting 64 lowercase hexadecimal digits (not the key) as private `garmin-store` environment variables `GARMIN_WAYLOOM_PUBLIC_SHA256`, `GARMIN_THERMLET_PUBLIC_SHA256`, `GARMIN_STILLCUE_PUBLIC_SHA256`, and `GARMIN_ROOMTAP_PUBLIC_SHA256`. The matching local files are `garmin-wayloom.der`, `garmin-thermlet.der`, `garmin-stillcue.der`, and `garmin-roomtap.der`. A mismatch or missing official profile fails the build closed.

4. Review the isolation and files. Ensure the new intent workflow is present on all four public main branches, then set private repository variable `GARMIN_SIGNER_ENABLED=true`. Scheduled runs normally poll twice an hour; you can run the private workflow on `main` manually after a versioned push to make it immediate. There is no public dispatch secret, no public runner access, and no automatic Garmin or GitHub release publication. Keep the signing runner offline or disable the variable when not in use. Scheduled Actions execution may be delayed.

## Download the build

After a qualified versioned main push and successful compiler checks, open the private signing repository’s **Actions → Garmin store IQ packages → successful run → Artifacts**. The named artifact contains only the verified signed `.iq` package(s), `SHA256SUMS` and `BUILD.json`. Wayloom gets two independent IQ files for its two existing listings. Use `sha256sum -c SHA256SUMS` after unzipping to check the packages; compare the manifest version and source revision in BUILD.json. Artifacts are retained for 30 days. A still-current eligible version can rebuild if its artifact expires or is deleted, and source changes during signing prevent upload. Choose the corresponding existing app in the [Garmin developer dashboard](https://apps.garmin.com/developer/dashboard) and upload the IQ file as a new version. This workflow does not submit anything to Garmin.

The signer checks the version, original-key public fingerprint, full device/region coverage, manifest identity, signed-program entries, matching two Venu 4 direct programs, and archive integrity; it refuses minimal compile-only profiles. It does not replace testing on a watch/simulator, Garmin review, or the existing independent Mac-staged public GitHub release. Before relying on the first real artifact, inspect its store upload preview with the original key. The local `scripts/store.py` path remains available unchanged.
