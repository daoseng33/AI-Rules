# Installs the shared AI rules for Claude Code and Codex on Windows.
# - ~/.ai-rules: a directory junction to this clone (no admin rights needed).
# - Claude Code: ~/.claude/CLAUDE.md is a one-line import of ~/.ai-rules/CLAUDE.md.
# - Codex: ~/.codex/AGENTS.md is a copy, because Codex cannot import files and
#   file symlinks need admin rights. Re-run this script after every `git pull`.
# - Git: two global config keys that run hooks/commit-msg in every repo.
$ErrorActionPreference = "Stop"

# Returns the absolute path a link points to. Windows PowerShell can report a
# junction target in NT form ("\??\C:\..."), and a symlink target may be
# relative to the link's own directory.
function Get-LinkTarget($Item) {
    $Target = [string](@($Item.Target)[0]) -replace '^\\\?\?\\', ''
    if ([System.IO.Path]::IsPathRooted($Target)) { return $Target }
    return [System.IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $Item.FullName) $Target))
}

# Resolve the clone's real path: run as ~/.ai-rules/scripts/install-windows.ps1,
# $PSScriptRoot would make the clone look like the ~/.ai-rules junction itself.
$RepoItem = Get-Item -LiteralPath (Split-Path -Parent $PSScriptRoot) -Force
$RepoDir = if ($RepoItem.LinkType) { Get-LinkTarget $RepoItem } else { $RepoItem.FullName }
$RulesLink = Join-Path $env:USERPROFILE ".ai-rules"
$ClaudeDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $env:USERPROFILE ".claude" }
$CodexDir = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE ".codex" }
# Legacy path that some projects' rules reference literally.
$LegacyDocsLink = Join-Path $env:USERPROFILE ".claude\docs"
$BackupSuffix = "bak." + (Get-Date -Format "yyyyMMdd-HHmmss")
$ClaudeImport = "@~/.ai-rules/CLAUDE.md"
# Windows PowerShell 5.1 writes a BOM with -Encoding utf8, which would hide the
# leading "@" of the import from Claude Code.
$Utf8NoBom = New-Object System.Text.UTF8Encoding $false
# The commit hook's name in the global git config (`hook.<name>.*`), and the
# command Git's own sh runs for it. Both must match scripts/install-macos.sh,
# which explains them; scripts/tests/install-windows-test.sh compares the two.
$HookName = "ai-rules-verified"
$HookCommand = 'h="$HOME/.ai-rules/hooks/commit-msg"; [ -x "$h" ] || { echo "ai-rules: $h is missing or not executable; the Verified: trailer is not checked" >&2; exit 0; }; "$h"'

# Moves an existing path aside and returns the backup path, or $null if there
# was nothing to back up.
function Backup-Path([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $Backup = "$Path.$BackupSuffix"
    Move-Item -LiteralPath $Path -Destination $Backup
    Write-Host "Backed up $Path -> $Backup"
    return $Backup
}

# Backs up $Path, runs $Write, and puts the backup back if $Write fails, so a
# failed install never leaves the path missing.
function Invoke-Replace([string]$Path, [scriptblock]$Write) {
    $Backup = Backup-Path $Path
    try {
        & $Write
    } catch {
        if ($Backup) {
            # Drop a partial write so the backup can move back into place.
            Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
            Move-Item -LiteralPath $Backup -Destination $Path
        }
        throw
    }
}

# Points $Link at the $Target directory with a junction: replaces an existing
# link, backs up a real file or directory, and leaves the path alone when it
# already is the target. If creating the junction fails, the previous state is
# restored.
function Set-Junction([string]$Link, [string]$Target) {
    $Existing = Get-Item -LiteralPath $Link -Force -ErrorAction SilentlyContinue
    if ($Existing -and -not $Existing.LinkType -and $Existing.FullName -eq (Get-Item -LiteralPath $Target -Force).FullName) {
        Write-Host "Skipped ${Link}: it already is $Target"
        return
    }
    if ($Existing -and $Existing.LinkType) {
        $OldTarget = Get-LinkTarget $Existing
        # Deleting the link itself (non-recursively) never touches the files it points to.
        if ($Existing.PSIsContainer) {
            [System.IO.Directory]::Delete($Link, $false)
        } else {
            [System.IO.File]::Delete($Link)
        }
        try {
            New-Item -ItemType Junction -Path $Link -Target $Target | Out-Null
        } catch {
            if ($Existing.PSIsContainer -and $OldTarget) {
                New-Item -ItemType Junction -Path $Link -Target $OldTarget | Out-Null
            }
            throw
        }
        Write-Host "Linked $Link -> $Target (was -> $OldTarget)"
    } else {
        Invoke-Replace $Link { New-Item -ItemType Junction -Path $Link -Target $Target | Out-Null }
        Write-Host "Linked $Link -> $Target"
    }
}

# Writes one key of the commit hook to the global git config and reads it back:
# Windows PowerShell can cut a value at an inner double quote while git still
# reports success.
function Set-HookConfig([string]$Name, [string]$Value) {
    $Key = "hook.$HookName.$Name"
    # Windows PowerShell always passes arguments the legacy way, where an inner
    # double quote needs a backslash. Ask PowerShell 7 for the same.
    $PSNativeCommandArgumentPassing = "Legacy"
    git config --global $Key $Value.Replace('"', '\"')
    if ($LASTEXITCODE -ne 0) { throw "git config --global $Key failed with exit code $LASTEXITCODE" }
    $Stored = git config --global --get $Key
    if ($Stored -cne $Value) {
        # A damaged command would block every commit on the machine, so leave no
        # hook at all. (Writing the old value back could damage it the same way.)
        git config --global --remove-section "hook.$HookName"
        throw "git config --global $Key was stored as '$Stored' instead of '$Value'; the commit hook was removed."
    }
}

# Whether this Git runs config-based hooks (2.54 or later).
function Test-ConfigHook {
    # Under "Stop", Windows PowerShell turns redirected stderr into an exception.
    $ErrorActionPreference = "Continue"
    git -C $RepoDir -c hook.probe.event=commit-msg -c hook.probe.command=true hook list commit-msg 2>$null | Out-Null
    return $LASTEXITCODE -eq 0
}

# 1. ~/.ai-rules -> this clone
Set-Junction $RulesLink $RepoDir

# 2. Claude Code: import stub, plus the legacy ~/.claude/docs path
New-Item -ItemType Directory -Path $ClaudeDir -Force | Out-Null
$ClaudeMd = Join-Path $ClaudeDir "CLAUDE.md"
$CurrentStub = if (Test-Path -LiteralPath $ClaudeMd) { [System.IO.File]::ReadAllText($ClaudeMd).Trim() } else { $null }
if ($CurrentStub -ne $ClaudeImport) {
    Invoke-Replace $ClaudeMd { [System.IO.File]::WriteAllText($ClaudeMd, "$ClaudeImport`n", $Utf8NoBom) }
}
Write-Host "Installed $ClaudeMd (imports ~/.ai-rules/CLAUDE.md)"
New-Item -ItemType Directory -Path (Split-Path -Parent $LegacyDocsLink) -Force | Out-Null
Set-Junction $LegacyDocsLink (Join-Path $RepoDir "docs")

# Claude Code subagents: copies, because file symlinks need admin rights.
# One file each, so the user's own agents in ~/.claude/agents stay beside them.
$ClaudeAgentsDir = Join-Path $ClaudeDir "agents"
New-Item -ItemType Directory -Path $ClaudeAgentsDir -Force | Out-Null
foreach ($Agent in Get-ChildItem -LiteralPath (Join-Path $RepoDir "agents") -Filter "*.md" -File) {
    $AgentCopy = Join-Path $ClaudeAgentsDir $Agent.Name
    $AgentIsCurrent = (Test-Path -LiteralPath $AgentCopy) -and
        ((Get-FileHash -LiteralPath $AgentCopy).Hash -eq (Get-FileHash -LiteralPath $Agent.FullName).Hash)
    if (-not $AgentIsCurrent) {
        Invoke-Replace $AgentCopy { Copy-Item -LiteralPath $Agent.FullName -Destination $AgentCopy }
    }
    Write-Host "Installed $AgentCopy (a copy: re-run this script after git pull)"
}

# 3. Codex: copy
New-Item -ItemType Directory -Path $CodexDir -Force | Out-Null
$CodexAgents = Join-Path $CodexDir "AGENTS.md"
$SourceAgents = Join-Path $RepoDir "AGENTS.md"
$IsCurrent = (Test-Path -LiteralPath $CodexAgents) -and
    ((Get-FileHash -LiteralPath $CodexAgents).Hash -eq (Get-FileHash -LiteralPath $SourceAgents).Hash)
if (-not $IsCurrent) {
    Invoke-Replace $CodexAgents { Copy-Item -LiteralPath $SourceAgents -Destination $CodexAgents }
}
Write-Host "Installed $CodexAgents (a copy: re-run this script after git pull)"

if (Test-Path -LiteralPath (Join-Path $CodexDir "AGENTS.override.md")) {
    Write-Warning "$CodexDir\AGENTS.override.md exists; Codex reads it instead of AGENTS.md."
}

# 4. Commit hook: checks the `Verified:` trailer (docs/git-conventions.md) on
# commits made from an agent session, in every repo on this machine. Setting
# the same keys again replaces them, so re-running adds no duplicate.
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Warning "git was not found; the commit hook was not installed."
} else {
    # The command goes first: Git stops with an error on a hook that has an
    # event but no command.
    Set-HookConfig "command" $HookCommand
    Set-HookConfig "event" "commit-msg"
    Write-Host "Installed the commit-msg hook (git config --global hook.$HookName.*)"
    if (-not (Test-ConfigHook)) {
        Write-Warning "$(git --version) does not run config-based hooks (needs 2.54 or later); the Verified: trailer is not checked until Git is updated."
    }
    # Git takes its home from HOME or HOMEDRIVE and HOMEPATH before USERPROFILE.
    git -c "alias.ai-rules-probe=!test -x ~/.ai-rules/hooks/commit-msg" ai-rules-probe
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Git's home directory has no runnable .ai-rules/hooks/commit-msg (is HOME set to something other than ${env:USERPROFILE}?); the Verified: trailer is not checked."
    }
}
