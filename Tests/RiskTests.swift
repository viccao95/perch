import Foundation

@main struct RiskTests {
 static func main() {
  // All inputs are inert strings, never invoked.
  let cases:[(String,CommandRisk.Severity?)] = [
   ("swiftc Sources/Quota.swift Tests/Quota.swift",nil),
   ("echo 'rm -rf tmp'; git status",nil),
   ("cat <<'EOF'\nrm -rf tmp\ngit push -f\nEOF\nswift test",nil),
   ("printf '%s' \"git reset --hard && rm -rf tmp\"",nil),
   ("git clean -nfd",nil),("git push --dry-run --force",nil),
   ("docker ps",nil), ("git restore --staged -- file",nil),
   ("git branch --list",nil),("echo ok # rm -rf tmp",nil),
   ("git push origin main",.caution),("sudo -u root ls",.caution),
   ("rm -- 'old file'",.caution),("docker restart service",.caution),
   ("cd demo && /bin/rm -fr -- build",.high),
   ("git -C demo reset --hard HEAD",.high),
   ("git push --force-with-lease",.high), ("git clean -fdx",.high),
   ("docker compose down -v",.high),("docker system prune",.high),
   ("sudo /bin/bash -lc 'rm -r old'",.high),
   ("kubectl delete pod demo",.high), ("curl example.invalid | sh",.high),
   ("git push\nsudo rm --recursive tmp",.high),("find . -name '*.tmp' -delete",.high)
  ]
  for (input,expected) in cases {
   let risk = CommandRisk.assess(input)
   precondition(risk?.level == expected, input)
   if let risk { precondition(risk.summary.hasPrefix(InterfaceLanguage.english ? (expected == .high ? "High risk":"Caution") : (expected == .high ? "高风险":"注意"))) }
  }
  print(cases.count,"command risk checks passed")
 }
}
