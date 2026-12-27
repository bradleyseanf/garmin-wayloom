# Security

Report suspected vulnerabilities through [private vulnerability reporting](https://github.com/bradleyseanf/garmin-wayloom/security/advisories/new). Keep credentials, signing files, route data, home addresses, photos and device identifiers out of issues and pull requests.

Release builds are signed outside GitHub Actions. Check the file digest with `shasum -a 256` on macOS or `Get-FileHash` on Windows. Use files under Releases for installation. CI artifacts are temporary development builds.
