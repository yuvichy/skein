import Foundation
@testable import HubCore

private typealias S = Scenes

// Which answer is lit first. The commands here are only read, never run.

/// Something leaves the Mac or is deleted.
private let goes = [
    // git
    "git push", "git push origin dev", "git push --force-with-lease", "git push origin --delete old", "git -C /work/orrery push", "git -c user.name=x push origin dev", "git --no-pager push", "git --git-dir /work/.git push", "git lfs push origin dev",
    "git clean -fd", "git reset --hard", "git reset HEAD~1 --hard", "git branch -D old", "git branch -fD old", "git tag -d v1", "git stash drop", "git stash clear", "git worktree remove ../old", "git restore planets.css", "git checkout -- planets.css", "git checkout HEAD -- planets.css", "git rm planets.css",
    // GitHub
    "gh pr create --fill", "gh pr new --fill", "gh pr revert 5", "gh pr merge 5 --squash", "gh pr -R uv/orrery merge 5", "gh pr edit 5 --title x", "gh pr close 5", "gh pr comment 5 --body ok", "gh issue create -t x -b y", "gh issue delete 5", "gh issue comment 5 -b x", "gh release create v1", "gh release upload v1 a.zip", "gh repo delete uv/old", "gh repo create orrery --private", "gh workflow run build.yml", "gh run rerun 12", "gh secret set KEY",
    "gh api -X DELETE repos/uv/old", "gh api repos/uv/old --method PATCH", "gh api --method=POST repos/uv/x/issues", "gh api repos/uv/x/issues -f title=x", "gh api repos/uv/x/issues --field title=x", "gh api repos/uv/x --input body.json",
    // Packages
    "npm publish", "npm publish --access public", "npm --workspace moons publish", "pnpm -r publish", "yarn publish", "yarn npm publish", "bun publish", "cargo publish", "cargo +nightly publish", "gem push orrery-1.gem", "twine upload dist/*", "python3 -m twine upload dist/*", "uv publish", "uvx twine upload dist/*", "uv run twine upload dist/*", "docker push uv/orrery", "docker --context far push uv/orrery", "docker buildx build --push -t uv/orrery .",
    // Deploys
    "vercel", "vercel --prod", "vercel deploy", "npx vercel@latest --prod", "netlify deploy --prod", "npx wrangler deploy", "npx --yes wrangler@4 pages deploy dist", "wrangler publish", "firebase deploy --only hosting", "firebase hosting:channel:deploy test", "fly deploy", "flyctl deploy", "gcloud run deploy orrery", "gcloud --project x app deploy", "aws s3 cp a s3://b/a", "aws s3 sync . s3://b", "aws --profile x s3 rm s3://b/a", "aws s3 mv a s3://b/a",
    "kubectl apply -f x.yml", "kubectl -n prod delete pod x", "terraform apply", "terraform -chdir=infra destroy",
    // To other machines, and mail
    "scp a.zip me@host:/tmp/", "scp -P 22 -r build host:", "sftp host", "rsync -av build/ host:/srv/www/", "rsync -a ./ host:/srv --exclude .git", "rsync a rsync://host/x",
    "curl -d a=b https://example.org", "curl -sd '{}' https://example.org", "curl https://example.org -d@file", "curl --data-raw '{}' https://example.org", "curl --json '{}' https://example.org", "curl -F file=@a.png https://example.org", "curl -T a.zip https://example.org", "curl -X DELETE https://example.org/1", "curl -sXPOST https://example.org", "curl --request PUT https://example.org",
    "wget --post-data=a=b https://example.org", "wget --method=DELETE https://example.org/1", "wget --method PUT https://example.org", "mail -s hi a@example.org", "echo hi | mail -s hi a@example.org", "sendmail a@example.org",
    // Files
    "rm a", "rm -rf build", "/bin/rm a", "\\rm a", "\"rm\" a", "r''m a", "rmdir a", "unlink a", "shred a", "trash a", "truncate -s 0 a", "dd if=/dev/zero of=/tmp/a", "mkfs.ext4 /dev/sdb", "diskutil eraseDisk APFS X disk4", "diskutil erasevolume free x disk4s1",
    "find . -name '*.o' -delete", "find . -name '*.o' -exec rm {} \\;", "find . -type f -exec /bin/rm -f {} +", "find . -execdir sh -c 'rm \"$1\"' _ {} ';'",
    // Databases
    "psql -c 'DROP TABLE moons'", "psql -c 'delete  from moons'", "sqlite3 a.db 'truncate moons'", "mysql -e \"DELETE FROM moons WHERE id = 1\"", "echo 'drop table moons;' | psql", "psql <<< 'drop table moons'", "psql <<EOF\ndrop table moons;\nEOF", "cat <<'EOF' | psql\nit's gone: DROP TABLE moons;\nEOF",
    "docker exec -it db psql -U x -c 'drop table moons'",
    // Inside something longer
    "git add -A && git commit -m \"$(cat <<'EOF'\nfix: don't cut (it's `x`)\n\nMore; of it\nEOF\n)\" && git push origin dev 2>&1 | tail -3", "cd /work && gh pr create --title \"a\" --body \"$(cat <<'EOF'\n- it's done\nEOF\n)\"", "[ -f a ] && rm a", "find . -name '*.o' -print0 | xargs -0 rm -f",
    "make && git push", "make || rm a", "make; rm a", "make|xargs rm", "make & rm a", "make&&rm a", "make\nrm a", "make \\\n  && git \\\n  push", "echo $(rm a)", "echo \"done $(git push)\"", "echo `rm a`", "echo \"`rm a`\"", "(cd build; rm a)", "{ rm a; }", "x=$(rm a)", "echo ${x:-$(rm a)}", "echo $((1 + 2)) && rm a", "diff <(rm a) b",
    "if make; then git push; fi", "for f in *.o; do rm \"$f\"; done", "while read f; do rm \"$f\"; done < list", "case $x in a) rm a;; esac", "f() { rm a; }; f", "! git push", "coproc rm a", "make # it's fine\nrm a", "make > log 2>&1 && rm a", ">log git push", "make &> log; rm a", "cat <<EOF\n$(rm a)\nEOF", "cat <<'EOF' > a\ntext\nEOF\nrm a",
    // Behind something in front
    "sudo rm a", "sudo -u root rm a", "sudo -uroot rm a", "sudo --user root rm a", "env rm a", "env -i A=b rm a", "A=b git push", "A=b C='d e' git push", "time git push", "time -p git push", "nohup git push &", "ls | xargs rm", "ls | xargs -0 -n 1 rm -f", "ls | xargs -I{} rm {}", "ls | xargs -I {} git push {}", "command rm a", "exec rm a", "timeout 10 git push", "timeout -s KILL 10 git push", "nice -n 5 rm a", "caffeinate -i git push", "sudo env A=b nohup rm a",
    "sh -c 'rm a'", "sh -c \"git push\"", "bash -lc 'cd x && git push'", "/bin/bash -euo pipefail -c 'rm a'", "zsh -c \"sh -c 'rm a'\"", "eval 'rm a'", "eval rm a", "eval \"$(echo x)\"; rm a", "bash <<'EOF'\nrm a\nEOF", "echo 'rm a' | sh", "ssh host rm -rf /srv/a", "ssh -p 22 host 'cd /srv && rm a'",
    // A shell reads what it is given
    "bash -euo pipefail <<'EOF'\nrm -rf build\nEOF", "bash -s -- a <<'EOF'\nrm a\nEOF", "zsh -o errexit <<'EOF'\ngit push\nEOF", "bash /dev/stdin <<'EOF'\nrm a\nEOF", "sh -x - <<'EOF'\nrm a\nEOF", "ssh host <<'EOF'\nrm a\nEOF", "ssh host bash <<'EOF'\nrm a\nEOF", "ssh host 'bash -s' <<'EOF'\nrm a\nEOF", "ssh host 'cd /srv && sudo bash' <<'EOF'\nrm a\nEOF",
    "bash -c \"$(cat <<'EOF'\nrm -rf build\nEOF\n)\"", "eval \"$(printf 'rm a')\"", "printf '%s\\n' 'rm a' | sh", "bash -o pipefail -c 'git push'", "bash --norc -c 'git push'", "bash -c -- 'git push'",
    // Nobody can say which command it is
    "CMD=\"git push origin dev\"; $CMD", "CMD=\"git push\"; eval \"$CMD\"", "x='rm a'; eval $x", "RM=rm; $RM -rf build", "$RM -rf build", "eval \"$CMD\"", "bash -c \"$CMD\"", "\"$(which rm)\" a", "$(cat cmd.txt)", "ls && \"$X\" a", "export RM=rm; (cd a; $RM b)", "c=(git push); \"${c[@]}\"", "X=ls; X=rm; $X a", "${GIT:-git} push", "$PYTHON -m twine upload dist/*", "sudo $CMD", "for p in rm mv; do $p a; done",
    // Scripts in other languages
    "python3 -c \"import shutil; shutil.rmtree('build')\"", "python3 - <<'EOF'\nimport os\nos.remove('a')\nEOF", "python3 -c 'os.unlink(\"a\")'", "node -e \"require('fs').rmSync('build')\"", "node -e \"fs.rm('a')\"", "node <<'EOF'\nfs.rmdirSync('a')\nEOF", "perl -e 'unlink \"a\"'", "ruby -e 'File.delete(\"a\")'", "pwsh -c 'Remove-Item a'", "osascript -e 'tell application \"Mail\" to send m'", "osascript -e 'tell application \"Finder\" to delete x'", "osascript -e 'do shell script \"rm -rf /tmp/a\"'", "osascript <<'EOF'\ndo shell script \"cd \\\"a b\\\" && git push\"\nEOF",
    // More of git
    "git checkout app/Once.swift", "git checkout HEAD Makefile", "git checkout -f", "git checkout -f dev", "git checkout .", "git -C /work checkout a.css", "git switch -f dev", "git switch --discard-changes dev", "git reset --merge", "git update-ref -d refs/heads/x", "git reflog expire --expire=now --all", "git gc --prune=now", "git submodule foreach 'git push'", "git submodule foreach --recursive git clean -fd", "git rebase -x 'git push' dev", "git rebase --exec 'rm a' dev", "jj git push", "hg push", "glab mr create", "glab mr merge 5",
    "git -c a=1 -c b=2 -c c=3 -c d=4 -c e=5 -c f=6 -c g=7 -c h=8 -c i=9 push", "GIT PUSH x; RM a",
    // More that runs something
    "trap 'rm -f \"$tmp\"' EXIT; ls", "ls *.o | parallel rm", "parallel rm ::: a b", "op run -- git push", "mise exec -- git push", "mise x -- npm publish", "uv tool run twine upload dist/*", "pipx run twine upload dist/*", "npx rimraf dist", "npx shx rm -rf dist", "docker run --rm -v $PWD:/w alpine rm -rf /w/build", "docker run --name x alpine rm a",
    // More clouds
    "aws s3api delete-object --bucket b --key k", "aws ec2 terminate-instances --instance-ids i", "aws --profile x cloudformation delete-stack --stack-name s", "gsutil rm gs://b/a", "gsutil -m cp a gs://b", "cdk deploy", "cdk destroy", "pulumi up", "pulumi destroy", "helm upgrade x .", "helm uninstall x", "supabase db push", "supabase db reset", "supabase functions deploy x", "docker compose down -v", "kubectl scale --replicas=0 deployment x", "docker-compose down --volumes", "redis-cli FLUSHALL", "redis-cli -h x flushdb", "rclone sync a r:b", "rclone delete r:b", "rclone purge r:b",
    // Scripts and targets that say it
    "make deploy", "make -j8 test deploy", "make clean", "npm run deploy", "npm run deploy:prod", "yarn deploy", "bun run release", "pnpm run publish", "./deploy.sh", "./scripts/deploy_all.sh now", "bash scripts/release.sh", "python3 scripts/deploy.py", "node clean.js", "source deploy.sh",
    // Not only what it would do
    "git push --dry-run && git push", "kubectl apply --dry-run=none -f x", "git restore --staged --worktree a", "bash -c 'rm a' --help", "rsync -h a host:b", "rm a --help", "bash -c 'rm a' -n", "gh api repos/x/y/issues -f title=GET", "rm a --dry-run", "npm publish --dry-run=false", "curl -d localhost example.org", "curl -d x localhost:3000 example.org", "git checkout --theirs a", "curl -d x localhost:3000 https://example.org", "curl -d x https://localhost.example.org", "curl -d x http://localhost:80@example.org", "curl -G -X POST https://example.org", "gh api graphql -f query='mutation { x }'", "gh api graphql -f query=\"$Q\"",
    // What cannot be taken apart
    "echo 'a", "echo \"a", "echo `a", "echo $(ls", "(ls", "ls )", "cat <<EOF\nno end", "echo " + String(repeating: "x", count: 20_000), String(repeating: "(", count: 5000), String(repeating: "$((", count: 5000), String(repeating: "eval ", count: 3900), String(repeating: "sudo --a ", count: 2000) + "ls",
]

/// Nothing does.
private let stays = [
    "ls", "make planets", "make planets && open build/orrery.html", "swift build", "npm run build", "npm install", "npm test", "npx tsc --noEmit", "uv run pytest -q", "python3 -m http.server", "python3 trash.py", "cargo build", "docker build -t x .", "docker run --rm x", "docker ps", "gem list",
    "git status", "git log --oneline", "git --no-pager log -5", "git -C /work/orrery status", "git pull", "git fetch --prune", "git add -A", "git commit -m 'delete the old moons'", "git commit -m \"rm a && git push\"", "git commit -m \"$(cat <<'EOF'\nDon't rm this; git push later (it's `rm`)\n\n$(rm a)\nEOF\n)\"", "git checkout main", "git checkout -b push", "git reset --soft HEAD~1", "git reset a.css", "git branch", "git branch --list 'D*'", "git tag v1", "git stash", "git stash push -m drop", "git stash list", "git worktree add ../new", "git worktree list", "git diff -- a.css", "git help push", "git log --grep push",
    "gh pr view 5", "gh pr list", "gh pr diff 5", "gh pr checks", "gh issue list --search 'delete'", "gh run view 5 --log", "gh run list", "gh release list", "gh repo view", "gh api repos/uv/x", "gh api -X GET repos/uv/x", "gh api --method get repos/uv/x", "gh search code delete", "gh workflow list",
    "vercel ls", "vercel logs x", "vercel --version", "netlify status", "wrangler dev", "firebase emulators:start", "fly status", "gcloud config list", "aws s3 ls", "kubectl get pods", "kubectl -n prod describe pod x", "terraform plan",
    "rsync -a build/ site/", "rsync -a host:/srv/x ./x", "scp host:a.zip .", "curl https://example.org", "curl -fsSL https://example.org -o a", "curl -X GET https://example.org", "curl -I https://example.org", "curl --request-target /x https://example.org", "wget https://example.org/a", "wget -qO- https://example.org",
    "echo 'rm this'", "echo \"rm this; git push\"", "echo rm a", "echo 'a' # rm a", "grep -r 'git push' .", "grep -rn \"rm -rf\" docs | head", "ls | xargs grep rm", "ls | xargs -0 grep rm", "cat delete.md", "cd trash", "ls trash", "man rm", "which rm", "command -v rm", "type rm", "find . -name rm", "find . -name '*.o' -exec ls {} +", "sed -n '1,5p' push.md", "sudo ls", "sudo -u rm ls", "env", "time make", "timeout 10 make", "sh -c 'ls'", "bash build.sh", "bash build.sh rm", "eval 'ls'", "ssh host ls",
    "psql -c 'select * from moons'", "psql -c 'select * from drop_log'", "sqlite3 a.db .tables", "echo 'drop table moons'", "grep 'drop table' a.sql", "cat <<'EOF' > a.sh\nrm a\ngit push\nEOF", "cat <<-EOF\n\tit's \"fine\n\tEOF\nls", "python3 - <<'EOF'\nprint(\"don't rm\")\nEOF",
    "awk 'BEGIN { rm = 1 } /x/ { print rm }' a", "sed -E 's/(rm|b) a/\\1/g' a", "jq -r '.[] | select(.a==\"rm\")' a", "rg -n \"gh pr merge|git push\" .", "[[ $a == *rm* ]] && ls", "[ \"$a\" = \"rm\" ]", "x='rm a'; echo $x", "find . \\( -name rm -o -name b \\) -print",
    "echo $x", "cat \"$f\"", "\"$PYTHON\" -m pytest", "$PY -m pytest", "$NODE a.js", "${PYTHON:-python3} a.py", "X=ls; $X -la", "BIN=./build/tool; \"$BIN\" --x", "c=(ls -la); \"${c[@]}\"", "\"$HOME/bin/tool\" x", "$(which python3) a.py", "files=($(git ls-files)); echo ${#files[@]}", "files=(\"$a\" \"$b\")", "[[ $a == 1 && $b =~ ^(rm|x)$ ]] && ls", "if [[ $a < $b || $c ]]; then ls; fi", "eval \"$(brew shellenv)\"", "eval \"$(ssh-agent -s)\"", "bash \"$script\"", "docker run --name x \"$IMAGE\"", "exec $SHELL -l", "bash -n deploy.sh", "gh api -X GET search/issues -f q=x", "for f in a b; do python3 $f.py; done", "python3 \"$f\"", "\"/Applications/Release It.app/run\" a",
    "python3 -c 'print(1)'", "python3 -m json.tool a.json", "node -e 'console.log(1)'", "node unlink.js", "osascript -e 'display notification \"x\"'", "osascript -e 'do shell script \"ls\"'", "bash -euo pipefail <<'EOF'\nls\nEOF", "bash tests/run.sh delete_test", "trap 'echo done' EXIT", "trap - EXIT", "parallel echo ::: a b", "git submodule foreach 'git status'", "git rebase dev", "git switch dev", "git switch -c x", "git gc", "git checkout -", "git checkout -b fix/x origin/dev", "docker compose down", "docker run --rm -it x bash", "aws sts get-caller-identity", "helm list", "make test", "make CONFIG=release", "npm run clean-room-x --help", "cat release.md", "cargo build --release", "ls deploy", "git checkout release",
    "rm --help", "git push --help", "git push -h", "gh pr create --help", "git push --dry-run", "git push -n", "npm publish --dry-run", "rsync -avn a/ host:b/", "git clean -n", "git clean -nfd", "git clean --dry-run", "git restore --staged a", "git rm --cached a", "curl -s -X POST localhost:3000/test -d '{}'", "curl -d x http://127.0.0.1:8080/a", "wget --post-data=x http://localhost/a", "curl -G https://example.org --data-urlencode q=x", "curl -sG -d q=x https://example.org", "curl -X HEAD https://example.org", "gh api graphql -f query='query { viewer { login } }'", "gh api graphql -f query='{ viewer { login } }'", "gh api graphql -F n=5 -f query='query($n: Int!) { x(first: $n) { id } }'",
    "echo $((1 << 2))", "((i++))", "for f in rm mv; do echo $f; done", "for ((i = 0; i < 3; i++)); do echo $i; done", "case $x in a) ls;; b|c) ls;; esac", "echo \"$(case $x in a) ls;; esac)\"", "echo ${x#\\'}", "echo $'it\\'s'", "x=(a b)", "[[ -f a && -n $b ]] && ls", "ls 2>&1 | tee log", "ls > rm", "echo don\\'t", "",
]

private func first(_ command: String, _ rules: [String] = [], _ more: [String] = []) -> Bool { Once(tool: "Bash", command: command, rules: rules).holds(more) }

@MainActor let onceTests: [Test] = [
    ("allow once: what leaves the Mac or deletes something, wherever it stands in a command", {
        check(goes.count + stays.count >= 80)
        for c in goes { check(first(c), "stays: \(c.prefix(120))") }
        for c in stays { check(!first(c), "goes: \(c)") }
    }),
    ("allow once: nothing takes long, however it is nested", {
        let from = Date()
        for c in [String(repeating: "(", count: 19_000), String(repeating: "$((", count: 6000), String(repeating: "${x:-", count: 3900), String(repeating: "`", count: 19_000), String(repeating: "eval ", count: 3900), String(repeating: "sudo --a eval ", count: 1400), String(repeating: "xargs --a sh -c ", count: 1200),
                  String(repeating: "a;", count: 9900), String(repeating: "x='$x' $x;", count: 1900), "x='$x $x'; $x", String(repeating: "git --a stash ", count: 1400), String(repeating: "git --a b ", count: 1900), String(repeating: "find . -exec ", count: 1500), String(repeating: "echo a|", count: 2800)] { _ = first(c, [c]) }
        check(Date().timeIntervalSince(from) < 10, "\(Date().timeIntervalSince(from)) s")
    }),
    ("allow once: a rule that covers such commands counts like one", {
        for r in ["git push:*", "git push *", "git push origin dev", "git:*", "git *", "git*", "git pu*", "g*", "*", "git -C /work:*", "git * main", "* --force", "git reset:*", "git branch:*", "git checkout:*", "gh:*", "gh pr:*", "gh pr create:*", "gh api:*", "npm:*", "rm:*", "/bin/rm:*", "find:*", "find . -name:*", "curl:*", "curl -s https://example.org:*",
                  "rsync:*", "scp:*", "docker:*", "aws s3:*", "psql:*", "sudo:*", "xargs:*", "env:*", "bash:*", "bash -c:*", "sh -c 'rm a'", "npx:*", "ssh host:*", "timeout 10:*", "vercel:*",
                  "node:*", "node -e:*", "perl:*", "ruby:*", "osascript:*", "osascript -e:*", "deno:*", "make:*", "timeout 10 make:*", "npm run:*", "bun run:*", "docker run:*", "source:*", "bash script.sh:*", "bash -euo pipefail:*", "python3:*", "trap:*", "parallel:*", "git switch:*", "git rebase:*", "make deploy:*", "./deploy.sh:*", "git push --dry-run:*", "curl -G:*", "curl -s localhost:3000:*", "$X:*", "redis-cli:*", "fd:*", "helm:*", "cd /work && npm run:*"] { check(first("ls", [r]), "stays: \(r)") }
        for r in ["ls:*", "make planets *", "make planets", "git status:*", "git status", "git log *", "git add:*", "git commit:*", "git commit -m 'rm a'", "git -C /work log:*", "git --no-pager log:*", "gh pr view:*", "npm run build:*", "node a.js:*", "bash -n:*", "git switch -c x", "make test:*", "docker ps:*", "aws s3 ls:*", "xargs grep:*", "npx tsc:*", "uv run pytest:*", "timeout 10 make test:*", "grep \"a.*b\" c", "vercel ls:*", "kubectl get:*"] {
            check(!first("ls", [r]), "goes: \(r)")
        }
        // One of several is enough.
        check(first("ls", ["ls:*", "git push:*"]) && !first("ls", ["ls:*", "cp:*"]))
    }),
    ("allow once: the name of a tool says it with one of its words", {
        for t in ["mcp__mail__send_message", "mcp__garden__delete_bed", "mcp__garden__removeBed", "SendMessage", "mcp__x__file-upload", "mcp__x__shareFile", "mcp__github__merge_pull_request", "mcp__x__publishPage", "mcp__x__trash_file", "mcp__x__postReply", "mcp__x__HTTPPost", "mcp__x__deploy", "mcp__x__db_drop", "mcp__github__push_files"] { check(Once(tool: t).holds(), "stays: \(t)") }
        for t in ["Edit", "Write", "WebFetch", "mcp__garden__plant_tree", "mcp__x__list_senders", "mcp__x__undelete2", "mcp__x__dropdown", "mcp__x__postpone"] { check(!Once(tool: t).holds(), "goes: \(t)") }
    }),
    ("allow once: the config adds beginnings of commands and names of tools, and what is broken adds nothing", {
        let more = ["make ship", "mcp__garden__plant_tree", "./send.sh"]
        for c in ["make ship", "make ship VERSION=2", "make -C /work ship", "ls && sudo make ship", "sh -c 'make ship'", "/work/send.sh now"] { check(first(c, [], more) && !first(c), c) }
        for c in ["make", "make planets", "make shipping", "echo make ship", "echo 'make ship'"] { check(!first(c, [], more), c) }
        for r in ["make:*", "make ship:*", "*"] { check(first("ls", [r], more), r) }
        check(!first("ls", ["make planets:*"], more))
        check(Once(tool: "mcp__garden__plant_tree").holds(more) && !Once(tool: "mcp__garden__plant_tree_house").holds(more))
        check(!first("ls", [], ["", "  "]))

        let home = "/tmp/nh-once-\(getpid())", file = home + "/.config/autopilot-app/config.json"
        defer { try? FileManager.default.removeItem(atPath: home) }
        try FileManager.default.createDirectory(atPath: home + "/.config/autopilot-app", withIntermediateDirectories: true)
        same(Settings(home: home).allowOnceFirst, [])
        for (text, its) in [(#"["make ship", "mcp__x__y"]"#, ["make ship", "mcp__x__y"]), ("[]", []), (#""make ship""#, []), ("true", []), (#"["make ship", 3]"#, []), (#"{"make ship": true}"#, []), ("null", [])] as [(String, [String])] {
            try #"{"allowOnceFirst": \#(text), "messages": {"staySeconds": 4}}"#.write(toFile: file, atomically: true, encoding: .utf8)
            let s = Settings(home: home)
            same(s.allowOnceFirst, its); same(s.stays, 4)
            check(first("git push", [], s.allowOnceFirst) && !first("ls", [], s.allowOnceFirst), text)
        }
        // Which words are a line. The core tells about a wrong value.
        for (text, its) in [(#""finished""#, Comes.finished), (#""everything""#, .everything), (#""some""#, .everything), ("3", .everything)] {
            try #"{"comes": \#(text)}"#.write(toFile: file, atomically: true, encoding: .utf8)
            let m = Model(place: Place(Render.macBook), material: .blend, clock: { S.clock })
            m.take(Watch.News(state: S.state(chats: []), yesterday: [], settings: Settings(home: home)))
            same(m.comes, its)
        }
        // From the file to the sheet.
        try #"{"allowOnceFirst": ["make planets"]}"#.write(toFile: file, atomically: true, encoding: .utf8)
        let m = Model(place: Place(Render.macBook), material: .blend, clock: { S.clock })
        m.take(Watch.News(state: S.state(chats: [S.chat(S.permission, asks: S.makes)]), yesterday: [], settings: Settings(home: home), asks: [S.makes]))
        same(m.allowOnceFirst, ["make planets"])
    }),
]
