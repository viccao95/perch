# Local installation from reviewed source

Use a checkout instead of piping downloaded code into a shell. Build in a private directory next to the final path. Reuse build.sh, sign.sh and the app's same-volume installer swap. Never upgrade an existing bundle without its pin. Store the previous bundle beside the new one. Verify the app path and identity again after normal termination. A launch failure with no running target restores the previous bundle. Never force termination.

Create an identity only on explicit opt-in. A temporary PEM in a private directory is removed on script exit. Import the key as non-exportable, allow codesign and store the certificate fingerprint separately. Keep the original login keychain and system trust settings. A fixed identity reduces reauthorization but macOS controls Accessibility access.

Uninstall moves only the selected application to Trash. Keep preferences, backups, access settings and signing material so a later install can reuse them. A generated certificate is local and is not a public distribution credential.
