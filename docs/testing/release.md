# Release checklist

1. Inspect branch, remote, untracked files and the proposed commit. Verify both localized READMEs and change logs. Use synthetic screenshots and GIFs. Exclude local settings, credentials, private keys and build output.
2. Run `bash Tests/verify.sh --release` and [acceptance checks](acceptance.md) for changed behavior. Compare the intended tag with the plist. Document real-device gaps.
3. For a requested package, run `./package.sh`. It verifies the bundle and disk image. In build, run `shasum -a 256 -c Perch-VERSION-arm64.dmg.sha256` with the exact version. Only distribute that version's verified files.
4. For a local update, build separately with the existing pinned identity. Compare `codesign -dr -` on both bundles and verify the new signature with `codesign --verify --deep --strict`. Preserve the original path, settings and a backup. Quit normally and restore the backup if launch or tracking regresses. Never substitute an ad hoc CI build for a pinned local installation.
5. The [workflow](../../.github/workflows/macos.yml) uploads test artifacts only. Never publish these as stable assets. Before pushing, check the actual remote workflow and any existing release or tag. A release and a tag are separate checks.
6. For source-only releases, tag the reviewed commit after CI passes. Use GitHub source archives only. Link both installation guides and explain local builds and manual upgrades. Verify the tag, archive, notes and absence of uploaded binaries.
7. For stable binary distribution, follow the gates below. After publication verify the tag target, release notes, checksum and GitHub asset digest. Test a same-signer upgrade from an older build on a clean Mac.

## Public build on a trusted maintainer Mac

1. Start from a clean, reviewed checkout. Check the version and localized change logs. Use the Apple Developer Program's **Developer ID Application** identity with a private key. Find the uppercase fingerprint with `security find-identity -v -p codesigning`. Never export it to CI with the private key. Keep the local development signing pin unchanged.
2. Use `xcrun notarytool store-credentials perch-notary` interactively. Store credentials only in Keychain. Set `PERCH_NOTARY_PROFILE=perch-notary` and `PERCH_DEVELOPER_ID` to the certificate fingerprint in the local environment. Never put secrets in source, logs or shell arguments.
3. Run `./package.sh --public` only when authorized to submit the app and image to Apple. The script checks credentials, tests, signs with hardened runtime and secure timestamps, submits a zipped app, staples its ticket, signs and notarizes the DMG, validates both tickets and Gatekeeper assessments, and computes the final checksum. Use only the files from this successful run under `build/distribution/`. A failed run does not invalidate old files already in that directory.
4. Download the exact artifacts through a browser in a clean test environment. Verify the checksum, install from the quarantined disk image, launch without overrides, check optional permissions and exercise a matching Developer ID update. A local or ad hoc installation cannot silently migrate to a new signing identity.
5. Only after publication approval, create a **draft** for the exact reviewed commit and a new tag matching `vVERSION`. Attach the verified DMG and matching checksum. Confirm the filename and SHA-256, link both change logs, then publish as stable. Never overwrite an existing tag. If any gate fails, keep the draft unpublished.

See Apple's [notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution/) and [distribution packaging guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution).

## Isolated 1.0.0 upgrade rehearsal

Use a trusted, locally signed 0.13.0 backup and the same identity for 1.0.0. This test invokes the new executable with `--version` only. It replaces GitHub responses inside the test process, checks download timing, rejects modified bytes, verifies the mounted app, swaps a disposable copy and rolls back. It does not exercise a public download, a GUI restart, or Apple notarization.

```sh
./package.sh
swiftc Sources/Updates.swift Tests/UpdateIntegration.swift -o build/UpdateIntegration
build/UpdateIntegration "/path/to/0.13.0/Perch.app" "$PWD/build/Perch-1.0.0-arm64.dmg"
```
