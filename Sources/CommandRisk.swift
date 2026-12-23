import Foundation

// Display-only heuristics. Never evaluate shell input or inspect terminal output.
struct CommandRisk: Equatable {
    enum Severity: Int { case caution = 1, high }
    let level: Severity
    let reason: String
    var summary: String {
        (level == .high ? tr("高风险","High risk") : tr("注意","Caution")) + " · " + reason
    }

    static func assess(_ command: String, depth: Int = 0) -> CommandRisk? {
        guard depth < 4 else { return nil }
        var best: CommandRisk?
        var downloader = false
        for (words, pipe) in split(command) {
            var args = words[...]
            func skipEnvironment() {
                while let first = args.first, first.contains("="), !first.hasPrefix("-") { args = args.dropFirst() }
            }
            skipEnvironment()
            var elevated = false
            while let first = args.first {
                let name = (first as NSString).lastPathComponent
                guard ["env","command","sudo","exec","doas"].contains(name) else {break}
                args = args.dropFirst()
                elevated = elevated || name == "sudo" || name == "doas"
                while let flag = args.first, flag.hasPrefix("-") {
                    args = args.dropFirst()
                    if ["-u","-g","-h","-C","--user","--group"].contains(flag) {args = args.dropFirst()}
                }
                skipEnvironment()
            }
            guard let first = args.popFirst() else { downloader = false; continue }
            let name = (first as NSString).lastPathComponent
            let shell = ["sh","bash","zsh","dash","ksh"].contains(name)
            var risk: CommandRisk?
            if downloader && shell {
                risk = CommandRisk(level:.high,reason:tr("下载后直接执行脚本","Runs a downloaded script"))
            } else if shell, let option = args.firstIndex(where:{$0.hasPrefix("-") && !$0.hasPrefix("--") && $0.contains("c")}), option+1 < args.endIndex {
                risk = assess(args[option+1],depth:depth+1)
            } else {
                risk = classify(name,Array(args))
            }
            if risk == nil && elevated {risk = CommandRisk(level:.caution,reason:tr("使用提升的权限","Uses elevated privileges"))}
            if let risk, risk.level == .high { return risk }
            if best == nil { best = risk }
            downloader = pipe && ["curl","wget"].contains(name)
        }
        return best
    }

    private static func classify(_ name: String, _ args: [String]) -> CommandRisk? {
        let options = args.prefix(while:{$0 != "--"})
        func flag(_ letter: Character) -> Bool {
            options.contains{$0.hasPrefix("-") && !$0.hasPrefix("--") && $0.contains(letter)}
        }
        func high(_ zh:String, _ en:String) -> CommandRisk { .init(level:.high,reason:tr(zh,en)) }
        func caution(_ zh:String, _ en:String) -> CommandRisk { .init(level:.caution,reason:tr(zh,en)) }
        if options.contains("--help") {return nil}
        switch name {
        case "rm","unlink","rmdir":
            if flag("r") || flag("R") || options.contains("--recursive") {
                return high("rm · 递归删除目录","rm · Recursive deletion")
            }
            return caution("删除文件或目录","Deletes files or directories")
        case "chmod","chown":
            if flag("R") || options.contains("--recursive") || args.contains("777") {
                return high("大范围修改权限或所有者","Broad permission or ownership change")
            }
            return caution("更改权限或所有者","Changes permissions or ownership")
        case "git":
            var rest = args[...]
            while let opt = rest.first, opt.hasPrefix("-") {
                rest = rest.dropFirst()
                if ["-C","-c","--git-dir","--work-tree"].contains(opt) {rest = rest.dropFirst()}
            }
            guard let op = rest.popFirst() else {return nil}
            if rest.contains("--dry-run") || (["clean","push"].contains(op) && flag("n")) {return nil}
            switch op {
            case "reset" where rest.contains("--hard"): return high("git reset · 丢弃本地修改","git reset · Discards local changes")
            case "clean" where flag("f") || rest.contains("--force"): return high("git clean · 删除未跟踪文件","git clean · Deletes untracked files")
            case "push":
                if flag("f") || rest.contains(where:{$0.hasPrefix("--force") || $0.hasPrefix("+") || $0 == "--mirror"}) {
                    return high("git push · 可能覆盖远程历史","git push · May overwrite remote history")
                }
                if flag("d") || rest.contains("--delete") || rest.contains(where:{$0.hasPrefix(":")}) {
                    return high("删除远程引用","Deletes remote refs")
                }
                return caution("推送至远程仓库","Updates remote repository")
            case "branch" where flag("D"): return high("强制删除分支","Force-deletes a branch")
            case "restore" where !rest.contains("--staged") || rest.contains("--worktree"):
                return caution("可能覆盖工作区文件","May overwrite working files")
            default: return nil
            }
        case "docker","podman":
            let op = args.first
            if (["system","volume","container","image","builder","network"].contains(op ?? "") && args.dropFirst().first == "prune") ||
                (op == "compose" && args.contains("down") && (flag("v") || options.contains("--volumes"))) {
                return high("批量清理资源或删除数据卷","Prunes resources or deletes volumes")
            }
            if ["rm","rmi","stop","restart","kill"].contains(op ?? "") || (op == "compose" && args.contains("down")) {
                return caution("删除资源或中断容器服务","Removes resources or interrupts containers")
            }
        case "kubectl":
            if options.contains(where:{$0.hasPrefix("--dry-run") && $0 != "--dry-run=none"}) {return nil}
            if args.first(where:{!$0.hasPrefix("-")}) == "delete" {return high("删除集群资源","Deletes cluster resources")}
        case "find" where args.contains("-delete"): return high("批量删除匹配项","Deletes matching paths")
        case "shutdown","reboot": return high("中断系统服务","Interrupts system availability")
        default: break
        }
        return nil
    }

    // Called only for terminal exit 1. Never run the command. A conditional
    // list can short-circuit before the search, so leave its status untouched.
    static func endsWithSearch(_ command:String) -> Bool {
        guard command.utf8.count<16000,command.contains("grep") || command.contains("rg") else{return false}
        let parts=split(command,forResult:true)
        guard let (words,pipe)=parts.last,!pipe,let program=words.first,
              !parts.contains(where:{["set","exit","return","if","while","until","!","trap"].contains($0.0.first ?? "")}),
              !words.contains(where:{$0.contains(">") || $0.contains("<")}) else{return false}
        let path=program as NSString
        guard ["","/bin","/usr/bin","/usr/local/bin","/opt/homebrew/bin"].contains(path.deletingLastPathComponent) else{return false}
        let name=path.lastPathComponent
        if name=="git" {return words.count>2 && words[1]=="grep"}
        return words.count>1 && ["grep","fgrep","egrep","rg"].contains(name)
    }

    // Recognize common shell separators outside quotes. Skip literal here-doc bodies.
    private static func split(_ command: String, forResult:Bool=false) -> [([String],Bool)] {
        var result = [([String],Bool)](), words = [String](), token = ""
        var previousPipe=false
        var quote: Character?, escaped = false, heredocs = [String]()
        func finishWord() {
            if !token.isEmpty {words.append(token);token = ""}
        }
        func finish(_ pipe: Bool) {
            finishWord()
            for (index,word) in words.enumerated() where word.hasPrefix("<<") && !word.hasPrefix("<<<") {
                let delimiter = String(word.dropFirst(word.hasPrefix("<<-") ? 3 : 2))
                if !delimiter.isEmpty {heredocs.append(delimiter)}
                else if index+1 < words.count {heredocs.append(words[index+1])}
            }
            if !words.isEmpty {result.append((words,pipe));words.removeAll(keepingCapacity:true)}
        }
        for line in command.split(separator:"\n",omittingEmptySubsequences:false) {
            if let delimiter = heredocs.first {
                if line.drop(while:{$0 == "\t"}) == delimiter {heredocs.removeFirst()}
                continue
            }
            for c in line {
                if forResult {
                    if previousPipe && c=="|" {return []}
                    previousPipe = c=="|" && quote==nil && !escaped
                    if !escaped && quote==nil && "&()`".contains(c) {return []}
                }
                if escaped {token.append(c);escaped = false;continue}
                if c == "\\", quote != "'" {escaped = true;continue}
                if let q = quote {
                    if q == c {quote = nil} else {token.append(c)}
                } else if c == "'" || c == "\"" {quote = c}
                else if c == "#" && token.isEmpty {break}
                else if ";|&()".contains(c) {finish(c == "|")}
                else if c.isWhitespace {finishWord()}
                else {token.append(c)}
            }
            if escaped {escaped = false}
            else if quote == nil {finish(false)}
            else {token.append("\n")}
        }
        finish(false)
        if forResult && (quote != nil || !heredocs.isEmpty) {return []}
        return result
    }
}
