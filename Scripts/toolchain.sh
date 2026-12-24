# Sourced by the installer. Never modify xcode-select or accept licenses.
perch_compiler_works() {
  /usr/bin/xcrun --find swiftc >/dev/null 2>&1 &&
  /usr/bin/swiftc -typecheck -target arm64-apple-macos14.0 -module-cache-path "${TMPDIR:-/tmp}/perch-swift" - >/dev/null 2>&1 <<'SWIFT'
import SwiftUI
struct PerchProbe: View {
  @State var flag = false
  var body: some View { Text("Perch").onChange(of: flag) { _,_ in } }
}
SWIFT
}

perch_select_tools() {
  perch_compiler_works && return 0
  local tools=/Library/Developer/CommandLineTools sdk
  [[ -x "$tools/usr/bin/swiftc" ]] || return 1
  export DEVELOPER_DIR="$tools"
  unset SDKROOT
  perch_compiler_works && return 0
  # A newly installed SDK may reference SwiftUI macros unavailable in standalone tools.
  while IFS= read -r sdk; do
    [[ -d "$sdk" && ! -L "$sdk" ]] || continue
    export SDKROOT="$sdk"
    perch_compiler_works && return 0
  done < <(printf '%s\n' "$tools"/SDKs/MacOSX[0-9]*.sdk | LC_ALL=C sort -Vr)
  return 1
}
