# Separate public builds from local upgrades

Only the explicit public packaging mode may submit binaries to Apple. It requires Developer ID Application, a Keychain profile and a disposable staging path. Local builds keep the existing pin. A missing public identity never falls back to the local certificate or ad hoc signing.

CI previously created prereleases on pushes, which could reserve a stable tag with an ad hoc image. CI now builds test artifacts with read-only repository access. A maintainer reviews and publishes the verified stable assets separately. This trades automatic publication for avoiding private signing keys in CI and keeping the public channel independent of local development.

The app and disk image each get a stapled ticket so the extracted app also carries its ticket. Certificate changes require manual review under the existing update policy.
