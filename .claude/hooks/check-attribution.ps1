# PreToolUse hook on Bash: blocks commits and PR bodies that carry attribution other than "Assisted-by: Claude".
$cmd = ([Console]::In.ReadToEnd() | ConvertFrom-Json).tool_input.command
if ($cmd -notmatch 'git\s+commit|/pulls|gh\s+pr\s') { exit 0 }

# The message can also come from a file: git commit -F msg.txt, gh api -F body=@body.md or --input pr.json.
$text = $cmd
foreach ($m in [regex]::Matches($cmd, '(?:-F|--file|--input)[ =]+([^\s;&|]+)')) {
    $file = $m.Groups[1].Value -replace '^\w+=@', ''
    if (Test-Path -LiteralPath $file -PathType Leaf) { $text += "`n" + (Get-Content -LiteralPath $file -Raw) }
}

if ($text -match 'Co-Authored-By|Claude-Session|Generated (with|by) \[?Claude Code') {
    [Console]::Error.WriteLine('Blocked: commits end with only "Assisted-by: Claude", and PR bodies carry no attribution or "Generated with Claude Code" footer (CLAUDE.md, Commits and PRs). Remove those lines and retry.')
    exit 2
}
